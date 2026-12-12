import Foundation

@main
struct TodayTest {
    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let now = calendar.date(from: .init(year: 2026, month: 3, day: 8, hour: 9))!
        let midnight = calendar.dateInterval(of: .day, for: now)!.end
        func date(_ minutes: Int) -> Date { now.addingTimeInterval(TimeInterval(minutes * 60)) }
        func meeting(_ start: Int, _ end: Int, allDay: Bool = false, declined: Bool = false) -> MeetingEvent {
            MeetingEvent(
                id: String(start), title: "Demo", start: date(start), end: date(end),
                isAllDay: allDay, isDeclined: declined, calendarID: "test", calendarName: "",
                calendarColor: nil, calendarItemID: "", link: nil)
        }
        func task(_ day: String?, _ done: Bool = false) -> LocalTodo {
            LocalTodo(
                id: UUID(), title: "Task", isCompleted: done, project: nil, parentID: nil,
                reminder: nil, plannedDay: day)
        }
        let yesterday = task("2026-03-07")
        let today = task("2026-03-08", true)
        var child = task(nil)
        child.parentID = yesterday.id
        child.priority = .high
        child.reminder = date(5)
        var future = task(nil)
        future.reminder = midnight
        let items = [yesterday, today, child, task(nil), task("2026-03-07", true), task("2026-03-09"), future]
        let events = [
            meeting(20, 65), meeting(8, 35), meeting(-3, 12), meeting(-15, 0), meeting(1, 900, allDay: true),
            meeting(2, 120, declined: true), meeting(90, 110), meeting(900, 920)
        ]
        let plan = TodayPlan(items: items, events: events, now: now, calendar: calendar, focusMinutes: 25)
        precondition(plan.tasks == [child, yesterday] && plan.completed == [today])
        precondition(plan.agenda.map(\.start) == [-3, 8, 20, 90].map(date))
        precondition(plan.focusSlot == DateInterval(start: date(65), end: date(90)))
        let late = TodayPlan(items: [], events: [], now: midnight - 900, calendar: calendar, focusMinutes: 25)
        precondition(late.focusSlot == nil)
        let empty = TodayPlan(items: [], events: [], now: now, calendar: calendar, focusMinutes: 45)
        precondition(empty.focusSlot == DateInterval(start: now, end: date(45)))
        print("Overlapping events, DST, due children, overdue work and exact-fit focus slots passed.")
    }
}
