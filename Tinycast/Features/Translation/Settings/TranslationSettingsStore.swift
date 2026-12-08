import Foundation
import Observation

@MainActor
@Observable
final class TranslationSettingsStore {
    private let defaults: UserDefaults

    var defaultEngine: TranslationEngine {
        didSet { defaults.set(defaultEngine.rawValue, forKey: AppSettingsKey.translationDefaultEngine.rawValue) }
    }
    var fallbackToTraditional: Bool {
        didSet { defaults.set(fallbackToTraditional, forKey: AppSettingsKey.translationFallbackToTraditional.rawValue) }
    }
    var model: AIModelSelection? {
        didSet {
            let data = model.flatMap { try? JSONEncoder().encode($0) }
            defaults.set(data, forKey: AppSettingsKey.translationModel.rawValue)
        }
    }
    var systemPrompt: String {
        didSet { defaults.set(systemPrompt, forKey: AppSettingsKey.translationSystemPrompt.rawValue) }
    }
    var userPrompt: String {
        didSet { defaults.set(userPrompt, forKey: AppSettingsKey.translationUserPrompt.rawValue) }
    }

    var systemTemplate: String { systemPrompt.isEmpty ? TranslationPrompt.defaultSystem : systemPrompt }
    var userTemplate: String { userPrompt.isEmpty ? TranslationPrompt.defaultUser : userPrompt }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaultEngine = defaults.string(forKey: AppSettingsKey.translationDefaultEngine.rawValue)
            .flatMap(TranslationEngine.init(rawValue:)) ?? .ai
        fallbackToTraditional = defaults.object(forKey: AppSettingsKey.translationFallbackToTraditional.rawValue)
            as? Bool ?? true
        model = defaults.data(forKey: AppSettingsKey.translationModel.rawValue)
            .flatMap { try? JSONDecoder().decode(AIModelSelection.self, from: $0) }
        systemPrompt = defaults.string(forKey: AppSettingsKey.translationSystemPrompt.rawValue) ?? ""
        userPrompt = defaults.string(forKey: AppSettingsKey.translationUserPrompt.rawValue) ?? ""
    }

    func repairAPIModel(against connections: [AIConnection]) {
        guard case .api(let id, let name, let effort) = model else { return }
        guard let connection = connections.first(where: { $0.id == id && $0.models.contains(name) }) else {
            model = nil
            return
        }
        let resolved = connection.offeredEffort(effort, for: name)
        if resolved != effort { model = model?.withEffort(resolved) }
    }
}
