import CryptoKit
import Foundation

@MainActor
struct RemoteNotesSync {
    let client: RemoteSyncClient
    let store: NotesStore
    let repository: NotesRepository
    let checkSession: () throws -> Void
    let checkpoint: (String, NoteSyncBaseline?) -> Void

    func run(baselines: [String: NoteSyncBaseline]) async throws {
        let pins = store.pinnedIDs
        let notes = try await Self.read(repository, pins: pins, previouslySynced: !baselines.isEmpty)
        let listing = try await client.notes()
        let summaries = Dictionary(
            listing.notes.map { ($0.filename, $0) }, uniquingKeysWith: { first, _ in first })
        let plans = RemoteSyncPlanner.notes(local: notes, remote: listing.notes, baselines: baselines)
        var assets = RemoteSyncAssets(directory: repository.notesDirectory, client: client)
        var failure: Error?
        var reload = false
        let writesFirst =
            plans.filter { $0.action != .deleteRemote } + plans.filter { $0.action == .deleteRemote }
        for plan in writesFirst {
            if plan.action == .deleteRemote, failure != nil { continue }
            try check()
            do {
                guard RemoteSyncPlanner.validFilename(plan.filename) else {
                    throw CocoaError(.fileReadInvalidFileName)
                }
                let source: String
                if case .push(_, let original?) = plan.action {
                    source = original
                } else {
                    source = plan.filename
                }
                try await apply(
                    plan, local: notes[plan.filename], remote: summaries[plan.filename],
                    previous: baselines[source], assets: &assets,
                    reload: &reload)
            } catch {
                try check()
                failure = failure ?? error
            }
        }
        if reload { await store.applyRemoteReload() }
        if let failure { throw failure }
    }

    private func check() throws {
        try Task.checkCancellation()
        try checkSession()
        guard store.notesDirectory == repository.notesDirectory else { throw CancellationError() }
    }

    private func apply(
        _ plan: RemoteSyncPlanner.NotePlan, local: LocalSyncNote?, remote: RemoteNoteSummary?,
        previous: NoteSyncBaseline?, assets: inout RemoteSyncAssets, reload: inout Bool
    ) async throws {
        let name = plan.filename
        let id = NoteID(rawValue: name)
        let editing = store.activeID == id && store.isDirty
        let action = plan.action == .deleteRemote && editing ? .pull : plan.action
        let hadPin = local?.pinned ?? store.pinnedIDs.contains(id)
        var pinned = plan.pinned
        var local = local
        var prepared: RemoteSyncAssets.Markdown?
        switch action {
        case .matched, .push, .conflict:
            if let note = local {
                let markdown = try await assets.prepare(note.content, aliases: previous?.assetPaths ?? [:])
                try check()
                if let repaired = markdown.repaired {
                    try await Self.install(
                        repository, id: id, content: repaired, replacing: note, copy: false)
                    try check()
                    local?.content = repaired
                    local?.sha256 = RemoteSyncDigest.hex(Data(repaired.utf8))
                    if store.activeID == id, store.isDirty {
                        store.surfaceRemoteConflict(remoteSource: repaired)
                    }
                    reload = true
                }
                prepared = markdown
            }
        default: break
        }
        var aliases = prepared?.aliases
        let localSHA: String
        let serverSHA: String
        switch action {
        case .forget:
            store.applySyncedPin(false, to: id, expecting: hadPin)
            checkpoint(name, nil)
            return
        case .deleteRemote:
            let current = try await client.note(name)
            try await Self.expectAbsent(repository.fileURL(for: id))
            try check()
            guard current.sha256 == remote?.sha256, current.pinned == remote?.pinned,
                store.activeID != id || !store.isDirty
            else {
                throw RemoteSyncClient.Failure.changed
            }
            try await client.deleteNote(name)
            try check()
            store.applySyncedPin(false, to: id, expecting: hadPin)
            checkpoint(name, nil)
            return
        case .trashLocal:
            guard let local else { return }
            if store.activeID == id, store.isDirty { return }
            try await Self.trash(repository, id: id, local: local)
            try check()
            if store.activeID == id, store.isDirty {
                try await Self.install(
                    repository, id: id, content: local.content, replacing: nil, copy: false)
            } else {
                store.applySyncedPin(false, to: id, expecting: hadPin)
            }
            checkpoint(name, nil)
            reload = true
            return
        case .matched:
            guard let local, let remote, let wire = prepared?.wire else { return }
            try check()
            if RemoteSyncDigest.hex(Data(wire.utf8)) != remote.sha256 {
                let receipt = try await client.putNote(
                    name,
                    .init(
                        content: wire, baseSHA256: remote.sha256,
                        pinned: pinned == remote.pinned ? nil : pinned))
                serverSHA = receipt.sha256
                pinned = receipt.pinned
            } else {
                if pinned != remote.pinned { try await client.pin(name, pinned: pinned) }
                serverSHA = remote.sha256
            }
            localSHA = local.sha256
        case .push(let base, let renameFrom):
            guard let local, let wire = prepared?.wire else { return }
            try check()
            let pinEdit = !base.isEmpty && local.pinned == previous?.pinned ? nil : pinned
            let receipt = try await client.putNote(
                name, .init(content: wire, baseSHA256: base, pinned: pinEdit, renameFrom: renameFrom))
            pinned = receipt.pinned
            try check()
            if let renameFrom { checkpoint(renameFrom, nil) }
            serverSHA = receipt.sha256
            localSHA = local.sha256
        case .pull, .conflict:
            let doc = try await client.note(name)
            guard doc.filename == name, RemoteSyncDigest.hex(Data(doc.content.utf8)) == doc.sha256 else {
                throw RemoteSyncClient.Failure.response
            }
            try await assets.download(in: doc.content)
            try check()
            if remote?.pinned != doc.pinned { pinned = doc.pinned }
            let copy = action == .conflict
            if copy, let local, let wire = prepared?.wire {
                try check()
                if RemoteSyncDigest.hex(Data(wire.utf8)) == doc.sha256 {
                    if pinned != doc.pinned { try await client.pin(name, pinned: pinned) }
                    try check()
                    store.applySyncedPin(pinned, to: id, expecting: hadPin)
                    checkpoint(
                        name,
                        .init(
                            sha256: doc.sha256, localSHA256: local.sha256, pinned: pinned, assetPaths: aliases
                        ))
                    return
                }
            }
            try await Self.install(repository, id: id, content: doc.content, replacing: local, copy: copy)
            try check()
            if store.activeID == id, store.isDirty { store.surfaceRemoteConflict(remoteSource: doc.content) }
            reload = true
            if pinned != doc.pinned { try await client.pin(name, pinned: pinned) }
            serverSHA = doc.sha256
            aliases = nil
            localSHA = doc.sha256
        }
        try check()
        store.applySyncedPin(pinned, to: id, expecting: hadPin)
        checkpoint(name, .init(sha256: serverSHA, localSHA256: localSHA, pinned: pinned, assetPaths: aliases))
    }

    @concurrent private static func read(
        _ repository: NotesRepository, pins: Set<NoteID>, previouslySynced: Bool
    ) async throws -> [String: LocalSyncNote] {
        if previouslySynced {
            _ = try FileManager.default.attributesOfItem(atPath: repository.notesDirectory.path)
        }
        var result: [String: LocalSyncNote] = [:]
        for summary in try repository.list() {
            try Task.checkCancellation()
            let source = try repository.load(summary.id).source
            result[summary.id.rawValue] = LocalSyncNote(
                content: source, sha256: RemoteSyncDigest.hex(Data(source.utf8)),
                modifiedAt: summary.modifiedAt, pinned: pins.contains(summary.id))
        }
        return result
    }

    @concurrent private static func expectAbsent(_ file: URL) async throws {
        do { _ = try FileManager.default.attributesOfItem(atPath: file.path) } catch CocoaError
            .fileReadNoSuchFile
        { return }
        throw RemoteSyncClient.Failure.changed
    }

    @concurrent private static func trash(
        _ repository: NotesRepository, id: NoteID, local: LocalSyncNote
    ) async throws {
        try Task.checkCancellation()
        try repository.trash(id: id, expectedRevision: Data(SHA256.hash(data: Data(local.content.utf8))))
    }

    @concurrent private static func install(
        _ repository: NotesRepository, id: NoteID, content: String, replacing local: LocalSyncNote?,
        copy: Bool
    ) async throws {
        try Task.checkCancellation()
        if copy, let local {
            let stem = String(id.rawValue.dropLast(3).prefix(40))
            let title = String(localized: "\(stem) (conflict copy)")
            guard try repository.importNotes([.init(title: title, source: local.content)]).count == 1 else {
                throw CocoaError(.fileWriteUnknown)
            }
        }
        let expected = local.map { Data(SHA256.hash(data: Data($0.content.utf8))) }
        try repository.save(id: id, source: content, expectedRevision: expected, createOnly: local == nil)
    }
}
