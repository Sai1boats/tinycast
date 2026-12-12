import Darwin
import Foundation

enum FileBatchRunner {
    @concurrent static func preview(
        urls: [URL], options: FileBatchOptions, calendar: Calendar
    ) async throws -> FileBatchPlan {
        let sources = Array(Set(urls.filter(\.isFileURL).map(\.standardizedFileURL))).sorted {
            let order = $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent)
            return order == .orderedSame
                ? $0.path(percentEncoded: false) < $1.path(percentEncoded: false)
                : order == .orderedAscending
        }
        let width = max(2, String(sources.count).count)
        var entries: [FileBatchPlan.Entry] = []
        var stamps: [URL: FileBatchFileStamp] = [:]
        var reserved = Set<String>()
        for (index, source) in sources.enumerated() {
            try Task.checkCancellation()
            var destination: URL?
            do {
                let sourceStamp = try stamp(source)
                if options.operation == .images { try FileBatchImageCodec.validate(source) }
                let proposed = try FileBatchNaming.destination(
                    for: source, date: sourceStamp.modified.date, number: index + 1, width: width,
                    options: options, calendar: calendar)
                destination = proposed
                try validateDestination(proposed)
                let path = proposed.path(percentEncoded: false)
                    .folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
                    .precomposedStringWithCanonicalMapping
                guard reserved.insert(path).inserted else { throw FileBatchIssue.destinationExists }
                stamps[source] = sourceStamp
                entries.append(.init(source: source, destination: proposed, issue: nil))
            } catch {
                entries.append(.init(source: source, destination: destination, issue: issue(for: error)))
            }
        }
        return FileBatchPlan(entries: entries, options: options, sources: stamps)
    }

    @concurrent static func run(
        _ plan: FileBatchPlan, update: @MainActor @Sendable (FileBatchResult) -> Void
    ) async {
        for entry in plan.entries {
            guard !Task.isCancelled else { return }
            guard entry.canRun, let destination = entry.destination, let expected = plan.sources[entry.source]
            else {
                continue
            }
            let outcome: FileBatchResult.Outcome
            do {
                try perform(
                    source: entry.source, destination: destination, stamp: expected, options: plan.options)
                outcome = .completed
            } catch is CancellationError {
                return
            } catch {
                outcome = .failed(issue(for: error))
            }
            await update(FileBatchResult(entry: entry, outcome: outcome))
        }
    }

    private static func perform(
        source: URL, destination: URL, stamp expected: FileBatchFileStamp, options: FileBatchOptions
    ) throws {
        let parentURL = source.deletingLastPathComponent()
        let parent = try openFolder(parentURL)
        defer { close(parent) }
        let name = source.lastPathComponent
        guard (try? stamp(name, relativeTo: parent)) == expected else { throw FileBatchIssue.sourceChanged }
        try validateDestination(destination)
        let output = destination.lastPathComponent
        switch options.operation {
        case .rename:
            try moveExclusively(name, from: parent, to: output, in: parent)
        case .images:
            try FileBatchImageCodec.encode(source, in: parentURL, options: options) { temp in
                let temporary = try openFolder(temp.deletingLastPathComponent())
                defer { close(temporary) }
                guard (try? stamp(name, relativeTo: parent)) == expected else {
                    throw FileBatchIssue.sourceChanged
                }
                try moveExclusively(temp.lastPathComponent, from: temporary, to: output, in: parent)
            }
        case .organize:
            let group = destination.deletingLastPathComponent().lastPathComponent
            let created = mkdirat(parent, group, S_IRWXU | S_IRWXG | S_IRWXO) == 0
            if !created, errno != EEXIST { throw posixIssue(errno) }
            do {
                let folder = try group.withCString { try openFolder($0, relativeTo: parent) }
                defer { close(folder) }
                try moveExclusively(name, from: parent, to: output, in: folder)
            } catch {
                if created { _ = unlinkat(parent, group, AT_REMOVEDIR) }
                throw error
            }
        }
    }

    private static func stamp(_ url: URL) throws -> FileBatchFileStamp {
        try url.withUnsafeFileSystemRepresentation { path in
            guard let path else { throw FileBatchIssue.invalidName }
            var value = stat()
            guard lstat(path, &value) == 0 else { throw posixIssue(errno) }
            return try stamp(value)
        }
    }

    private static func stamp(_ name: String, relativeTo folder: Int32) throws -> FileBatchFileStamp {
        var value = stat()
        guard fstatat(folder, name, &value, AT_SYMLINK_NOFOLLOW) == 0 else { throw posixIssue(errno) }
        return try stamp(value)
    }

    private static func stamp(_ value: stat) throws -> FileBatchFileStamp {
        guard value.st_mode & S_IFMT == S_IFREG else { throw FileBatchIssue.notRegularFile }
        return FileBatchFileStamp(
            device: value.st_dev, inode: value.st_ino, size: value.st_size,
            modified: .init(seconds: value.st_mtimespec.tv_sec, nanoseconds: value.st_mtimespec.tv_nsec),
            changed: .init(seconds: value.st_ctimespec.tv_sec, nanoseconds: value.st_ctimespec.tv_nsec))
    }

    private static func validateDestination(_ url: URL) throws {
        var value = stat()
        let parent = url.deletingLastPathComponent()
        if parent.withUnsafeFileSystemRepresentation({ lstat($0, &value) }) == 0 {
            guard value.st_mode & S_IFMT == S_IFDIR else { throw FileBatchIssue.invalidFolder }
        } else if errno != ENOENT {
            throw posixIssue(errno)
        }
        if url.withUnsafeFileSystemRepresentation({ lstat($0, &value) }) == 0 {
            throw FileBatchIssue.destinationExists
        }
        guard errno == ENOENT else { throw posixIssue(errno) }
    }

    private static func moveExclusively(
        _ name: String, from source: Int32, to output: String, in destination: Int32
    ) throws {
        try Task.checkCancellation()
        guard renameatx_np(source, name, destination, output, UInt32(RENAME_EXCL)) == 0 else {
            let code = errno
            throw code == EEXIST ? FileBatchIssue.destinationExists : posixIssue(code)
        }
    }

    private static func openFolder(_ url: URL) throws -> Int32 {
        try url.withUnsafeFileSystemRepresentation { path in
            guard let path else { throw FileBatchIssue.invalidName }
            return try openFolder(path, relativeTo: AT_FDCWD)
        }
    }

    private static func openFolder(_ path: UnsafePointer<CChar>, relativeTo folder: Int32) throws -> Int32 {
        let descriptor = openat(folder, path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw posixIssue(errno) }
        return descriptor
    }

    private static func posixIssue(_ code: Int32) -> FileBatchIssue {
        let error = NSError(domain: NSPOSIXErrorDomain, code: Int(code))
        return .filesystem(error.localizedDescription)
    }

    private static func issue(for error: Error) -> FileBatchIssue {
        (error as? FileBatchIssue) ?? .filesystem(error.localizedDescription)
    }
}
