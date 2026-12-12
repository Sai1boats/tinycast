import AppKit
import Observation

@MainActor @Observable
final class FileBatchCoordinator: NSObject {
    var options = FileBatchOptions() {
        didSet {
            if oldValue != options { refresh() }
        }
    }

    private(set) var plan: FileBatchPlan?
    private(set) var results: [URL: FileBatchResult.Outcome] = [:]
    private(set) var isPreviewing = false
    private(set) var isRunning = false
    private(set) var isStopping = false
    private(set) var hasRun = false
    private(set) var completed = 0
    private(set) var failed = 0
    private(set) var skipped = 0

    @ObservationIgnored private let window: AppWindowController
    @ObservationIgnored private var picker: NSOpenPanel?
    @ObservationIgnored private var selection: [URL] = []
    @ObservationIgnored private var previewWork: Task<Void, Never>?
    @ObservationIgnored private var execution: Task<Void, Never>?

    init(activation: ActivationPolicy) {
        window = AppWindowController(
            title: String(localized: "Batch Process Files"), contentSize: Theme.Size.utilityFocusWindow,
            minimumSize: Theme.Size.utilityFocusMinimum, resizable: true,
            autosaveName: "UtilityFocus-FileBatch", activation: activation, closesOnEscape: true)
        super.init()
        window.onClose = { [weak self] in self?.didClose() }
    }

    var onFinderTools: (([URL]) -> Void)?

    func start() {
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
    }

    func stop() {
        if NSApp.servicesProvider as? FileBatchCoordinator === self { NSApp.servicesProvider = nil }
        previewWork?.cancel()
        close()
    }

    func show() {
        if !selection.isEmpty, plan == nil, previewWork == nil { refresh() }
        window.show(chrome: UtilityWindowChrome()) {
            FileBatchView().environment(self)
        }
    }

    func close() {
        window.close()
    }

    func chooseFiles() {
        guard !isRunning, picker == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        picker = panel
        panel.begin { [weak self, weak panel] response in
            guard let self, let panel, self.picker === panel else { return }
            self.picker = nil
            if response == .OK { self.load(panel.urls) }
        }
    }

    @objc(showFinderTools:userData:error:)
    func showFinderTools(
        _ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>?
    ) {
        let urls = PasteboardFiles.urls(on: pasteboard)
        guard !urls.isEmpty else {
            error?.pointee = String(localized: "Select a folder or files in Finder.") as NSString
            return
        }
        onFinderTools?(urls)
    }

    func show(files: [URL]) -> Bool {
        guard !isRunning else { return false }
        dismissPicker()
        load(files)
        show()
        return true
    }

    @objc(batchProcessFiles:userData:error:)
    func receiveFiles(
        _ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>?
    ) {
        guard !isRunning else {
            show()
            error?.pointee =
                String(localized: "Stop or finish the current batch before opening another.") as NSString
            return
        }
        let urls = PasteboardFiles.urls(on: pasteboard)
        guard !urls.isEmpty else {
            error?.pointee = String(localized: "Finder did not provide any file URLs.") as NSString
            return
        }
        _ = show(files: urls)
    }

    func apply() {
        guard !isRunning, !hasRun, let plan, plan.hasWork else { return }
        isRunning = true
        execution = Task { [weak self] in
            await FileBatchRunner.run(plan) { [weak self] result in
                guard let self else { return }
                self.results[result.id] = result.outcome
                switch result.outcome {
                case .completed: self.completed += 1
                case .failed: self.failed += 1
                }
            }
            guard let self else { return }
            self.isRunning = false
            self.isStopping = false
            self.hasRun = true
            self.execution = nil
        }
    }

    func cancel() {
        guard isRunning else { return }
        isStopping = true
        execution?.cancel()
    }

    private func didClose() {
        dismissPicker()
        previewWork?.cancel()
        previewWork = nil
        isPreviewing = false
        if isRunning { cancel() }
    }

    private func dismissPicker() {
        let openPanel = picker
        picker = nil
        openPanel?.cancel(nil)
    }

    private func load(_ urls: [URL]) {
        selection = urls
        refresh()
    }

    private func refresh() {
        guard !isRunning else { return }
        previewWork?.cancel()
        previewWork = nil
        plan = nil
        results = [:]
        hasRun = false
        completed = 0
        failed = 0
        skipped = 0
        isPreviewing = !selection.isEmpty
        guard isPreviewing else { return }
        let urls = selection
        let options = options
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        previewWork = Task { [weak self] in
            let preview = try? await FileBatchRunner.preview(urls: urls, options: options, calendar: calendar)
            guard let self, !Task.isCancelled else { return }
            self.plan = preview
            self.skipped = preview?.entries.count(where: { !$0.canRun }) ?? 0
            self.isPreviewing = false
            self.previewWork = nil
        }
    }
}
