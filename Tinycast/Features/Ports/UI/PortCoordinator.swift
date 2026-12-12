import AppKit
import Observation

@MainActor
@Observable
final class PortCoordinator {
    private unowned let core: AppCore
    private let window: AppWindowController
    @ObservationIgnored private var operation: Task<Void, Never>?
    private(set) var busy = false
    private(set) var error: String?
    private(set) var listeners: [LocalListener] = []
    var selection: LocalListener.Identity?
    var query = "" {
        didSet {
            if selected == nil { selection = results.first?.id }
        }
    }

    init(core: AppCore) {
        self.core = core
        window = AppWindowController(
            title: CommandID.portManager.name, contentSize: Theme.Size.utilityFocusWindow,
            minimumSize: Theme.Size.utilityFocusMinimum, resizable: true, autosaveName: "PortManager",
            activation: core.activationPolicy, closesOnEscape: true)
        window.onClose = { [weak self] in self?.clear() }
    }

    var results: [LocalListener] {
        let filter = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return listeners.filter { $0.matches(filter) }
    }

    var selected: LocalListener? { results.first { $0.id == selection } }

    var canStop: Bool {
        !busy && selected?.canStop(user: getuid(), caller: getpid()) == true
    }

    func show() {
        window.show(chrome: UtilityWindowChrome()) { PortManagerView().environment(self) }
        refresh()
    }

    func close() { window.close() }

    func copyPort() {
        guard let item = selected else { return }
        let board = NSPasteboard.general
        board.clearContents()
        if board.setString(String(item.id.port), forType: .string) {
            core.showMessage(String(localized: "Copied"))
        } else {
            core.showMessage(String(localized: "Could not copy to the clipboard."), tone: .danger)
        }
    }

    func revealDirectory() {
        guard let item = selected, !item.directory.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: item.directory, directoryHint: .isDirectory)])
    }

    func refresh() {
        guard !busy else { return }
        busy = true
        operation = Task { [weak self] in await self?.load() }
    }

    func confirmStop() {
        guard canStop, let item = selected else { return }
        busy = true
        operation = Task { [weak self] in
            guard let self else { return }
            let confirmed = await core.confirm(
                title: String(localized: "Stop \(item.name)?"),
                message: String(localized: "PID \(Int(item.id.pid)) is listening on port \(Int(item.id.port)).")
                    + "\n" + String(localized: "Stopping it affects the entire process and may lose unsaved work."),
                symbol: CommandID.portManager.sfSymbol, confirmTitle: String(localized: "Stop Process"))
            guard !Task.isCancelled else { return }
            guard confirmed, item.id == selected?.id else { busy = false; return }
            do {
                try await PortScanner.requestStop(item)
                guard !Task.isCancelled else { return }
                core.showMessage(String(localized: "Termination requested."))
                try await Task.sleep(for: .milliseconds(400))
            } catch {
                guard !Task.isCancelled else { return }
                core.showMessage(String(localized: "The process changed or could not be stopped."), tone: .danger)
            }
            await load()
        }
    }

    private func load() async {
        do {
            let items = try await PortScanner.scan()
            guard !Task.isCancelled else { return }
            listeners = items
            if selected == nil { selection = results.first?.id }
            error = nil
        } catch {
            guard !Task.isCancelled else { return }
            listeners = []
            selection = nil
            self.error = String(localized: "Could not read local ports.")
        }
        busy = false
    }

    private func clear() {
        operation?.cancel()
        operation = nil
        listeners = []
        busy = false
        error = nil
        selection = nil
        query = ""
    }
}
