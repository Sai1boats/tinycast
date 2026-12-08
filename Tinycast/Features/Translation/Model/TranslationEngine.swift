import Foundation

enum TranslationEngine: String, CaseIterable, Codable, Identifiable, Sendable {
    case ai, baidu, apple

    var id: Self { self }

    var title: String {
        switch self {
        case .ai: String(localized: "AI Translation")
        case .baidu: String(localized: "Baidu Translate")
        case .apple: String(localized: "Apple Translation")
        }
    }

    var symbol: String {
        switch self {
        case .ai: "sparkles"
        case .baidu: "translate"
        case .apple: "apple.logo"
        }
    }

    static func resolve(override: Self?, defaultEngine: Self) -> Self {
        override ?? defaultEngine
    }

    func fallback(after error: any Error, aiFallbackEnabled: Bool, hasBaiduCredentials: Bool) -> Self? {
        guard BaiduTranslation.allowsFallback(after: error) else { return nil }
        switch self {
        case .ai where aiFallbackEnabled: return hasBaiduCredentials ? .baidu : .apple
        case .baidu: return .apple
        case .ai, .apple: return nil
        }
    }
}
