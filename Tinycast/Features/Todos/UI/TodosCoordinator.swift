import SwiftUI

@MainActor @Observable
final class TodosCoordinator {
    enum SaveState { case saved, unsaved, saving, failed }

    private struct Composer: Equatable {
        let id = UUID()
        var title = ""
        var parent: UUID?
        var reminderEnabled = false
        var reminderDate = Date.now.addingTimeInterval(3600)
        var plannedDay: String?
        var sourceNote: String?
    }

    private struct ParkedComposer {
        var input: Composer
        let scope: TodoViewScope
        let priority: TodoPriority
    }

    private struct RowEditor {
        let id: UUID
        let session = UUID()
        let originalDraftTitle: String?
        let originalReminder: Date?
        var reminderEnabled: Bool
        var reminderDate: Date
    }

    private struct SubmittedText {
        let id = UUID()
        let draft: TodoTextDraft
    }

    private enum ItemField: Hashable { case priority, estimate, plan, reminder }

    private enum ItemEdit {
        case priority(TodoPriority)
        case estimate(Int)
        case adjustEstimate(Int)
        case plan(String?)
        case reminder(Date?)

        var field: ItemField {
            switch self {
            case .priority: .priority
            case .estimate, .adjustEstimate: .estimate
            case .plan: .plan
            case .reminder: .reminder
            }
        }

        func apply(to item: inout LocalTodo) {
            switch self {
            case .priority(let priority): item.priority = priority == .none ? nil : priority
            case .estimate(let estimate): item.estimatedPomodoros = Self.clamp(estimate)
            case .adjustEstimate(let delta): item.estimatedPomodoros = Self.clamp(item.effectiveEstimatedPomodoros + delta)
            case .plan(let key): item.plannedDay = key
            case .reminder(let date): item.reminder = date
            }
        }

        private static func clamp(_ estimate: Int) -> Int? {
            let clamped = min(max(0, estimate), 8)
            return clamped == 0 ? nil : clamped
        }
    }

    private let repository: TodoRepository
    private let window: AppWindowController
    private let reminders: any TodoReminderScheduling
    private let requestProjectName: (String?) async -> String?
    private let confirmDelete: (String, String) async -> Bool
    private let clock: () -> Date
    private let calendar: () -> Calendar
    private var terminating = false
    private var requestedID: UUID?
    private var composer = Composer()
    private var parkedComposers: [ParkedComposer] = []
    private var rowEditor: RowEditor?
    private var submittingComposer: Composer?
    private var submittingRows: Set<UUID> = []
    private var submittingSubtasks: [UUID: String] = [:]
    private var pendingEdits: [UUID: [ItemField: UUID]] = [:]
    private var failedEdits: [UUID: [ItemField: ItemEdit]] = [:]
    private var writeTask: Task<Void, Never>?
    private var dialogTask: Task<Void, Never>?
    private var loadQueued = false
    @ObservationIgnored private var writeID = 0
    @ObservationIgnored private var dialogID = 0

    private(set) var board = TodoBoard()
    var items: [LocalTodo] { board.items }
    var project: String? { scope.projectName }
    private(set) var scope: TodoViewScope = .inbox
    private(set) var loaded = false
    private var writeError: String?
    private var reminderError: String?
    var errorMessage: String? { writeError ?? reminderError }
    var canRetry: Bool { reminderError != nil || (!loaded && writeError != nil) }
    var pending: Task<Void, Never>? { dialogTask ?? writeTask }

    var editingID: UUID? { rowEditor?.id }
    var parentID: UUID? { composer.parent }
    var composerTitle: String { composer.title }
    var draft: String {
        get { rowEditor.map { title(for: $0.id) } ?? composer.title }
        set {
            if let id = rowEditor?.id { stageText(id, title: newValue) } else { composer.title = newValue }
        }
    }

    var reminderEnabled: Bool {
        get { rowEditor?.reminderEnabled ?? composer.reminderEnabled }
        set {
            if rowEditor != nil { rowEditor?.reminderEnabled = newValue } else { composer.reminderEnabled = newValue }
        }
    }

    var reminderDate: Date {
        get { rowEditor?.reminderDate ?? composer.reminderDate }
        set {
            if rowEditor != nil { rowEditor?.reminderDate = newValue } else { composer.reminderDate = newValue }
        }
    }

    var expanded: Set<UUID> = []
    private var collapsedMatches: Set<UUID> = []
    var searchQuery = "" {
        didSet { if oldValue != searchQuery { collapsedMatches.removeAll() } }
    }
    var sortOrder: TodoSortOrder = .manual
    var showCompletedGroup = false
    private(set) var selectedID: UUID?
    private(set) var inspectorOpen = false
    private(set) var inlineSubtaskParentID: UUID?
    private var subtaskDrafts: [UUID: String] = [:]
    var inlineSubtaskDraft: String {
        get { inlineSubtaskParentID.map { subtaskDraft(for: $0) } ?? "" }
        set { if let parent = inlineSubtaskParentID { setSubtaskDraft(parent, title: newValue) } }
    }
    var composerPriority: TodoPriority = .none
    var isQuickEntry: Bool { !parkedComposers.isEmpty }
    private(set) var composerFocusRequest = 0

    private var textDrafts: [UUID: TodoTextDraft] = [:]
    private var savingDrafts: [UUID: SubmittedText] = [:]
    private var recoveredDrafts: [UUID: TodoTextDraft] = [:]
    private var failedDrafts: Set<UUID> = []
    private var lastDeletion: TodoDeletion?
    private var undoInProgress = false
    var undoBannerMessage: String? {
        lastDeletion.map { deletion in String(localized: "Deleted “\(deletion.title)”") }
    }
    var canUndoDelete: Bool { lastDeletion != nil }
    var canRestoreDeletion: Bool { canUndoDelete && !undoInProgress }
    @ObservationIgnored private var undoClearTask: Task<Void, Never>?
    @ObservationIgnored weak var remoteSync: (any RemoteSyncReporting)?
    @ObservationIgnored var onDidPersistBoard: ((TodoBoard) -> Void)?
    @ObservationIgnored var focusBridge: TodoFocusBridge?
    @ObservationIgnored var openSourceNote: ((String) -> Void)?

    init(
        repository: TodoRepository, activation: ActivationPolicy?, reminders: any TodoReminderScheduling,
        clock: @escaping () -> Date = { .now }, calendar: @escaping () -> Calendar = { .current },
        requestProjectName: @escaping (String?) async -> String?, confirmDelete: @escaping (String, String) async -> Bool
    ) {
        self.repository = repository
        self.reminders = reminders
        self.clock = clock
        self.calendar = calendar
        self.requestProjectName = requestProjectName
        self.confirmDelete = confirmDelete
        window = AppWindowController(
            title: String(localized: "Local Todos"), contentSize: Theme.Size.todosWindow,
            minimumSize: Theme.Size.todosMinimum, resizable: true,
            autosaveName: "Local Todo Projects", activation: activation, closesOnEscape: true)
        window.onClose = { [weak self] in self?.windowDidClose() }
    }

    func show(itemID: UUID? = nil) {
        requestedID = itemID
        window.show(chrome: UtilityWindowChrome()) { TodosView().environment(self) }
        load()
        revealRequestedItem()
    }

    func close() {
        windowDidClose()
        window.close()
    }

    func showQuickEntry(title: String, reminder: Date?, plannedDay: String?, project: String?, sourceNote: String? = nil) {
        finishRowEditor()
        closeInspector()
        parkedComposers.append(ParkedComposer(input: composer, scope: scope, priority: composerPriority))
        select(project)
        composer = Composer(
            title: title, reminderEnabled: reminder != nil, reminderDate: reminder ?? clock().addingTimeInterval(3600),
            plannedDay: plannedDay, sourceNote: LocalTodo.noteFilename(sourceNote))
        composerPriority = .none
        composerFocusRequest &+= 1
        show()
    }

    func load() {
        guard !loaded, !loadQueued, !terminating else { return }
        loadQueued = true
        perform {
            defer { self.loadQueued = false }
            try await self.loadBoard()
            await self.reconcileReminders()
        }
    }

    func retry() {
        if loaded {
            perform { await self.reconcileReminders() }
        } else {
            load()
        }
    }

    func item(_ id: UUID) -> LocalTodo? { items.first { $0.id == id } }

    func select(_ name: String?) {
        selectScope(name.map(TodoViewScope.project) ?? .inbox)
    }

    func selectScope(_ nextScope: TodoViewScope) {
        guard scope != nextScope else { return }
        selectTask(nil)
        scope = nextScope
        collapsedMatches.removeAll()
        inlineSubtaskParentID = nil
        composer.parent = nil
    }

    func selectTask(_ id: UUID?) {
        guard selectedID != id else { return }
        if let previous = selectedID { saveTextDraft(previous) }
        if let editor = rowEditor, editor.id != id {
            rowEditor = nil
            saveTextDraft(editor.id)
        }
        selectedID = id
        if id == nil { inspectorOpen = false }
    }

    func showInspector(for id: UUID) {
        guard item(id) != nil else { return }
        selectTask(id)
        if rowEditor?.id == id {
            rowEditor = nil
            saveTextDraft(id)
        }
        inspectorOpen = true
    }

    func closeInspector() {
        inspectorOpen = false
        if let selectedID { saveTextDraft(selectedID) }
    }

    func reconcileSelection(visibleIDs: [UUID]) {
        if let selectedID, !visibleIDs.contains(selectedID) { selectTask(nil) }
    }

    func isExpanded(_ id: UUID, matchingParents: Set<UUID>) -> Bool {
        expanded.contains(id) || (matchingParents.contains(id) && !collapsedMatches.contains(id))
    }

    func toggleExpansion(_ id: UUID, matchingParents: Set<UUID>) {
        if isExpanded(id, matchingParents: matchingParents) {
            expanded.remove(id)
            collapsedMatches.insert(id)
        } else {
            collapsedMatches.remove(id)
            expanded.insert(id)
        }
    }

    func presentation(at now: Date) -> TodoListPresentation {
        TodoListFilter.presentation(in: items, scope: scope, query: searchQuery, sort: sortOrder, now: now, calendar: calendar())
    }

    var now: Date { clock() }

    func reminderDate(for preset: TodoReminderPreset, at now: Date) -> Date {
        preset.date(from: now, calendar: calendar())
    }

    func isToday(_ date: Date, relativeTo now: Date) -> Bool {
        calendar().isDate(date, inSameDayAs: now)
    }

    func composerPlan(at now: Date) -> Date? {
        guard composer.parent == nil else { return nil }
        if let day = composer.plannedDay { return TodoPlannedDay.date(for: day, calendar: calendar()) }
        switch scope {
        case .today: return now
        case .scheduled: return calendar().date(byAdding: .day, value: 1, to: now)
        default: return nil
        }
    }

    func addProject() {
        guard loaded else { return }
        presentDialog {
            guard let name = await self.projectName(replacing: nil), !self.terminating else { return }
            await self.perform {
                var next = self.board
                if !next.projects.contains(name) {
                    next.projects.append(name)
                    var colors = next.projectColors ?? [:]
                    let palette = TodoProjectPalette.hexes
                    colors[name] = palette[(next.projects.count - 1) % palette.count]
                    next.projectColors = colors
                    try await self.persist(next)
                }
                self.select(name)
            }?.value
        }
    }

    func renameProject(_ original: String) {
        guard board.projects.contains(original) else { return }
        presentDialog {
            guard let name = await self.projectName(replacing: original), name != original, !self.terminating else { return }
            await self.perform {
                guard let index = self.board.projects.firstIndex(of: original) else { return }
                guard !self.board.projects.contains(name) else {
                    self.writeError = String(localized: "A project with this name already exists.")
                    return
                }
                var next = self.board
                next.projects[index] = name
                if var colors = next.projectColors, let oldColor = colors.removeValue(forKey: original) {
                    colors[name] = oldColor
                    next.projectColors = colors
                }
                for index in next.items.indices where next.items[index].project == original {
                    next.items[index].project = name
                }
                try await self.persist(next)
                if self.project == original { self.scope = .project(name) }
            }?.value
        }
    }

    private func projectName(replacing original: String?) async -> String? {
        let input = await requestProjectName(original)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return input?.isEmpty == false ? input : nil
    }

    func deleteProject(_ name: String) {
        guard board.projects.contains(name) else { return }
        presentDialog {
            let message = String(localized: "Tasks in “\(name)” will move to Inbox.")
            guard await self.confirmDelete(String(localized: "Delete project?"), message), !self.terminating else { return }
            await self.perform {
                guard self.board.projects.contains(name) else { return }
                var next = self.board
                next.projects.removeAll { $0 == name }
                if var colors = next.projectColors {
                    colors.removeValue(forKey: name)
                    next.projectColors = colors.isEmpty ? nil : colors
                }
                for index in next.items.indices where next.items[index].project == name {
                    next.items[index].project = nil
                }
                try await self.persist(next)
                if self.project == name { self.select(nil) }
            }?.value
        }
    }

    func projectColorHex(for name: String) -> String {
        TodoProjectPalette.hex(for: name, stored: board.projectColors)
    }

    func addChild(to item: LocalTodo) {
        finishRowEditor()
        composer.parent = item.id
        expanded.insert(item.id)
    }

    func startInlineSubtask(for parent: LocalTodo) {
        guard parent.parentID == nil else { return }
        finishRowEditor()
        inlineSubtaskParentID = parent.id
        expanded.insert(parent.id)
    }

    func cancelInlineSubtask() {
        if let parent = inlineSubtaskParentID { subtaskDrafts[parent] = nil }
        closeInlineSubtask()
    }

    func closeInlineSubtask() {
        inlineSubtaskParentID = nil
    }

    func subtaskDraft(for parent: UUID) -> String { subtaskDrafts[parent, default: ""] }

    func setSubtaskDraft(_ parent: UUID, title: String) { subtaskDrafts[parent] = title.isEmpty ? nil : title }

    func submitInlineSubtask() {
        if let parent = inlineSubtaskParentID { submitSubtask(for: parent) }
    }

    func submitSubtask(for parent: UUID) {
        let raw = subtaskDraft(for: parent)
        let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard loaded, !terminating, !title.isEmpty, submittingSubtasks[parent] != raw else { return }
        submittingSubtasks[parent] = raw
        perform {
            defer {
                if self.submittingSubtasks[parent] == raw { self.submittingSubtasks[parent] = nil }
            }
            var next = self.board
            guard let parentIndex = next.items.firstIndex(where: { $0.id == parent && $0.parentID == nil }) else {
                throw CocoaError(.fileNoSuchFile)
            }
            next.items[parentIndex].isCompleted = false
            next.items.append(LocalTodo(
                id: UUID(), title: title, isCompleted: false,
                project: next.items[parentIndex].project, parentID: parent, reminder: nil))
            try await self.persist(next)
            if self.subtaskDraft(for: parent) == raw { self.subtaskDrafts[parent] = nil }
            self.expanded.insert(parent)
        }
    }

    func edit(_ item: LocalTodo) {
        guard rowEditor?.id != item.id, let current = self.item(item.id) else { return }
        selectTask(item.id)
        rowEditor = RowEditor(
            id: item.id, originalDraftTitle: textDrafts[item.id]?.title, originalReminder: current.reminder,
            reminderEnabled: current.reminder != nil,
            reminderDate: current.reminder ?? clock().addingTimeInterval(3600))
    }

    func cancelEditing() {
        if let editor = rowEditor {
            var draft = textDrafts[editor.id] ?? TodoTextDraft()
            draft.title = editor.originalDraftTitle
            setTextDraft(editor.id, to: draft)
            rowEditor = nil
        } else {
            resetComposer()
        }
    }

    func finishRowEditor() {
        guard let id = rowEditor?.id else { return }
        rowEditor = nil
        saveTextDraft(id)
    }

    func submit() {
        let title = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard loaded, !terminating, !title.isEmpty else { return }
        if let editor = rowEditor {
            submitRow(editor)
        } else {
            submitComposer(title: title)
        }
    }

    private func submitRow(_ editor: RowEditor) {
        let reminder = editor.reminderEnabled ? editor.reminderDate : nil
        let changedReminder = reminder != editor.originalReminder
        guard !changedReminder || validateReminder(reminder) else { return }
        guard submittingRows.insert(editor.session).inserted else { return }
        saveTextDraft(editor.id)
        withReminderAuthorization(changedReminder ? reminder : nil, onFailure: {
            self.submittingRows.remove(editor.session)
        }) {
            defer { self.submittingRows.remove(editor.session) }
            if changedReminder, let index = self.items.firstIndex(where: { $0.id == editor.id }) {
                var next = self.board
                next.items[index].reminder = reminder
                try await self.persist(next)
            }
            if self.rowEditor?.session == editor.session, self.textDrafts[editor.id] == nil,
                self.rowEditor?.reminderDate == editor.reminderDate,
                self.rowEditor?.reminderEnabled == editor.reminderEnabled
            {
                self.rowEditor = nil
            }
        }
    }

    private func submitComposer(title: String) {
        let input = composer
        let date = input.reminderEnabled ? input.reminderDate : nil
        guard input != submittingComposer, validateReminder(date) else { return }
        let priority = composerPriority
        let destination = scope
        let plannedDay = input.plannedDay ?? composerPlan(at: clock()).map { TodoPlannedDay.key(for: $0, calendar: calendar()) }
        submittingComposer = input
        withReminderAuthorization(date, onFailure: {
            if self.submittingComposer == input { self.submittingComposer = nil }
        }) {
            defer {
                if self.submittingComposer == input { self.submittingComposer = nil }
            }
            var next = self.board
            var project = destination.projectName.flatMap { next.projects.contains($0) ? $0 : nil }
            if let parentID = input.parent {
                guard let index = next.items.firstIndex(where: { $0.id == parentID && $0.parentID == nil }) else {
                    throw CocoaError(.fileNoSuchFile)
                }
                project = next.items[index].project
                next.items[index].isCompleted = false
            }
            let id = UUID()
            next.items.insert(LocalTodo(
                id: id, title: title, isCompleted: false, project: project, parentID: input.parent,
                reminder: date, plannedDay: plannedDay, sourceNote: input.sourceNote,
                priority: priority == .none ? nil : priority), at: 0)
            try await self.persist(next)
            if self.scope == destination && self.rowEditor == nil, self.composer == input { self.selectTask(id) }
            if self.composer == input {
                self.resetComposer()
            } else if let index = self.parkedComposers.firstIndex(where: { $0.input == input }) {
                self.parkedComposers[index].input = Composer()
            }
        }
    }

    private func resetComposer() {
        if let restored = parkedComposers.popLast() {
            selectScope(restored.scope)
            composer = restored.input
            composerPriority = restored.priority
        } else {
            composer = Composer()
            composerPriority = .none
        }
    }

    func title(for id: UUID) -> String { textDrafts[id]?.title ?? item(id)?.title ?? "" }

    func notes(for id: UUID) -> String { textDrafts[id]?.notes ?? item(id)?.notes ?? "" }

    func stageText(_ id: UUID, title: String? = nil, notes: String? = nil) {
        guard let item = item(id) else { return }
        var draft = textDrafts[id] ?? TodoTextDraft()
        if let title { draft.title = title == item.title && savingDrafts[id]?.draft.title == nil ? nil : title }
        if let notes { draft.notes = notes == (item.notes ?? "") && savingDrafts[id]?.draft.notes == nil ? nil : notes }
        failedDrafts.remove(id)
        setTextDraft(id, to: draft)
    }

    func saveState(for id: UUID) -> SaveState {
        if failedDrafts.contains(id) || failedEdits[id] != nil { return .failed }
        if let draft = textDrafts[id] {
            return savingDrafts[id]?.draft == draft ? .saving : .unsaved
        }
        return pendingEdits[id] == nil ? .saved : .saving
    }

    func canSaveInspector(_ id: UUID) -> Bool {
        canSaveTextDraft(id) || failedEdits[id] != nil
    }

    func saveInspector(_ id: UUID) {
        saveTextDraft(id)
        let failed = failedEdits[id] ?? [:]
        for edit in failed.values where pendingEdits[id]?[edit.field] == nil {
            requestEdit(edit, for: id)
        }
    }

    private func canSaveTextDraft(_ id: UUID) -> Bool {
        guard let draft = textDrafts[id]?.saveable else { return false }
        return !draft.isEmpty && savingDrafts[id]?.draft != draft
    }

    func saveTextDraft(_ id: UUID) {
        guard !terminating, canSaveTextDraft(id), let submitted = textDrafts[id]?.saveable else { return }
        let submission = SubmittedText(draft: submitted)
        savingDrafts[id] = submission
        failedDrafts.remove(id)
        perform(onFailure: { _ in
            guard self.savingDrafts[id]?.id == submission.id else { return }
            self.savingDrafts[id] = nil
            self.failedDrafts.insert(id)
        }) {
            guard let index = self.items.firstIndex(where: { $0.id == id }) else {
                throw CocoaError(.fileNoSuchFile)
            }
            var next = self.board
            submitted.applying(to: &next.items[index])
            try await self.persist(next)
            guard self.savingDrafts[id]?.id == submission.id else { return }
            self.savingDrafts[id] = nil
            if var remaining = self.textDrafts[id] {
                if remaining.title == submitted.title { remaining.title = nil }
                if remaining.notes == submitted.notes { remaining.notes = nil }
                self.setTextDraft(id, to: remaining)
            }
            self.failedDrafts.remove(id)
            if var recovered = self.recoveredDrafts[id] {
                if submitted.title != nil { recovered.title = nil }
                if submitted.notes != nil { recovered.notes = nil }
                self.recoveredDrafts[id] = recovered.isEmpty ? nil : recovered
                try await self.repository.saveDrafts(self.recoveredDrafts)
            }
        }
    }

    private func setTextDraft(_ id: UUID, to draft: TodoTextDraft) {
        textDrafts[id] = draft.isEmpty ? nil : draft
    }

    func snooze(_ id: UUID, minutes: Int) {
        guard let item = item(id), !item.isCompleted, let reminder = item.reminder, minutes > 0 else { return }
        updateTask(id, reminder: max(reminder, clock()).addingTimeInterval(TimeInterval(minutes) * 60))
    }

    func updateTask(
        _ id: UUID, title: String? = nil, notes: String? = nil, priority: TodoPriority? = nil,
        reminder: Date?? = nil, estimatedPomodoros: Int? = nil
    ) {
        guard loaded, item(id) != nil else { return }
        if title != nil || notes != nil {
            stageText(id, title: title, notes: notes)
            saveTextDraft(id)
        }
        if let priority { requestEdit(.priority(priority), for: id) }
        if let estimatedPomodoros { requestEdit(.estimate(estimatedPomodoros), for: id) }
        if let reminder { requestEdit(.reminder(reminder), for: id) }
    }

    private func requestEdit(_ edit: ItemEdit, for id: UUID) {
        guard !terminating, let current = item(id) else { return }
        let field = edit.field
        var authorization: Date?
        if case .reminder(let date) = edit, current.reminder != date {
            guard validateReminder(date) else {
                failedEdits[id, default: [:]][field] = edit
                return
            }
            authorization = date
        }
        let request = UUID()
        pendingEdits[id, default: [:]][field] = request
        switch edit {
        case .adjustEstimate: break
        default: clearFailedEdit(field, for: id)
        }
        withReminderAuthorization(authorization, onFailure: {
            guard self.pendingEdits[id]?[field] == request else { return }
            self.clearPendingEdit(field, for: id, request: request)
            self.failedEdits[id, default: [:]][field] = edit
        }) {
            if field == .reminder, self.pendingEdits[id]?[field] != request { return }
            defer { self.clearPendingEdit(field, for: id, request: request) }
            guard let index = self.items.firstIndex(where: { $0.id == id }) else {
                throw CocoaError(.fileNoSuchFile)
            }
            var next = self.board
            if case .adjustEstimate = edit { self.failedEdits[id]?[field]?.apply(to: &next.items[index]) }
            edit.apply(to: &next.items[index])
            do {
                try await self.persist(next)
                self.clearFailedEdit(field, for: id)
            } catch {
                let failed = field == .estimate ? .estimate(next.items[index].effectiveEstimatedPomodoros) : edit
                self.failedEdits[id, default: [:]][field] = failed
                throw error
            }
        }
    }

    private func clearPendingEdit(_ field: ItemField, for id: UUID, request: UUID) {
        guard pendingEdits[id]?[field] == request else { return }
        pendingEdits[id]?[field] = nil
        if pendingEdits[id]?.isEmpty == true { pendingEdits[id] = nil }
    }

    private func clearFailedEdit(_ field: ItemField, for id: UUID) {
        failedEdits[id]?[field] = nil
        if failedEdits[id]?.isEmpty == true { failedEdits[id] = nil }
    }

    func adjustEstimate(_ id: UUID, by delta: Int) {
        requestEdit(.adjustEstimate(delta), for: id)
    }

    func updatePlannedDay(_ id: UUID, date: Date?) {
        let key = date.map { TodoPlannedDay.key(for: $0, calendar: calendar()) }
        requestEdit(.plan(key), for: id)
    }

    func plannedDate(for item: LocalTodo) -> Date? {
        item.plannedDay.flatMap { TodoPlannedDay.date(for: $0, calendar: calendar()) }
    }

    func recordCompletedPomodoro(taskID: UUID, minutes: Int) {
        let clampedMinutes = max(1, minutes)
        perform {
            try await self.loadBoard()
            guard let index = self.items.firstIndex(where: { $0.id == taskID }) else { return }
            var next = self.board
            next.items[index].completedPomodoros = next.items[index].effectiveCompletedPomodoros + 1
            next.items[index].focusedMinutes = next.items[index].effectiveFocusedMinutes + clampedMinutes
            try await self.persist(next)
        }
    }

    func toggle(_ item: LocalTodo) {
        perform {
            guard let current = self.item(item.id) else { return }
            var next = self.board
            let completed = !current.isCompleted
            for index in next.items.indices {
                let row = next.items[index]
                if row.id == current.id || (completed && row.parentID == current.id)
                    || (!completed && row.id == current.parentID)
                {
                    next.items[index].isCompleted = completed
                }
            }
            try await self.persist(next)
        }
    }

    func move(_ item: LocalTodo, to project: String?) {
        perform {
            guard self.item(item.id)?.parentID == nil, self.item(item.id) != nil,
                project.map(self.board.projects.contains) ?? true else { return }
            var next = self.board
            for index in next.items.indices where next.items[index].id == item.id || next.items[index].parentID == item.id {
                next.items[index].project = project
            }
            try await self.persist(next)
        }
    }

    func delete(_ item: LocalTodo) {
        guard loaded else { return }
        presentDialog {
            guard let current = self.item(item.id),
                await self.confirmDelete(String(localized: "Delete task?"), current.title), !self.terminating
            else { return }
            await self.perform {
                guard let deletion = TodoDeletion(itemID: item.id, from: self.board) else { return }
                var next = self.board
                let deletedIDs = deletion.ids
                next.items.removeAll { deletedIDs.contains($0.id) }
                try await self.persist(next)
                if let focusedID = self.focusBridge?.snapshot.activeTaskID, deletedIDs.contains(focusedID) {
                    self.focusBridge?.unbindTask()
                }
                if let id = self.rowEditor?.id, deletedIDs.contains(id) { self.rowEditor = nil }
                if let id = self.selectedID, deletedIDs.contains(id) {
                    self.selectedID = nil
                    self.inspectorOpen = false
                }
                if let id = self.inlineSubtaskParentID, deletedIDs.contains(id) { self.inlineSubtaskParentID = nil }
                if let id = self.composer.parent, deletedIDs.contains(id) { self.composer.parent = nil }
                self.armUndo(for: deletion)
            }?.value
        }
    }

    func undoDelete() {
        guard !terminating, canRestoreDeletion, let deletion = lastDeletion else { return }
        undoClearTask?.cancel()
        undoInProgress = true
        perform {
            defer { self.undoInProgress = false }
            try await self.persist(deletion.restoring(to: self.board))
            if self.lastDeletion?.itemID == deletion.itemID { self.dismissUndo() }
        }
    }

    func dismissUndo() {
        undoClearTask?.cancel()
        undoClearTask = nil
        if let lastDeletion {
            for id in lastDeletion.ids where item(id) == nil {
                textDrafts[id] = nil
                subtaskDrafts[id] = nil
                failedEdits[id] = nil
            }
        }
        lastDeletion = nil
    }

    func revealTask(id: UUID) {
        guard let item = item(id) else { return }
        select(item.project)
        searchQuery = ""
        if item.isCompleted { showCompletedGroup = true }
        if let parentID = item.parentID { expanded.insert(parentID) }
        showInspector(for: item.id)
    }

    private func armUndo(for deletion: TodoDeletion) {
        dismissUndo()
        lastDeletion = deletion
        undoClearTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { self?.dismissUndo() }
        }
    }

    private func windowDidClose() {
        rowEditor = nil
        closeInspector()
        saveAllTextDrafts()
    }

    private func saveAllTextDrafts() {
        for id in textDrafts.keys where item(id) != nil { saveTextDraft(id) }
    }

    func finishForTermination() async {
        saveAllTextDrafts()
        terminating = true
        await writeTask?.value
        guard loaded else { return }
        do {
            try await repository.saveDrafts(textDrafts.filter { item($0.key) != nil })
        } catch {
            writeError = error.localizedDescription
        }
    }

    func applySyncedBoard(_ next: TodoBoard, expecting expected: TodoBoard? = nil) async throws {
        try Task.checkCancellation()
        let previous = expected ?? board
        guard !terminating, loaded, pending == nil, board == previous else { throw CancellationError() }
        guard next != board else { return }
        guard !canUndoDelete else { throw CancellationError() }
        let previousItems = Dictionary(uniqueKeysWithValues: previous.items.map { ($0.id, $0) })
        let nextItems = Dictionary(uniqueKeysWithValues: try next.validated().items.map { ($0.id, $0) })
        var editingIDs = Set(textDrafts.keys).union(subtaskDrafts.keys).union(failedEdits.keys)
        editingIDs.formUnion([editingID, inlineSubtaskParentID, composer.parent].compactMap { $0 })
        guard editingIDs.allSatisfy({ previousItems[$0] == nextItems[$0] }) else { throw CancellationError() }
        var failure: Error?
        if let task = perform(onFailure: { failure = $0 }, {
            try Task.checkCancellation()
            try await self.persist(next, fromSync: true)
        }) {
            await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        }
        if let failure { throw failure }
    }

    func boardForBackup() async throws -> TodoBoard {
        load()
        await writeTask?.value
        guard loaded else { return try await repository.load() }
        saveAllTextDrafts()
        await writeTask?.value
        let unsavedIDs = Set(textDrafts.keys).union(failedEdits.keys)
        guard unsavedIDs.allSatisfy({ item($0) == nil }) else { throw CocoaError(.fileWriteUnknown) }
        return board
    }

    func importBoard(_ incoming: TodoBoard) async throws -> Int {
        try Task.checkCancellation()
        _ = try incoming.validated()
        guard !terminating else { throw CancellationError() }
        var count = 0
        var failure: Error?
        if let task = perform(onFailure: { failure = $0 }, {
            try Task.checkCancellation()
            try await self.loadBoard()
            var next = self.board
            count = next.mergeBackup(incoming)
            try await self.persist(next)
        }) {
            await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        }
        if let failure { throw failure }
        return count
    }

    private func loadBoard() async throws {
        guard !loaded else { return }
        board = try await repository.load()
        loaded = true
        recoveredDrafts = try await repository.loadDrafts()
        textDrafts = recoveredDrafts.filter { item($0.key) != nil }
    }

    private func persist(_ next: TodoBoard, fromSync: Bool = false) async throws {
        guard next != board else { return }
        try await repository.save(next)
        let previous = board
        board = next
        if !fromSync { onDidPersistBoard?(next) }
        if previous.items != next.items { await reconcileReminders() }
    }

    private func reconcileReminders() async {
        do {
            try await reminders.synchronize(items)
            reminderError = nil
        } catch {
            reminderError = error.localizedDescription
        }
    }

    private func revealRequestedItem() {
        guard let id = requestedID, item(id) != nil else { return }
        requestedID = nil
        revealTask(id: id)
    }

    private func validateReminder(_ date: Date?) -> Bool {
        guard let date, date <= clock() else { return true }
        writeError = TodoReminderError.past.localizedDescription
        return false
    }

    private func withReminderAuthorization(
        _ date: Date?, onFailure: @escaping () -> Void = {}, _ operation: @escaping @MainActor () async throws -> Void
    ) {
        guard date != nil else {
            perform(onFailure: { _ in onFailure() }, operation)
            return
        }
        presentDialog {
            do { try await self.reminders.authorize() } catch {
                onFailure()
                throw error
            }
            guard !self.terminating else { return }
            await self.perform(onFailure: { _ in onFailure() }, operation)?.value
        }
    }

    @discardableResult
    private func perform(
        onFailure: ((Error) -> Void)? = nil, _ operation: @escaping @MainActor () async throws -> Void
    ) -> Task<Void, Never>? {
        guard !terminating else { return nil }
        let preceding = writeTask
        writeID &+= 1
        let identity = writeID
        let task = Task {
            defer {
                if writeID == identity { writeTask = nil }
                revealRequestedItem()
            }
            await preceding?.value
            writeError = nil
            do { try await operation() } catch {
                if !(error is CancellationError) { writeError = error.localizedDescription }
                onFailure?(error)
            }
        }
        writeTask = task
        return task
    }

    private func presentDialog(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !terminating else { return }
        let preceding = dialogTask
        dialogID &+= 1
        let identity = dialogID
        dialogTask = Task {
            defer { if dialogID == identity { dialogTask = nil } }
            await preceding?.value
            guard !terminating else { return }
            do { try await operation() } catch {
                if !(error is CancellationError) { writeError = error.localizedDescription }
            }
        }
    }
}
