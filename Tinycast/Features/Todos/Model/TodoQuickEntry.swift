import Foundation

struct TodoQuickEntry: Equatable, Sendable {
    var title: String
    var reminder: Date?
    var plannedDay: String?
    var project: String?

    static func query(_ text: String, now: Date, calendar: Calendar, projects: [String]) -> Self? {
        guard text.utf8.count <= 4096, !text.contains(where: \.isNewline) else { return nil }
        let value = text.trimmingCharacters(in: .whitespaces)
        if let match = value.prefixMatch(of: /(?i)^(?:todo|待办)[ \t]+/) {
            return parse(String(value[match.range.upperBound...]), now: now, calendar: calendar, projects: projects)
        }
        guard value.hasPrefix("明天") || value.hasPrefix("今天"),
            let entry = parse(value, now: now, calendar: calendar, projects: projects),
            entry.reminder != nil
        else { return nil }
        return entry
    }

    static func parse(_ text: String, now: Date, calendar: Calendar, projects: [String]) -> Self? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        var entry = Self(title: value)
        if let marker = value.range(of: " #", options: .backwards) {
            let name = String(value[marker.upperBound...])
            if projects.contains(name) {
                entry.project = name
                value = String(value[..<marker.lowerBound]).trimmingCharacters(in: .whitespaces)
            }
        }
        entry.title = value
        guard let day = value.prefixMatch(of: /(?i)^(今天|明天|today\b|tomorrow\b)[ \t]*/),
            let date = calendar.date(
                byAdding: .day, value: ["明天", "tomorrow"].contains(day.1.lowercased()) ? 1 : 0, to: now)
        else { return entry }
        var rest = String(value[day.range.upperBound...])
        let pattern = /^(\d{1,2})[ \t]*(?:点(?:(半)|(\d{1,2})分?)?|[:：](\d{2}))(?!\d)[ \t]*/
        if let clock = rest.prefixMatch(of: pattern),
            let hour = Int(clock.1), let minute = Int(clock.2 != nil ? "30" : clock.3 ?? clock.4 ?? "0"),
            (0...23).contains(hour), (0...59).contains(minute),
            let target = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: date),
            calendar.isDate(target, inSameDayAs: date),
            calendar.component(.hour, from: target) == hour, target > now
        {
            rest = String(rest[clock.range.upperBound...])
            entry.reminder = target
        } else if rest.first?.isNumber == true {
            return entry
        }
        guard !rest.isEmpty else { return Self(title: value, project: entry.project) }
        entry.title = rest
        entry.plannedDay = TodoPlannedDay.key(for: date, calendar: calendar)
        return entry
    }
}
