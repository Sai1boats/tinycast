import Foundation

struct TodoRepository: Sendable {
    let url: URL
    private var draftURL: URL { url.deletingPathExtension().appendingPathExtension("drafts.json") }

    @concurrent func load() async throws -> TodoBoard {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return TodoBoard()
        }
        let decoder = JSONDecoder()
        if let legacy = try? decoder.decode([LocalTodo].self, from: data) {
            return try TodoBoard(items: legacy).validated()
        }
        return try decoder.decode(TodoBoard.self, from: data).validated()
    }

    @concurrent func save(_ board: TodoBoard) async throws {
        let data = try JSONEncoder().encode(board.validated())
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Task.checkCancellation()
        try data.write(to: url, options: .atomic)
    }

    @concurrent func loadDrafts() async throws -> [UUID: TodoTextDraft] {
        do {
            return try JSONDecoder().decode([UUID: TodoTextDraft].self, from: Data(contentsOf: draftURL))
        } catch CocoaError.fileReadNoSuchFile {
            return [:]
        }
    }

    @concurrent func saveDrafts(_ drafts: [UUID: TodoTextDraft]) async throws {
        if drafts.isEmpty {
            do { try FileManager.default.removeItem(at: draftURL) } catch CocoaError.fileNoSuchFile {}
        } else {
            try FileManager.default.createDirectory(at: draftURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(drafts).write(to: draftURL, options: .atomic)
        }
    }
}
