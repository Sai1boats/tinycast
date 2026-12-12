import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class WorkflowsCoordinator {
    struct Prompt {
        let workflow: Workflow
        let mode: WorkflowRunner.Mode
        let fromEditor: Bool
        var text = ""
    }

    struct Execution {
        let workflow: Workflow
        var result: WorkflowRunner.Result
        var isRunning = true
    }

    private let appIndex: AppIndex
    private let window: AppWindowController
    private let repository: WorkflowRepository
    @ObservationIgnored private var snapshot: WorkflowRepository.Snapshot?
    @ObservationIgnored private var storageTask: Task<Void, Never>?
    @ObservationIgnored private var pendingFinderRun: (id: UUID, input: String)?
    @ObservationIgnored private var runTask: Task<Void, Never>?

    @ObservationIgnored var beforeRun: (() -> Void)?
    @ObservationIgnored var openCommand: ((WorkflowCommand) -> Bool)?
    @ObservationIgnored var availableLayouts: (() -> [WorkflowLayoutChoice])?
    @ObservationIgnored var applyLayout: ((UUID) async throws -> Void)?
    @ObservationIgnored var confirmDelete: ((String) async -> Bool)?
    @ObservationIgnored var reportFailure: ((String) -> Void)?
    @ObservationIgnored var onChange: (() -> Void)?

    private(set) var workflows: [Workflow] = []
    private(set) var drafts: [WorkflowDraft] = []
    private(set) var selectedID: UUID?
    private(set) var isLoading = false
    private(set) var isSaving = false
    private(set) var libraryError: String?
    private(set) var editorError: String?
    private(set) var execution: Execution?
    var prompt: Prompt?

    init(appIndex: AppIndex, activation: ActivationPolicy) {
        self.appIndex = appIndex
        window = AppWindowController(
            title: String(localized: "Workflows"),
            contentSize: Theme.Size.utilityFocusWindow, minimumSize: Theme.Size.utilityFocusMinimum,
            resizable: true, autosaveName: "UtilityFocus-Workflows", activation: activation, closesOnEscape: true)
        let bundleID = Bundle.main.bundleIdentifier ?? "com.tinycast.app"
        repository = WorkflowRepository(url: URL.applicationSupportDirectory
            .appending(path: bundleID, directoryHint: .isDirectory)
            .appending(path: "workflows.json", directoryHint: .notDirectory))
        window.onClose = { [weak self] in self?.prompt = nil }
    }

    var draft: WorkflowDraft? { drafts.first { $0.id == selectedID } }
    var isRunning: Bool { execution?.isRunning == true }

    func start() {
        guard snapshot == nil, storageTask == nil else { return }
        isLoading = true
        libraryError = nil
        let repository = repository
        storageTask = Task { [weak self] in
            do {
                let snapshot = try await repository.load()
                guard !Task.isCancelled, let self else { return }
                self.snapshot = snapshot
                self.workflows = snapshot.library.workflows
                if let first = self.workflows.first, self.selectedID == nil { self.select(id: first.id) }
                self.onChange?()
            } catch {
                guard !Task.isCancelled else { return }
                self?.libraryError = error.localizedDescription
            }
            guard let self, !Task.isCancelled else { return }
            self.isLoading = false
            self.storageTask = nil
            if let request = self.pendingFinderRun {
                self.pendingFinderRun = nil
                self.run(id: request.id, input: request.input)
            }
        }
    }

    func show(id: UUID? = nil) {
        start()
        if let id { select(id: id) }
        window.show(chrome: UtilityWindowChrome()) {
            WorkflowsWindowView().environment(self).environment(appIndex)
        }
    }

    func closeWindow() {
        window.close()
    }

    func finishForTermination() async {
        pendingFinderRun = nil
        runTask?.cancel()
        if isSaving { await storageTask?.value }
    }

    func close() {
        closeWindow()
        pendingFinderRun = nil
        storageTask?.cancel()
        storageTask = nil
        isLoading = false
        isSaving = false
        runTask?.cancel()
    }

    func select(id: UUID) {
        if drafts.contains(where: { $0.id == id }) {
            selectedID = id
        } else if let workflow = workflows.first(where: { $0.id == id }) {
            drafts.append(WorkflowDraft(workflow, saved: true))
            selectedID = id
        } else {
            return
        }
        editorError = nil
    }

    func create(_ template: WorkflowTemplate) {
        let names = Set((workflows.map(\.name) + drafts.map(\.workflow.name)).map(WorkflowLibrary.nameKey))
        let base = template == .blank ? String(localized: "Untitled Workflow") : template.title
        var name = base
        var suffix = 2
        while names.contains(WorkflowLibrary.nameKey(name)) {
            name = "\(base) \(suffix)"
            suffix += 1
        }
        let draft = WorkflowDraft(template.workflow(named: name), saved: false)
        drafts.append(draft)
        select(id: draft.id)
    }

    func discardChanges() {
        guard let draft else { return }
        editorError = nil
        if let saved = draft.saved {
            draft.workflow = saved
        } else {
            leaveWorkflow(id: draft.id)
        }
    }

    func save() {
        guard let snapshot, !isSaving, let draft else { return }
        do {
            let next = try snapshot.library.saving(draft.workflow)
            persist(next) { [weak draft] in
                if let draft, let saved = next.workflows.first(where: { $0.id == draft.id }) {
                    draft.markSaved(saved)
                }
            }
        } catch {
            editorError = error.localizedDescription
        }
    }

    func delete() async {
        guard let saved = draft?.saved, !isSaving,
            await confirmDelete?(saved.name) == true,
            let snapshot, !isSaving, snapshot.library.workflows.contains(where: { $0.id == saved.id })
        else { return }
        persist(snapshot.library.removing(saved.id)) { [weak self] in
            self?.leaveWorkflow(id: saved.id)
        }
    }

    func runFromFinder(id: UUID, files: [URL]) {
        guard pendingFinderRun == nil, !isSaving else {
            reportFailure?(String(localized: "This workflow is unavailable."))
            return
        }
        do {
            let input = try WorkflowText.finderInput(files)
            start()
            if isLoading {
                pendingFinderRun = (id, input)
            } else {
                run(id: id, input: input)
            }
        } catch {
            reportFailure?(error.localizedDescription)
        }
    }

    func run(id: UUID, input: String? = nil) {
        guard let workflow = workflows.first(where: { $0.id == id }) else {
            reportFailure?(libraryError ?? String(localized: "This workflow is unavailable."))
            return
        }
        prepare(workflow, mode: .run, fromEditor: false, input: input)
    }

    func executeDraft(_ mode: WorkflowRunner.Mode) {
        guard let draft else { return }
        prepare(draft.workflow, mode: mode, fromEditor: true)
    }

    func submitInput() {
        guard let prompt else { return }
        self.prompt = nil
        if !prompt.fromEditor { closeWindow() }
        execute(prompt.workflow, input: prompt.text, mode: prompt.mode, fromEditor: prompt.fromEditor)
    }

    func cancelInput() {
        if prompt?.fromEditor == false { closeWindow() }
        prompt = nil
    }

    func stopExecution() { runTask?.cancel() }

    private func persist(_ next: WorkflowLibrary, onSaved: @escaping () -> Void) {
        guard storageTask == nil, let snapshot else { return }
        isSaving = true
        editorError = nil
        let repository = repository
        storageTask = Task { [weak self] in
            do {
                let written = try await repository.write(next, replacing: snapshot)
                guard !Task.isCancelled, let self else { return }
                self.snapshot = written
                self.workflows = written.library.workflows
                onSaved()
                self.onChange?()
            } catch {
                guard !Task.isCancelled else { return }
                self?.editorError = error.localizedDescription
            }
            guard let self, !Task.isCancelled else { return }
            self.isSaving = false
            self.storageTask = nil
        }
    }

    private func leaveWorkflow(id: UUID) {
        drafts.removeAll { $0.id == id }
        guard selectedID == id else { return }
        selectedID = nil
        if let next = workflows.first?.id ?? drafts.first?.id {
            select(id: next)
        }
    }

    private func prepare(_ workflow: Workflow, mode: WorkflowRunner.Mode, fromEditor: Bool, input: String? = nil) {
        do {
            guard runTask == nil else {
                reportFailure?(String(localized: "Another workflow is running."))
                return
            }
            if let prompt {
                if input != nil || prompt.workflow.id != workflow.id {
                    reportFailure?(String(localized: "Finish or cancel the current workflow input."))
                } else {
                    show()
                }
                return
            }
            let workflow = try workflow.validated()
            editorError = nil
            if mode == .run { beforeRun?() }
            if workflow.inputPrompt != nil {
                prompt = Prompt(workflow: workflow, mode: mode, fromEditor: fromEditor, text: input ?? "")
                show()
            } else {
                execute(workflow, input: input, mode: mode, fromEditor: fromEditor)
            }
        } catch {
            if fromEditor { editorError = error.localizedDescription } else { reportFailure?(error.localizedDescription) }
        }
    }

    private func execute(_ workflow: Workflow, input: String?, mode: WorkflowRunner.Mode, fromEditor: Bool) {
        execution = Execution(workflow: workflow, result: .init(mode: mode))
        let effects = WorkflowRunner.Effects(
            readClipboard: UtilityClipboard.text, writeClipboard: Paster.copyPlainText,
            openApplication: WorkflowSystemActions.openApplication, openWebsite: WorkflowSystemActions.openWebsite,
            openCommand: { [weak self] command in
                guard self?.openCommand?(command) == true else { throw WorkflowFailure.commandUnavailable }
            },
            applyLayout: { [weak self] id in
                guard let applyLayout = self?.applyLayout else { throw WorkflowFailure.layoutUnavailable }
                try await applyLayout(id)
            })
        runTask = Task { [weak self] in
            let result = await WorkflowRunner.execute(workflow, input: input, mode: mode, effects: effects) {
                self?.execution?.result = $0
            }
            self?.execution = Execution(workflow: workflow, result: result, isRunning: false)
            self?.runTask = nil
            if let problem = result.problem, !fromEditor { self?.reportFailure?(problem) }
        }
    }
}
