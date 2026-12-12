import Foundation

enum FinderBridge {
    static var container: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "FinderGroup") as? String,
            group.prefix(while: { $0 != "." }).count == 10
        else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }

    static func readMenu(in folder: URL) throws -> [FinderMenuItem] {
        let data = try Data(contentsOf: folder.appending(path: "Menu.json"))
        return try JSONDecoder().decode([FinderMenuItem].self, from: data)
    }

    static func publish(_ menu: [FinderMenuItem], in folder: URL) throws {
        try JSONEncoder().encode(menu).write(to: folder.appending(path: "Menu.json"), options: .atomic)
    }

    static func send(_ command: FinderCommand, in folder: URL) throws -> URL {
        let id = UUID()
        let data = try JSONEncoder().encode(command)
        guard data.count <= 4_194_304 else { throw CocoaError(.fileReadTooLarge) }
        try data.write(to: request(id, in: folder), options: .atomic)
        return URL(string: "tinycast://finder/" + id.uuidString)!
    }

    static func take(_ url: URL, in folder: URL) throws -> FinderCommand {
        guard url.scheme == "tinycast", url.host() == "finder", url.pathComponents.count == 2,
            let id = UUID(uuidString: url.lastPathComponent)
        else { throw CocoaError(.fileReadInvalidFileName) }
        let source = request(id, in: folder)
        let claimed = folder.appending(path: UUID().uuidString + ".claimed")
        try FileManager.default.moveItem(at: source, to: claimed)
        defer { try? FileManager.default.removeItem(at: claimed) }
        let data = try Data(contentsOf: claimed)
        guard data.count <= 4_194_304 else { throw CocoaError(.fileReadTooLarge) }
        return try JSONDecoder().decode(FinderCommand.self, from: data)
    }

    static func clearExpired(in folder: URL, now: Date) {
        let files = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles)
        for file in files ?? [] where ["request", "claimed"].contains(file.pathExtension) {
            guard UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil,
                let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                now.timeIntervalSince(date) > 60
            else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }

    private static func request(_ id: UUID, in folder: URL) -> URL {
        folder.appending(path: id.uuidString + ".request")
    }
}

extension FinderBridge {
    @concurrent
    static func update(_ menu: [FinderMenuItem]) async throws {
        guard let folder = container else { return }
        try Task.checkCancellation()
        try publish(menu, in: folder)
        clearExpired(in: folder, now: Date())
    }

    @concurrent
    static func receive(_ link: URL) async throws -> FinderCommand {
        guard let folder = container else { throw CocoaError(.fileReadNoPermission) }
        return try take(link, in: folder)
    }
}
