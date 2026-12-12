import AppKit
import Synchronization

@main
@MainActor
struct TranslationSessionTests {
    static func main() async {
        let core = AppCore()
        let palette = PaletteCoordinator()
        let injector = TextInjector()
        let coordinator = TranslationCoordinator(core: core, palette: palette, injector: injector)
        await testSelection(coordinator, core: core, palette: palette, injector: injector)
        await testStreaming(coordinator, core: core)
        await testFallback(coordinator, core: core)
        await testTraditional(coordinator, core: core)
        await testHistory(coordinator)
        await testChunkPreflight(coordinator)
        testPreferences(core.defaults)
        coordinator.close()
        precondition(Permissions.promptCount == 0)
        print("Translation selection, streaming, cancellation, fallback, engine switching and preferences passed")
    }

    static func testHistory(_ coordinator: TranslationCoordinator) async {
        let selection = NSRange(location: 3, length: 2)
        coordinator.text = "😀 unfinished"
        coordinator.source = "jp"
        coordinator.destination = "en"
        TranslationPanelController.selection = selection
        precondition(coordinator.canBrowseHistory(older: true) && !coordinator.canBrowseHistory(older: false))
        precondition(!coordinator.browseHistory(older: false))
        coordinator.sourceCompositionChanged(true)
        precondition(!coordinator.browseHistory(older: true) && coordinator.text == "😀 unfinished")
        coordinator.sourceCompositionChanged(false)
        precondition(coordinator.browseHistory(older: true) && coordinator.result?.text == "current")
        precondition(coordinator.browseHistory(older: true) && coordinator.result?.text != "current")
        precondition(coordinator.browseHistory(older: false) && coordinator.result?.text == "current")
        precondition(coordinator.browseHistory(older: false))
        precondition(coordinator.text == "😀 unfinished" && coordinator.source == "jp" && coordinator.destination == "en")
        precondition(TranslationPanelController.selection == selection && coordinator.result == nil)

        coordinator.browseHistory(older: true)
        coordinator.text = "edit taken from history"
        precondition(!coordinator.canBrowseHistory(older: false))
        coordinator.browseHistory(older: true)
        coordinator.browseHistory(older: false)
        precondition(coordinator.text == "edit taken from history", "a real edit becomes the current draft")

        coordinator.browseHistory(older: true)
        coordinator.selectEngine(.apple)
        precondition(coordinator.text == "edit taken from history" && !coordinator.canBrowseHistory(older: false))
        await waitUntil { AppleTranslationService.pending != nil }
        AppleTranslationService.finish(text: "new engine")
        await waitUntil { coordinator.result?.text == "new engine" }

        coordinator.text = "discarded when the panel closes"
        coordinator.source = "kor"
        coordinator.destination = "en"
        coordinator.browseHistory(older: true)
        coordinator.close()
        coordinator.show()
        precondition(coordinator.text.isEmpty && coordinator.source == "kor" && coordinator.destination == "en")
        precondition(!coordinator.canBrowseHistory(older: false) && coordinator.canBrowseHistory(older: true))
        coordinator.browseHistory(older: true)
        precondition(coordinator.result?.text == "new engine", "closing clears the draft and keeps completed history")
        coordinator.browseHistory(older: false)
        precondition(coordinator.text.isEmpty && coordinator.result == nil)
    }

    static func testChunkPreflight(_ coordinator: TranslationCoordinator) async {
        let priorRequests = BaiduTranslationService.pending.count
        coordinator.text = "a" + String(repeating: "\u{301}", count: 3000)
        coordinator.translate()
        await waitUntil { AppleTranslationService.pending != nil }
        precondition(BaiduTranslationService.pending.count == priorRequests, "preflight runs before the first request")
        precondition(coordinator.displayedEngine == .apple && !coordinator.fallbackReason.isEmpty)
        AppleTranslationService.finish(text: "oversized grapheme")
        await waitUntil { coordinator.result?.text == "oversized grapheme" }
    }

    static func testSelection(
        _ coordinator: TranslationCoordinator, core: AppCore, palette: PaletteCoordinator, injector: TextInjector
    ) async {
        guard let app = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleIdentifier != nil && $0.localizedName != nil && !$0.isTerminated
                && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
        }) else { preconditionFailure("Selection fixtures require a running app identity") }

        palette.targetApp = app
        coordinator.show()
        precondition(TranslationPanelController.isVisible && coordinator.text.isEmpty)
        precondition(!coordinator.isReadingSelection && AccessibilityText.reads == 0)

        Permissions.trusted = true
        palette.targetApp = app
        coordinator.show()
        await waitUntil { !coordinator.isReadingSelection }
        precondition(coordinator.text.isEmpty && coordinator.message.isEmpty && core.reports.isEmpty)
        precondition(AccessibilityText.reads == 1 && injector.copyCalls == 0)

        AccessibilityText.selection = .text("This is an English sentence.")
        palette.targetApp = app
        coordinator.show()
        await waitUntil { core.provider.count == 1 }
        precondition(coordinator.text == "This is an English sentence.")
        precondition(coordinator.capturedAppName == app.localizedName)
        precondition(core.provider.request(at: 0).messages.first?.text ==
            "Translate to Simplified Chinese:\n\nThis is an English sentence.")
        core.provider.yield(.text("这是一句英语。"), at: 0)
        core.provider.finish(at: 0)
        await waitUntil { coordinator.result != nil }
        precondition(coordinator.result?.target == "zh")

        AccessibilityText.selection = .empty
        palette.targetApp = app
        coordinator.show()
        await waitUntil { !coordinator.isReadingSelection }
        precondition(coordinator.text == "This is an English sentence." && coordinator.capturedAppName == nil)

        AccessibilityText.selection = .unreadable
        palette.targetApp = app
        coordinator.show()
        await waitUntil { injector.pending != nil }
        injector.finishCopy("    ")
        await waitUntil { !coordinator.isReadingSelection }
        precondition(coordinator.text == "This is an English sentence." && core.provider.count == 1)

        palette.targetApp = app
        coordinator.show()
        await waitUntil { injector.pending != nil }
        coordinator.text = "typed while reading"
        injector.finishCopy("late selection")
        await waitUntil { injector.copiesCompleted == 2 }
        precondition(coordinator.text == "typed while reading" && coordinator.capturedAppName == nil)
        precondition(coordinator.message.isEmpty && core.reports.isEmpty && core.provider.count == 1)

        coordinator.close()
        palette.targetApp = app
        coordinator.show()
        await waitUntil { injector.pending != nil }
        injector.finishCopy("今天天气很好，很适合出去散步。")
        await waitUntil { core.provider.count == 2 }
        precondition(coordinator.capturedAppName == app.localizedName)
        precondition(core.provider.request(at: 1).messages.first?.text.hasPrefix("Translate to English:") == true)
        core.provider.yield(.text("It's a good day for a walk."), at: 1)
        core.provider.finish(at: 1)
        await waitUntil { coordinator.result != nil }
        coordinator.text = "replaced selection"
        precondition(coordinator.capturedAppName == nil)

        coordinator.close()
        palette.targetApp = NSRunningApplication.current
        coordinator.show()
        precondition(coordinator.text.isEmpty && !coordinator.isReadingSelection)
        precondition(injector.copyCalls == 3 && core.provider.count == 2)
    }

    static func testStreaming(_ coordinator: TranslationCoordinator, core: AppCore) async {
        coordinator.destination = "jp"
        coordinator.text = "hello"
        coordinator.translate()
        await waitUntil { core.provider.count == 3 }
        let prompt = core.provider.request(at: 2)
        precondition(prompt.instructions?.hasPrefix("You are a professional Japanese native translator.") == true)
        precondition(prompt.messages == [.init(role: .user, text: "Translate to Japanese:\n\nhello")])
        precondition(!prompt.webSearch && prompt.tools.isEmpty)
        core.provider.yield(.thinking, at: 2)
        await waitUntil { coordinator.isThinking }
        core.provider.yield(.reasoning("private reasoning"), at: 2)
        await waitUntil { coordinator.reasoning == "private reasoning" }
        precondition(coordinator.result == nil && coordinator.partial == nil)
        core.provider.yield(.text("こん"), at: 2)
        await waitUntil { coordinator.partial?.text == "こん" }
        precondition(!coordinator.isThinking && coordinator.result == nil)
        core.provider.yield(.text("にちは"), at: 2)
        core.provider.finish(at: 2)
        await waitUntil { !coordinator.isTranslating }
        precondition(coordinator.result?.text == "こんにちは" && coordinator.result?.provider == .ai)
        precondition(coordinator.result?.modelLabel == "Fixture · High")
        precondition(coordinator.reasoning == "private reasoning")

        coordinator.translate()
        await waitUntil { core.provider.count == 4 }
        core.provider.yield(.text("unfinished"), at: 3)
        await waitUntil { coordinator.partial != nil }
        coordinator.stopTranslation()
        core.provider.yield(.text("stale"), at: 3)
        await waitUntil { core.provider.wasCancelled(at: 3) }
        precondition(coordinator.text == "hello" && coordinator.displayedResult == nil && !coordinator.isTranslating)

        coordinator.translate()
        await waitUntil { core.provider.count == 5 }
        coordinator.destination = "zh"
        coordinator.translate()
        await waitUntil { core.provider.count == 6 && core.provider.wasCancelled(at: 4) }
        core.provider.yield(.text("old language"), at: 4)
        core.provider.yield(.text("你好"), at: 5)
        core.provider.finish(at: 5)
        await waitUntil { coordinator.result?.target == "zh" }
        precondition(coordinator.result?.text == "你好")

        coordinator.selectEngine(.apple)
        await waitUntil { AppleTranslationService.pending != nil }
        precondition(coordinator.activeEngine == .apple && coordinator.result == nil && coordinator.isTranslating)
        AppleTranslationService.finish(text: "苹果")
        await waitUntil { coordinator.result?.provider == .apple }
        precondition(coordinator.result?.text == "苹果" && core.translationSettings.defaultEngine == .ai)
        coordinator.selectEngine(.ai)
        await waitUntil { core.provider.count == 7 }
        coordinator.close()
        coordinator.show()
        core.provider.yield(.text("closed"), at: 6)
        await waitUntil { core.provider.wasCancelled(at: 6) }
        precondition(coordinator.displayedResult == nil && coordinator.text.isEmpty && coordinator.activeEngine == .ai)
    }

    static func testFallback(_ coordinator: TranslationCoordinator, core: AppCore) async {
        coordinator.text = "fallback"
        coordinator.translate()
        await waitUntil { core.provider.count == 8 }
        core.provider.yield(.reasoning("discard this"), at: 7)
        core.provider.yield(.text("discard this too"), at: 7)
        core.provider.finish(at: 7, error: AIProviderError.responseFailed("AI failed"))
        await waitUntil { BaiduTranslationService.pending.count == 1 }
        precondition(coordinator.displayedEngine == .baidu && coordinator.activeEngine == .ai)
        precondition(coordinator.fallbackReason.contains("AI failed"))
        precondition(coordinator.reasoning == nil && coordinator.partial == nil)
        BaiduTranslationService.fail(index: 0, error: .unavailable)
        await waitUntil { AppleTranslationService.pending != nil }
        precondition(coordinator.displayedEngine == .apple && coordinator.fallbackReason.contains("Baidu"))
        AppleTranslationService.finish(text: "后备")
        await waitUntil { coordinator.result?.provider == .apple }
        precondition(coordinator.result?.text == "后备" && coordinator.fallbackReason.contains("AI failed"))

        core.translationModel = nil
        BaiduTranslationService.stored = nil
        coordinator.translate()
        await waitUntil { AppleTranslationService.pending != nil }
        precondition(coordinator.requiresConfiguration && BaiduTranslationService.pending.count == 1)
        coordinator.text = "new edit"
        AppleTranslationService.finish(text: "stale Apple")
        await waitUntil { AppleTranslationService.completed == 3 }
        precondition(coordinator.displayedResult == nil && coordinator.fallbackReason.isEmpty)

        core.translationSettings.fallbackToTraditional = false
        coordinator.translate()
        await waitUntil { !coordinator.isTranslating }
        precondition(coordinator.requiresConfiguration && coordinator.message.contains("No AI provider configured"))
        precondition(AppleTranslationService.pending == nil && BaiduTranslationService.pending.count == 1)
        core.translationSettings.fallbackToTraditional = true
    }

    static func testTraditional(_ coordinator: TranslationCoordinator, core: AppCore) async {
        core.translationSettings.defaultEngine = .baidu
        BaiduTranslationService.stored = .init(appID: "fixture", secret: "fixture")
        coordinator.close()
        coordinator.show()
        precondition(coordinator.activeEngine == .baidu && coordinator.text.isEmpty)
        coordinator.text = "first"
        coordinator.translate()
        await waitUntil { BaiduTranslationService.pending.count == 2 }
        coordinator.text = "second"
        coordinator.translate()
        await waitUntil { BaiduTranslationService.pending.count == 3 }
        BaiduTranslationService.finish(index: 1, text: "stale")
        await waitUntil { BaiduTranslationService.completed == 1 }
        precondition(coordinator.result == nil && coordinator.isTranslating)
        BaiduTranslationService.finish(index: 2, text: "current")
        await waitUntil { coordinator.result?.text == "current" }
        precondition(coordinator.result?.provider == .baidu && !coordinator.isTranslating)
        coordinator.browseHistory(older: true)
        coordinator.swapLanguages()
        precondition(coordinator.text == "current" && coordinator.source == "zh" && coordinator.destination == "en")

        coordinator.text = " "
        coordinator.translate()
        precondition(!coordinator.message.isEmpty && !coordinator.isTranslating)
        precondition(BaiduTranslationService.pending.count == 3 && AppleTranslationService.pending == nil)
    }

    static func testPreferences(_ defaults: UserDefaults) {
        let store = TranslationSettingsStore(defaults: defaults)
        precondition(store.defaultEngine == .baidu && store.fallbackToTraditional && store.model == nil)
        let route = AIModelSelection.api(connection: UUID(), model: "fixture", effort: "high")
        store.model = route
        store.systemPrompt = "system"
        store.userPrompt = "user"
        let reloaded = TranslationSettingsStore(defaults: defaults)
        precondition(reloaded.model == route && reloaded.systemTemplate == "system" && reloaded.userTemplate == "user")
        reloaded.repairAPIModel(against: [])
        precondition(reloaded.model == nil && TranslationSettingsStore(defaults: defaults).model == nil)
    }

    static func waitUntil(_ condition: () -> Bool) async {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while !condition() {
            precondition(ContinuousClock.now < deadline, "Timed out waiting for the coordinator")
            await Task.yield()
        }
    }
}

@MainActor
final class AppCore {
    enum Tone { case danger }
    let defaults = UserDefaults(suiteName: "translation-session-\(UUID())")!
    let translationSettings: TranslationSettingsStore
    let provider = StreamProvider()
    let settingsCoordinator = SettingsCoordinator()
    var translationModel: AIModelSelection? = .codex(model: "fixture", effort: "high")
    var translationModelLabel: String? { translationModel.map { _ in "Fixture · High" } }
    var reports: [String] = []

    init() {
        translationSettings = TranslationSettingsStore(defaults: defaults)
        precondition(translationSettings.defaultEngine == .ai && translationSettings.fallbackToTraditional)
    }

    func prepareTranslationAI() -> Task<Void, Never>? { nil }

    func translationProvider() throws -> any AIProvider {
        guard translationModel != nil else { throw AIProviderError.unavailable("No AI provider configured") }
        return provider
    }

    func showMessage(_ message: String, tone: Tone? = nil) { reports.append(message) }
}

final class StreamProvider: AIProvider {
    private struct State {
        var turns: [(request: AIRequest, continuation: AIProviderStream.Continuation)] = []
        var cancelled: Set<Int> = []
    }

    private let state = Mutex(State())
    var count: Int { state.withLock { $0.turns.count } }

    func stream(_ request: AIRequest) -> AIProviderStream {
        let (stream, continuation) = AIProviderStream.makeStream()
        let index = state.withLock { state in
            state.turns.append((request, continuation))
            return state.turns.count - 1
        }
        continuation.onTermination = { [weak self] termination in
            guard case .cancelled = termination else { return }
            self?.state.withLock { _ = $0.cancelled.insert(index) }
        }
        return stream
    }

    func request(at index: Int) -> AIRequest { state.withLock { $0.turns[index].request } }
    func wasCancelled(at index: Int) -> Bool { state.withLock { $0.cancelled.contains(index) } }

    func yield(_ event: AIStreamEvent, at index: Int) {
        _ = state.withLock { $0.turns[index].continuation }.yield(event)
    }

    func finish(at index: Int, error: (any Error)? = nil) {
        state.withLock { $0.turns[index].continuation }.finish(throwing: error)
    }
}

@MainActor
final class PaletteCoordinator {
    var targetApp: NSRunningApplication?
    func hidePalette(restoreFocus: Bool) { targetApp = nil }
}

@MainActor
final class TextInjector {
    var pending: CheckedContinuation<String?, Never>?
    var copyCalls = 0
    var copiesCompleted = 0

    func copySelection(from targetApp: NSRunningApplication?, promptForAccessibility: Bool) async -> String? {
        precondition(!promptForAccessibility && targetApp != nil)
        copyCalls += 1
        let copied = await withCheckedContinuation { pending = $0 }
        copiesCompleted += 1
        return copied
    }

    func finishCopy(_ text: String?) {
        pending?.resume(returning: text)
        pending = nil
    }

    func replaceSelection(
        with text: String, in target: NSRunningApplication,
        onDelivered: @escaping @MainActor () -> Void, onFailed: @escaping @MainActor () -> Void
    ) { preconditionFailure("No system input is allowed in this harness") }
}

enum SettingsTab { case translation }

@MainActor
final class SettingsCoordinator {
    func showSettings(tab: SettingsTab) {}
}

@MainActor
final class TranslationPanelController {
    static var isVisible = false
    static var selection = NSRange(location: 0, length: 0)
    var sourceSelection: NSRange { Self.selection }
    func show(_ coordinator: TranslationCoordinator) { Self.isVisible = true }
    func presentSource(_ text: String, selection: NSRange) { Self.selection = selection }
    func setExpanded(_ expanded: Bool) -> Bool { expanded }
    func dismiss() { Self.isVisible = false }
    func focus() {}
}

@MainActor
enum Paster {
    static func copyPlainText(_ text: String) { preconditionFailure("No shared clipboard writes") }
}

@MainActor
enum Permissions {
    static var trusted = false
    static var promptCount = 0
    static func isAccessibilityTrusted() -> Bool { trusted }
    static func ensureAccessibility() -> Bool { promptCount += 1; return false }
}

@MainActor
enum AccessibilityText {
    enum Selection { case text(String), empty, unreadable }
    static var selection: Selection = .empty
    static var reads = 0
    static func read(in app: NSRunningApplication) -> Selection {
        precondition(TranslationPanelController.isVisible)
        reads += 1
        return selection
    }
}

@MainActor
enum BaiduTranslationService {
    struct Credentials {
        let appID: String
        let secret: String
    }

    static var pending: [CheckedContinuation<TranslationResult, any Error>] = []
    static var completed = 0
    static var stored: Credentials? = Credentials(appID: "fixture", secret: "fixture")
    static func credentials() async throws -> Credentials? { stored }

    static func translate(
        text: String, source: String, target: String, credentials: Credentials
    ) async throws -> TranslationResult {
        let result = try await withCheckedThrowingContinuation { pending.append($0) }
        completed += 1
        return result
    }

    static func fail(index: Int, error: BaiduTranslation.Failure) {
        pending[index].resume(throwing: error)
    }

    static func finish(index: Int, text: String) {
        pending[index].resume(returning: TranslationResult(
            original: "second", paragraphs: [.init(source: "second", text: text)], source: "en", target: "zh",
            provider: .baidu))
    }
}

@MainActor
enum AppleTranslationService {
    enum Failure: String, Error { case unsupportedLanguage }
    static var pending: CheckedContinuation<TranslationResult, any Error>?
    static var completed = 0

    static func translate(text: String, source: String, target: String) async throws -> TranslationResult {
        let result = try await withCheckedThrowingContinuation { pending = $0 }
        completed += 1
        return result
    }

    static func finish(text: String) {
        pending?.resume(returning: TranslationResult(
            original: "apple", paragraphs: [.init(source: "apple", text: text)], source: "en", target: "zh",
            provider: .apple))
        pending = nil
    }
}

enum Theme {
    enum Size {
        static let translationTextDefault: CGFloat = 15
        static let translationTextMinimum: CGFloat = 12
        static let translationTextMaximum: CGFloat = 26
    }
}
