import Foundation

@main @MainActor
struct RemoteSyncTest {
    static let early = "2026-05-01T12:00:00.000000Z"
    static let middle = "2026-05-01T12:01:00.000000Z"
    static let late = "2026-05-01T12:02:00.000000Z"

    static func main() async throws {
        try configuration()
        try notes()
        try boards()
        try wire()
        try eventFrames()
        if let path = ProcessInfo.processInfo.environment["TINYCAST_SYNC_TEST_FIXTURE"] {
            let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: URL(filePath: path)))
            try await integration(fixture)
        }
        print("Remote sync checks passed")
    }

    static func check(_ value: Bool, _ label: String, line: Int = #line) throws {
        guard value else {
            throw NSError(
                domain: "remote-sync-test", code: line, userInfo: [NSLocalizedDescriptionKey: label])
        }
    }

    static func config(_ origin: String, pin: String = "") -> RemoteSyncConfig {
        RemoteSyncConfig(
            isEnabled: true, serverURL: origin, deviceName: "Fixture Mac",
            pinnedCertSHA256: pin, syncNotes: true, syncTodos: true)
    }

    static func configuration() throws {
        let sample = config(" HTTPS://101.132.115.46:60002/\n")
        try check(sample.notesPWA?.absoluteString == RemoteSyncConfig.defaultServer, "Notes origin")
        try check(sample.todosPWA?.port == 60002 && sample.origin?.port == 60002, "Todos origin")
        try check(config("http://127.0.0.1:8192").notesPWA?.port == 8192, "custom port")
        for bad in [
            "http://example.org", "http://127.0.0.1.example.org", "ftp://localhost", "https://a/b",
            "https://u:p@example.org", "https://a?q", "https://a#key", "https://a:65536"
        ] {
            try check(config(bad).origin == nil, "invalid origin")
        }
        let digest = String(repeating: "ab", count: 32)
        try check(
            RemoteSyncConfig.fingerprint(Array(repeating: "AB", count: 32).joined(separator: ": \n"))
                == digest, "pin")
        for wrong in ["abc", digest + "a", String(repeating: "g", count: 64)] {
            try check(config("https://example.org", pin: wrong).credentialScope == nil, "reject bad pin")
        }
        try check(config("http://localhost", pin: digest).credentialScope == nil, "no pin over plain HTTP")
    }

    static func local(_ hash: String, pin: Bool = false) -> LocalSyncNote {
        LocalSyncNote(content: "text", sha256: hash, modifiedAt: Date(timeIntervalSince1970: 0), pinned: pin)
    }

    static func summary(
        _ hash: String, pin: Bool = false, deleted: Bool = false, name: String = "A.md"
    ) -> RemoteNoteSummary {
        RemoteNoteSummary(
            filename: name, sha256: hash, updatedAt: middle, pinned: pin, deletedAt: deleted ? late : nil,
            size: 4, preview: "text", tags: [], taskDone: 0, taskTotal: 0, imageCount: 0)
    }

    static func notes() throws {
        let base = NoteSyncBaseline(sha256: "v1", localSHA256: "local1", pinned: false)
        func plan(
            _ note: LocalSyncNote?, _ server: RemoteNoteSummary?, baseline: NoteSyncBaseline? = base
        )
            -> RemoteSyncPlanner.NotePlan?
        {
            RemoteSyncPlanner.notes(
                local: note.map { ["A.md": $0] } ?? [:], remote: server.map { [$0] } ?? [],
                baselines: baseline.map { ["A.md": $0] } ?? [:]
            ).first
        }
        try check(plan(local("a"), nil, baseline: nil)?.action == .push(base: ""), "create only")
        try check(plan(local("b"), summary("v1"))?.action == .push(base: "v1"), "compare and put")
        try check(plan(local("local1"), summary("v2"))?.action == .pull, "remote edit")
        try check(plan(nil, summary("v2"), baseline: nil)?.action == .pull, "new remote")
        try check(plan(local("v3"), summary("v2"))?.action == .conflict, "simultaneous changes")
        try check(plan(nil, summary("v1"))?.action == .deleteRemote, "local delete")
        try check(plan(nil, summary("v2"))?.action == .pull, "remote edit survives local deletion")
        try check(
            plan(local("local1"), summary("v1", deleted: true))?.action == .trashLocal, "remote tombstone")
        try check(
            plan(local("v2"), summary("v1", deleted: true))?.action == .push(base: ""), "edited tombstone")
        try check(plan(local("local1", pin: true), summary("v1"))?.pinned == true, "local pin")
        try check(plan(local("local1"), summary("v1", pin: true))?.pinned == true, "remote pin")
        try check(plan(local("local1"), summary("v1"))?.action == .matched, "mapped image digest")
        let rename = RemoteSyncPlanner.notes(
            local: ["New.md": local("local1")], remote: [summary("v1")], baselines: ["A.md": base])
        try check(rename.map(\.action) == [.push(base: "v1", renameFrom: "A.md")], "revision-checked rename")
        let text = """
            🧭 ![a](assets/one.png) and ![二](<assets/two files.jpg> "caption")
            `![code](assets/code.jpg)` ![escape](assets/../outside.png)
            ```md
            ![fence](assets/fence.jpg)
            ```
            """
        try check(
            NoteAssetLinks.assetPaths(in: text) == ["assets/one.png", "assets/two files.jpg"],
            "Markdown destinations")
        try check(
            NoteAssetLinks.replacingAssetPaths(in: text) { _ in "assets/x.jpg" }.contains(
                "![二](<assets/x.jpg>"),
            "only destinations rewritten")
        for name in ["../oops.md", ".hidden.md", "a/b.md", "x\\y.md", "test.txt"] {
            try check(!RemoteSyncPlanner.validFilename(name), "unsafe filename")
        }
    }

    static func boards() throws {
        let root = LocalTodo(
            id: UUID(), title: "Root", isCompleted: false, project: "A", parentID: nil, reminder: nil)
        let child = LocalTodo(
            id: UUID(), title: "Child", isCompleted: false, project: "A", parentID: root.id, reminder: nil)
        let gone = LocalTodo(
            id: UUID(), title: "Old", isCompleted: false, project: nil, parentID: nil, reminder: nil)
        let other = LocalTodo(
            id: UUID(), title: "Remote", isCompleted: false, project: "B", parentID: nil, reminder: nil)
        let new = LocalTodo(
            id: UUID(), title: "Local", isCompleted: false, project: "C", parentID: nil, reminder: nil)
        var remote = RemoteTodoBoardResponse(
            projects: ["A"], items: [root, child, gone].map { .init($0, updatedAt: early) },
            projectColors: ["A": "#112233"], revision: 1, updatedAt: early,
            updatedBy: "phone", deletedIDs: [])
        var snapshot = RemoteSyncSnapshot()
        snapshot.accept(remote)
        var local = remote.board
        local.projects.append("C")
        local.projectColors?["C"] = "#abcdef"
        local.items.removeLast()
        local.items[0].title = "Mac edit"
        local.items[1].title = "Child edit"
        local.items.append(new)
        snapshot.observe(board: local, at: middle)
        remote.revision += 1
        remote.projects.append("B")
        remote.projectColors["B"] = "#334455"
        remote.items[0].item.title = "Phone edit"
        remote.items[0].item.project = "B"
        remote.items[0].item.isCompleted = true
        remote.items[0].updatedAt = late
        remote.items[1].item.isCompleted = true
        remote.items[1].item.project = "B"
        remote.items.append(.init(other, updatedAt: early))
        let merged = try RemoteSyncPlanner.todos(
            local: local, remote: remote, previous: snapshot, now: late, device: "Mac")
        let board = try TodoBoard(
            projects: merged.projects, items: merged.items.map(\.item), projectColors: merged.projectColors
        )
        .validated()
        try check(board.items.first { $0.id == root.id }?.title == "Phone edit", "newer task wins")
        let sub = board.items.first { $0.id == child.id }
        try check(
            sub?.title == "Child edit" && sub?.project == "B" && sub?.isCompleted == true, "merged subtask")
        try check(
            Set(board.items.map(\.id)) == [root.id, child.id, new.id, other.id],
            "both additions, one deletion")
        try check(merged.deletedIDs == [gone.id] && merged.baseRevision == 2, "revision and tombstone")
        try check(merged.projectColors?.count == 3, "project colors")
        remote.items.removeAll { $0.item.id == root.id || $0.item.id == child.id }
        remote.deletedIDs = [root.id]
        let removed = try RemoteSyncPlanner.todos(
            local: local, remote: remote, previous: snapshot, now: late, device: "Mac")
        try check(
            removed.deletedIDs.contains(child.id) && !removed.items.contains { $0.item.id == child.id },
            "cascade deletion")
    }

    static func wire() throws {
        let json = #"""
            {"projects":["Work"],"projectColors":{"Work":"#abc123"},"revision":12,"updated_by":"PWA","deleted_ids":[],
             "updated_at":"2026-05-01T12:00:00.000001Z","items":[{"id":"EFDE6D55-17C6-4AD3-9601-F742D4025683",
             "title":"Überprüfen","isCompleted":false,"reminder":725846400.125,"updatedAt":"2026-05-01T12:00:00.000001Z",
             "project":"Work","notes":"hello","priority":"high","estimatedPomodoros":2,
             "completedPomodoros":1,"focusedMinutes":25}]}
            """#
        let response = try JSONDecoder().decode(RemoteTodoBoardResponse.self, from: Data(json.utf8))
        let edit = try RemoteSyncPlanner.todos(
            local: TodoBoard(), remote: response, previous: .init(), now: middle, device: "Mac")
        let data = try JSONEncoder().encode(edit)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let item = (object?["items"] as? [[String: Any]])?.first
        try check(
            item?["reminder"] as? Double == 725846400.125
                && item?["updatedAt"] as? String == response.updatedAt, "wire dates")
        try check(
            item?["item"] == nil && object?["base_revision"] as? Int == 12 && object?["revision"] == nil,
            "flat request")
        try check(
            try JSONDecoder().decode(TodoBoard.self, from: data).validated() == response.board,
            "Swift board compatibility")
        var snapshot = RemoteSyncSnapshot()
        snapshot.accept(response)
        try check(
            try JSONDecoder().decode(RemoteSyncSnapshot.self, from: JSONEncoder().encode(snapshot))
                == snapshot,
            "durable snapshot round trip")
    }

    static func eventFrames() throws {
        var parser = RemoteEventParser()
        let stream = "event: ping\r\ndata: {}\r\n\r\n:comment\nevent: todos_changed\ndata: one\ndata: two\n\n"
        let frames = try stream.utf8.compactMap { try parser.consume($0) }
        try check(
            frames.map(\.name) == ["ping", "todos_changed"] && frames.last?.data == "one\ntwo", "SSE framing")
    }

    struct Fixture: Decodable {
        let origin: String
        let token: String
        let leaf: String
        let root: String
    }

    static func integration(_ fixture: Fixture) async throws {
        guard URL(string: fixture.origin)?.host == "127.0.0.1" else { throw URLError(.badURL) }
        for pin in [fixture.leaf, fixture.root] {
            let probe = try RemoteSyncClient(config: config(fixture.origin, pin: pin), token: fixture.token)
            defer { probe.close() }
            try check(try await probe.health().tlsCertSHA256 == fixture.leaf && !pin.isEmpty, "pinned health")
            try check(try await probe.verifyAuth(), "bearer verification")
        }
        for pin in ["", String(repeating: "0", count: 64)] {
            let probe = try RemoteSyncClient(config: config(fixture.origin, pin: pin), token: fixture.token)
            defer { probe.close() }
            let accepted = (try? await probe.health()) != nil
            try check(!accepted, "private certificate rejected without matching trust")
        }
        let client = try RemoteSyncClient(
            config: config(fixture.origin, pin: fixture.root), token: fixture.token)
        defer { client.close() }
        let root = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = NotesRepository(notesDirectory: root) { try FileManager.default.removeItem(at: $0) }
        let store = NotesStore(repository: repository)
        let note = try repository.create(title: UUID().uuidString)
        let name = note.id.rawValue
        var baselines: [String: NoteSyncBaseline] = [:]
        let job = RemoteNotesSync(client: client, store: store, repository: repository, checkSession: {}) {
            baselines[$0] = $1
        }
        let png = Data(
            base64Encoded:
                "iVBORw0KGgoAAAANSUhEUgAAAAMAAAADCAYAAABWKLW/AAAAFElEQVR4nGNkaHD4zwAFTDAGBgcAPvkBxYJoej4AAAAASUVORK5CYII="
        )!
        let files = NotesAssetStore(notesDirectory: root)
        let alias = try await files.importImage(.bitmap(png))
        try repository.save(id: note.id, source: "![icon](\(alias))")
        try await job.run(baselines: baselines)
        var remote = try await client.note(name)
        let canonical = try requirePath(remote.content)
        try check(
            canonical != alias && (try repository.load(note.id)).source.contains(alias),
            "asset mapped on wire")
        try await streamEvent(client, filename: name)
        let saved = try await client.downloadAsset(String(canonical.dropFirst(7)))
        try check(RemoteSyncDigest.hex(saved) == String(canonical.dropFirst(7).prefix(64)), "uploaded bytes")
        try FileManager.default.removeItem(at: files.validatedAssetURL(alias))
        try await job.run(baselines: baselines)
        try check(try repository.load(note.id).source.contains(canonical), "lost local attachment repaired")
        try FileManager.default.removeItem(at: files.validatedAssetURL(canonical))
        try check(await store.start(), "open editor")
        try check(await store.select(note.id), "select fixture note")
        let newer = "phone ![icon](\(canonical))"
        _ = try await client.putNote(name, .init(content: newer, baseSHA256: remote.sha256, pinned: true))
        store.updateSource("unsaved Mac draft")
        try await job.run(baselines: baselines)
        try check(
            store.source == "unsaved Mac draft" && store.saveState == .conflict(diskSource: newer),
            "draft conflict bar")
        try check(try Data(contentsOf: files.validatedAssetURL(canonical)) == saved, "downloaded asset")
        await store.resolveConflictKeepDraft()
        try await job.run(baselines: baselines)
        remote = try await client.note(name)
        try check(remote.content == "unsaved Mac draft" && remote.pinned, "keep draft and pin")
        _ = try await client.putNote(name, .init(content: "phone branch", baseSHA256: remote.sha256))
        try repository.save(id: note.id, source: "disk branch")
        try await job.run(baselines: baselines)
        try check(
            try repository.list().contains { try repository.load($0.id).source == "disk branch" },
            "disk conflict copy")
        try check(try repository.load(note.id).source == "phone branch", "remote branch")
        do {
            _ = try await client.putNote(name, .init(content: "stale", baseSHA256: remote.sha256))
            try check(false, "stale PUT must conflict")
        } catch let conflict as RemoteNoteConflict {
            try check(conflict.serverContent == "phone branch", "409 body")
        }
        try check(await store.select(note.id), "reopen before external removal")
        store.updateSource("draft after file removal")
        try FileManager.default.removeItem(at: repository.fileURL(for: note.id))
        try await job.run(baselines: baselines)
        try check(
            store.source == "draft after file removal" && store.saveState == .conflict(diskSource: "phone branch"),
            "external removal preserves draft and remote revision")
        await store.resolveConflictLoadDisk()
        try check(try await client.note(name).content == store.source, "restored disk revision")
        try await client.deleteNote(name)
        try await job.run(baselines: baselines)
        try check(
            !FileManager.default.fileExists(atPath: repository.fileURL(for: note.id).path), "local Trash")
        let board = try await client.todos()
        let edit = try RemoteSyncPlanner.todos(
            local: board.board, remote: board, previous: .init(), now: middle, device: "Fixture")
        try check(try await client.putTodos(edit).revision == board.revision + 1, "board round trip")
        let timer = try await client.pomodoro()
        try check(try await client.putPomodoro(timer) == timer, "timer round trip")
        try await client.heartbeat(id: "fixture", name: "Test Mac", app: "notes")
        store.stop()
        try await storeIntegration(
            fixture, client: client, directory: root.appending(component: "second-mac"))
        print("Disposable HTTPS server checks passed")
    }

    static func streamEvent(_ client: RemoteSyncClient, filename: String) async throws {
        let (stream, continuation) = AsyncStream<String>.makeStream()
        let listener = Task {
            defer { continuation.finish() }
            try await client.listen { event, _ in continuation.yield(event) }
        }
        defer { listener.cancel() }
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                for await event in stream {
                    if event == "ping" { try await client.pin(filename, pinned: false) }
                    if event == "notes_changed" { return }
                }
                throw URLError(.networkConnectionLost)
            }
            group.addTask {
                try await Task.sleep(for: .seconds(6))
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            try await group.next()
        }
    }

    static func storeIntegration(_ fixture: Fixture, client: RemoteSyncClient, directory: URL) async throws {
        var settings = config(fixture.origin, pin: fixture.root)
        settings.syncNotes = false
        let keychain = RemoteSyncTokenStore(bundleIdentifier: "com.tinycast.tests." + UUID().uuidString)
        let scope = settings.credentialScope!
        try await keychain.save(fixture.token, scope: scope)
        do {
            try check(try await keychain.read(scope: "another-server") == nil, "credential bound to server")
            let notes = NotesStore(
                repository: NotesRepository(notesDirectory: directory.appending(component: "Notes")))
            let repo = TodoRepository(url: directory.appending(component: "todos.json"))
            let item = LocalTodo(
                id: UUID(), title: "From Mac", isCompleted: false, project: nil, parentID: nil, reminder: nil,
                plannedDay: "2030-06-15", sourceNote: "Local note.md")
            try await repo.save(TodoBoard(items: [item]))
            let reminders = Reminders()
            let todos = TodosCoordinator(
                repository: repo, activation: nil, reminders: reminders, requestProjectName: { _ in nil },
                confirmDelete: { _, _ in false })
            let configuration = PomodoroConfiguration(
                focusMinutes: 10, shortBreakMinutes: 2, longBreakMinutes: 7, longBreakEvery: 3)
            let timer = PomodoroStore(
                fileURL: directory.appending(component: "focus.json"), configuration: configuration)
            let sync = RemoteSyncStore(
                config: settings, directory: directory, tokens: keychain, deviceID: UUID().uuidString)
            sync.start(notes: notes, todos: todos, focus: timer)
            do {
                try await wait { sync.status == .synced }
                try check(
                    !FileManager.default.fileExists(atPath: notes.notesDirectory.path),
                    "disabled domain stays idle")
                let verified = try await sync.testConnection()
                try check(
                    verified.verified && sync.hasToken && sync.serverHealth?.app == "notes",
                    "Settings connection")
                let current = try await client.todos()
                let row = current.items.first { $0.item.id == item.id }
                try check(
                    try row.map { try Date($0.updatedAt, strategy: .iso8601) } != nil,
                    "full UTC edit timestamp")
                try check(
                    row?.item.plannedDay == "2030-06-15" && row?.item.reminder == nil && row?.item.sourceNote == nil,
                    "plan syncs independently of reminders and local Notes links")
                var board = current.board
                guard let index = board.items.firstIndex(where: { $0.id == item.id }) else {
                    throw URLError(.badServerResponse)
                }
                board.items[index].title = "From phone"
                board.items[index].reminder = Date(timeIntervalSinceNow: 7200)
                board.items[index].plannedDay = nil
                var base = RemoteSyncSnapshot()
                base.accept(current)
                let stamp = Date.now.addingTimeInterval(1).ISO8601Format(
                    .init(includingFractionalSeconds: true))
                let edit = try RemoteSyncPlanner.todos(
                    local: board, remote: current, previous: base, now: stamp, device: "phone")
                todos.edit(item)
                todos.draft = "still editing"
                _ = try await client.putTodos(edit, includesPlannedDay: true)
                try await wait { sync.status == .failed }
                try check(
                    todos.draft == "still editing" && todos.board.items.contains(item),
                    "preserve inline editor")
                todos.cancelEditing()
                sync.syncNow()
                try await wait { todos.items.contains { $0.title == "From phone" && $0.id == item.id } }
                try check(
                    reminders.items.contains { $0.id == item.id && $0.reminder != nil }, "reconcile reminders"
                )
                try check(
                    todos.board.items.contains { $0.id == item.id && $0.plannedDay == nil && $0.sourceNote == "Local note.md" },
                    "clearing a plan remotely preserves the Mac's private note association")
                try check(try await repo.load() == todos.board, "atomic board apply")
                timer.focusTask(id: item.id, title: "From phone")
                try await wait { sync.snapshot.lastPomodoro?.isRunning == true }
                let running = try await client.pomodoro()
                try check(running.activeTaskID == item.id && running.endsAt != nil, "start shared focus")
                try check(
                    running.configuration == configuration && running.remainingSeconds == 600,
                    "Mac settings define the shared timing configuration")
                var paused = running
                paused.isRunning = false
                paused.endsAt = nil
                paused.remainingSeconds = 300
                paused.startedAt = nil
                paused.elapsedSeconds = 300
                paused.mutationID = UUID()
                _ = try await client.putPomodoro(paused)
                try await wait { !timer.state.isRunning && timer.state.remaining == 300 }
                timer.toggleRunning()
                try await wait { sync.snapshot.lastPomodoro?.isRunning == true }
                let resumed = try await client.pomodoro()
                try check(
                    resumed.elapsedSeconds == 300 && resumed.remainingSeconds == 300 && resumed.configuration == configuration,
                    "Mac resumes the exact remainder supplied by another device")
                todos.draft = "Debounced task"
                todos.submit()
                await todos.pending?.value
                try await wait {
                    sync.snapshot.todoBaseline?.items.contains { $0.title == "Debounced task" } == true
                }
                try check(
                    try await client.todos().items.contains { $0.item.title == "Debounced task" },
                    "local push")
            } catch {
                await sync.finishForTermination()
                timer.stop()
                if let detail = sync.lastError { print("Store status:", detail) }
                throw error
            }
            await sync.finishForTermination()
            await todos.finishForTermination()
            timer.stop()
            let file = directory.appending(
                component: RemoteSyncDigest.hex(Data(fixture.origin.utf8)) + ".json")
            let data = try Data(contentsOf: file)
            let durable = try JSONDecoder().decode(RemoteSyncSnapshot.self, from: data)
            try check(
                durable.todoRevision == sync.snapshot.todoRevision && durable.lastSyncedAt != nil,
                "shutdown checkpoint")
            try check(data.range(of: Data(fixture.token.utf8)) == nil, "credential absent from journal")
        } catch {
            try await keychain.delete()
            throw error
        }
        try await keychain.delete()
        try check(try await keychain.read(scope: scope) == nil, "keychain delete")
    }

    static func wait(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        while !condition() {
            guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
            try await Task.sleep(for: .milliseconds(25))
        }
    }

    @MainActor final class Reminders: TodoReminderScheduling {
        var items: [LocalTodo] = []
        func authorize() async throws {}
        func synchronize(_ items: [LocalTodo]) async throws { self.items = items }
    }

    static func requirePath(_ content: String) throws -> String {
        guard let path = NoteAssetLinks.assetPaths(in: content).first else {
            throw CocoaError(.coderInvalidValue)
        }
        return path
    }
}
