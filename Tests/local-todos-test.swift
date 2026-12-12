import AppKit
import SwiftUI

@main @MainActor
struct LocalTodosTest {
    static func main() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = TodoRepository(url: directory.appending(path: "todos.json"))
        let reminders = TestReminders()
        var allowDelete = false
        let todos = TodosCoordinator(
            repository: repository, activation: nil, reminders: reminders, requestProjectName: { _ in nil }
        ) { _, _ in allowDelete }
        todos.load()
        await todos.pending?.value
        precondition(todos.loaded && todos.items.isEmpty)
        try await preview(directory: directory)
        todos.draft = "  "
        todos.submit()
        precondition(todos.pending == nil)
        todos.draft = "  Review release notes  "
        todos.submit()
        todos.submit()
        await todos.pending?.value
        precondition(todos.items.count == 1 && todos.items[0].title == "Review release notes")
        let first = todos.items[0]
        todos.edit(first)
        todos.draft = "Review the checklist"
        todos.submit()
        await todos.pending?.value
        todos.toggle(todos.items[0])
        await todos.pending?.value
        todos.draft = "Check Chinese input 中文"
        todos.submit()
        await todos.pending?.value
        let reopened = TodosCoordinator(
            repository: repository, activation: nil, reminders: reminders, requestProjectName: { _ in nil }
        ) { _, _ in false }
        reopened.load()
        await reopened.pending?.value
        precondition(reopened.items == todos.items && reopened.items[1].isCompleted)
        precondition(reopened.items[1].id == first.id && reopened.items[1].title == "Review the checklist")
        try await projectChecks(directory: directory)
        todos.toggle(todos.items[1])
        await todos.pending?.value
        precondition(!todos.items[1].isCompleted)
        todos.delete(first)
        await todos.pending?.value
        precondition(todos.items.count == 2)
        allowDelete = true
        todos.delete(first)
        await todos.pending?.value
        let persisted = try await repository.load().items
        precondition(persisted == todos.items && persisted.count == 1 && persisted[0].id != first.id)
        todos.draft = "Save before quitting"
        todos.submit()
        await todos.finishForTermination()
        let atQuit = try await repository.load().items
        precondition(atQuit.first?.title == "Save before quitting")
        try await queueAndUndoChecks(directory: directory)
        try await draftChecks(directory: directory)
        try await planAndBackupChecks(directory: directory)

        try FileManager.default.removeItem(at: repository.url)
        try FileManager.default.createDirectory(at: repository.url, withIntermediateDirectories: false)
        reopened.draft = "Retry this task"
        let beforeFailure = reopened.items
        reopened.submit()
        await reopened.pending?.value
        precondition(reopened.errorMessage != nil && reopened.items == beforeFailure && reopened.draft == "Retry this task")
        try FileManager.default.removeItem(at: repository.url)
        try Data("invalid".utf8).write(to: repository.url)
        let damaged = TodosCoordinator(
            repository: repository, activation: nil, reminders: reminders, requestProjectName: { _ in nil }
        ) { _, _ in false }
        damaged.load()
        await damaged.pending?.value
        damaged.draft = "Keep the original file"
        damaged.submit()
        let bytes = try Data(contentsOf: repository.url)
        precondition(!damaged.loaded && damaged.errorMessage != nil && bytes == Data("invalid".utf8))
    }

    static func projectChecks(directory: URL) async throws {
        let url = directory.appending(path: "legacy.json")
        let id = UUID()
        let legacy = #"[{"id":"\#(id.uuidString)","title":"Review release notes","isCompleted":false}]"#
        try Data(legacy.utf8).write(to: url)
        let reminders = TestReminders()
        let repository = TodoRepository(url: url)
        var projectName: String?
        var approve = false
        let todos = TodosCoordinator(
            repository: repository, activation: nil, reminders: reminders, requestProjectName: { _ in projectName }
        ) { _, _ in approve }
        todos.load()
        await todos.pending?.value
        precondition(todos.items.first?.id == id && todos.project == nil)
        todos.addProject()
        await todos.pending?.value
        precondition(todos.board.projects.isEmpty && todos.project == nil)
        projectName = " Release "
        todos.addProject()
        await todos.pending?.value
        let root = todos.items[0]
        todos.move(root, to: "Release")
        await todos.pending?.value
        todos.addChild(to: root)
        todos.draft = "Verify the signed build"
        todos.reminderEnabled = true
        todos.reminderDate = .distantPast
        todos.submit()
        precondition(todos.errorMessage != nil && todos.items.count == 1)
        todos.reminderDate = Date.now.addingTimeInterval(3600)
        reminders.allowed = false
        todos.submit()
        await todos.pending?.value
        precondition(todos.items.count == 1 && todos.errorMessage != nil && !todos.draft.isEmpty)
        reminders.allowed = true
        todos.submit()
        await todos.pending?.value
        let child = todos.items[0]
        precondition(child.parentID == id && child.project == "Release" && reminders.upcoming == [child.id])
        todos.draft = "Unsubmitted title"
        todos.edit(child)
        let revised = Date.now.addingTimeInterval(7200)
        todos.reminderDate = revised
        todos.submit()
        await todos.pending?.value
        let nextFire = TodoReminders.trigger(at: revised).nextTriggerDate()
        precondition(nextFire.map { abs($0.timeIntervalSince(revised)) < 1 } == true)
        precondition(todos.draft == "Unsubmitted title")
        let rescheduled = try await repository.load()
        precondition(rescheduled.items[0].reminder == revised && reminders.upcoming == [child.id])
        todos.edit(todos.items[0])
        todos.reminderEnabled = false
        todos.submit()
        await todos.pending?.value
        precondition(todos.items[0].reminder == nil && reminders.upcoming.isEmpty)
        todos.edit(child)
        todos.reminderEnabled = true
        todos.reminderDate = revised
        todos.submit()
        await todos.pending?.value
        todos.toggle(root)
        await todos.pending?.value
        precondition(todos.items.allSatisfy(\.isCompleted) && reminders.upcoming.isEmpty)
        todos.toggle(todos.items[0])
        await todos.pending?.value
        precondition(todos.items.allSatisfy { !$0.isCompleted } && reminders.upcoming == [child.id])
        projectName = "Shipping"
        todos.renameProject("Release")
        await todos.pending?.value
        let renamed = try await repository.load()
        precondition(renamed.projects == ["Shipping"] && todos.project == "Shipping")
        precondition(renamed.items.count == 2 && renamed.items.allSatisfy { $0.project == "Shipping" })
        precondition(renamed.items[0].parentID == id && reminders.upcoming == [child.id])
        projectName = "Other"
        todos.addProject()
        await todos.pending?.value
        todos.renameProject("Shipping")
        await todos.pending?.value
        precondition(todos.errorMessage != nil && todos.board.projects == ["Shipping", "Other"])
        todos.select("Shipping")
        todos.deleteProject("Shipping")
        await todos.pending?.value
        precondition(todos.board.projects == ["Shipping", "Other"] && todos.project == "Shipping")
        approve = true
        todos.deleteProject("Shipping")
        await todos.pending?.value
        let saved = try await repository.load()
        precondition(saved.projects == ["Other"] && todos.project == nil && saved.items.allSatisfy { $0.project == nil })
        precondition(saved.items.count == 2 && reminders.upcoming == [child.id])
        todos.delete(root)
        await todos.pending?.value
        precondition(todos.items.isEmpty && reminders.upcoming.isEmpty)
        precondition(todos.canUndoDelete && todos.undoBannerMessage != nil)
        todos.undoDelete()
        await todos.pending?.value
        precondition(todos.items.count == 2 && !todos.canUndoDelete)
        try await v2FeatureChecks(directory: directory)
    }

    static func v2FeatureChecks(directory: URL) async throws {
        let url = directory.appending(path: "v2.json")
        let reminders = TestReminders()
        let todos = TodosCoordinator(
            repository: TodoRepository(url: url), activation: nil, reminders: reminders,
            requestProjectName: { _ in "Work" }, confirmDelete: { _, _ in true })
        todos.load()
        await todos.pending?.value
        todos.composerPriority = .high
        todos.draft = "Plan v2 release"
        todos.submit()
        await todos.pending?.value
        let parent = todos.items[0]
        precondition(parent.effectivePriority == .high)

        todos.startInlineSubtask(for: parent)
        todos.inlineSubtaskDraft = "Write release checklist"
        todos.submitInlineSubtask()
        await todos.pending?.value
        precondition(todos.items.count == 2 && todos.items[1].parentID == parent.id)

        let futureDate = TodoReminderPreset.tomorrowMorning.date(from: .now, calendar: .current)
        precondition(futureDate > .now)
        todos.updateTask(
            parent.id, title: "Plan v2 launch", notes: "Focus on polish",
            priority: .medium, reminder: .some(futureDate), estimatedPomodoros: 3)
        await todos.pending?.value
        let updated = todos.items.first { $0.id == parent.id }!
        precondition(updated.title == "Plan v2 launch" && updated.notes == "Focus on polish")
        precondition(updated.effectivePriority == .medium && updated.effectiveEstimatedPomodoros == 3)
        precondition(updated.reminder == futureDate && reminders.upcoming == [parent.id])

        todos.recordCompletedPomodoro(taskID: parent.id, minutes: 25)
        try await Task.sleep(for: .milliseconds(150))
        await todos.pending?.value
        let withPomo = todos.items.first { $0.id == parent.id }!
        precondition(withPomo.effectiveCompletedPomodoros == 1 && withPomo.effectiveFocusedMinutes == 25)

        let search = TodoListFilter.presentation(
            in: todos.items, scope: .all, query: "checklist", sort: .priority,
            now: .now, calendar: .current)
        precondition(search.active.count == 1 && search.active[0].id == parent.id)
        precondition(search.matchingParents == [parent.id])
        precondition(search.openCounts[.today, default: 0] == 0)
        precondition(search.openCounts[.scheduled, default: 0] == 1)
    }

    static func queueAndUndoChecks(directory: URL) async throws {
        let repository = TodoRepository(url: directory.appending(path: "queue.json"))
        let removed = makeItem("Delete A")
        let child = makeItem("Delete A’s child", parentID: removed.id)
        let retained = makeItem("Keep B")
        try await repository.save(TodoBoard(items: [removed, child, retained]))
        let reminders = TestReminders()
        let todos = makeCoordinator(repository, reminders: reminders)
        todos.load()
        await todos.pending?.value

        reminders.pauseNextReconciliation = true
        todos.updateTask(retained.id, priority: .high)
        await reminders.waitForPausedReconciliation()
        todos.updateTask(retained.id, estimatedPomodoros: 4)
        todos.adjustEstimate(retained.id, by: 1)
        todos.adjustEstimate(retained.id, by: 1)
        reminders.resumeReconciliation()
        await todos.pending?.value
        let edited = try await repository.load().items[2]
        precondition(edited.effectivePriority == .high && edited.effectiveEstimatedPomodoros == 6)

        try blockWrites(at: repository.url)
        todos.adjustEstimate(retained.id, by: 1)
        todos.adjustEstimate(retained.id, by: 1)
        await todos.pending?.value
        precondition(todos.saveState(for: retained.id) == .failed)
        try FileManager.default.removeItem(at: repository.url)
        todos.saveInspector(retained.id)
        await todos.pending?.value
        let retried = try await repository.load().items[2]
        precondition(retried.effectiveEstimatedPomodoros == 8 && todos.saveState(for: retained.id) == .saved)

        todos.delete(removed)
        await todos.pending?.value
        todos.updateTask(retained.id, notes: "Retain the edit")
        todos.draft = "Keep C"
        todos.submit()
        todos.recordCompletedPomodoro(taskID: retained.id, minutes: 10)
        await todos.pending?.value
        let kept = try await repository.load().items
        try blockWrites(at: repository.url)
        todos.undoDelete()
        await todos.pending?.value
        precondition(todos.canRestoreDeletion && todos.errorMessage != nil)
        try FileManager.default.removeItem(at: repository.url)
        todos.undoDelete()
        await todos.pending?.value
        let restored = try await repository.load().items
        precondition(!todos.canUndoDelete)
        precondition(restored.map(\.title) == ["Keep C", removed.title, child.title, retained.title])
        precondition(restored[1] == removed && restored[2] == child)
        precondition(restored[3] == kept[1] && restored[3].notes == "Retain the edit")
        precondition(restored[3].effectiveCompletedPomodoros == 1 && restored[3].effectiveFocusedMinutes == 10)
    }

    static func draftChecks(directory: URL) async throws {
        let repository = TodoRepository(url: directory.appending(path: "drafts.json"))
        let first = makeItem("Edit A")
        let second = makeItem("Edit B")
        try await repository.save(TodoBoard(items: [first, second]))
        let todos = makeCoordinator(repository, reminders: TestReminders())
        todos.load()
        await todos.pending?.value
        precondition(!todos.inspectorOpen)

        todos.showInspector(for: first.id)
        todos.stageText(first.id, title: "Edited A", notes: "Keep A's notes")
        precondition(todos.saveState(for: first.id) == .unsaved)
        todos.updateTask(first.id, priority: .low)
        await todos.pending?.value
        precondition(todos.notes(for: first.id) == "Keep A's notes" && todos.saveState(for: first.id) == .unsaved)
        todos.selectTask(second.id)
        precondition(todos.saveState(for: first.id) == .saving && todos.notes(for: second.id).isEmpty)
        todos.stageText(second.id, notes: "Keep B's notes")
        todos.closeInspector()
        await todos.pending?.value
        precondition(todos.saveState(for: first.id) == .saved && todos.saveState(for: second.id) == .saved)
        let saved = try await repository.load()
        precondition(saved.items[0].title == "Edited A" && saved.items[0].notes == "Keep A's notes")
        precondition(saved.items[0].effectivePriority == .low && saved.items[1].notes == "Keep B's notes")

        todos.edit(first)
        precondition(todos.draft == "Edited A")
        todos.draft = "Inline A"
        todos.showInspector(for: first.id)
        precondition(todos.title(for: first.id) == "Inline A")
        todos.stageText(first.id, title: "Details A")
        todos.saveTextDraft(first.id)
        todos.stageText(first.id, title: "Inline A")
        todos.close()
        await todos.pending?.value
        let closed = try await repository.load()
        precondition(closed.items[0].title == "Inline A" && closed.items[0].notes == "Keep A's notes")

        todos.showInspector(for: first.id)
        todos.stageText(first.id, notes: "Draft under write failure")
        var remote = todos.board
        remote.items[0].notes = "Remote override"
        do {
            try await todos.applySyncedBoard(remote, expecting: closed)
            preconditionFailure("Synchronizing over an active draft must fail")
        } catch is CancellationError {}
        try blockWrites(at: repository.url)
        todos.saveTextDraft(first.id)
        await todos.pending?.value
        precondition(todos.saveState(for: first.id) == .failed && todos.notes(for: first.id) == "Draft under write failure")
        do {
            _ = try await todos.boardForBackup()
            preconditionFailure("Backing up a board with unwritten text must fail")
        } catch CocoaError.fileWriteUnknown {}
        await todos.finishForTermination()
        try FileManager.default.removeItem(at: repository.url)
        try await repository.save(closed)
        let recovered = makeCoordinator(repository, reminders: TestReminders())
        recovered.load()
        await recovered.pending?.value
        precondition(recovered.notes(for: first.id) == "Draft under write failure")
        recovered.stageText(second.id, title: "Save B at quit")
        await recovered.finishForTermination()
        let atQuit = try await repository.load()
        precondition(atQuit.items[0].notes == "Draft under write failure" && atQuit.items[1].title == "Save B at quit")
        let remainingDrafts = try await repository.loadDrafts()
        precondition(remainingDrafts.isEmpty)
    }

    static func planAndBackupChecks(directory: URL) async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let before = try date("2026-12-12T17:59:00Z")
        let boundary = try date("2026-12-12T18:00:00Z")
        let after = try date("2026-12-12T18:01:00Z")
        let tomorrow = try date("2026-12-13T18:00:00Z")
        let midnight = try date("2026-12-13T00:00:00Z")
        for (now, expected) in [(before, boundary), (boundary, tomorrow), (after, tomorrow), (midnight, tomorrow)] {
            let preset = TodoReminderPreset.tonight
            let selected = preset.date(from: now, calendar: calendar)
            let isToday = calendar.isDate(selected, inSameDayAs: now)
            precondition(selected == expected)
            precondition(preset.title(isToday: isToday) == (isToday ? "Tonight 18:00" : "Tomorrow 18:00"))
        }
        let local = makeItem("Parent with a reminder")
        let child = makeItem("Child due today", parentID: local.id, reminder: boundary)
        let repository = TodoRepository(url: directory.appending(path: "schedule.json"))
        try await repository.save(TodoBoard(items: [local, child]))
        let reminders = TestReminders()
        let todos = TodosCoordinator(
            repository: repository, activation: nil, reminders: reminders, clock: { before },
            calendar: { calendar }, requestProjectName: { _ in nil }, confirmDelete: { _, _ in true })
        todos.load()
        await todos.pending?.value
        todos.selectScope(.today)
        let due = todos.presentation(at: before)
        precondition(due.active == [local] && due.matchingParents == [local.id])
        precondition(due.openCounts[.today] == 1 && due.openCounts[.scheduled] == 1)
        precondition(todos.isExpanded(local.id, matchingParents: due.matchingParents))
        todos.toggleExpansion(local.id, matchingParents: due.matchingParents)
        precondition(!todos.isExpanded(local.id, matchingParents: due.matchingParents))
        todos.draft = "Plan for today"
        todos.submit()
        await todos.pending?.value
        let today = todos.presentation(at: before).active
        precondition(today.first?.title == "Plan for today" && today.first?.plannedDay == "2026-12-12")
        precondition(today.first?.reminder == nil && todos.selectedID == today.first?.id)
        todos.showInspector(for: child.id)
        todos.selectScope(.scheduled)
        precondition(todos.selectedID == nil && !todos.inspectorOpen)
        precondition(todos.isExpanded(local.id, matchingParents: todos.presentation(at: before).matchingParents))
        todos.draft = "Plan for tomorrow"
        todos.submit()
        await todos.pending?.value
        let scheduled = todos.presentation(at: before).active
        precondition(scheduled.first?.plannedDay == "2026-12-13" && scheduled.first?.reminder == nil)
        precondition(!todos.items.filter { $0.title.hasPrefix("Plan for") }.contains { $0.reminder != nil })
        precondition(reminders.authorizationRequests == 0)

        var remoteParent = local
        remoteParent.project = "Imported"
        remoteParent.title = "Keep the local title"
        var incoming = makeItem("From backup", parentID: local.id, reminder: tomorrow)
        incoming.project = "Imported"
        incoming.plannedDay = "2026-12-13"
        let imported = try await todos.importBoard(TodoBoard(projects: ["Imported"], items: [remoteParent, incoming]))
        precondition(imported == 1)
        let exported = try await todos.boardForBackup()
        precondition(exported.items.contains(local) && exported.items.last?.project == nil)
        precondition(exported.items.last?.plannedDay == "2026-12-13" && exported.projects == ["Imported"])
        precondition(reminders.authorizationRequests == 0)
        todos.snooze(child.id, minutes: 15)
        await todos.pending?.value
        precondition(todos.item(child.id)?.reminder == boundary.addingTimeInterval(900))
        todos.snooze(local.id, minutes: 30)
        precondition(todos.item(local.id)?.reminder == nil)
    }

    private static func makeCoordinator(_ repository: TodoRepository, reminders: TestReminders) -> TodosCoordinator {
        TodosCoordinator(
            repository: repository, activation: nil, reminders: reminders, requestProjectName: { _ in nil },
            confirmDelete: { _, _ in true })
    }

    static func makeItem(_ title: String, parentID: UUID? = nil, reminder: Date? = nil) -> LocalTodo {
        LocalTodo(id: UUID(), title: title, isCompleted: false, project: nil, parentID: parentID, reminder: reminder)
    }

    static func date(_ source: String) throws -> Date {
        try Date(source, strategy: .iso8601)
    }

    static func blockWrites(at url: URL) throws {
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
    }

    static func preview(directory: URL) async throws {
        guard let path = ProcessInfo.processInfo.environment["TINYCAST_TODO_PREVIEW_DIRECTORY"] else { return }
        let now = Date()
        let day = TodoPlannedDay.key(for: now, calendar: .current)
        let task = LocalTodo(
            id: UUID(), title: "Write the release notes", isCompleted: false, project: "Product",
            parentID: nil, reminder: nil, plannedDay: day,
            notes: "Summarize the changes, check the screenshots, and double-check each link before sharing.",
            priority: .high, estimatedPomodoros: 3, completedPomodoros: 1, focusedMinutes: 18)
        let child = LocalTodo(
            id: UUID(), title: "Verify the Spanish and Japanese screenshots", isCompleted: false,
            project: task.project, parentID: task.id, reminder: now.addingTimeInterval(900))
        let second = LocalTodo(
            id: UUID(), title: "Prepare the demo for the design review", isCompleted: false, project: "Design",
            parentID: nil, reminder: nil, plannedDay: day)
        let third = LocalTodo(
            id: UUID(), title: "Send the weekly project update", isCompleted: true, project: nil,
            parentID: nil, reminder: nil, plannedDay: day)
        let repository = TodoRepository(url: directory.appending(path: "preview.json"))
        try await repository.save(TodoBoard(projects: ["Product", "Design", "Personal"], items: [task, child, second, third]))
        let coordinator = makeCoordinator(repository, reminders: TestReminders())
        coordinator.load()
        await coordinator.pending?.value
        coordinator.selectScope(.today)
        coordinator.selectTask(task.id)
        coordinator.focusBridge = TodoFocusBridge(
            readSnapshot: {
                .init(isEnabled: true, isRunning: true, isIdle: false, phaseKind: .focus, phaseTitle: "Focus",
                      remainingText: "21:38", progress: 0.22, activeTaskID: task.id, activeTaskTitle: task.title,
                      todayCount: 2, todayMinutes: 36, isWidgetVisible: false)
            }, onToggleRunning: {}, onSkip: {}, onFocusTask: { _, _ in }, onUnbindTask: {}, onToggleWidget: {})
        for detail in [false, true] {
            if detail { coordinator.showInspector(for: task.id) }
            try await capturePreview(coordinator, path: path, state: detail ? "details" : "list")
        }
    }

    private static func capturePreview(_ coordinator: TodosCoordinator, path: String, state: String) async throws {
        for (name, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
            for (label, size) in [("minimum", Theme.Size.todosMinimum), ("opening", Theme.Size.todosWindow)] {
                let root = NSHostingView(rootView: TodosView().environment(coordinator))
                let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless],
                                      backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.appearance = NSAppearance(named: appearance)
                window.contentView = root
                window.setContentSize(size)
                window.orderFront(nil)
                defer { window.close() }
                try await Task.sleep(for: .milliseconds(200))
                root.layoutSubtreeIfNeeded()
                guard let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                root.cacheDisplay(in: root.bounds, to: bitmap)
                try bitmap.representation(using: .png, properties: [:])?.write(
                    to: URL(filePath: path).appending(path: "todos-\(state)-\(name)-\(label).png"))
            }
        }
    }
}

@MainActor private final class TestReminders: TodoReminderScheduling {
    var allowed = true
    var upcoming: [UUID] = []
    var authorizationRequests = 0
    var pauseNextReconciliation = false
    private var pausedReconciliation: CheckedContinuation<Void, Never>?
    private var waitingForPause: CheckedContinuation<Void, Never>?

    func authorize() async throws {
        authorizationRequests += 1
        if !allowed { throw TodoReminderError.denied }
    }

    func synchronize(_ items: [LocalTodo]) async throws {
        if pauseNextReconciliation {
            pauseNextReconciliation = false
            await withCheckedContinuation { continuation in
                pausedReconciliation = continuation
                waitingForPause?.resume()
                waitingForPause = nil
            }
        }
        upcoming = items.filter { !$0.isCompleted && ($0.reminder ?? .distantPast) > Date() }.map(\.id)
    }

    func waitForPausedReconciliation() async {
        guard pausedReconciliation == nil else { return }
        await withCheckedContinuation { waitingForPause = $0 }
    }

    func resumeReconciliation() {
        pausedReconciliation?.resume()
        pausedReconciliation = nil
    }
}
