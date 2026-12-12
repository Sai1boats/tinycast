import Foundation

enum TodoPriority: String, Codable, CaseIterable, Sendable, Equatable {
    case none, low, medium, high

    var sortRank: Int {
        switch self {
        case .high: 0
        case .medium: 1
        case .low: 2
        case .none: 3
        }
    }

    var next: TodoPriority {
        switch self {
        case .none: .low
        case .low: .medium
        case .medium: .high
        case .high: .none
        }
    }
}

enum TodoViewScope: Equatable, Hashable, Sendable {
    case inbox
    case today
    case scheduled
    case all
    case project(String)

    var projectName: String? {
        if case .project(let name) = self { return name }
        return nil
    }
}

enum TodoSortOrder: String, CaseIterable, Sendable {
    case manual, reminder, priority
}

enum TodoReminderPreset: CaseIterable, Sendable {
    case in30Minutes
    case tonight
    case tomorrowMorning
    case nextMonday

    func date(from now: Date, calendar: Calendar) -> Date {
        switch self {
        case .in30Minutes:
            return now.addingTimeInterval(30 * 60)
        case .tonight:
            let candidate = calendar.date(
                bySettingHour: 18, minute: 0, second: 0, of: now) ?? now
            if candidate > now { return candidate }
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
            return calendar.date(bySettingHour: 18, minute: 0, second: 0, of: tomorrow) ?? candidate
        case .tomorrowMorning:
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
            return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        case .nextMonday:
            let start = calendar.startOfDay(for: now)
            let weekday = calendar.component(.weekday, from: start)
            // Weekday 2 is Monday in Gregorian; jump 1..7 days forward to the next Monday.
            let delta = ((9 - weekday) % 7) == 0 ? 7 : (9 - weekday) % 7
            let monday = calendar.date(byAdding: .day, value: delta, to: start) ?? start
            return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: monday) ?? monday
        }
    }
}

enum TodoPlannedDay {
    static func key(for date: Date, calendar: Calendar) -> String {
        let parts = gregorian(in: calendar).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func date(for key: String, calendar: Calendar) -> Date? {
        guard key.utf8.count == 10 else { return nil }
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, parts[0] > 0 else { return nil }
        let date = gregorian(in: calendar).date(from: DateComponents(
            year: parts[0], month: parts[1], day: parts[2], hour: 12
        ))
        return date.flatMap { Self.key(for: $0, calendar: calendar) == key ? $0 : nil }
    }

    static func isValid(_ key: String) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return date(for: key, calendar: calendar) != nil
    }

    private static func gregorian(in calendar: Calendar) -> Calendar {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return gregorian
    }
}

enum TodoProjectPalette {
    static let hexes = ["#38BDF8", "#A78BFA", "#34D399", "#FBBF24", "#FB7185", "#60A5FA"]

    static func hex(for name: String, stored: [String: String]?) -> String {
        if let saved = stored?[name], !saved.isEmpty { return saved }
        let sum = name.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
        return hexes[abs(sum) % hexes.count]
    }
}

struct LocalTodo: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var title: String
    var isCompleted: Bool
    var project: String?
    var parentID: UUID?
    var reminder: Date?
    var plannedDay: String?
    var sourceNote: String?
    var notes: String?
    var priority: TodoPriority?
    var estimatedPomodoros: Int?
    var completedPomodoros: Int?
    var focusedMinutes: Int?

    init(
        id: UUID,
        title: String,
        isCompleted: Bool,
        project: String?,
        parentID: UUID?,
        reminder: Date?,
        plannedDay: String? = nil,
        sourceNote: String? = nil,
        notes: String? = nil,
        priority: TodoPriority? = nil,
        estimatedPomodoros: Int? = nil,
        completedPomodoros: Int? = nil,
        focusedMinutes: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.isCompleted = isCompleted
        self.project = project
        self.parentID = parentID
        self.reminder = reminder
        self.plannedDay = plannedDay
        self.sourceNote = sourceNote
        self.notes = notes
        self.priority = priority
        self.estimatedPomodoros = estimatedPomodoros
        self.completedPomodoros = completedPomodoros
        self.focusedMinutes = focusedMinutes
    }

    var effectivePriority: TodoPriority { priority ?? .none }
    var effectiveEstimatedPomodoros: Int { max(0, estimatedPomodoros ?? 0) }
    var effectiveCompletedPomodoros: Int { max(0, completedPomodoros ?? 0) }
    var effectiveFocusedMinutes: Int { max(0, focusedMinutes ?? 0) }

    static func noteFilename(_ value: String?) -> String? {
        guard let value, !value.isEmpty, value != ".", value != "..",
            !value.contains("/"), !value.contains("\\"), !value.contains("\0")
        else { return nil }
        return value
    }
}

struct TodoBoard: Codable, Equatable, Sendable {
    var projects: [String] = []
    var items: [LocalTodo] = []
    var projectColors: [String: String]?

    init(
        projects: [String] = [],
        items: [LocalTodo] = [],
        projectColors: [String: String]? = nil
    ) {
        self.projects = projects
        self.items = items
        self.projectColors = projectColors
    }

    func validated() throws -> Self {
        let ids = Set(items.map(\.id))
        let roots = Dictionary(grouping: items.filter { $0.parentID == nil }, by: \.id)
        let names = Set(projects)
        guard names.count == projects.count, ids.count == items.count,
            projects.allSatisfy({ !$0.isEmpty }),
            items.allSatisfy({ item in
                guard !item.title.isEmpty, item.project.map(names.contains) ?? true,
                    item.plannedDay.map(TodoPlannedDay.isValid) ?? true,
                    item.sourceNote == LocalTodo.noteFilename(item.sourceNote)
                else { return false }
                guard let parentID = item.parentID else { return true }
                guard let parent = roots[parentID]?.first else { return false }
                return parent.project == item.project && (!parent.isCompleted || item.isCompleted)
            })
        else { throw CocoaError(.fileReadCorruptFile) }
        return self
    }

    mutating func mergeBackup(_ incoming: Self) -> Int {
        let existingIDs = Set(items.map(\.id))
        let existingProjects = Set(projects)
        let newProjects = incoming.projects.filter { !existingProjects.contains($0) }
        projects.append(contentsOf: newProjects)
        for name in newProjects {
            if let color = incoming.projectColors?[name] {
                var colors = projectColors ?? [:]
                colors[name] = color
                projectColors = colors
            }
        }
        let added = incoming.items.filter { !existingIDs.contains($0.id) }
        let roots = Dictionary(uniqueKeysWithValues: (items + added)
            .filter { $0.parentID == nil }.map { ($0.id, $0) })
        for var item in added {
            if let parentID = item.parentID {
                if let parent = roots[parentID] {
                    item.project = parent.project
                    if parent.isCompleted { item.isCompleted = true }
                } else {
                    item.parentID = nil
                }
            }
            items.append(item)
        }
        return added.count
    }
}
