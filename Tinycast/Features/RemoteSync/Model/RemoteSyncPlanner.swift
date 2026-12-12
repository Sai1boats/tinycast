import Foundation

struct LocalSyncNote: Sendable {
    var content: String
    var sha256: String
    var modifiedAt: Date
    var pinned: Bool
}

enum RemoteSyncPlanner {
    enum NoteAction: Equatable, Sendable {
        case push(base: String, renameFrom: String? = nil)
        case pull, conflict, trashLocal, deleteRemote, matched, forget
    }

    struct NotePlan: Equatable, Sendable {
        let filename: String
        var action: NoteAction
        let pinned: Bool
    }

    static func notes(
        local: [String: LocalSyncNote], remote: [RemoteNoteSummary], baselines: [String: NoteSyncBaseline]
    ) -> [NotePlan] {
        let summaries = Dictionary(remote.map { ($0.filename, $0) }, uniquingKeysWith: { first, _ in first })
        let names = Set(local.keys).union(summaries.keys).union(baselines.keys)
        var plans = names.sorted().map { name in
            let note = local[name]
            let summary = summaries[name]
            let baseline = baselines[name]
            let live = summary?.deletedAt == nil ? summary : nil
            let pin: Bool
            if let note, let live {
                pin =
                    baseline.map { note.pinned != $0.pinned ? note.pinned : live.pinned }
                    ?? (note.pinned || live.pinned)
            } else {
                pin = note?.pinned ?? live?.pinned ?? false
            }
            let action: NoteAction
            switch (note, live) {
            case (nil, nil): action = .forget
            case (let note?, nil):
                if summary?.deletedAt != nil, let baseline,
                    note.sha256 == baseline.localSHA256, note.pinned == baseline.pinned
                {
                    action = .trashLocal
                } else {
                    action = .push(base: "")
                }
            case (nil, let live?):
                action =
                    baseline?.sha256 == live.sha256 && baseline?.pinned == live.pinned ? .deleteRemote : .pull
            case (let note?, let live?):
                if note.sha256 == live.sha256 {
                    action = .matched
                } else if let baseline {
                    let localEdit = note.sha256 != baseline.localSHA256
                    let remoteEdit = live.sha256 != baseline.sha256
                    switch (localEdit, remoteEdit) {
                    case (false, false): action = .matched
                    case (true, false): action = .push(base: baseline.sha256)
                    case (false, true): action = .pull
                    case (true, true): action = .conflict
                    }
                } else {
                    action = .conflict
                }
            }
            return NotePlan(filename: name, action: action, pinned: pin)
        }
        let deleted = plans.filter { $0.action == .deleteRemote }
        let removed = Dictionary(grouping: deleted) { baselines[$0.filename]?.localSHA256 }
        let byName = Dictionary(grouping: deleted) { folded($0.filename) }
        let additions = plans.indices.filter { plans[$0].action == .push(base: "") }
        let created = Dictionary(grouping: additions) { local[plans[$0].filename]?.sha256 }
        var renamed = Set<String>()
        for index in additions {
            let target = plans[index].filename
            let digest = local[target]?.sha256
            let candidates = byName[folded(target)] ?? (created[digest]?.count == 1 ? removed[digest] : nil)
            guard let candidates, candidates.count == 1, let source = candidates.first?.filename,
                let baseline = baselines[source], renamed.insert(source).inserted
            else { continue }
            plans[index].action = .push(base: baseline.sha256, renameFrom: source)
        }
        return plans.filter { !renamed.contains($0.filename) }
    }

    private static func folded(_ filename: String) -> String {
        filename.folding(
            options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    static func validFilename(_ name: String) -> Bool {
        name.hasSuffix(".md") && !name.hasPrefix(".")
            && !name.dropLast(3).trimmingCharacters(in: .whitespaces).isEmpty
            && !name.contains("/") && !name.contains("\\") && name.utf8.count <= 255
            && !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
    }
}
