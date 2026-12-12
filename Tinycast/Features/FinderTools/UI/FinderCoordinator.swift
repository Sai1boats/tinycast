import AppKit
import FinderSync
import Observation

@MainActor @Observable
final class FinderCoordinator: NSObject {
    private unowned let core: AppCore
    private var settings: AppSettings { core.settings }
    private(set) var extensionEnabled = false
    @ObservationIgnored private var chooser: NSOpenPanel?
    @ObservationIgnored private var active = false
    @ObservationIgnored private var pending: [URL] = []
    @ObservationIgnored private var operations: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var menuWrite: Task<Void, Never>?
    @ObservationIgnored private var shortcuts: [FinderCommand] = []

    init(core: AppCore) {
        self.core = core
        super.init()
    }

    var actions: [FinderAction] { FinderAction.ordered(settings.finderMenuOrder) }
    var folders: [String] {
        FinderPath.folders(settings.finderMenuFolders, home: NSHomeDirectory())
    }
    var workflows: [Workflow] { core.workflowsCoordinator.workflows }

    private var menu: [FinderMenuItem] {
        let bound = workflows.filter { isBound($0.id) }.map { ($0.id, $0.name) }
        return FinderMenuCatalog.entries(
            order: settings.finderMenuOrder, hidden: settings.finderMenuHidden,
            folders: folders, workflows: bound)
    }

    func start() {
        active = true
        settings.finderMenuDidChange = { [weak self] in self?.publish() }
        core.fileBatchCoordinator.onFinderTools = { [weak self] in self?.showMenu($0) }
        publish()
        for url in pending { receive(url) }
        pending.removeAll()
    }

    func stop() {
        active = false
        settings.finderMenuDidChange = nil
        core.fileBatchCoordinator.onFinderTools = nil
        chooser?.cancel(nil)
        chooser = nil
        menuWrite?.cancel()
        menuWrite = nil
        operations.values.forEach { $0.cancel() }
        operations.removeAll()
    }

    func refreshStatus() {
        extensionEnabled = FIFinderSyncController.isExtensionEnabled
    }

    func manage() {
        FIFinderSyncController.showExtensionManagementInterface()
    }

    func isVisible(_ action: FinderAction) -> Bool {
        !settings.finderMenuHidden.contains(action.rawValue)
    }

    func setVisible(_ action: FinderAction, _ visible: Bool) {
        var hidden = settings.finderMenuHidden.filter { $0 != action.rawValue }
        if !visible { hidden.append(action.rawValue) }
        settings.finderMenuHidden = hidden
    }

    func move(_ action: FinderAction, by offset: Int) {
        var entries = actions
        guard let index = entries.firstIndex(of: action), entries.indices.contains(index + offset) else { return }
        entries.swapAt(index, index + offset)
        settings.finderMenuOrder = entries.map(\.rawValue)
    }

    func resetOrder() { settings.finderMenuOrder = [] }

    func isBound(_ id: UUID) -> Bool { settings.finderMenuWorkflows.contains(id.uuidString) }

    func bind(_ id: UUID, _ enabled: Bool) {
        var ids = settings.finderMenuWorkflows.filter { $0 != id.uuidString }
        if enabled { ids.append(id.uuidString) }
        settings.finderMenuWorkflows = ids
    }

    func addFolder() {
        chooseFolder { [weak self] folder in
            guard let self else { return }
            let path = folder.path(percentEncoded: false)
            if !self.folders.contains(path) {
                self.settings.finderMenuFolders.append((path as NSString).abbreviatingWithTildeInPath)
            }
        }
    }

    func removeFolder(_ path: String) {
        settings.finderMenuFolders.removeAll {
            FinderPath.folders([$0], home: NSHomeDirectory()).first == path
        }
    }

    func publish() {
        guard active else { return }
        let snapshot = menu
        let previous = menuWrite
        menuWrite = Task { [weak self] in
            await previous?.value
            guard !Task.isCancelled else { return }
            do {
                try await FinderBridge.update(snapshot)
            } catch {
                guard !Task.isCancelled else { return }
                self?.core.showMessage(String(localized: "Finder menu could not be updated."), tone: .danger)
            }
        }
    }

    func receive(_ link: URL) {
        guard active else {
            if pending.count < 16 { pending.append(link) }
            return
        }
        run { coordinator in
            let command = try await FinderBridge.receive(link)
            try Task.checkCancellation()
            try await coordinator.dispatch(command)
        }
    }

    private func showMenu(_ files: [URL]) {
        guard let first = files.first, files.allSatisfy(\.isFileURL) else { return }
        let paths = files.map { $0.path(percentEncoded: false) }
        let directory = first.deletingLastPathComponent().path(percentEncoded: false)
        shortcuts.removeAll()
        let popup = buildMenu(menu, paths: paths, folder: directory)
        defer { shortcuts.removeAll() }
        popup.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    private func buildMenu(_ entries: [FinderMenuItem], paths: [String], folder: String) -> NSMenu {
        let popup = NSMenu()
        for entry in entries {
            let item = popup.addItem(withTitle: entry.title, action: nil, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: entry.symbol, accessibilityDescription: nil)
            if entry.children.isEmpty {
                item.target = self
                item.action = #selector(performItem(_:))
                item.tag = shortcuts.count
                shortcuts.append(FinderCommand(
                    action: entry.action, argument: entry.argument, paths: paths, folder: folder, created: .now))
            } else {
                item.submenu = buildMenu(entry.children, paths: paths, folder: folder)
            }
        }
        return popup
    }

    @objc private func performItem(_ sender: NSMenuItem) {
        guard shortcuts.indices.contains(sender.tag) else { return }
        let command = shortcuts[sender.tag]
        run { try await $0.dispatch(command) }
    }

    private func run(_ operation: @escaping @MainActor (FinderCoordinator) async throws -> Void) {
        let id = UUID()
        operations[id] = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            defer { self.operations[id] = nil }
            do {
                try await operation(self)
            } catch {
                if !Task.isCancelled { self.unavailable() }
            }
        }
    }

    private func unavailable() {
        core.showMessage(String(localized: "This Finder action is no longer available."), tone: .danger)
    }

    private func dispatch(_ command: FinderCommand) async throws {
        var current = menu
        if command.action == .workflows, core.workflowsCoordinator.isLoading, isVisible(.workflows),
            let argument = command.argument, let id = UUID(uuidString: argument), isBound(id) {
            current.append(FinderMenuItem(action: .workflows, title: argument, symbol: "bolt", argument: argument))
        }
        guard command.isValid(in: current, now: .now) else { return unavailable() }
        if command.action == .settings {
            core.settingsCoordinator.showSettings(tab: .finderMenu)
            return
        }
        let selection = try await FinderSelection.resolve(command)
        try Task.checkCancellation()
        let files = selection.files
        let action = command.action
        switch action {
        case .newFile:
            if let format = command.argument { core.finderFiles.create(format, in: selection.destination) }
        case .batch:
            if !core.fileBatchCoordinator.show(files: files) {
                core.showMessage(String(localized: "Stop or finish the current batch before opening another."), tone: .danger)
            }
        case .fullPath, .name, .relativePath, .plainText: await copyText(action, selection: selection)
        case .terminal, .vscode, .cursor: await open(action, selection: selection)
        case .move, .copy:
            let transfer: @MainActor (URL) -> Void = { [weak self] folder in
                if action == .move {
                    self?.core.finderFiles.move(files, to: folder)
                } else {
                    self?.core.finderFiles.copy(files, to: folder)
                }
            }
            if let path = command.argument {
                transfer(URL(filePath: path, directoryHint: .isDirectory))
            } else {
                chooseFolder(transfer)
            }
        case .cut: core.finderFiles.cut(files)
        case .paste: core.finderFiles.paste(in: selection.destination)
        case .hashes: core.finderInspect.show(files, mode: .hashes)
        case .duplicates: core.finderInspect.show(selection.items, mode: .duplicates)
        case .dates: core.finderInspect.show(files, mode: .dates)
        case .share: core.localTransferCoordinator.show(files: files)
        case .workflows:
            if let argument = command.argument, let id = UUID(uuidString: argument), isBound(id) {
                core.workflowsCoordinator.runFromFinder(id: id, files: selection.items)
            }
        case .hidden:
            if !FinderSystemActions.toggleHidden() {
                core.showMessage(String(localized: "Allow Accessibility access to toggle hidden files."), tone: .danger)
            }
        case .refresh:
            if await !FinderSystemActions.refresh(folder: selection.folder), !Task.isCancelled {
                core.showMessage(
                    String(localized: "Could not refresh Finder. Check Automation access in System Settings."), tone: .danger)
            }
        case .settings: break
        }
    }

    private func copyText(_ action: FinderAction, selection: FinderSelection) async {
        let board = NSPasteboard.general
        let revision = board.changeCount
        do {
            let text = try await selection.text(for: action, home: NSHomeDirectory())
            guard !Task.isCancelled, board.changeCount == revision else { return }
            board.clearContents()
            guard board.setString(text, forType: .string) else {
                core.showMessage(String(localized: "Could not copy to the clipboard."), tone: .danger)
                return
            }
            core.showMessage(String(localized: "Copied"))
        } catch {
            if !Task.isCancelled {
                core.showMessage(String(localized: "Choose UTF-8 text files totaling up to 4 MB."), tone: .danger)
            }
        }
    }

    private func open(_ action: FinderAction, selection: FinderSelection) async {
        do {
            try await FinderSystemActions.open(action, selection: selection)
        } catch {
            guard !Task.isCancelled else { return }
            let message = (error as? CocoaError)?.code == .fileNoSuchFile
                ? String(localized: "This editor is not installed.") : String(localized: "Could not open the selected items.")
            core.showMessage(message, tone: .danger)
        }
    }

    private func chooseFolder(_ perform: @escaping @MainActor (URL) -> Void) {
        guard chooser == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        chooser = panel
        NSApp.activate()
        panel.begin { [weak self, weak panel] response in
            guard let self, let panel, self.chooser === panel else { return }
            self.chooser = nil
            if response == .OK, let url = panel.url { perform(url) }
        }
    }
}
