import AppKit
import Observation

@MainActor @Observable
final class LocalTransferCoordinator {
    private let activation: ActivationPolicy?
    private(set) var session: LocalTransferSession?
    private(set) var networks: [LocalTransferNetwork] = []
    var selectedNetwork: LocalTransferNetwork?
    var draft = ""
    private(set) var selectedFiles: [URL] = []
    private(set) var notice: String?
    private(set) var error: String?
    private(set) var working = false

    @ObservationIgnored private var operation: Task<Void, Never>?
    @ObservationIgnored private var operationID: UUID?
    @ObservationIgnored private var chooser: NSOpenPanel?
    @ObservationIgnored private lazy var window: AppWindowController = {
        let controller = AppWindowController(
            title: String(localized: "Local Transfer"),
            contentSize: Theme.Size.utilityFocusWindow, minimumSize: Theme.Size.utilityFocusMinimum,
            resizable: true, autosaveName: "UtilityFocus-localTransfer",
            activation: activation, closesOnEscape: true)
        controller.onClose = { [weak self] in
            self?.stop()
            self?.session = nil
        }
        return controller
    }()

    init(activation: ActivationPolicy? = nil) {
        self.activation = activation
    }

    func show() {
        refreshNetworks()
        window.show(chrome: UtilityWindowChrome()) { LocalTransferView().environment(self) }
    }

    func show(files: [URL]) {
        show()
        guard !files.isEmpty else { return }
        guard !working else {
            error = String(localized: "Wait for the current transfer to finish and try again.")
            return
        }
        clearSelection()
        guard files.count <= LocalTransferItem.itemLimit else {
            error = String(localized: "Select up to 8 files at a time.")
            return
        }
        selectedFiles = files
    }

    func removeFile(at index: Int) {
        guard !working, selectedFiles.indices.contains(index) else { return }
        selectedFiles.remove(at: index)
        error = nil
    }

    func clearSelection() {
        selectedFiles = []
        error = nil
        notice = nil
    }

    func shareSelection() {
        let files = selectedFiles
        guard !files.isEmpty, session?.state != .starting else { return }
        let current = session
        let active = current?.isActive == true
        let network = selectedNetwork
        perform { coordinator in
            let items = try await LocalTransferFiles.read(files, queued: current?.outgoing ?? [])
            try Task.checkCancellation()
            guard coordinator.session === current, coordinator.selectedFiles == files else { return }
            if active {
                guard let current, current.isActive else { return }
                guard current.share(items) else { throw LocalTransferFiles.Failure.queueFull }
            } else {
                guard coordinator.selectedNetwork == network, coordinator.startSharing(files: items) else { return }
            }
            coordinator.clearSelection()
        }
    }

    func close() {
        window.close()
    }

    func start() {
        guard selectedFiles.isEmpty, !working else { return }
        _ = startSharing(files: [])
    }

    private func startSharing(files: [LocalTransferItem]) -> Bool {
        switch session?.state {
        case .starting, .active: return false
        default: break
        }
        let network = selectedNetwork
        refreshNetworks()
        error = nil
        notice = nil
        guard let network, network == selectedNetwork else {
            error = String(localized: "No local network found. Connect to Wi-Fi or Ethernet and try again.")
            return false
        }
        do {
            session = try LocalTransferSession(network: network, files: files)
            return true
        } catch {
            self.error = String(localized: "Could not start sharing. Check Local Network access in System Settings.")
            return false
        }
    }

    func stop() {
        session?.stop()
        sessionDidEnd()
    }

    func sessionDidEnd() {
        operationID = nil
        operation?.cancel()
        operation = nil
        chooser?.cancel(nil)
        chooser = nil
        working = false
        draft = ""
        clearSelection()
        refreshNetworks()
    }

    func copyLink(_ url: URL) {
        guard session?.isActive == true, session?.state == .active(url) else { return }
        guard copy(url.absoluteString) else { return }
        notice = String(localized: "Link copied.")
    }

    func copyText(_ item: LocalTransferItem) {
        guard let session, session.isActive, session.incoming.contains(where: { $0.id == item.id }) else { return }
        guard copy(item.text) else { return }
        notice = String(localized: "Text copied.")
    }

    func shareText() {
        guard let session, session.canShare else { return }
        let value = draft
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard value.utf8.count <= LocalTransferItem.textLimit else {
            error = String(localized: "Text must fit within 64 KiB.")
            return
        }
        guard session.share(LocalTransferItem(kind: .text, name: "", data: Data(value.utf8))) else {
            error = String(localized: "The share queue is full. Remove an item and try again.")
            return
        }
        draft = ""
        error = nil
        notice = String(localized: "Available on the phone.")
    }

    func chooseFile() {
        guard let session, session.canShare else { return }
        let panel = NSOpenPanel()
        panel.prompt = String(localized: "Share File")
        panel.resolvesAliases = false
        perform(with: panel, session: session) { coordinator, current, url in
            let item = try await LocalTransferFiles.read(url)
            try Task.checkCancellation()
            guard current.share(item) else {
                coordinator.error = String(localized: "The share queue is full. Remove an item and try again.")
                return
            }
            coordinator.notice = String(localized: "Available on the phone.")
        }
    }

    func save(_ item: LocalTransferItem) {
        guard let session, session.isActive, session.incoming.contains(where: { $0.id == item.id }) else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Save Here")
        panel.message = String(localized: "Choose a folder for the received file.")
        perform(with: panel, session: session) { coordinator, current, url in
            let destination = try await LocalTransferFiles.write(item, into: url)
            try Task.checkCancellation()
            current.removeIncoming(item.id)
            coordinator.notice = String(localized: "Saved \(destination.lastPathComponent).")
        }
    }

    func refreshNetworks() {
        networks = LocalTransferNetwork.available()
        if let selectedNetwork, networks.contains(selectedNetwork) { return }
        selectedNetwork = networks.first
    }

    private func copy(_ text: String) -> Bool {
        notice = nil
        error = nil
        NSPasteboard.general.clearContents()
        guard NSPasteboard.general.setString(text, forType: .string) else {
            error = String(localized: "Could not copy to the clipboard.")
            return false
        }
        return true
    }

    private func perform(
        with panel: NSOpenPanel, session: LocalTransferSession,
        action: @escaping @MainActor (LocalTransferCoordinator, LocalTransferSession, URL) async throws -> Void
    ) {
        guard operationID == nil, session.isActive else { return }
        chooser = panel
        perform { coordinator in
            let result = await panel.begin()
            try Task.checkCancellation()
            coordinator.chooser = nil
            guard result == .OK, let url = panel.url,
                coordinator.session === session, session.isActive else { return }
            try await action(coordinator, session, url)
        }
    }

    private func perform(_ action: @escaping @MainActor (LocalTransferCoordinator) async throws -> Void) {
        guard operationID == nil else { return }
        let id = UUID()
        operationID = id
        working = true
        notice = nil
        error = nil
        operation = Task { [weak self] in
            guard let self, operationID == id, !Task.isCancelled else { return }
            defer {
                if operationID == id {
                    operationID = nil
                    working = false
                    operation = nil
                }
            }
            do {
                try await action(self)
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled, operationID == id else { return }
                self.error = switch error {
                case LocalTransferFiles.Failure.queueFull:
                    String(localized: "The share queue is full. Remove an item and try again.")
                case LocalTransferFiles.Failure.tooLarge:
                    String(localized: "Files must fit within 32 MiB.")
                case LocalTransferFiles.Failure.invalidFile:
                    String(localized: "Could not read this file. Choose a regular file with a supported name.")
                default:
                    error.localizedDescription
                }
            }
        }
    }
}
