import Foundation

struct TodoTextDraft: Codable, Equatable, Sendable {
    var title: String?
    var notes: String?

    var isEmpty: Bool { title == nil && notes == nil }

    var saveable: Self {
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        return Self(title: trimmed?.isEmpty == true ? nil : title, notes: notes)
    }

    func applying(to item: inout LocalTodo) {
        if let title { item.title = title.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let notes { item.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : notes }
    }
}
