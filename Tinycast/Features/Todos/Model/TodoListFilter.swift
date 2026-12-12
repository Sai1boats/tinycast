import Foundation

struct TodoListPresentation {
    let active: [LocalTodo]
    let completed: [LocalTodo]
    let children: [UUID: [LocalTodo]]
    let matchingParents: Set<UUID>
    let openCounts: [TodoViewScope: Int]

    var rootCount: Int { active.count + completed.count }
}

enum TodoListFilter {
    static func presentation(
        in items: [LocalTodo], scope: TodoViewScope, query: String,
        sort: TodoSortOrder, now: Date, calendar: Calendar
    ) -> TodoListPresentation {
        let today = TodoPlannedDay.key(for: now, calendar: calendar)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        let children = Dictionary(grouping: items.compactMap { item in item.parentID.map { ($0, item) } }, by: \.0)
            .mapValues { entries in entries.map(\.1) }
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var matches: [LocalTodo] = []
        var matchingParents: Set<UUID> = []
        var reminderDates: [UUID: Date] = [:]
        var openCounts: [TodoViewScope: Int] = [:]

        for root in items where root.parentID == nil {
            let group = children[root.id, default: []]
            let matchingScope = root.project.map(TodoViewScope.project) ?? .inbox
            let todayMatches = isToday(root, day: today, before: tomorrow)
                || group.contains { isToday($0, day: today, before: tomorrow) }
            let scheduledMatches = isScheduled(root) || group.contains(where: isScheduled)
            if !root.isCompleted {
                openCounts[.all, default: 0] += 1
                openCounts[matchingScope, default: 0] += 1
                if todayMatches { openCounts[.today, default: 0] += 1 }
                if scheduledMatches { openCounts[.scheduled, default: 0] += 1 }
            }

            let childInScope: Bool
            switch scope {
            case .today:
                guard todayMatches else { continue }
                childInScope = group.contains { isToday($0, day: today, before: tomorrow) }
            case .scheduled:
                guard scheduledMatches else { continue }
                childInScope = group.contains(where: isScheduled)
            case .all, .inbox, .project:
                guard scope == .all || scope == matchingScope else { continue }
                childInScope = false
            }

            let childMatches = !query.isEmpty && group.contains { matchesQuery($0, query: query) }
            guard query.isEmpty || childMatches || matchesQuery(root, query: query) else { continue }
            if childInScope || childMatches { matchingParents.insert(root.id) }
            matches.append(root)
            if sort == .reminder {
                reminderDates[root.id] = ([root.reminder].compactMap { $0 } + group.compactMap(\.reminder)).min()
            }
        }

        switch sort {
        case .manual: break
        case .reminder:
            matches.sort { (reminderDates[$0.id] ?? .distantFuture) < (reminderDates[$1.id] ?? .distantFuture) }
        case .priority:
            matches.sort { $0.effectivePriority.sortRank < $1.effectivePriority.sortRank }
        }

        return TodoListPresentation(
            active: matches.filter { !$0.isCompleted }, completed: matches.filter(\.isCompleted),
            children: children, matchingParents: matchingParents, openCounts: openCounts)
    }

    static func isOverdueReminder(_ item: LocalTodo, now: Date) -> Bool {
        guard !item.isCompleted, let reminder = item.reminder else { return false }
        return reminder < now
    }

    static func isToday(_ item: LocalTodo, day: String, before tomorrow: Date) -> Bool {
        item.plannedDay.map { $0 <= day } == true || item.reminder.map { $0 < tomorrow } == true
    }

    private static func isScheduled(_ item: LocalTodo) -> Bool {
        item.plannedDay != nil || item.reminder != nil
    }

    private static func matchesQuery(_ item: LocalTodo, query: String) -> Bool {
        item.title.localizedStandardContains(query) || item.notes?.localizedStandardContains(query) == true
    }
}
