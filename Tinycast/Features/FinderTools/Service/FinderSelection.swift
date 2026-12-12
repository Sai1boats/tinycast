import Foundation

struct FinderSelection: Sendable {
    let files: [URL]
    let folder: URL

    var items: [URL] { files.isEmpty ? [folder] : files }
    var destination: URL {
        if files.count == 1, let first = files.first, first.hasDirectoryPath { return first }
        return folder
    }

    @concurrent
    static func resolve(_ command: FinderCommand) async throws -> Self {
        let files = try command.paths.map { path in
            try Task.checkCancellation()
            return try resolve(path)
        }
        let target = try resolve(command.folder)
        return Self(files: files, folder: target.hasDirectoryPath ? target : target.deletingLastPathComponent())
    }

    private static func resolve(_ path: String) throws -> URL {
        var directory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &directory) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return URL(filePath: path, directoryHint: directory.boolValue ? .isDirectory : .notDirectory)
    }

    @concurrent
    func text(for action: FinderAction, home: String) async throws -> String {
        let limit = 4_194_304
        var used = 0
        var values: [String] = []
        for file in items {
            try Task.checkCancellation()
            let path = file.path(percentEncoded: false)
            switch action {
            case .fullPath: values.append(path)
            case .name: values.append(file.lastPathComponent)
            case .relativePath:
                let base = file.hasDirectoryPath ? file : file.deletingLastPathComponent()
                values.append(FinderPath.relative(path, to: Self.repository(at: base) ?? home))
            case .plainText:
                guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                    throw CocoaError(.fileReadUnsupportedScheme)
                }
                let handle = try FileHandle(forReadingFrom: file)
                defer { try? handle.close() }
                let data = try handle.read(upToCount: limit - used + 1) ?? Data()
                used += data.count
                guard used <= limit, !data.contains(0), let string = String(data: data, encoding: .utf8) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                values.append(string)
            default: throw CocoaError(.fileReadUnknown)
            }
        }
        return values.joined(separator: "\n")
    }

    private static func repository(at folder: URL) -> String? {
        var cursor = folder
        while cursor.pathComponents.count > 1 {
            if FileManager.default.fileExists(atPath: cursor.appending(path: ".git").path(percentEncoded: false)) {
                return cursor.path(percentEncoded: false)
            }
            cursor.deleteLastPathComponent()
        }
        return nil
    }
}
