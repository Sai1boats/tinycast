import Foundation

struct FocusHistory: Codable, Equatable, Sendable {
    struct Day: Identifiable, Sendable {
        let date: Date
        let stats: PomodoroStats
        var id: String { stats.day }
    }

    private var days: [String: PomodoroStats] = [:]

    mutating func archive(_ stats: PomodoroStats) {
        guard !stats.day.isEmpty, stats.focusSeconds > 0 || stats.completedFocusCount > 0 else { return }
        days[stats.day] = stats
        for key in days.keys.sorted().dropLast(30) { days.removeValue(forKey: key) }
    }

    func series(ending date: Date, calendar: Calendar, current: PomodoroStats, length: Int) -> [Day] {
        let start = calendar.startOfDay(for: date)
        return (0..<max(0, min(30, length))).reversed().compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: start) else { return nil }
            let key = PomodoroStats.dayKey(for: date, calendar: calendar)
            let stats = current.day == key ? current : days[key] ?? PomodoroStats.empty.rolled(to: key)
            return Day(date: date, stats: stats)
        }
    }
}
