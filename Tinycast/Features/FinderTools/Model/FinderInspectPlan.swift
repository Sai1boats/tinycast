import Foundation

struct FinderInspectPlan: Sendable {
    enum Mode: Sendable {
        case hashes, duplicates, dates
    }

    struct Stamp: Equatable, Sendable {
        struct Identity: Hashable, Sendable {
            let device: Int32
            let inode: UInt64
        }

        struct Time: Equatable, Sendable {
            let seconds: Int
            let nanoseconds: Int

            var date: Date {
                Date(timeIntervalSince1970: Double(seconds) + Double(nanoseconds) / 1e9)
            }
        }

        let identity: Identity
        let size: Int64
        let created: Time
        let modified: Time
        let changed: Time
        let links: UInt16
    }

    struct File: Identifiable, Sendable {
        let id: URL
        let stamp: Stamp
        var md5 = ""
        var sha256 = ""
    }

    struct Failure: Identifiable, Sendable {
        let id: URL
        let message: String
    }

    struct Group: Identifiable, Sendable {
        let id: String
        let files: [File]
    }

    struct Dates: Sendable {
        let created: Date?
        let modified: Date?
    }

    enum Change: Sendable {
        case trash(File, keeping: File)
        case setDates(File, Dates)

        var url: URL {
            switch self {
            case .trash(let file, _), .setDates(let file, _): file.id
            }
        }
    }

    var files: [File] = []
    var failures: [Failure] = []
    var groups: [Group] = []

    mutating func groupDuplicates() {
        let buckets = Dictionary(grouping: files, by: \.sha256)
        groups = buckets.compactMap { digest, candidates in
            guard !digest.isEmpty, candidates.count > 1 else { return nil }
            return Group(id: digest, files: candidates)
        }.sorted { $0.id < $1.id }
        files = []
    }

    func trashChanges(selected: Set<URL>) -> [Change] {
        var changes: [Change] = []
        for group in groups {
            guard let keeper = group.files.first(where: { !selected.contains($0.id) }) else { continue }
            for file in group.files
            where selected.contains(file.id) && file.stamp.identity != keeper.stamp.identity {
                changes.append(.trash(file, keeping: keeper))
            }
        }
        return changes
    }
}
