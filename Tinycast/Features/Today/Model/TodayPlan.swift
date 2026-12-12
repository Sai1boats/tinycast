import Foundation

struct TodayPlan {
    let tasks: [LocalTodo]
    let completed: [LocalTodo]
    let agenda: [MeetingEvent]
    let focusSlot: DateInterval?

    init(items: [LocalTodo], events: [MeetingEvent], now: Date, calendar: Calendar, focusMinutes: Int) {
        let day = TodoPlannedDay.key(for: now, calendar: calendar)
        let midnight = calendar.dateInterval(of: .day, for: now)?.end ?? now
        let included = items.filter { item in
            if item.isCompleted {
                return item.plannedDay == day || item.reminder.map { calendar.isDate($0, inSameDayAs: now) } == true
            }
            return TodoListFilter.isToday(item, day: day, before: midnight)
        }
        completed = included.filter(\.isCompleted)
        tasks = included.filter { !$0.isCompleted }.sorted { lhs, rhs in
            let left = (lhs.effectivePriority.sortRank, lhs.reminder ?? .distantFuture)
            let right = (rhs.effectivePriority.sortRank, rhs.reminder ?? .distantFuture)
            return left < right
        }
        agenda = UpcomingWindow.agenda(from: events, now: now).filter { $0.start < midnight }
        focusSlot = Self.available(in: agenda, from: now, until: midnight, minutes: focusMinutes)
    }

    private static func available(
        in agenda: [MeetingEvent], from now: Date, until midnight: Date, minutes: Int
    ) -> DateInterval? {
        let duration = TimeInterval(minutes) * 60
        guard duration > 0 else { return nil }
        var cursor = now
        for event in agenda {
            if event.start.timeIntervalSince(cursor) >= duration {
                return DateInterval(start: cursor, duration: duration)
            }
            cursor = max(cursor, event.end)
        }
        guard midnight.timeIntervalSince(cursor) >= duration else { return nil }
        return DateInterval(start: cursor, duration: duration)
    }
}
