import Foundation
import ImageIO
import UniformTypeIdentifiers

struct RemoteSyncAssets {
    let files: NotesAssetStore
    let client: RemoteSyncClient
    private var confirmed = Set<String>()

    init(directory: URL, client: RemoteSyncClient) {
        files = NotesAssetStore(notesDirectory: directory)
        self.client = client
    }

    struct Markdown {
        let wire: String
        let repaired: String?
        let aliases: [String: String]
    }

    mutating func prepare(_ markdown: String, aliases: [String: String]) async throws -> Markdown {
        var repairs: [String: String] = [:]
        var paths: [String: String] = [:]
        for path in RemoteSyncPlanner.assetPaths(in: markdown).sorted() {
            try Task.checkCancellation()
            if let asset = try await read(path) {
                if !confirmed.contains(asset.path), try await !client.hasAsset(asset.name) {
                    let receipt = try await client.uploadAsset(asset.data, filename: asset.name)
                    guard receipt.path == asset.path, receipt.sha256 == asset.digest,
                        receipt.size == asset.data.count
                    else { throw RemoteSyncClient.Failure.response }
                }
                confirmed.insert(asset.path)
                if asset.path != path { paths[path] = asset.path }
            } else if let canonical = aliases[path] {
                try await fetch(canonical)
                repairs[path] = canonical
            } else {
                try await fetch(path)
            }
        }
        let wire = RemoteSyncPlanner.replacingAssetPaths(in: markdown) { paths[$0] ?? repairs[$0] ?? $0 }
        let repaired =
            repairs.isEmpty ? nil : RemoteSyncPlanner.replacingAssetPaths(in: markdown) { repairs[$0] ?? $0 }
        return Markdown(wire: wire, repaired: repaired, aliases: paths)
    }

    func download(in markdown: String) async throws {
        for path in RemoteSyncPlanner.assetPaths(in: markdown).sorted() { try await fetch(path) }
    }

    private func fetch(_ path: String) async throws {
        guard let match = path.wholeMatch(of: #/assets/([0-9a-f]{64})\.(png|jpg|jpeg|gif|webp)/#) else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        let digest = String(match.1)
        if let existing = try await read(path) {
            guard existing.digest == digest else { throw CocoaError(.fileReadCorruptFile) }
            return
        }
        let data = try await client.downloadAsset(String(path.dropFirst("assets/".count)))
        try await install(data, path: path, digest: digest)
    }

    private struct Asset {
        let data: Data
        let digest: String
        let ext: String
        var name: String { digest + "." + ext }
        var path: String { "assets/" + name }
    }

    @concurrent private func read(_ path: String) async throws -> Asset? {
        let url = try files.validatedAssetURL(path)
        let bytes: Data
        do { bytes = try Data(contentsOf: url, options: .mappedIfSafe) } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
        let ext = url.pathExtension.lowercased()
        if ext == "heic" {
            let png = NSMutableData()
            guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                let writer = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil)
            else { throw CocoaError(.fileReadCorruptFile) }
            CGImageDestinationAddImageFromSource(writer, source, 0, nil)
            guard CGImageDestinationFinalize(writer) else { throw CocoaError(.fileWriteUnknown) }
            return Asset(data: png as Data, digest: RemoteSyncDigest.hex(png as Data), ext: "png")
        }
        return Asset(data: bytes, digest: RemoteSyncDigest.hex(bytes), ext: ext == "jpeg" ? "jpg" : ext)
    }

    @concurrent private func install(_ bytes: Data, path: String, digest: String) async throws {
        try Task.checkCancellation()
        guard RemoteSyncDigest.hex(bytes) == digest else { throw CocoaError(.fileReadCorruptFile) }
        let url = try files.validatedAssetURL(path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        do { try NoteFileAccess.writeNewFileAtomically(bytes, to: url) } catch CocoaError.fileWriteFileExists
        {
            guard try Data(contentsOf: files.validatedAssetURL(path)) == bytes else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
    }
}
