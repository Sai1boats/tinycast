import AppKit
import Observation

@MainActor
@Observable
final class TranslationCoordinator {
    struct Progress: Equatable {
        let completed: Int
        let total: Int
    }

    private struct Request {
        let text: String
        let source: String
        let detectedSource: String
        let target: String
        let engine: TranslationEngine
        let fallbackEnabled: Bool
        let systemTemplate: String
        let userTemplate: String
        let generation: Int
        let session: UUID
    }

    private unowned let core: AppCore
    private let palette: PaletteCoordinator
    private let injector: TextInjector
    private let panels = TranslationPanelController()
    private var target: NSRunningApplication?
    private var history = TranslationHistory()
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var selectionProbe: Task<Void, Never>?
    private var generation = 0
    private var session = UUID()
    private var engineOverride: TranslationEngine?
    private var attemptedEngine: TranslationEngine?
    private var attemptedModelLabel: String?
    private var configurationIssue: TranslationEngine?
    private var hasBaiduCredentials: Bool?

    var text = "" {
        didSet {
            guard oldValue != text else { return }
            capturedAppName = nil
            invalidate()
        }
    }
    var source = "auto" { didSet { if oldValue != source { invalidate() } } }
    var destination = "auto" { didSet { if oldValue != destination { invalidate() } } }
    private(set) var capturedAppName: String?
    private(set) var result: TranslationResult?
    private(set) var partial: TranslationResult?
    private(set) var progress: Progress?
    private var requestedLanguages: (source: String, target: String)?
    private(set) var reasoning: String?
    private(set) var isThinking = false
    private(set) var fallbackReason = ""
    private(set) var isReadingSelection = false
    private(set) var isTranslating = false
    private(set) var message = ""
    private(set) var isExpanded = false
    var showsBilingual = false
    var textSize = Theme.Size.translationTextDefault
    var isPinned = false

    var activeEngine: TranslationEngine {
        TranslationEngine.resolve(override: engineOverride, defaultEngine: core.translationSettings.defaultEngine)
    }
    var displayedEngine: TranslationEngine { result?.provider ?? attemptedEngine ?? activeEngine }
    var aiModelLabel: String? { core.translationModelLabel }
    var displayedModelLabel: String? {
        if let result { return result.modelLabel }
        if attemptedEngine != nil { return attemptedModelLabel }
        return aiModelLabel
    }
    var requiresConfiguration: Bool {
        configurationIssue != nil || (activeEngine == .ai && core.translationModel == nil)
            || (activeEngine == .baidu && hasBaiduCredentials == false)
    }
    var displayedResult: TranslationResult? { result ?? partial }
    var displayedLanguages: (source: String, target: String)? {
        if let displayedResult { return (displayedResult.source, displayedResult.target) }
        return requestedLanguages
    }
    var canTranslate: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    init(core: AppCore, palette: PaletteCoordinator, injector: TextInjector) {
        self.core = core
        self.palette = palette
        self.injector = injector
    }

    func show() {
        let capturedTarget = palette.targetApp.flatMap { app -> NSRunningApplication? in
            guard app != .current, !app.isTerminated,
                Bundle.main.bundleIdentifier.map({ $0 != app.bundleIdentifier }) ?? true
            else { return nil }
            return app
        }
        target = capturedTarget
        palette.hidePalette(restoreFocus: false)
        session = UUID()
        capturedAppName = nil
        invalidate()
        panels.show(self)
        panels.focus()

        guard let capturedTarget, Permissions.isAccessibilityTrusted() else { return }
        let currentSession = session
        let version = generation
        isReadingSelection = true
        selectionProbe = Task { [weak self] in
            guard let self, self.isCurrent(version, currentSession) else { return }
            let selection: String?
            switch AccessibilityText.read(in: capturedTarget) {
            case .text(let value): selection = value
            case .empty: selection = nil
            case .unreadable:
                selection = await self.injector.copySelection(from: capturedTarget, promptForAccessibility: false)
            }
            guard self.isCurrent(version, currentSession) else { return }
            self.selectionProbe = nil
            self.isReadingSelection = false
            self.panels.focus()
            guard let selection, !selection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            self.text = selection
            self.capturedAppName = capturedTarget.localizedName
            self.translate()
        }
    }

    func selectEngine(_ engine: TranslationEngine) {
        guard engine != activeEngine else { return }
        engineOverride = engine
        if canTranslate { translate() } else { invalidate() }
    }

    func checkConfiguration() async {
        guard activeEngine == .baidu else { return }
        let version = generation
        let currentSession = session
        let credentials = try? await BaiduTranslationService.credentials()
        guard isCurrent(version, currentSession) else { return }
        hasBaiduCredentials = credentials != nil
    }

    func openSettings() {
        cancelSelectionProbe()
        core.settingsCoordinator.showSettings(tab: .translation)
    }

    func submit() {
        if isTranslating { stopTranslation() } else if canTranslate { translate() }
    }

    func translate() {
        invalidate()
        let input = text
        do {
            try BaiduTranslation.validateInput(input, source: source, target: destination)
        } catch {
            report(error)
            return
        }
        let engine = activeEngine
        let detectsSource = source == "auto" || (engine == .ai && destination == "auto")
        let detected = detectsSource ? TranslationLanguageDetector.detect(input) : nil
        let target = destination == "auto"
            ? TranslationLanguage.automaticTarget(detectedSource: detected ?? source) : destination
        let settings = core.translationSettings
        let request = Request(
            text: input, source: source, detectedSource: source == "auto" ? detected ?? source : source,
            target: target, engine: engine, fallbackEnabled: settings.fallbackToTraditional,
            systemTemplate: settings.systemTemplate, userTemplate: settings.userTemplate,
            generation: generation, session: session)
        requestedLanguages = (request.detectedSource, request.target)
        isTranslating = true
        attemptedEngine = request.engine
        attemptedModelLabel = request.engine == .ai ? aiModelLabel : nil
        running = Task { [weak self] in
            await self?.run(request)
        }
    }

    func stopTranslation() {
        invalidate()
    }

    func swapLanguages() {
        let from = result?.source ?? source
        let to = result?.target ?? destination
        guard from != "auto", to != "auto", TranslationLanguage.codes.contains(from),
            TranslationLanguage.codes.contains(to)
        else {
            message = String(localized: "Translate once or choose both languages before swapping.")
            return
        }
        let translated = result?.text
        source = to
        destination = from
        if let translated { text = translated }
    }

    func browseHistory(older: Bool) {
        guard let entry = history.move(older: older) else { return }
        invalidate()
        capturedAppName = nil
        text = entry.original
        source = entry.source
        destination = entry.target
        result = entry
    }

    func readClipboard() {
        guard let value = NSPasteboard.general.string(forType: .string), !value.isEmpty else {
            message = String(localized: "The clipboard contains no text.")
            return
        }
        capturedAppName = nil
        text = value
    }

    func copy(_ text: String) {
        guard !text.isEmpty else { return }
        Paster.copyPlainText(text)
        core.showMessage(String(localized: "Copied"))
    }

    func pasteResult() {
        guard let result, !result.text.isEmpty, let target, !target.isTerminated
        else {
            message = String(localized: "No destination app. Copy the translation instead.")
            return
        }
        guard Permissions.ensureAccessibility() else { return }
        let output = result.text
        close()
        injector.replaceSelection(
            with: output, in: target,
            onDelivered: {},
            onFailed: { [weak self] in
                Paster.copyPlainText(output)
                self?.core.showMessage(String(localized: "Could not paste. Translation copied instead."), tone: .danger)
            })
    }

    func adjustTextSize(by step: CGFloat) {
        textSize = min(max(textSize + step, Theme.Size.translationTextMinimum), Theme.Size.translationTextMaximum)
    }

    func toggleExpanded() { isExpanded = panels.setExpanded(!isExpanded) }

    func close() {
        session = UUID()
        invalidate()
        target = nil
        capturedAppName = nil
        engineOverride = nil
        hasBaiduCredentials = nil
        text = ""
        isExpanded = false
        panels.dismiss()
    }

    private func run(_ request: Request) async {
        var engine = request.engine
        var credentials: BaiduTranslationService.Credentials?
        guard isCurrent(request.generation, request.session) else { return }
        while true {
            attemptedEngine = engine
            do {
                let translated: TranslationResult
                switch engine {
                case .ai:
                    translated = try await translateWithAI(request)
                case .baidu:
                    if credentials == nil { credentials = try await BaiduTranslationService.credentials() }
                    try checkCurrent(request)
                    hasBaiduCredentials = credentials != nil
                    guard let credentials else { throw BaiduTranslation.Failure.credentials }
                    translated = try await translateWithBaidu(request, credentials: credentials)
                case .apple:
                    translated = try await AppleTranslationService.translate(
                        text: request.text, source: request.source, target: request.target)
                }
                try checkCurrent(request)
                result = translated
                history.append(translated)
                finishRequest()
                return
            } catch {
                guard isCurrent(request.generation, request.session) else { return }
                if let failure = error as? BaiduTranslation.Failure, failure == .credentials || failure == .authentication {
                    configurationIssue = .baidu
                }
                if engine == .ai, case .unavailable = error as? AIProviderError {
                    configurationIssue = .ai
                }
                if engine == .ai, request.fallbackEnabled, BaiduTranslation.allowsFallback(after: error) {
                    credentials = try? await BaiduTranslationService.credentials()
                    guard isCurrent(request.generation, request.session) else { return }
                }
                guard let next = engine.fallback(
                    after: error, aiFallbackEnabled: request.fallbackEnabled, hasBaiduCredentials: credentials != nil)
                else {
                    finishRequest()
                    if BaiduTranslation.allowsFallback(after: error) || error is BaiduTranslation.Failure {
                        report(error, engine: engine)
                    }
                    return
                }

                let reason = engine.title + " · " + describe(error)
                fallbackReason = fallbackReason.isEmpty ? reason : fallbackReason + "\n" + reason
                partial = nil
                progress = nil
                reasoning = nil
                isThinking = false
                attemptedModelLabel = nil
                engine = next
            }
        }
    }

    private func translateWithAI(_ request: Request) async throws -> TranslationResult {
        if let preparation = core.prepareTranslationAI() {
            await preparation.value
            try checkCurrent(request)
        }
        let provider = try core.translationProvider()
        attemptedModelLabel = aiModelLabel
        guard let system = TranslationPrompt.render(
            request.systemTemplate, target: request.target, text: request.text),
            let user = TranslationPrompt.render(request.userTemplate, target: request.target, text: request.text)
        else { throw BaiduTranslation.Failure.language }
        let prompt = AIRequest(instructions: system, messages: [AIMessage(role: .user, text: user)])
        var output = ""
        for try await event in provider.stream(prompt) {
            try checkCurrent(request)
            switch event {
            case .text(let delta):
                guard !delta.isEmpty else { continue }
                isThinking = false
                output += delta
                partial = .ai(
                    original: request.text, text: output, source: request.detectedSource, target: request.target,
                    modelLabel: attemptedModelLabel)
            case .thinking:
                isThinking = true
                if reasoning == nil { reasoning = "" }
            case .reasoning(let delta):
                isThinking = true
                reasoning = (reasoning ?? "") + delta
            case .finished:
                isThinking = false
            default:
                break
            }
        }
        try checkCurrent(request)
        guard !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AIProviderError.responseFailed(String(localized: "The model returned nothing."))
        }
        return .ai(
            original: request.text, text: output, source: request.detectedSource, target: request.target,
            modelLabel: attemptedModelLabel, align: true)
    }

    private func translateWithBaidu(
        _ request: Request, credentials: BaiduTranslationService.Credentials
    ) async throws -> TranslationResult {
        try BaiduTranslation.validateDocument(request.text, source: request.source, target: request.target)
        let chunks = TranslationChunks.split(request.text)
        progress = Progress(completed: 0, total: chunks.count)
        var combined: TranslationResult?
        for (index, chunk) in chunks.enumerated() {
            if index > 0 {
                // Baidu's standard tier accepts one request per second.
                try await Task.sleep(for: .milliseconds(1100))
                try checkCurrent(request)
            }
            let piece = try await BaiduTranslationService.translate(
                text: chunk, source: combined?.source ?? request.source, target: combined?.target ?? request.target,
                credentials: credentials)
            try checkCurrent(request)
            combined = combined.map { $0.appending(piece) } ?? piece
            partial = combined
            progress = Progress(completed: index + 1, total: chunks.count)
        }
        guard let combined else { throw BaiduTranslation.Failure.empty }
        return combined
    }

    private func isCurrent(_ version: Int, _ currentSession: UUID) -> Bool {
        !Task.isCancelled && generation == version && session == currentSession
    }

    private func checkCurrent(_ request: Request) throws {
        guard isCurrent(request.generation, request.session) else { throw CancellationError() }
    }

    private func finishRequest() {
        isTranslating = false
        isThinking = false
        partial = nil
        progress = nil
        running = nil
    }

    private func invalidate() {
        generation += 1
        cancelSelectionProbe()
        running?.cancel()
        finishRequest()
        result = nil
        requestedLanguages = nil
        reasoning = nil
        attemptedEngine = nil
        attemptedModelLabel = nil
        configurationIssue = nil
        fallbackReason = ""
        message = ""
    }

    private func cancelSelectionProbe() {
        selectionProbe?.cancel()
        selectionProbe = nil
        isReadingSelection = false
    }

    private func describe(_ error: any Error) -> String {
        if let failure = error as? BaiduTranslation.Failure {
            return NSLocalizedString(failure.rawValue, comment: "Translation error")
        }
        if let failure = error as? AppleTranslationService.Failure {
            return NSLocalizedString(failure.rawValue, comment: "Translation error")
        }
        return error.localizedDescription
    }

    private func report(_ error: any Error, engine: TranslationEngine? = nil) {
        let detail = describe(error)
        message = engine.map { $0.title + " · " + detail } ?? detail
        core.showMessage(message, tone: .danger)
    }
}
