import Foundation

struct TodoDeletion {
    private struct RemovedItem {
        var item: LocalTodo
        var index: Int
        var preceding: UUID?
        var following: UUID?
    }

    let itemID: UUID
    let title: String
    private let removed: [RemovedItem]

    init?(itemID: UUID, from board: TodoBoard) {
        guard let item = board.items.first(where: { $0.id == itemID }) else { return nil }
        self.itemID = itemID
        title = item.title
        var following: UUID?
        var entries: [RemovedItem] = []
        for (index, item) in board.items.enumerated().reversed() {
            if item.id == itemID || item.parentID == itemID {
                let preceding = index > 0 ? board.items[index - 1].id : nil
                entries.append(RemovedItem(item: item, index: index, preceding: preceding, following: following))
            } else {
                following = item.id
            }
        }
        removed = entries.reversed()
    }

    var ids: Set<UUID> { Set(removed.map(\.item.id)) }

    func restoring(to board: TodoBoard) -> TodoBoard {
        var next = board
        let stored = Dictionary(uniqueKeysWithValues: board.items.map { ($0.id, $0) })
        var parents = stored
        for entry in removed where entry.item.parentID == nil && stored[entry.item.id] == nil {
            var root = entry.item
            if let project = root.project, !board.projects.contains(project) { root.project = nil }
            parents[root.id] = root
        }
        for entry in removed where stored[entry.item.id] == nil {
            var item = parents[entry.item.id] ?? entry.item
            if let parentID = item.parentID {
                if let parent = parents[parentID], parent.parentID == nil {
                    item.project = parent.project
                    if parent.isCompleted { item.isCompleted = true }
                } else {
                    item.parentID = nil
                    if let project = item.project, !board.projects.contains(project) { item.project = nil }
                }
            }
            let preceding = entry.preceding.flatMap { id in next.items.firstIndex { $0.id == id } }
            let following = entry.following.flatMap { id in next.items.firstIndex { $0.id == id } }
            let index = preceding.map { $0 + 1 } ?? following ?? min(entry.index, next.items.count)
            next.items.insert(item, at: index)
        }
        return next
    }
}
