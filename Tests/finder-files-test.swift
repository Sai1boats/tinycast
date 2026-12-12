import Foundation

@main
@MainActor
struct FinderFilesTests {
    private typealias Service = FinderFileService
    private static let manager = FileManager.default

    static func main() async throws {
        let root = try folder("files-\(UUID())", in: manager.temporaryDirectory)
        defer { try? manager.removeItem(at: root) }
        try await documents(in: root)
        try await transfers(in: root)
        try await folders(in: root)
        try await cancellation(in: root)
        print("Finder documents, exclusive transfer, partial paste, source identity, nesting and cancellation passed")
    }

    private static func documents(in root: URL) async throws {
        let concurrent = try folder("concurrent", in: root)
        async let first = Service.create(.txt, in: concurrent)
        async let second = Service.create(.txt, in: concurrent)
        let pair = try await [first, second]
        precondition(Set(pair).count == 2 && pair.allSatisfy { exists($0) })
        for kind in FinderDocument.allCases {
            let url = try await Service.create(kind, in: root)
            let contents = try Data(contentsOf: url)
            precondition(url.pathExtension == kind.rawValue)
            switch kind {
            case .txt, .md: precondition(contents.isEmpty)
            case .json: _ = try JSONSerialization.jsonObject(with: contents)
            case .docx, .xlsx:
                let paths = try archiveParts(contents)
                let shared = ["[Content_Types].xml", "_rels/.rels"]
                let workbook = ["xl/workbook.xml", "xl/_rels/workbook.xml.rels", "xl/worksheets/sheet1.xml"]
                precondition(paths == shared + (kind == .docx ? ["word/document.xml"] : workbook))
            }
            try Data([1]).write(to: url)
            let another = try await Service.create(kind, in: root)
            let original = try Data(contentsOf: url)
            precondition(another != url && original == Data([1]))
        }
    }

    private static func archiveParts(_ data: Data) throws -> [String] {
        func value(_ position: Int, _ count: Int) -> Int {
            data[position..<(position + count)].reversed().reduce(0) { $0 * 256 + Int($1) }
        }
        var paths = [String]()
        var offset = 0
        while value(offset, 4) == 0x04034B50 {
            let length = value(offset + 18, 4)
            let name = offset + 30
            let body = name + value(offset + 26, 2)
            let xml = data.subdata(in: body..<(body + length))
            precondition(value(offset + 14, 4) == Int(Zlib.crc32(xml)))
            _ = try XMLDocument(data: xml)
            paths.append(String(bytes: data[name..<body], encoding: .utf8) ?? "")
            offset = body + length
        }
        precondition(value(offset, 4) == 0x02014B50)
        precondition(value(data.count - 22, 4) == 0x06054B50)
        precondition(value(data.count - 12, 2) == paths.count)
        precondition(value(data.count - 6, 4) == offset)
        return paths
    }

    private static func transfers(in root: URL) async throws {
        let output = try folder("output", in: root)
        let first = root.appending(component: "first")
        let second = root.appending(component: "second")
        let conflict = output.appending(component: "second")
        try Data([1]).write(to: first)
        try Data([2]).write(to: second)
        try Data([3]).write(to: conflict)
        let items = try await Service.capture([first, second, second])
        precondition(items.count == 2 && exists(first) && exists(second))
        let same = try await Service.transfer(items, to: root, moving: true)
        precondition(same.pending.count == 2)
        let result = try await Service.transfer(items, to: output, moving: true)
        let untouched = try Data(contentsOf: conflict)
        precondition(!exists(first) && exists(second) && untouched == Data([3]))
        precondition(result.pending.map(\.url.path) == [second.resolvingSymlinksInPath().path])
        try manager.removeItem(at: conflict)
        let missing = root.appending(component: "missing")
        try manager.createSymbolicLink(at: conflict, withDestinationURL: missing)
        let blocked = try await Service.transfer(result.pending, to: output, moving: true)
        precondition(blocked.pending.count == 1 && exists(second) && !exists(missing))
        try manager.removeItem(at: conflict)
        let retry = try await Service.transfer(result.pending, to: output, moving: true)
        precondition(retry.pending.isEmpty && !exists(second) && exists(conflict))

        let stale = try await Service.capture([conflict])
        try manager.moveItem(at: conflict, to: first)
        try Data([4]).write(to: conflict)
        let changed = try await Service.transfer(stale, to: root, moving: true)
        precondition(changed.pending.count == 1 && exists(conflict) && !exists(second))
    }

    private static func folders(in root: URL) async throws {
        let source = try folder("source", in: root)
        let child = try folder("child", in: source)
        let target = try folder("target", in: root)
        let link = root.appending(component: "link")
        try manager.createSymbolicLink(at: link, withDestinationURL: child)
        do {
            _ = try await Service.capture([child, source])
            preconditionFailure("Overlapping sources accepted")
        } catch Service.Issue.nested {}
        let links = try await Service.capture([link])
        let copied = try await Service.transfer(links, to: target, moving: false)
        let copiedLink = target.appending(component: "link")
        let linkPath = try manager.destinationOfSymbolicLink(atPath: copiedLink.path)
        precondition(copied.pending.isEmpty && !linkPath.isEmpty)
        try manager.removeItem(at: copiedLink)
        let moved = try await Service.transfer(links, to: target, moving: true)
        precondition(moved.pending.isEmpty && exists(child) && exists(copiedLink))
        let items = try await Service.capture([source])
        for moving in [true, false] {
            for nested in [source, child, copiedLink] {
                let result = try await Service.transfer(items, to: nested, moving: moving)
                precondition(result.pending.count == 1 && exists(source))
            }
        }
        let copy = try await Service.transfer(items, to: target, moving: false)
        precondition(copy.pending.isEmpty && exists(child) && exists(target.appending(path: "source/child")))
        let collision = try await Service.transfer(items, to: target, moving: false)
        precondition(collision.pending.count == 1)
        let move = try await Service.transfer(items, to: try folder("move", in: root), moving: true)
        precondition(move.pending.isEmpty && !exists(source))
    }

    private static func cancellation(in root: URL) async throws {
        let output = try folder("cancel", in: root)
        let source = root.appending(component: "cancelled")
        try Data([1]).write(to: source)
        let items = try await Service.capture([source])
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await Service.transfer(items, to: output, moving: true)
        }
        do {
            _ = try await task.value
            preconditionFailure("Cancelled transfer completed")
        } catch is CancellationError {
            precondition(exists(source))
        }
    }

    private static func folder(_ name: String, in parent: URL) throws -> URL {
        let url = parent.appending(component: name, directoryHint: .isDirectory)
        try manager.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    private static func exists(_ url: URL) -> Bool {
        manager.fileExists(atPath: url.path)
    }
}
