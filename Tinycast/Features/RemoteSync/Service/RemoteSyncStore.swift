import Foundation
import Observation

@MainActor @Observable
final class RemoteSyncStore: RemoteSyncReporting {
    private(set) var status = RemoteSyncStatus.disabled
    private(set) var isSyncing = false
    private(set) var lastSyncedAt: Date?
    private(set) var lastError: String?
    private(set) var serverHealth: RemoteHealthResponse?
    private(set) var hasToken = false
    private(set) var config: RemoteSyncConfig
    var isEnabled: Bool { config.isEnabled }
    var statusDetail: String {
        if status == .syncing { return status.title }
        if let lastError { return lastError }
        if let lastSyncedAt { return String(localized: "Last synced \(lastSyncedAt.formatted())") }
        return status.title
    }

    private let directory: URL
    private let tokens: RemoteSyncTokenStore
    let deviceID: String
    @ObservationIgnored private(set) var notes: NotesStore?
    @ObservationIgnored private(set) var todos: TodosCoordinator?
    @ObservationIgnored private(set) var focus: PomodoroStore?
    @ObservationIgnored private var client: RemoteSyncClient?
    @ObservationIgnored private var probe: RemoteSyncClient?
    @ObservationIgnored private var setup: Task<Void, Never>?
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var events: Task<Void, Never>?
    @ObservationIgnored private var periodic: Task<Void, Never>?
    @ObservationIgnored private var debounce: Task<Void, Never>?
    @ObservationIgnored private var write: Task<Void, Error>?
    @ObservationIgnored private var snapshotURL: URL?
    @ObservationIgnored var snapshot = RemoteSyncSnapshot()
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var queued = false
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var pendingBoard: (TodoBoard, String)?
    @ObservationIgnored private var pendingFocus: RemotePomodoroState?
    @ObservationIgnored private var stopping = false

    init(config: RemoteSyncConfig, directory: URL, tokens: RemoteSyncTokenStore, deviceID: String) {
        self.config = config
        self.directory = directory
        self.tokens = tokens
        self.deviceID = deviceID
    }

    func start(notes: NotesStore, todos: TodosCoordinator, focus: PomodoroStore) {
        self.notes = notes
        self.todos = todos
        self.focus = focus
        notes.onDidMutate = { [weak self] in self?.notifyLocalNotesChanged() }
        todos.remoteSync = self
        todos.onDidPersistBoard = { [weak self] board in self?.notifyLocalTodosChanged(board) }
        focus.onSessionChanged = { [weak self] in self?.notifyLocalFocusChanged() }
        configure(config, restart: true)
    }

    func configure(_ updated: RemoteSyncConfig, restart: Bool = false) {
        guard !stopping, restart || updated != config else { return }
        cancel()
        config = updated
        enableSharedDeadlineRequests(updated.isEnabled && updated.syncTodos)
        lastError = nil
        serverHealth = nil
        lastSyncedAt = nil
        hasToken = false
        loaded = false
        pendingBoard = nil
        pendingFocus = nil
        snapshot = RemoteSyncSnapshot()
        snapshotURL = nil
        status = updated.isEnabled ? .setup : .disabled
        guard let scope = updated.credentialScope, let origin = updated.origin else {
            if isEnabled { lastError = RemoteSyncClient.Failure.configuration.localizedDescription }
            return
        }
        let identity = generation
        setup = Task { [weak self] in
            guard let self else { return }
            do {
                let token = try await tokens.read(scope: scope)
                try check(identity)
                hasToken = token != nil
                guard updated.isEnabled else { return }
                guard let token else {
                    enableSharedDeadlineRequests(false)
                    lastError = RemoteSyncClient.Failure.token.localizedDescription
                    return
                }
                let connection = try RemoteSyncClient(config: updated, token: token)
                client = connection
                let key = RemoteSyncDigest.hex(Data(origin.absoluteString.utf8))
                snapshotURL = directory.appending(component: key + ".json")
                status = .ready
                syncNow()
                events = Task { [weak self] in await self?.listen(connection, generation: identity) }
                periodic = Task { [weak self] in
                    while !Task.isCancelled {
                        do { try await Task.sleep(for: .seconds(60)) } catch { return }
                        self?.syncNow()
                    }
                }
            } catch {
                if !Task.isCancelled, identity == generation { report(error) }
            }
        }
    }

    func storedToken() async throws -> String {
        let identity = generation
        guard let scope = config.credentialScope else { return "" }
        let token = try await tokens.read(scope: scope)
        try check(identity)
        return token ?? ""
    }

    func saveToken(_ value: String, for scope: String) async throws {
        guard config.credentialScope == scope else { throw CancellationError() }
        let token = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if token.isEmpty {
            try await tokens.delete()
        } else {
            try await tokens.save(token, scope: scope)
        }
        guard !stopping, config.credentialScope == scope else { throw CancellationError() }
        configure(config, restart: true)
    }

    func testConnection() async throws -> (health: RemoteHealthResponse, verified: Bool) {
        let token = try await storedToken()
        let connection = try RemoteSyncClient(config: config, token: token)
        probe?.close()
        probe = connection
        let identity = generation
        defer { connection.close() }
        let health = try await connection.health()
        try check(identity)
        serverHealth = health
        guard !token.isEmpty else { throw RemoteSyncClient.Failure.token }
        let verified = try await connection.verifyAuth()
        try check(identity)
        return (health, verified)
    }

    func notifyLocalNotesChanged() {
        if config.syncNotes { schedule() }
    }

    func notifyLocalTodosChanged(_ changed: TodoBoard? = nil) {
        guard client != nil, config.syncTodos, let board = changed ?? todos?.board, todos?.loaded == true else { return }
        let stamp = Date.now.ISO8601Format(.init(includingFractionalSeconds: true))
        if loaded {
            snapshot.observe(board: boardForSync(board), at: stamp)
            saveSnapshot()
        } else {
            pendingBoard = (board, stamp)
        }
        schedule()
    }

    func notifyLocalFocusChanged() {
        guard client != nil, config.syncTodos, let focus else { return }
        var value = focus.syncState
        value.revision = snapshot.lastPomodoro?.revision
        value.mutationID = UUID()
        if loaded {
            snapshot.pendingPomodoro = value
            saveSnapshot()
        } else {
            pendingFocus = value
        }
        schedule()
    }

    func enableSharedDeadlineRequests(_ enabled: Bool) {
        if enabled {
            focus?.onSharedDeadline = { [weak self] in self?.syncNow() }
        } else {
            focus?.onSharedDeadline = nil
            focus?.useLocalCalendar()
        }
    }

    private func schedule() {
        guard client != nil, !stopping else { return }
        debounce?.cancel()
        debounce = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
            self?.syncNow()
        }
    }

    func syncNow() {
        guard !stopping else { return }
        guard let client else {
            if isEnabled, status == .failed { configure(config, restart: true) }
            return
        }
        if worker != nil { queued = true; return }
        let identity = generation
        isSyncing = true
        status = .syncing
        worker = Task { [weak self] in
            guard let self else { return }
            defer {
                if identity == generation {
                    worker = nil
                    isSyncing = false
                    if queued { queued = false; syncNow() }
                }
            }
            do {
                try await run(client, identity: identity)
                try check(identity)
                lastError = nil
                status = .synced
            } catch {
                guard !Task.isCancelled, identity == generation else { return }
                report(
                    error is RemoteNoteConflict || error is CancellationError
                        ? RemoteSyncClient.Failure.changed : error)
            }
        }
    }

    private func run(_ client: RemoteSyncClient, identity: Int) async throws {
        guard let url = snapshotURL, let notes else { return }
        if !loaded {
            _ = await write?.result
            let stored = try await Self.load(url)
            try check(identity)
            snapshot = stored
            loaded = true
            if let (board, stamp) = pendingBoard {
                snapshot.observe(board: boardForSync(board), at: stamp); pendingBoard = nil
            }
            if let pendingFocus { snapshot.pendingPomodoro = pendingFocus; self.pendingFocus = nil }
            lastSyncedAt = snapshot.lastSyncedAt
        }
        if serverHealth == nil || (config.syncTodos && serverHealth?.capabilities?.contains("pomodoro-session-v2") != true) {
            let health = try await client.health()
            try check(identity)
            serverHealth = health
        }
        var failure: Error?
        if config.syncNotes {
            if snapshot.notesDirectory != notes.notesDirectory {
                snapshot.noteBaselines = [:]
                snapshot.notePinsSynced = []
                snapshot.notesDirectory = notes.notesDirectory
            }
            let job = RemoteNotesSync(client: client, store: notes, repository: notes.repository) {
                try self.check(identity)
            } checkpoint: { name, baseline in
                self.snapshot.noteBaselines[name] = baseline
                if baseline?.pinned == true {
                    self.snapshot.notePinsSynced.insert(name)
                } else {
                    self.snapshot.notePinsSynced.remove(name)
                }
            }
            do { try await job.run(baselines: snapshot.noteBaselines) } catch { failure = error }
        }
        try check(identity)
        if config.syncTodos {
            do { try await syncTodos(client, identity: identity) } catch { failure = failure ?? error }
            try check(identity)
            do { try await syncFocus(client, identity: identity) } catch { failure = failure ?? error }
        }
        try check(identity)
        do {
            try await client.heartbeat(
                id: deviceID, name: deviceName, app: config.syncNotes ? "notes" : "todos")
        } catch { failure = failure ?? error }
        try check(identity)
        if failure == nil { snapshot.lastSyncedAt = .now }
        try await flushSnapshot()
        try check(identity)
        lastSyncedAt = snapshot.lastSyncedAt
        if let failure { throw failure }
    }

    var deviceName: String {
        let name = config.deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        return String((name.isEmpty ? "Mac" : name).prefix(160))
    }

    func check(_ identity: Int) throws {
        try Task.checkCancellation()
        guard identity == generation else { throw CancellationError() }
    }

    private func listen(_ client: RemoteSyncClient, generation identity: Int) async {
        var retry = 1
        while !Task.isCancelled, identity == generation {
            let start = ContinuousClock.now
            do {
                try await client.listen { [weak self] event, _ in
                    await self?.received(event, generation: identity)
                }
            } catch { if Task.isCancelled { return } }
            if start.duration(to: .now) >= .seconds(30) { retry = 1 }
            do { try await Task.sleep(for: .seconds(retry)) } catch { return }
            retry = min(retry * 2, 60)
        }
    }

    private func received(_ event: String, generation identity: Int) {
        guard identity == generation else { return }
        if event == "connected" || (event == "notes_changed" && config.syncNotes)
            || (["todos_changed", "pomodoro_changed"].contains(event) && config.syncTodos)
        {
            syncNow()
        }
    }

    func flushSnapshot() async throws {
        saveSnapshot()
        try await write?.value
    }

    private func saveSnapshot() {
        guard loaded, let url = snapshotURL else { return }
        let preceding = write
        let value = snapshot
        write = Task {
            _ = await preceding?.result
            try await Self.persist(value, to: url)
        }
    }

    @concurrent private static func load(_ url: URL) async throws -> RemoteSyncSnapshot {
        do {
            return try JSONDecoder().decode(RemoteSyncSnapshot.self, from: Data(contentsOf: url))
        } catch CocoaError.fileReadNoSuchFile { return RemoteSyncSnapshot() }
    }

    @concurrent private static func persist(_ value: RemoteSyncSnapshot, to url: URL) async throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
    }

    private func report(_ error: Error) {
        lastError = error.localizedDescription
        status = .failed
    }

    private func cancel() {
        if loaded { saveSnapshot() }
        generation &+= 1
        setup?.cancel()
        worker?.cancel()
        events?.cancel()
        periodic?.cancel()
        debounce?.cancel()
        probe?.close()
        client?.close()
        worker = nil
        client = nil
        probe = nil
        queued = false
        isSyncing = false
    }

    func finishForTermination() async {
        stopping = true
        let active = worker
        cancel()
        await active?.value
        do { try await write?.value } catch { report(error) }
    }
}
