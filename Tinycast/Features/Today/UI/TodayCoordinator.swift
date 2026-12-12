import AppKit
import Observation

@MainActor
@Observable
final class TodayCoordinator {
    private unowned let core: AppCore
    private let window: AppWindowController

    init(core: AppCore) {
        self.core = core
        window = AppWindowController(
            title: CommandID.todayDesk.name, contentSize: Theme.Size.utilityFocusWindow,
            minimumSize: Theme.Size.utilityFocusMinimum, resizable: true, autosaveName: "TodayDashboard",
            activation: core.activationPolicy, closesOnEscape: true)
        window.onClose = { [weak self] in self?.core.calendarCoordinator.setDashboardVisible(false) }
    }

    var now: Date { core.meetingClock.now }
    var tasks: TodosCoordinator { core.todosCoordinator }
    var focus: PomodoroCoordinator { core.pomodoroCoordinator }
    var focusEnabled: Bool { core.settings.pomodoroEnabled }
    var notesEnabled: Bool { core.settings.notesEnabled }
    var hasCalendar: Bool { core.settings.calendarEnabled && core.calendarStore.access == .granted }

    var plan: TodayPlan {
        TodayPlan(
            items: tasks.items, events: hasCalendar ? core.calendarStore.events : [],
            now: now, calendar: .current, focusMinutes: focus.configuration.focusMinutes)
    }

    func show() {
        core.calendarCoordinator.setDashboardVisible(true)
        window.show(chrome: UtilityWindowChrome()) { TodayView().environment(self) }
    }

    func close() { window.close() }

    func openCalendar() {
        if hasCalendar { core.calendarCoordinator.showSchedule() } else { core.settingsCoordinator.showSettings(tab: .calendar) }
    }

    func openMeeting(_ event: MeetingEvent) {
        guard hasCalendar else { return }
        core.calendarCoordinator.activateMeeting(id: event.id)
    }

    func openFocusSettings() { core.settingsCoordinator.showSettings(tab: .pomodoro) }

    func days(_ length: Int) -> [FocusHistory.Day] {
        core.pomodoroStore.recentDays(length: length, now: now)
    }

    func addTask() {
        tasks.showQuickEntry(
            title: "", reminder: nil, plannedDay: TodoPlannedDay.key(for: Date(), calendar: .current), project: nil)
    }

    func startFocus(_ item: LocalTodo) {
        guard focusEnabled, let task = tasks.item(item.id), !task.isCompleted, task.parentID == nil else { return }
        focus.focusTask(id: task.id, title: tasks.title(for: task.id))
        focus.showWidget()
    }

    func createNote() { core.notesCoordinator.createNote() }

    func copySummary() {
        let plan = plan
        var lines = ["# " + now.formatted(date: .long, time: .omitted)]
        if focusEnabled {
            let duration = Duration.seconds(focus.stats.focusSeconds)
                .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
            lines += ["", String(localized: "Focus time") + " · " + duration]
        }
        lines += ["", "## " + String(localized: "Today")]
        for item in plan.completed + plan.tasks {
            let title = tasks.title(for: item.id).replacingOccurrences(of: "\n", with: " ")
            lines.append((item.isCompleted ? "- [x] " : "- [ ] ") + title)
        }
        let board = NSPasteboard.general
        board.clearContents()
        if board.setString(lines.joined(separator: "\n"), forType: .string) {
            core.showMessage(String(localized: "Copied"))
        } else {
            core.showMessage(String(localized: "Could not copy to the clipboard."), tone: .danger)
        }
    }
}
