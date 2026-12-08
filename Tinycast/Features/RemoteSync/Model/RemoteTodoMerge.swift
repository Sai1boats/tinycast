import Foundation

extension RemoteSyncSnapshot {
    mutating func observe(board: TodoBoard, at stamp: String) {
        defer { observedBoard = board }
        guard let previous = observedBoard ?? todoBaseline, previous != board else { return }
        let old = Dictionary(uniqueKeysWithValues: previous.items.map { ($0.id, $0) })
        let ids = Set(board.items.map(\.id))
        for item in board.items where old[item.id] != item {
            todoItemTimestamps[item.id] = stamp
            todoDeletedIDs[item.id] = nil
        }
        for id in old.keys where !ids.contains(id) { todoDeletedIDs[id] = stamp }
    }

    mutating func accept(_ remote: RemoteTodoBoardResponse) {
        todoRevision = remote.revision
        todoBaseline = remote.board
        observedBoard = remote.board
        todoItemTimestamps = Dictionary(uniqueKeysWithValues: remote.items.map { ($0.item.id, $0.updatedAt) })
        for id in remote.deletedIDs where todoDeletedIDs[id] == nil { todoDeletedIDs[id] = remote.updatedAt }
    }
}

extension RemoteSyncPlanner {
    static func todos(
        local: TodoBoard, remote: RemoteTodoBoardResponse, previous: RemoteSyncSnapshot, now: String,
        device: String
    ) throws -> RemoteTodoBoardPutRequest {
        _ = try local.validated()
        _ = try remote.board.validated()
        var snapshot = previous
        snapshot.observe(board: local, at: now)
        var deleted = Set(remote.deletedIDs).union(snapshot.todoDeletedIDs.keys)
        let serverItems = Dictionary(uniqueKeysWithValues: remote.items.map { ($0.item.id, $0) })
        var winners = serverItems
        for item in local.items {
            let other = serverItems[item.id]
            if other?.item == item { continue }
            let stamp = snapshot.todoItemTimestamps[item.id]
            if other != nil, stamp == nil { continue }
            let candidate = RemoteTodoItem(item, updatedAt: stamp ?? now)
            if let other, try !prefers(candidate, over: other) { continue }
            winners[item.id] = candidate
        }
        let children = Dictionary(grouping: winners.values, by: \.item.parentID)
        var ancestors = Array(deleted)
        while let id = ancestors.popLast() {
            for child in children[id] ?? [] where deleted.insert(child.item.id).inserted {
                ancestors.append(child.item.id)
            }
        }
        let roots = winners.filter { $0.value.item.parentID == nil }
        for (id, row) in winners {
            guard let parent = row.item.parentID else { continue }
            guard let root = roots[parent] else {
                winners[id]?.item.parentID = nil
                continue
            }
            winners[id]?.item.project = root.item.project
            if root.item.isCompleted { winners[id]?.item.isCompleted = true }
        }
        let baseline = previous.todoBaseline
        let useLocalOrder = local.items.map(\.id) != baseline?.items.map(\.id) && baseline != nil
        let localIDs = local.items.map(\.id)
        let serverIDs = remote.items.map(\.item.id)
        let order = orderedUnion(useLocalOrder ? localIDs : serverIDs, useLocalOrder ? serverIDs : localIDs)
        let items = order.filter { !deleted.contains($0) }.compactMap { winners[$0] }

        let projects: [String]
        if let baseline, local.projects == baseline.projects {
            projects = remote.projects
        } else if let baseline, remote.projects == baseline.projects {
            projects = local.projects
        } else {
            projects = orderedUnion(remote.projects, local.projects)
        }
        let names = orderedUnion(projects, items.compactMap(\.item.project))
        var colors = remote.projectColors
        for (name, color) in local.projectColors ?? [:] {
            let old = baseline?.projectColors?[name]
            guard color != old || colors[name] == nil else { continue }
            if let server = colors[name], server != old {
                colors[name] = max(color, server)
            } else {
                colors[name] = color
            }
        }
        colors = colors.filter { names.contains($0.key) }
        _ = try TodoBoard(projects: names, items: items.map(\.item), projectColors: colors).validated()
        return RemoteTodoBoardPutRequest(
            projects: names, items: items, projectColors: colors, baseRevision: remote.revision,
            updatedBy: device, deletedIDs: deleted.sorted { $0.uuidString < $1.uuidString })
    }

    private static func orderedUnion<T: Hashable>(_ first: [T], _ second: [T]) -> [T] {
        var seen = Set<T>()
        return (first + second).filter { seen.insert($0).inserted }
    }

    private static func prefers(_ left: RemoteTodoItem, over right: RemoteTodoItem) throws -> Bool {
        let lhs = try Date(left.updatedAt, strategy: .iso8601)
        let rhs = try Date(right.updatedAt, strategy: .iso8601)
        if lhs != rhs { return lhs > rhs }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(right.item).lexicographicallyPrecedes(encoder.encode(left.item))
    }
}
