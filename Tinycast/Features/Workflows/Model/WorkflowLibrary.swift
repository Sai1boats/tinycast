import Foundation

struct WorkflowLibrary: Codable, Equatable, Sendable {
    static let maximumBytes = 1_048_576
    var version = 1
    var workflows: [Workflow] = []

    func saving(_ draft: Workflow) throws -> Self {
        let workflow = try draft.validated()
        let duplicate = workflows.contains {
            $0.id != workflow.id && Self.nameKey($0.name) == Self.nameKey(workflow.name)
        }
        guard !duplicate else { throw WorkflowFailure.duplicateName }
        var library = self
        if let index = library.workflows.firstIndex(where: { $0.id == workflow.id }) {
            library.workflows[index] = workflow
        } else {
            library.workflows.append(workflow)
        }
        return library
    }

    func removing(_ id: UUID) -> Self {
        var library = self
        library.workflows.removeAll { $0.id == id }
        return library
    }

    func encode() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        guard data.count <= Self.maximumBytes else { throw WorkflowFailure.libraryTooLarge }
        return data
    }

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= maximumBytes,
            let library = try? JSONDecoder().decode(Self.self, from: data),
            library.version == 1,
            Set(library.workflows.map(\.id)).count == library.workflows.count
        else { throw WorkflowFailure.invalidLibrary }
        var checked = Self()
        var names: Set<String> = []
        for workflow in library.workflows {
            guard let valid = try? workflow.validated(), names.insert(nameKey(valid.name)).inserted else {
                throw WorkflowFailure.invalidLibrary
            }
            checked.workflows.append(valid)
        }
        return checked
    }

    static func nameKey(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}
