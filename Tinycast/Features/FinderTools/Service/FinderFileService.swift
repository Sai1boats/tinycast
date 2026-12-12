import Darwin
import Foundation

enum FinderFileService {
    enum Issue: LocalizedError {
        case changed, nested, crossVolume, conflict, invalid

        var errorDescription: String? {
            switch self {
            case .changed: String(localized: "The selected file or folder has changed")
            case .nested: String(localized: "A folder cannot go inside itself")
            case .crossVolume: String(localized: "Use Copy to transfer between volumes")
            case .conflict: String(localized: "A file or folder with this name already exists")
            case .invalid: String(localized: "Invalid file or folder")
            }
        }
    }

    struct Item: Sendable {
        let url: URL
        fileprivate let identity: Identity
    }

    fileprivate struct Identity: Hashable, Sendable {
        let device: dev_t
        let inode: ino_t
        let birthSeconds: Int
        let birthNanoseconds: Int
        let isDirectory: Bool

        init(_ url: URL) throws {
            var info = stat()
            guard url.isFileURL, !url.path.contains("\0") else { throw Issue.invalid }
            guard lstat(url.path, &info) == 0 else { throw posixError(errno) }
            try self.init(info)
        }

        init(_ info: stat) throws {
            let type = info.st_mode & S_IFMT
            guard type == S_IFDIR || type == S_IFREG || type == S_IFLNK else { throw Issue.invalid }
            device = info.st_dev
            inode = info.st_ino
            birthSeconds = info.st_birthtimespec.tv_sec
            birthNanoseconds = info.st_birthtimespec.tv_nsec
            isDirectory = type == S_IFDIR
        }
    }

    struct Result: Sendable {
        var pending: [Item] = []
        var failure: String?
    }

    @concurrent static func create(_ kind: FinderDocument, in folder: URL) async throws -> URL {
        try Task.checkCancellation()
        let target = try directory(folder)
        let stem = String(localized: "Untitled")
        let data = kind.contents
        return try staged(in: target) { temporary in
            try data.write(to: temporary, options: .withoutOverwriting)
            for index in 1...10_000 {
                try Task.checkCancellation()
                let name = index == 1 ? stem : "\(stem) \(index)"
                let destination = target.url.appending(component: "\(name).\(kind.rawValue)", directoryHint: .notDirectory)
                do {
                    try publish(temporary, at: destination, in: target)
                    return destination
                } catch Issue.conflict {
                    continue
                }
            }
            throw Issue.conflict
        }
    }

    @concurrent static func capture(_ urls: [URL]) async throws -> [Item] {
        var paths = Set<String>()
        var items = [Item]()
        for url in urls {
            try Task.checkCancellation()
            let name = url.lastPathComponent
            guard url.isFileURL, !["", "/", ".", ".."].contains(name) else { throw Issue.invalid }
            let parent = url.deletingLastPathComponent().resolvingSymlinksInPath()
            let source = parent.appending(component: name, directoryHint: .notDirectory)
            guard paths.insert(source.path).inserted else { continue }
            items.append(Item(url: source, identity: try Identity(source)))
        }
        guard !items.isEmpty else { throw Issue.invalid }
        let directories = Set(items.filter(\.identity.isDirectory).map(\.identity))
        if items.count > 1, !directories.isEmpty {
            var checked = Set<URL>()
            for item in items {
                try Task.checkCancellation()
                let parent = item.url.deletingLastPathComponent()
                if checked.insert(parent).inserted { try rejectAncestors(directories, of: parent) }
            }
        }
        return items
    }

    @concurrent static func transfer(_ items: [Item], to folder: URL, moving: Bool) async throws -> Result {
        try Task.checkCancellation()
        let target = try directory(folder)
        var result = Result()
        for item in items {
            do {
                try Task.checkCancellation()
                try transfer(item, to: target, moving: moving)
            } catch {
                result.pending.append(item)
                if result.failure == nil, !(error is CancellationError) {
                    result.failure = error.localizedDescription
                }
            }
        }
        return result
    }

    private static func transfer(_ item: Item, to target: Item, moving: Bool) throws {
        let destination = target.url.appending(component: item.url.lastPathComponent, directoryHint: .notDirectory)
        try validate(item)
        try validate(target)
        if item.identity.isDirectory {
            try rejectAncestors([item.identity], of: target.url)
        }
        var existing = stat()
        guard lstat(destination.path, &existing) != 0 else { throw Issue.conflict }
        guard errno == ENOENT else { throw posixError(errno) }
        if moving {
            try publish(item.url, at: destination, in: target, expected: item.identity)
        } else {
            try staged(in: target) { temporary in
                try Task.checkCancellation()
                try FileManager.default.copyItem(at: item.url, to: temporary)
                try validate(item)
                try publish(temporary, at: destination, in: target)
            }
        }
    }

    private static func rejectAncestors(_ directories: Set<Identity>, of folder: URL) throws {
        var ancestor = folder
        while true {
            try Task.checkCancellation()
            if try directories.contains(Identity(ancestor)) { throw Issue.nested }
            if ancestor.path == "/" { break }
            ancestor.deleteLastPathComponent()
        }
    }

    private static func directory(_ url: URL) throws -> Item {
        guard url.isFileURL else { throw Issue.invalid }
        let resolved = url.resolvingSymlinksInPath()
        let identity = try Identity(resolved)
        guard identity.isDirectory else { throw Issue.invalid }
        return Item(url: resolved, identity: identity)
    }

    private static func validate(_ item: Item) throws {
        guard try Identity(item.url) == item.identity else { throw Issue.changed }
    }

    private static func staged<Value>(in target: Item, perform: (URL) throws -> Value) throws -> Value {
        let folder = target.url.appending(component: ".tinycast-\(UUID())", directoryHint: .isDirectory)
        guard mkdir(folder.path, S_IRWXU) == 0 else { throw posixError(errno) }
        let staging = Item(url: folder, identity: try Identity(folder))
        defer {
            if (try? Identity(folder)) == staging.identity { try? FileManager.default.removeItem(at: folder) }
        }
        try validate(target)
        return try perform(folder.appending(component: "content", directoryHint: .notDirectory))
    }

    private static func openDirectory(_ url: URL) throws -> Int32 {
        let descriptor = open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw posixError(errno) }
        return descriptor
    }

    private static func publish(_ source: URL, at destination: URL, in target: Item, expected: Identity? = nil) throws {
        let parent = try openDirectory(source.deletingLastPathComponent())
        defer { close(parent) }
        let output = try openDirectory(target.url)
        defer { close(output) }
        var info = stat()
        guard fstat(output, &info) == 0, try Identity(info) == target.identity else { throw Issue.changed }
        let name = source.lastPathComponent
        if let expected {
            guard fstatat(parent, name, &info, AT_SYMLINK_NOFOLLOW) == 0, try Identity(info) == expected else {
                throw Issue.changed
            }
        }
        try Task.checkCancellation()
        guard renameatx_np(parent, name, output, destination.lastPathComponent, UInt32(RENAME_EXCL)) == 0 else {
            switch errno {
            case EEXIST, ENOTEMPTY: throw Issue.conflict
            case EXDEV: throw Issue.crossVolume
            default: throw posixError(errno)
            }
        }
    }

    private static func posixError(_ code: Int32) -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(code))
    }
}
