import CryptoKit
import Foundation

struct BackupNotes {
    let source: NotesAssetStore
    let destination: NotesAssetStore
    private var replacements: [String: String] = [:]
    private var copies: [Data: String] = [:]
    private(set) var missing = 0

    init(from source: URL, to destination: URL) {
        self.source = NotesAssetStore(notesDirectory: source)
        self.destination = NotesAssetStore(notesDirectory: destination)
    }

    mutating func export() throws -> Int {
        let directory = source.notesDirectory
        let files: [URL]
        do {
            files = try FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                options: .skipsHiddenFiles)
        } catch CocoaError.fileReadNoSuchFile {
            return 0
        }
        var count = 0
        for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
        where file.pathExtension.lowercased() == "md" && BackupBundle.isSafeName(file.lastPathComponent) {
            try Task.checkCancellation()
            let flags = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard flags.isRegularFile == true, flags.isSymbolicLink != true else { continue }
            let output = destination.notesDirectory.appendingPathComponent(file.lastPathComponent)
            try FileManager.default.copyItem(at: file, to: output)
            let original = try String(contentsOf: output, encoding: .utf8)
            let updated = try transfer(original)
            if updated != original { try updated.write(to: output, atomically: true, encoding: .utf8) }
            count += 1
        }
        return count
    }

    @concurrent
    static func restore(from bundle: BackupBundle, to directory: URL) async throws
        -> (notes: [NotesRepository.Incoming], missing: Int)
    {
        var attachments = BackupNotes(from: bundle.notesDirectory, to: directory)
        let notes = try bundle.documents(in: bundle.notesDirectory, extension: "md").map { document in
            try Task.checkCancellation()
            return NotesRepository.Incoming(
                title: (document.name as NSString).deletingPathExtension,
                source: try attachments.transfer(document.contents), originalName: document.name)
        }
        return (notes, attachments.missing)
    }

    private mutating func transfer(_ markdown: String) throws -> String {
        for path in NoteAssetLinks.assetPaths(in: markdown).sorted() where replacements[path] == nil {
            try Task.checkCancellation()
            guard let data = try? readImage(path) else {
                missing += 1
                replacements[path] = missingPath(for: path)
                continue
            }
            let digest = Data(SHA256.hash(data: data))
            if let copy = copies[digest] {
                replacements[path] = copy
            } else {
                let copy = try install(data, path: path, digest: digest)
                copies[digest] = copy
                replacements[path] = copy
            }
        }
        return NoteAssetLinks.replacingAssetPaths(in: markdown) { replacements[$0] ?? $0 }
    }

    private func readImage(_ path: String) throws -> Data {
        let file = try source.validatedAssetURL(path)
        guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        try NotesAssetStore.validateImage(data)
        return data
    }

    // An unrelated local image must never appear in place of an unavailable attachment.
    private func missingPath(for path: String) -> String {
        guard let file = try? destination.validatedAssetURL(path),
            FileManager.default.fileExists(atPath: file.path)
        else { return path }
        return "assets/missing-\(UUID()).\(file.pathExtension)"
    }

    private func install(_ data: Data, path: String, digest: Data) throws -> String {
        var candidate = path
        while true {
            try Task.checkCancellation()
            let url = try destination.validatedAssetURL(candidate)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            do {
                try NoteFileAccess.writeNewFileAtomically(data, to: url)
                return candidate
            } catch CocoaError.fileWriteFileExists {
                if try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true,
                    try Data(contentsOf: url, options: .mappedIfSafe) == data
                {
                    return candidate
                }
                let name = candidate == path ? digest.map { String(format: "%02x", $0) }.joined() : UUID().uuidString
                candidate = "assets/\(name).\(url.pathExtension)"
                if candidate == path { candidate = "assets/\(UUID()).\(url.pathExtension)" }
            }
        }
    }
}
