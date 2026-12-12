import Foundation

struct FileBatchOptions: Equatable, Sendable {
    enum Operation: String, CaseIterable, Sendable {
        case rename, images, organize
    }

    enum ImageFormat: String, CaseIterable, Sendable {
        case jpeg, heic, png

        var filenameExtension: String { self == .jpeg ? "jpg" : rawValue }
    }

    enum Grouping: String, CaseIterable, Sendable {
        case fileType, modificationMonth
    }

    var operation = Operation.rename
    var find = ""
    var replacement = ""
    var prefix = ""
    var suffix = ""
    var numberFiles = false
    var imageFormat = ImageFormat.jpeg
    var imageQuality = 0.75
    var imageMaxDimension = 0
    var grouping = Grouping.fileType
}

enum FileBatchIssue: Error, Equatable, Sendable {
    case notRegularFile
    case unchanged
    case invalidName
    case destinationExists
    case invalidFolder
    case unsupportedImage
    case sourceChanged
    case encodingFailed
    case filesystem(String)
}

struct FileBatchPlan: Sendable {
    struct Entry: Identifiable, Sendable {
        var id: URL { source }
        let source: URL
        let destination: URL?
        let issue: FileBatchIssue?

        var canRun: Bool { destination != nil && issue == nil }
    }

    let entries: [Entry]
    let options: FileBatchOptions
    let sources: [URL: FileBatchFileStamp]

    var hasWork: Bool { entries.contains(where: \.canRun) }
}

struct FileBatchFileStamp: Equatable, Sendable {
    let device: Int32
    let inode: UInt64
    let size: Int64
    let modified: Timestamp
    let changed: Timestamp

    struct Timestamp: Equatable, Sendable {
        let seconds: Int
        let nanoseconds: Int

        var date: Date {
            Date(timeIntervalSince1970: Double(seconds) + Double(nanoseconds) / 1_000_000_000)
        }
    }
}

struct FileBatchResult: Identifiable, Sendable {
    var id: URL { entry.id }
    let entry: FileBatchPlan.Entry
    let outcome: Outcome

    enum Outcome: Sendable {
        case completed
        case failed(FileBatchIssue)
    }
}

enum FileBatchNaming {
    static func destination(
        for source: URL, date: Date, number: Int, width: Int, options: FileBatchOptions, calendar: Calendar
    ) throws -> URL {
        let parent = source.deletingLastPathComponent()
        let name = source.lastPathComponent
        let ext = source.pathExtension
        let stem = source.deletingPathExtension().lastPathComponent
        switch options.operation {
        case .rename:
            let replaced =
                options.find.isEmpty
                ? stem
                : stem.replacingOccurrences(of: options.find, with: options.replacement, options: .literal)
            let sequence = options.numberFiles ? "-" + String(format: "%0*d", width, number) : ""
            let newStem = options.prefix + replaced + options.suffix + sequence
            guard isValidComponent(newStem) else { throw FileBatchIssue.invalidName }
            let newName = ext.isEmpty ? newStem : newStem + "." + ext
            guard isValidComponent(newName) else { throw FileBatchIssue.invalidName }
            guard newName != name else { throw FileBatchIssue.unchanged }
            return parent.appending(component: newName, directoryHint: .notDirectory)
        case .images:
            let outputExtension = options.imageFormat.filenameExtension
            let isSameFormat =
                ext.lowercased() == outputExtension
                || (options.imageFormat == .jpeg && ext.lowercased() == "jpeg")
            let newName = stem + (isSameFormat ? "-converted" : "") + "." + outputExtension
            guard isValidComponent(newName) else { throw FileBatchIssue.invalidName }
            return parent.appending(component: newName, directoryHint: .notDirectory)
        case .organize:
            let group =
                switch options.grouping {
                case .fileType:
                    isValidComponent(ext) ? ext.lowercased() : "No Extension"
                case .modificationMonth:
                    String(
                        format: "%04d-%02d", calendar.component(.year, from: date),
                        calendar.component(.month, from: date))
                }
            guard isValidComponent(group) else { throw FileBatchIssue.invalidName }
            return parent.appending(component: group, directoryHint: .isDirectory)
                .appending(component: name, directoryHint: .notDirectory)
        }
    }

    private static func isValidComponent(_ name: String) -> Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && name != "." && name != ".." && !name.contains("/") && !name.contains(":")
            && !name.utf8.contains(0) && name.utf8.count <= 255
    }
}
