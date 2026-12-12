import AppKit
import Observation

@MainActor @Observable
final class FinderInspectCoordinator {
    typealias Mode = FinderInspectPlan.Mode

    enum Phase {
        case scanning, preview, confirming, applying, stopping, finished
    }

    private unowned let core: AppCore
    private let window: AppWindowController
    @ObservationIgnored private var selection: [URL] = []
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var session = UUID()

    private(set) var mode: Mode = .hashes
    private(set) var plan = FinderInspectPlan()
    private(set) var phase: Phase = .preview
    private(set) var selected = Set<URL>()
    private(set) var selectedCounts: [String: Int] = [:]
    private(set) var completed = Set<URL>()
    private(set) var errors: [URL: String] = [:]
    private(set) var scanError: String?
    var editCreated = false
    var editModified = true
    var created = Date.now
    var modified = Date.now

    init(core: AppCore) {
        self.core = core
        window = AppWindowController(
            title: String(localized: "File Tools"), contentSize: Theme.Size.utilityFocusWindow,
            minimumSize: Theme.Size.utilityFocusMinimum, resizable: true,
            autosaveName: "UtilityFocus-FinderInspect", activation: core.activationPolicy,
            closesOnEscape: true)
        window.onClose = { [weak self] in self?.reset() }
    }

    var action: FinderAction {
        switch mode {
        case .hashes: .hashes
        case .duplicates: .duplicates
        case .dates: .dates
        }
    }

    var canApply: Bool {
        guard phase == .preview else { return false }
        switch mode {
        case .hashes: return false
        case .duplicates: return !selected.isEmpty
        case .dates: return !plan.files.isEmpty && (editCreated || editModified)
        }
    }

    func show(_ urls: [URL], mode: Mode) {
        if phase == .applying || phase == .stopping || phase == .confirming {
            window.focus()
            core.showMessage(
                String(localized: "Stop or finish the current batch before opening another."), tone: .danger)
            return
        }
        self.mode = mode
        selection = urls
        created = Calendar.current.dateInterval(of: .minute, for: .now)?.start ?? .now
        modified = created
        editCreated = false
        editModified = true
        refresh()
        window.show(chrome: UtilityWindowChrome()) { FinderInspectView().environment(self) }
    }

    func close() { window.close() }

    func refresh() {
        reset(keepSelection: true)
        phase = .scanning
        work = Task { [weak self, session, selection, mode] in
            do {
                let plan = try await FinderInspectRunner.scan(selection, mode: mode)
                guard let self, session == self.session, !Task.isCancelled else { return }
                self.plan = plan
                self.phase = .preview
                self.work = nil
            } catch {
                guard let self, session == self.session, !Task.isCancelled else { return }
                self.scanError = error.localizedDescription
                self.phase = .finished
                self.work = nil
            }
        }
    }

    func stop() {
        work?.cancel()
        if phase == .scanning {
            phase = .finished
            work = nil
            scanError = String(localized: "Cancelled")
        } else if phase == .applying {
            phase = .stopping
        }
    }

    func select(_ file: URL, in group: FinderInspectPlan.Group, enabled: Bool) {
        guard phase == .preview else { return }
        if enabled {
            guard selectedCounts[group.id, default: 0] < group.files.count - 1, selected.insert(file).inserted
            else { return }
            selectedCounts[group.id, default: 0] += 1
        } else if selected.remove(file) != nil {
            selectedCounts[group.id, default: 0] -= 1
        }
    }

    func copy(_ string: String) {
        let board = NSPasteboard.general
        board.clearContents()
        if board.setString(string, forType: .string) {
            core.showMessage(String(localized: "Copied"))
        } else {
            core.showMessage(String(localized: "Could not copy to the clipboard."), tone: .danger)
        }
    }

    func apply() {
        guard canApply else { return }
        let trash = mode == .duplicates
        let dates = FinderInspectPlan.Dates(
            created: editCreated ? created : nil, modified: editModified ? modified : nil)
        let changes = trash ? plan.trashChanges(selected: selected) : plan.files.map { .setDates($0, dates) }
        guard !changes.isEmpty else { return }
        phase = .confirming
        work = Task { [weak self, session] in
            guard let self, !Task.isCancelled else { return }
            let approved = await core.confirm(
                title: trash
                    ? String(localized: "Move selected duplicates to Trash?")
                    : String(localized: "Change file dates?"),
                message: String(localized: "Files affected: \(changes.count)"),
                symbol: trash ? "trash" : action.symbol,
                confirmTitle: trash ? String(localized: "Move to Trash") : String(localized: "Apply Changes"),
                tone: trash ? .danger : .neutral, confirmRole: trash ? .destructive : .standard)
            guard self.session == session, !Task.isCancelled else { return }
            guard approved else {
                phase = .preview
                work = nil
                return
            }
            phase = .applying
            await FinderInspectRunner.apply(changes) { [weak self] url, message in
                guard let self, self.session == session else { return }
                if let message { self.errors[url] = message } else { self.completed.insert(url) }
            }
            guard self.session == session else { return }
            phase = .finished
            work = nil
        }
    }

    private func reset(keepSelection: Bool = false) {
        session = UUID()
        work?.cancel()
        work = nil
        if !keepSelection { selection = [] }
        plan = FinderInspectPlan()
        phase = .preview
        selected = []
        selectedCounts = [:]
        completed = []
        errors = [:]
        scanError = nil
    }
}
