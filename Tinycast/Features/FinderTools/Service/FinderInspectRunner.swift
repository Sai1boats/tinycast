import CryptoKit
import Darwin
import Foundation

enum FinderInspectRunner {
    typealias Plan = FinderInspectPlan

    enum Issue: LocalizedError {
        case changed, notRegular, limit, dates, linked

        var errorDescription: String? {
            switch self {
            case .changed: String(localized: "This file changed after the preview.")
            case .notRegular: String(localized: "Select a regular file.")
            case .limit: String(localized: "Select a smaller folder with at most 20,000 items.")
            case .dates: String(localized: "The file system did not preserve the requested dates.")
            case .linked: String(localized: "Files with multiple hard links are skipped.")
            }
        }
    }

    @concurrent static func scan(_ urls: [URL], mode: Plan.Mode) async throws -> Plan {
        var plan = Plan()
        var visited = Set<URL>()
        var identities = Set<Plan.Stamp.Identity>()
        var directories = Set<Plan.Stamp.Identity>()
        var sizeCounts: [Int64: Int] = [:]

        func inspect(_ url: URL, nested: Bool) throws {
            try Task.checkCancellation()
            guard visited.insert(url).inserted else { return }
            guard visited.count <= 20_000 else { throw Issue.limit }
            do {
                let info = try metadata(url)
                if mode == .duplicates, info.st_mode & S_IFMT == S_IFDIR {
                    guard !nested, directories.insert(identity(info)).inserted else { return }
                    guard try url.resourceValues(forKeys: [.isPackageKey]).isPackage != true else {
                        throw Issue.notRegular
                    }
                    try walk(url) { try inspect($0, nested: true) }
                    return
                }
                if nested, info.st_mode & S_IFMT != S_IFREG { return }
                let stamp = try stamp(info)
                guard mode == .hashes || stamp.links == 1 else { throw Issue.linked }
                guard identities.insert(stamp.identity).inserted else { return }
                plan.files.append(.init(id: url, stamp: stamp))
                sizeCounts[stamp.size, default: 0] += 1
            } catch is CancellationError {
                throw CancellationError()
            } catch Issue.limit {
                throw Issue.limit
            } catch {
                plan.failures.append(.init(id: url, message: error.localizedDescription))
            }
        }

        for url in urls where url.isFileURL {
            try inspect(url.standardizedFileURL, nested: false)
        }
        guard mode != .dates else { return plan }
        let candidates = plan.files
        plan.files = []
        for var file in candidates {
            try Task.checkCancellation()
            if mode == .duplicates, sizeCounts[file.stamp.size] == 1 { continue }
            do {
                try autoreleasepool {
                    let input = try openFile(file)
                    defer { try? input.close() }
                    var md5 = Insecure.MD5()
                    var sha256 = SHA256()
                    while let data = try chunk(input) {
                        if mode == .hashes { md5.update(data: data) }
                        sha256.update(data: data)
                    }
                    try validate(file)
                    if mode == .hashes { file.md5 = hex(md5.finalize()) }
                    file.sha256 = hex(sha256.finalize())
                }
                plan.files.append(file)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                plan.failures.append(.init(id: file.id, message: error.localizedDescription))
            }
        }
        if mode == .duplicates { plan.groupDuplicates() }
        return plan
    }

    private static func walk(_ url: URL, visit: (URL) throws -> Void) throws {
        var failure: Error?
        guard
            let enumerator = FileManager.default.enumerator(
                at: url, includingPropertiesForKeys: [],
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { _, error in
                    failure = error
                    return false
                })
        else { throw CocoaError(.fileReadUnknown) }
        while let item = enumerator.nextObject() as? URL {
            try visit(item)
        }
        if let failure { throw failure }
    }

    @concurrent static func apply(
        _ changes: [Plan.Change],
        trash: @Sendable (URL) throws -> Void = {
            try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
        },
        update: @MainActor @Sendable (URL, String?) -> Void
    ) async {
        for change in changes {
            guard !Task.isCancelled else { return }
            do {
                try autoreleasepool {
                    switch change {
                    case .trash(let file, let keeper):
                        try compare(file, keeper)
                        try Task.checkCancellation()
                        try trash(file.id)
                    case .setDates(let file, let dates):
                        try setDates(file, dates)
                    }
                }
                await update(change.url, nil)
            } catch is CancellationError {
                return
            } catch {
                await update(change.url, error.localizedDescription)
            }
        }
    }

    private static func compare(_ file: Plan.File, _ keeper: Plan.File) throws {
        guard file.stamp.identity != keeper.stamp.identity, file.stamp.links == 1,
            file.stamp.size == keeper.stamp.size, !file.sha256.isEmpty, file.sha256 == keeper.sha256
        else { throw Issue.changed }
        let first = try openFile(file)
        defer { try? first.close() }
        let second = try openFile(keeper)
        defer { try? second.close() }
        while let data = try chunk(first) {
            guard data == (try chunk(second)) else { throw Issue.changed }
        }
        guard try chunk(second) == nil else { throw Issue.changed }
        try validate(keeper)
        try validate(file)
    }

    private static func setDates(_ file: Plan.File, _ dates: Plan.Dates) throws {
        guard file.stamp.links == 1 else { throw Issue.linked }
        let handle = try openFile(file)
        defer { try? handle.close() }
        guard dates.created != nil || dates.modified != nil else { return }
        func target(_ date: Date?, fallback: Plan.Stamp.Time) -> Plan.Stamp.Time {
            guard let date else { return fallback }
            return .init(seconds: Int(date.timeIntervalSince1970.rounded(.down)), nanoseconds: 0)
        }
        let created = target(dates.created, fallback: file.stamp.created)
        let modified = target(dates.modified, fallback: file.stamp.modified)
        // APFS can backdate creation when setting an earlier modification time alone.
        var attributes = attrlist()
        attributes.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        attributes.commonattr = UInt32(ATTR_CMN_CRTIME | ATTR_CMN_MODTIME)
        var times = [created, modified].map { timespec(tv_sec: $0.seconds, tv_nsec: $0.nanoseconds) }
        try validate(file)
        try Task.checkCancellation()
        let result = times.withUnsafeMutableBytes {
            fsetattrlist(handle.fileDescriptor, &attributes, $0.baseAddress, $0.count, 0)
        }
        guard result == 0 else { throw systemError() }
        let actual = try stamp(metadata(file.id))
        guard actual.identity == file.stamp.identity else { throw Issue.changed }
        guard actual.created == created, actual.modified == modified else { throw Issue.dates }
    }

    private static func openFile(_ file: Plan.File) throws -> FileHandle {
        let descriptor = try file.id.withUnsafeFileSystemRepresentation { path in
            guard let path else { throw Issue.notRegular }
            return open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        }
        guard descriptor >= 0 else { throw systemError() }
        var info = stat()
        do {
            guard fstat(descriptor, &info) == 0 else { throw systemError() }
            guard try stamp(info) == file.stamp else { throw Issue.changed }
            return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        } catch {
            close(descriptor)
            throw error
        }
    }

    private static func chunk(_ input: FileHandle) throws -> Data? {
        try Task.checkCancellation()
        return try autoreleasepool { try input.read(upToCount: 512 * 1024) }
    }

    private static func hex(_ digest: some Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func validate(_ file: Plan.File) throws {
        guard try stamp(metadata(file.id)) == file.stamp else { throw Issue.changed }
    }

    private static func metadata(_ url: URL) throws -> stat {
        var info = stat()
        guard url.withUnsafeFileSystemRepresentation({ lstat($0, &info) }) == 0 else { throw systemError() }
        return info
    }

    private static func identity(_ info: stat) -> Plan.Stamp.Identity {
        .init(device: info.st_dev, inode: info.st_ino)
    }

    private static func stamp(_ info: stat) throws -> Plan.Stamp {
        guard info.st_mode & S_IFMT == S_IFREG else { throw Issue.notRegular }
        func time(_ value: timespec) -> Plan.Stamp.Time {
            .init(seconds: value.tv_sec, nanoseconds: value.tv_nsec)
        }
        return .init(
            identity: identity(info), size: info.st_size, created: time(info.st_birthtimespec),
            modified: time(info.st_mtimespec), changed: time(info.st_ctimespec), links: info.st_nlink)
    }

    private static func systemError() -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
    }
}
