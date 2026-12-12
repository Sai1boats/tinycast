import Foundation

struct WorkflowRepository: Sendable {
    struct Snapshot: Sendable {
        let library: WorkflowLibrary
        fileprivate let data: Data?
    }

    let url: URL

    @concurrent
    func load() async throws -> Snapshot {
        guard let data = try read() else { return Snapshot(library: WorkflowLibrary(), data: nil) }
        return Snapshot(library: try WorkflowLibrary.decode(data), data: data)
    }

    @concurrent
    func write(_ library: WorkflowLibrary, replacing previous: Snapshot) async throws -> Snapshot {
        let data = try library.encode()
        let current = try read()
        if let current { _ = try WorkflowLibrary.decode(current) }
        guard previous.data == current else { throw WorkflowFailure.changedLibrary }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Task.checkCancellation()
        try data.write(to: url, options: .atomic)
        return Snapshot(library: library, data: data)
    }

    private func read() throws -> Data? {
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let data = try handle.read(upToCount: WorkflowLibrary.maximumBytes + 1) ?? Data()
            guard data.count <= WorkflowLibrary.maximumBytes else { throw WorkflowFailure.invalidLibrary }
            return data
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return nil
        }
    }
}
