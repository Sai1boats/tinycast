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
        let remote = try await client.todos(includeNoteLinks: sharesSourceNotes)
        try check(identity)
        guard todos.pending == nil else { throw RemoteSyncClient.Failure.changed }
        let local = todos.board
        let outgoing = boardForSync(local)
        if let interrupted = snapshot.pendingTodoResponse, outgoing == interrupted.board {
            snapshot.accept(interrupted)
        }
        snapshot.pendingTodoResponse = nil
        let stamp = Date.now.ISO8601Format(.init(includingFractionalSeconds: true))
        snapshot.observe(board: outgoing, at: stamp)
        let edit = try RemoteSyncPlanner.todos(
            local: outgoing, remote: remote, previous: snapshot, now: stamp, device: deviceName)
        let changed =
            edit.items != remote.items || edit.projects != remote.projects
            || edit.projectColors != remote.projectColors
            || Set(edit.deletedIDs) != Set(remote.deletedIDs)
        let result = changed
            ? try await client.putTodos(edit, includesPlannedDay: supportsPlannedDay, includeNoteLinks: sharesSourceNotes)
            : remote
        try check(identity)
        var received = result.board
        if !sharesSourceNotes || !supportsPlannedDay {
            let localItems = Dictionary(uniqueKeysWithValues: local.items.map { ($0.id, $0) })
            for index in received.items.indices {
                let existing = localItems[received.items[index].id]
                if !sharesSourceNotes { received.items[index].sourceNote = existing?.sourceNote }
                if !supportsPlannedDay { received.items[index].plannedDay = existing?.plannedDay }
            }
        }
        _ = try received.validated()
        if received != local {
            snapshot.pendingTodoResponse = result
            try await flushSnapshot()
            try check(identity)
            try await todos.applySyncedBoard(received, expecting: local)
        }
        try check(identity)
        guard todos.board == received else { throw RemoteSyncClient.Failure.changed }
        snapshot.accept(result)
        snapshot.pendingTodoResponse = nil
    }

    private var sharesSourceNotes: Bool {
        config.syncNotes && serverHealth?.capabilities?.contains("todo-source-note") == true
    }

    private var supportsPlannedDay: Bool {
        serverHealth?.capabilities?.contains("todo-planned-day") == true
    }

    func boardForSync(_ board: TodoBoard) -> TodoBoard {
        guard !sharesSourceNotes || !supportsPlannedDay else { return board }
        var outgoing = board
        for index in outgoing.items.indices {
            if !sharesSourceNotes { outgoing.items[index].sourceNote = nil }
            if !supportsPlannedDay { outgoing.items[index].plannedDay = nil }
        }
        return outgoing
    }

    func syncFocus(_ client: RemoteSyncClient, identity: Int) async throws {
        guard let focus else { return }
        guard serverHealth?.capabilities?.contains("pomodoro-session-v2") == true else {
            enableSharedDeadlineRequests(false)
            throw RemoteSyncClient.Failure.serverUpgrade
        }
        enableSharedDeadlineRequests(true)
        var remote = try await client.pomodoro()
        try check(identity)
        let pending = snapshot.pendingPomodoro
        let initialSession = snapshot.lastPomodoro == nil && remote.isFresh && !focus.syncState.isFresh
        if pending != nil || initialSession {
            var edit = pending?.configuration == nil ? focus.syncState : pending ?? focus.syncState
            edit.revision = pending?.revision ?? snapshot.lastPomodoro?.revision ?? remote.revision
            edit.mutationID = pending?.mutationID ?? UUID()
            if edit.revision == remote.revision, let stamp = edit.endsAt {
                try focus.markSharedDeadline(Date(stamp, strategy: .iso8601))
            }
            remote = try await client.putPomodoro(edit)
            try check(identity)
            if snapshot.pendingPomodoro != pending {
                if remote.mutationID == edit.mutationID, let base = edit.revision, remote.revision == base + 1 {
                    snapshot.pendingPomodoro?.revision = remote.revision
                }
                snapshot.lastPomodoro = remote
                syncNow()
                return
            }
            snapshot.pendingPomodoro = nil
        }
        let previous = snapshot.lastPomodoro
        snapshot.lastPomodoro = remote
        if remote != previous || !focus.matchesSession(remote) {
            try focus.accept(remote)
        }
    }
}

extension PomodoroStore {
    var syncState: RemotePomodoroState {
        RemotePomodoroState(
            activeTaskID: state.activeTaskID, activeTaskTitle: state.taskName,
            phaseKind: state.phase.rawValue,
            endsAt: state.endsAt?.ISO8601Format(.init(includingFractionalSeconds: true)),
            remainingSeconds: state.remaining, isRunning: state.isRunning,
            todayCount: stats.completedFocusCount, todayMinutes: stats.focusSeconds / 60,
            statsDate: stats.day, timeZone: timeZoneForSync.identifier,
            configuration: configuration, cycleIndex: state.cycleIndex,
            startedAt: state.startedAt?.ISO8601Format(.init(includingFractionalSeconds: true)),
            elapsedSeconds: state.elapsedBeforeRun,
            todayFocusSeconds: focusSecondsForSync,
            statsThrough: statsThroughForSync?.ISO8601Format(.init(includingFractionalSeconds: true)))
    }

    fileprivate func matchesSession(_ remote: RemotePomodoroState) -> Bool {
        guard configuration == remote.configuration, state.cycleIndex == remote.cycleIndex,
            state.isRunning == remote.isRunning, state.phase.rawValue == remote.phaseKind,
            state.activeTaskID == remote.activeTaskID, state.taskName == remote.activeTaskTitle
        else { return false }
        if let end = state.endsAt, let stamp = remote.endsAt, let other = try? Date(stamp, strategy: .iso8601)
        {
            return abs(end.timeIntervalSince(other)) < 0.002
        }
        return !state.isRunning && state.remaining == remote.remainingSeconds
    }

    fileprivate func accept(_ remote: RemotePomodoroState) throws {
        let phase =
            remote.phaseKind == "break" ? PomodoroPhase.shortBreak : PomodoroPhase(rawValue: remote.phaseKind)
        guard let phase else { throw RemoteSyncClient.Failure.response }
        let end = try remote.endsAt.map { try Date($0, strategy: .iso8601) }
        let now = Date.now
        let seconds = remote.todayFocusSeconds ?? Double(remote.todayMinutes) * 60
        guard !remote.isRunning || end != nil, remote.remainingSeconds >= 0, remote.todayCount >= 0,
            (0...Double(Int.max / 2)).contains(seconds)
        else { throw RemoteSyncClient.Failure.response }
        let effective = remote.configuration?.normalized ?? configuration
        let zone = remote.isFresh ? nil : remote.timeZone.flatMap(TimeZone.init(identifier:))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone ?? timeZoneForSync
        let today = PomodoroStats.dayKey(for: now, calendar: calendar)
        let stats = PomodoroStats(
            day: remote.statsDate ?? today, completedFocusCount: remote.todayCount,
            focusSeconds: Int(seconds))
        let duration = effective.duration(of: phase)
        let started = try remote.startedAt.map { try Date($0, strategy: .iso8601) }
            ?? end?.addingTimeInterval(-duration)
        let session = PomodoroState(
            phase: phase, isRunning: remote.isRunning, endsAt: remote.isRunning ? end : nil,
            remaining: end.map { max(0, $0.timeIntervalSince(now)) } ?? remote.remainingSeconds,
            cycleIndex: min(max(0, remote.cycleIndex ?? 0), PomodoroConfiguration.cycleRange.upperBound),
            taskName: remote.activeTaskTitle,
            activeTaskID: remote.activeTaskID, startedAt: started,
            elapsedBeforeRun: remote.elapsedSeconds)
        let through = try remote.statsThrough.map { try Date($0, strategy: .iso8601) } ?? started
        let completed = try remote.notifiedForEndsAt.map { try Date($0, strategy: .iso8601) }
        applySyncedSession(
            session, configuration: effective, stats: stats, focusSeconds: seconds,
            through: through, timeZone: zone, completedDeadline: completed)
    }
}

private extension RemotePomodoroState {
    var isFresh: Bool {
        (revision ?? 0) == 0 && !isRunning && activeTaskID == nil && activeTaskTitle.isEmpty
            && phaseKind == "focus" && (configuration ?? .standard) == .standard
            && remainingSeconds == PomodoroConfiguration.standard.duration(of: .focus)
            && todayCount == 0 && (todayFocusSeconds ?? Double(todayMinutes) * 60) == 0
    }
}
