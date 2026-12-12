import Foundation
import Observation

/// Owns the live pomodoro session, the day's stats and their JSON file.
@MainActor
@Observable
final class PomodoroStore {
    private(set) var state: PomodoroState
    private(set) var stats: PomodoroStats {
        didSet {
            if oldValue.day != stats.day { history.archive(oldValue) }
        }
    }
    private(set) var history = FocusHistory()
    private(set) var configuration: PomodoroConfiguration

    /// Reports a phase that ended by its deadline; skips stay silent.
    @ObservationIgnored var onPhaseCompleted: ((PomodoroPhase) -> Void)?
    /// Reports a focus phase completion with the bound task ID (if any) and focus minutes.
    @ObservationIgnored var onFocusCompleted: ((UUID?, Int) -> Void)?
    @ObservationIgnored var onSessionChanged: (() -> Void)?
    @ObservationIgnored var onSharedDeadline: (() -> Void)?
    @ObservationIgnored var onSharedConfiguration: ((PomodoroConfiguration) -> Void)?
    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private var isEnabled: Bool
    @ObservationIgnored private var localConfiguration: PomodoroConfiguration
    @ObservationIgnored private var deferredConfiguration: PomodoroConfiguration?
    @ObservationIgnored private var sharedDeadline: Date?
    @ObservationIgnored private var requestedDeadline: Date?
    @ObservationIgnored private var syncCalendar: Calendar?
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var settledOnServer = false
    @ObservationIgnored private var completedMinutes = 0
    @ObservationIgnored private var lastTickAt: Date?
    @ObservationIgnored private var statsThrough: Date?
    @ObservationIgnored private var focusAccumulator = PomodoroStats.FocusAccumulator()
    @ObservationIgnored private var unpersistedFocusSeconds = 0
    @ObservationIgnored private var taskNameWrite: Task<Void, Never>?
    @ObservationIgnored private var dayChangeToken: NotificationCenter.ObservationToken?
    @ObservationIgnored private var timeZoneToken: NotificationCenter.ObservationToken?

    /// A suspended Mac must not credit hours of focus time.
    private static let maxTickSeconds: TimeInterval = 2
    /// A quit mid-session must not lose more than half a minute of focus time.
    private static let focusPersistThreshold = 30

    init(
        fileURL: URL,
        configuration: PomodoroConfiguration,
        calendar: Calendar = .autoupdatingCurrent,
        now: Date = .now,
        isEnabled: Bool = true,
        clock: @escaping () -> Date = { .now }
    ) {
        self.fileURL = fileURL
        self.calendar = calendar
        self.clock = clock
        self.isEnabled = isEnabled
        let normalized = configuration.normalized
        self.localConfiguration = normalized
        self.configuration = normalized
        let today = PomodoroStats.dayKey(for: now, calendar: calendar)
        if let stored = Self.load(from: fileURL) {
            let effective = stored.configuration?.normalized ?? normalized
            self.configuration = effective
            self.sharedDeadline = stored.sharedDeadline
            self.statsThrough = stored.statsThrough
            let restoredCalendar = stored.timeZone.map(Self.calendar(in:))
            self.syncCalendar = restoredCalendar
            let statsDay = PomodoroStats.dayKey(for: now, calendar: restoredCalendar ?? calendar)
            var stats = stored.stats.rolled(to: statsDay)
            var restored = PomodoroEngine.restored(
                stored.state, configuration: effective, now: now)
            if restored.isRunning, isEnabled, stored.sharedDeadline != restored.endsAt {
                let settled = PomodoroEngine.settle(restored, now: now, configuration: effective)
                if let completed = settled.completed {
                    stats = stats.recording(completed, at: now, calendar: calendar)
                }
                restored = settled.state
            }
            self.stats = stats
            self.state = restored
            self.history = stored.history ?? FocusHistory()
            if statsDay != stored.stats.day { self.history.archive(stored.stats) }
            if statsDay == stored.stats.day {
                self.focusAccumulator = PomodoroStats.FocusAccumulator(pending: stored.focusRemainder ?? 0)
            }
        } else {
            self.stats = PomodoroStats(day: today, completedFocusCount: 0, focusSeconds: 0)
            self.state = .idle(now: now, configuration: normalized)
        }
        observeCalendar()
        if state.isRunning { startTicking() }
        persistNow()
    }

    isolated deinit {
        tickTask?.cancel()
        taskNameWrite?.cancel()
        if let dayChangeToken { NotificationCenter.default.removeObserver(dayChangeToken) }
        if let timeZoneToken { NotificationCenter.default.removeObserver(timeZoneToken) }
    }

    // MARK: - Session actions

    func toggleRunning() {
        guard isEnabled else { return }
        let now = clock()
        guard !awaitingSharedDeadline(at: now) else { return }
        accrueFocus(now: now)
        apply(PomodoroEngine.toggleRunning(
            state, now: now, configuration: configuration, settleDepleted: !isShared))
    }

    func skip() {
        guard isEnabled else { return }
        let now = clock()
        guard !awaitingSharedDeadline(at: now) else { return }
        accrueFocus(now: now)
        apply(PomodoroEngine.skip(state, now: now, configuration: configuration))
    }

    func reset() {
        guard isEnabled else { return }
        let now = clock()
        guard !awaitingSharedDeadline(at: now) else { return }
        accrueFocus(now: now)
        apply(PomodoroEngine.reset(state, now: now, configuration: configuration))
    }

    func setTaskName(_ taskName: String) {
        accrueFocus(now: clock())
        state = PomodoroEngine.setTaskName(state, taskName: taskName).state
        onSessionChanged?()
        taskNameWrite?.cancel()
        taskNameWrite = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.taskNameWrite = nil
            self?.persist()
        }
    }

    func bindTask(id: UUID?, title: String) {
        accrueFocus(now: clock())
        state = PomodoroEngine.setTask(state, id: id, name: title).state
        onSessionChanged?()
        persistNow()
    }

    func unbindTask() {
        bindTask(id: nil, title: "")
    }

    func focusTask(id: UUID?, title: String) {
        guard isEnabled else { return }
        let now = clock()
        guard !awaitingSharedDeadline(at: now) else { return }
        accrueFocus(now: now)
        apply(PomodoroEngine.focusTask(
            state, id: id, name: title, now: now, configuration: configuration, settleDepleted: !isShared))
    }

    func updateConfiguration(_ configuration: PomodoroConfiguration) {
        let normalized = configuration.normalized
        let previous = self.configuration
        guard normalized != localConfiguration else {
            if state.isRunning { startTicking() }
            return
        }
        let now = clock()
        if awaitingSharedDeadline(at: now) {
            deferredConfiguration = normalized
            return
        }
        localConfiguration = normalized
        deferredConfiguration = nil
        accrueFocus(now: now)
        let completed = isEnabled ? settleIfDue(now: now) : nil
        self.configuration = normalized
        state = PomodoroEngine.reanchor(state, from: previous, to: normalized, now: now)
        onSessionChanged?()
        if state.isRunning { startTicking() }
        if let completed {
            announceCompletion(completed)
        } else {
            persistNow()
        }
    }

    func start() {
        isEnabled = true
        if let completed = settleIfDue(now: clock()) { announceCompletion(completed) }
        if state.isRunning { startTicking() }
    }

    func applySyncedSession(
        _ session: PomodoroState, configuration: PomodoroConfiguration, stats nextStats: PomodoroStats,
        focusSeconds: TimeInterval, through: Date?, timeZone: TimeZone?, completedDeadline: Date?
    ) {
        let matchingDeadline = completedDeadline.flatMap { completion in
            state.endsAt.map { abs($0.timeIntervalSince(completion)) < 0.002 }
        } == true
        let completed = state.isRunning && matchingDeadline ? state.phase : nil
        state = session
        let configurationChanged = self.configuration != configuration
        self.configuration = configuration
        syncCalendar = timeZone.map(Self.calendar(in:))
        sharedDeadline = session.endsAt
        requestedDeadline = nil
        statsThrough = through
        let now = clock()
        stats = nextStats.rolled(to: dayKey(now))
        focusAccumulator = PomodoroStats.FocusAccumulator(
            pending: stats.day == nextStats.day ? focusSeconds - Double(nextStats.focusSeconds) : 0)
        if session.isRunning {
            if let through, isEnabled {
                lastTickAt = through
                accrueFocus(now: now)
            }
            startTicking()
        } else {
            stopTicking()
        }
        persistNow()
        if let completed, isEnabled { onPhaseCompleted?(completed) }
        if let deferredConfiguration {
            updateConfiguration(deferredConfiguration)
        } else if configurationChanged, let onSharedConfiguration {
            localConfiguration = configuration
            onSharedConfiguration(configuration)
        }
    }

    func markSharedDeadline(_ deadline: Date) {
        guard let end = state.endsAt, abs(end.timeIntervalSince(deadline)) < 0.002,
            sharedDeadline != end
        else { return }
        sharedDeadline = end
        persistNow()
    }

    func useLocalCalendar() {
        syncCalendar = nil
        rollStats()
    }

    func recentDays(length: Int, now: Date) -> [FocusHistory.Day] {
        history.series(ending: now, calendar: syncCalendar ?? calendar, current: stats, length: length)
    }

    var focusSecondsForSync: TimeInterval { TimeInterval(stats.focusSeconds) + focusAccumulator.pending }
    var statsThroughForSync: Date? { state.isRunning ? statsThrough : nil }
    var timeZoneForSync: TimeZone { (syncCalendar ?? calendar).timeZone }
    private var isShared: Bool { syncCalendar != nil && onSharedDeadline != nil }

    func stop() {
        accrueFocus(now: clock())
        isEnabled = false
        stopTicking()
        if taskNameWrite != nil || unpersistedFocusSeconds > 0 || (state.isRunning && state.endsAt == sharedDeadline) {
            persistNow()
        }
    }

    // MARK: - Ticking

    private func startTicking() {
        guard isEnabled, tickTask == nil else { return }
        let now = clock()
        lastTickAt = state.endsAt == sharedDeadline ? statsThrough ?? now : now
        accrueFocus(now: now)
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }
                self?.tick()
            }
        }
    }

    private func stopTicking() {
        tickTask?.cancel()
        tickTask = nil
        lastTickAt = nil
    }

    private func accrueFocus(now: Date) {
        guard let previous = lastTickAt else { return }
        lastTickAt = now
        statsThrough = now
        let today = dayKey(now)
        if stats.day != today {
            stats = stats.rolled(to: today)
            focusAccumulator = PomodoroStats.FocusAccumulator()
        }
        guard state.phase == .focus, state.isRunning, let deadline = state.endsAt else { return }
        let start = max(previous, (syncCalendar ?? calendar).startOfDay(for: now))
        let end = min(now, deadline)
        let seconds = max(0, end.timeIntervalSince(start))
        let capped = state.endsAt == sharedDeadline ? seconds : min(Self.maxTickSeconds, seconds)
        let wholeSeconds = focusAccumulator.record(capped)
        stats = stats.addingFocusSeconds(wholeSeconds, on: today)
        unpersistedFocusSeconds += wholeSeconds
    }

    private func tick() {
        let now = clock()
        accrueFocus(now: now)
        let completed = settleIfDue(now: now)
        if state.isRunning {
            state.remaining = PomodoroEngine.remaining(of: state, now: now)
        }
        if let completed {
            announceCompletion(completed)
        } else if unpersistedFocusSeconds >= Self.focusPersistThreshold {
            persistNow()
        }
    }

    private func apply(_ transition: PomodoroEngine.Transition) {
        let now = clock()
        if let completed = transition.completed {
            stats = stats.recording(completed, at: now, calendar: syncCalendar ?? calendar)
            completedMinutes = Int(state.elapsed(at: now, duration: configuration.duration(of: completed)) / 60)
        }
        state = transition.state
        if state.isRunning {
            startTicking()
        } else {
            stopTicking()
        }
        if let completed = transition.completed {
            announceCompletion(completed)
        } else {
            onSessionChanged?()
            persistNow()
        }
    }

    /// Completes a phase whose deadline passed while the loop was not running, such as after a disable.
    private func settleIfDue(now: Date) -> PomodoroPhase? {
        guard !awaitingSharedDeadline(at: now) else { return nil }
        let settled = PomodoroEngine.settle(state, now: now, configuration: configuration)
        guard let completed = settled.completed else { return nil }
        settledOnServer = state.endsAt == sharedDeadline
        completedMinutes = Int(state.elapsed(at: now, duration: configuration.duration(of: completed)) / 60)
        state = settled.state
        stats = stats.recording(completed, at: now, calendar: syncCalendar ?? calendar)
        return completed
    }

    private func announceCompletion(_ phase: PomodoroPhase) {
        persistNow()
        if phase == .focus, !settledOnServer {
            onFocusCompleted?(state.activeTaskID, completedMinutes)
        }
        onPhaseCompleted?(phase)
        onSessionChanged?()
        settledOnServer = false
    }

    private func dayKey(_ date: Date) -> String {
        PomodoroStats.dayKey(for: date, calendar: syncCalendar ?? calendar)
    }

    private static func calendar(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    private func awaitingSharedDeadline(at now: Date) -> Bool {
        guard let deadline = state.endsAt, deadline == sharedDeadline, deadline <= now,
            let onSharedDeadline
        else { return false }
        if requestedDeadline != deadline {
            requestedDeadline = deadline
            onSharedDeadline()
        }
        return true
    }

    // MARK: - Calendar

    /// A day change must roll the bucket even while the timer is paused or the feature is off.
    private func observeCalendar() {
        dayChangeToken = NotificationCenter.default.addObserver(
            of: Calendar.self, for: .calendarDayChanged
        ) { [weak self] _ in
            await self?.rollStats()
        }
        timeZoneToken = NotificationCenter.default.addObserver(
            of: TimeZone.self, for: .systemTimeZoneDidChange
        ) { [weak self] _ in
            self?.rollStats()
        }
    }

    private func rollStats() {
        let today = dayKey(clock())
        guard stats.day != today else { return }
        stats = stats.rolled(to: today)
        focusAccumulator = PomodoroStats.FocusAccumulator()
        persistNow()
    }

    // MARK: - Persistence

    private struct FileState: Codable {
        var state: PomodoroState
        var stats: PomodoroStats
        var configuration: PomodoroConfiguration?
        var sharedDeadline: Date?
        var timeZone: TimeZone?
        var statsThrough: Date?
        var focusRemainder: TimeInterval?
        var history: FocusHistory?
    }

    private func persistNow() {
        taskNameWrite?.cancel()
        taskNameWrite = nil
        persist()
    }

    private func persist() {
        unpersistedFocusSeconds = 0
        let payload = FileState(
            state: state, stats: stats, configuration: syncCalendar == nil ? nil : configuration,
            sharedDeadline: sharedDeadline, timeZone: syncCalendar?.timeZone,
            statsThrough: statsThroughForSync, focusRemainder: focusAccumulator.pending, history: history)
        do {
            let data = try JSONEncoder().encode(payload)
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // The file only restores a session on relaunch; the running timer is unaffected.
        }
    }

    private static func load(from fileURL: URL) -> FileState? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(FileState.self, from: data)
    }
}
