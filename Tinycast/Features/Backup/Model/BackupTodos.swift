import Foundation

extension BackupBundle {
    // Keep fractional reminder times intact when a board travels between Macs.
    func writeTodos(_ board: TodoBoard) throws {
        try write(JSONEncoder().encode(board.validated()), to: todosURL)
    }

    @concurrent
    func readTodos(noteNames: [String: String]? = nil) async throws -> TodoBoard {
        var board = try JSONDecoder().decode(TodoBoard.self, from: Data(contentsOf: todosURL)).validated()
        if let noteNames {
            for index in board.items.indices {
                guard let source = board.items[index].sourceNote else { continue }
                board.items[index].sourceNote = noteNames[source]
            }
        }
        return board
    }
}
