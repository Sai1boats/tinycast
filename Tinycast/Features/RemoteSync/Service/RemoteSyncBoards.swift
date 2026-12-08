import Foundation

extension RemoteSyncStore {
    func syncTodos(_ client: RemoteSyncClient, identity: Int) async throws {
        guard let todos else { return }
        if !todos.loaded {
            todos.load()
            await todos.pending?.value
        }
        try check(identity)
        guard todos.loaded else { throw CocoaError(.fileReadCorruptFile) }
        while todos.canUndoDelete {
            try await Task.sleep(for: .milliseconds(250))
            try check(identity)
        }
        let remote = try await client.todos()
        try check(identity)
        guard todos.pending == nil else { throw RemoteSyncClient.Failure.changed }
        let local = todos.board
        if let interrupted = snapshot.pendingTodoResponse, local == interrupted.board {
            snapshot.accept(interrupted)
        }
        snapshot.pendingTodoResponse = nil
        let stamp = Date.now.ISO8601Format(.init(includingFractionalSeconds: true))
        snapshot.observe(board: local, at: stamp)
        let edit = try RemoteSyncPlanner.todos(
            local: local, remote: remote, previous: snapshot, now: stamp, device: deviceName)
        let changed =
            edit.items != remote.items || edit.projects != remote.projects
            || edit.projectColors != remote.projectColors
            || Set(edit.deletedIDs) != Set(remote.deletedIDs)
        let result = changed ? try await client.putTodos(edit) : remote
        try check(identity)
        _ = try result.board.validated()
        if result.board != local {
            snapshot.pendingTodoResponse = result
            try await flushSnapshot()
            try check(identity)
            try await todos.applySyncedBoard(result.board, expecting: local)
        }
        try check(identity)
        guard todos.board == result.board else { throw RemoteSyncClient.Failure.changed }
        snapshot.accept(result)
        snapshot.pendingTodoResponse = nil
    }

    func serverOwns(deadline: Date) -> Bool {
        guard isEnabled, config.syncTodos, hasToken, let last = snapshot.lastPomodoro, last.isRunning,
            let text = last.endsAt, let accepted = try? Date(text, strategy: .iso8601)
        else { return false }
        return abs(accepted.timeIntervalSince(deadline)) < 0.002
    }

    func syncFocus(_ client: RemoteSyncClient, identity: Int) async throws {
        guard let focus else { return }
        var remote = try await client.pomodoro()
        try check(identity)
        if remote.isRunning, let stamp = remote.endsAt, try Date(stamp, strategy: .iso8601) <= .now {
            snapshot.lastPomodoro = remote
            return
        }
        let pending = snapshot.pendingPomodoro
        let initialSession = snapshot.lastPomodoro == nil && remote.isFresh && !focus.syncState.isFresh
        if let edit = pending ?? (initialSession ? focus.syncState : nil) {
            remote = try await client.putPomodoro(edit)
            try check(identity)
            guard snapshot.pendingPomodoro == pending else { throw RemoteSyncClient.Failure.changed }
            snapshot.pendingPomodoro = nil
        }
        if snapshot.lastPomodoro != remote || !focus.matchesSession(remote) {
            try focus.accept(remote)
        }
        snapshot.lastPomodoro = remote
    }
}

extension PomodoroStore {
    var syncState: RemotePomodoroState {
        RemotePomodoroState(
            activeTaskID: state.activeTaskID, activeTaskTitle: state.taskName,
            phaseKind: state.phase.rawValue,
            endsAt: state.endsAt?.ISO8601Format(.init(includingFractionalSeconds: true)),
            remainingSeconds: Int(ceil(state.remaining)), isRunning: state.isRunning,
            todayCount: stats.completedFocusCount, todayMinutes: stats.focusSeconds / 60,
            statsDate: stats.day, timeZone: TimeZone.current.identifier)
    }

    fileprivate func matchesSession(_ remote: RemotePomodoroState) -> Bool {
        guard state.isRunning == remote.isRunning, state.phase.rawValue == remote.phaseKind,
            state.activeTaskID == remote.activeTaskID, state.taskName == remote.activeTaskTitle
        else { return false }
        if let end = state.endsAt, let stamp = remote.endsAt, let other = try? Date(stamp, strategy: .iso8601)
        {
            return abs(end.timeIntervalSince(other)) < 0.002
        }
        return !state.isRunning && Int(ceil(state.remaining)) == remote.remainingSeconds
    }

    fileprivate func accept(_ remote: RemotePomodoroState) throws {
        let phase =
            remote.phaseKind == "break" ? PomodoroPhase.shortBreak : PomodoroPhase(rawValue: remote.phaseKind)
        guard let phase else { throw RemoteSyncClient.Failure.response }
        let end = try remote.endsAt.map { try Date($0, strategy: .iso8601) }
        let now = Date.now
        guard !remote.isRunning || end != nil, remote.remainingSeconds >= 0, remote.todayCount >= 0,
            (0...(Int.max / 60)).contains(remote.todayMinutes)
        else { throw RemoteSyncClient.Failure.response }
        let today = PomodoroStats.dayKey(for: now, calendar: .current)
        let stats = PomodoroStats(
            day: remote.statsDate ?? today, completedFocusCount: remote.todayCount,
            focusSeconds: remote.todayMinutes * 60
        ).rolled(to: today)
        let session = PomodoroState(
            phase: phase, isRunning: remote.isRunning, endsAt: remote.isRunning ? end : nil,
            remaining: end.map { max(0, $0.timeIntervalSince(now)) } ?? Double(remote.remainingSeconds),
            cycleIndex: stats.completedFocusCount % configuration.longBreakEvery,
            taskName: remote.activeTaskTitle,
            activeTaskID: remote.activeTaskID)
        applySyncedSession(session, stats: stats)
    }
}

private extension RemotePomodoroState {
    var isFresh: Bool {
        !isRunning && activeTaskID == nil && activeTaskTitle.isEmpty && phaseKind == "focus"
            && remainingSeconds == 1500 && todayCount == 0 && todayMinutes == 0
    }
}
