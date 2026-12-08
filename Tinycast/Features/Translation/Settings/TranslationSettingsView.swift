import SwiftUI

struct TranslationSettingsView: View {
    @Environment(AppCore.self) private var core
    @Environment(TranslationSettingsStore.self) private var store
    @Environment(AISettingsStore.self) private var ai
    @Environment(SettingsNavigationState.self) private var navigation

    var body: some View {
        Form {
            FeatureCommandsSection(
                owner: .translation, anchor: .translationCommands,
                footer: "Quick Translate translates selected text automatically or opens an editor for manual input.")
            engineSection
            aiSection
            promptsSection
            TranslationBaiduSettings()
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.translation)
        .onAppear { core.setTranslationSettingsVisible(true) }
        .onDisappear { core.setTranslationSettingsVisible(false) }
    }

    private var engineSection: some View {
        @Bindable var store = store
        return Section {
            Picker(selection: $store.defaultEngine) {
                ForEach(TranslationEngine.allCases) { engine in
                    Text(engine.title).tag(engine)
                }
            } label: {
                SettingsRowTitle(.translationEngine, "Default Engine")
            }
            Toggle(isOn: $store.fallbackToTraditional) {
                SettingsRowTitle(.translationEngine, "Fall back to traditional translation")
                Text("Use Baidu or Apple Translation when AI is unavailable.")
            }
        } header: {
            SettingsSectionHeader(.translationEngine)
        }
    }

    private var aiSection: some View {
        Section {
            AIModelSelectionRows(
                selection: store.model,
                inheritedTitle: String(localized: "Follow AI Default"),
                select: { store.model = $0 },
                modelLabel: { SettingsRowTitle(.translationAI, "Model") },
                effortLabel: { SettingsRowTitle(.translationAI, "Reasoning effort") })
            if (store.model ?? ai.defaultModel) == nil {
                Button("Open AI Settings…") { navigation.select(.ai) }
            }
        } header: {
            SettingsSectionHeader(.translationAI)
        } footer: {
            Text("Quick Translate sends text to the selected AI model. Follow AI Default uses the model set in AI settings.")
        }
    }

    private var promptsSection: some View {
        @Bindable var store = store
        return Section {
            DisclosureGroup("Customize prompts") {
                promptEditor(
                    "System Prompt", text: $store.systemPrompt,
                    defaultTemplate: TranslationPrompt.defaultSystem, height: 180)
                promptEditor(
                    "User Prompt", text: $store.userPrompt,
                    defaultTemplate: TranslationPrompt.defaultUser, height: 76)
                Text("Use {{to}} for the target language and {{text}} for the source text.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Reset to Defaults") {
                    store.systemPrompt = ""
                    store.userPrompt = ""
                }
            }
        } header: {
            SettingsSectionHeader(.translationPrompts)
        }
    }

    private func promptEditor(
        _ title: LocalizedStringResource, text: Binding<String>, defaultTemplate: String, height: CGFloat
    ) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text(title)
            TextEditor(text: Binding(
                get: { text.wrappedValue.isEmpty ? defaultTemplate : text.wrappedValue },
                set: { text.wrappedValue = $0 }))
                .font(.system(.callout, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(Theme.Spacing.sm)
                .frame(height: height)
                .background(Theme.Colors.cardFill, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
                .accessibilityLabel(Text(title))
        }
    }
}

private struct TranslationBaiduSettings: View {
    @State private var appID = ""
    @State private var secret = ""
    @State private var hasCredentials = false
    @State private var isBusy = true
    @State private var errorMessage: String?

    var body: some View {
        Section {
            TextField("Baidu APP ID", text: $appID)
                .autocorrectionDisabled()
            RevealableSecureField(title: String(localized: "Baidu Secret"), text: $secret)
            HStack {
                Button("Save Credentials") { update(credentials) }
                    .settingsEnabled(!credentials.appID.isEmpty && !credentials.secret.isEmpty)
                Button("Clear Credentials", role: .destructive) { update(nil) }
                    .settingsEnabled(hasCredentials || errorMessage != nil)
            }
            .buttonStyle(.bordered)
            if let errorMessage {
                Text(errorMessage).foregroundStyle(Theme.Colors.destructive)
            }
        } header: {
            SettingsSectionHeader(.translationTraditional)
        } footer: {
            Text("Apple Translation uses installed language pairs on this Mac.")
            Text("Baidu credentials stay in Keychain. Translating with Baidu sends your text to its service.")
        }
        .settingsEnabled(!isBusy)
        .task {
            defer { isBusy = false }
            do {
                let stored = try await BaiduTranslationService.credentials()
                guard !Task.isCancelled else { return }
                appID = stored?.appID ?? ""
                secret = stored?.secret ?? ""
                hasCredentials = stored != nil
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
            }
        }
    }

    private var credentials: BaiduTranslationService.Credentials {
        .init(
            appID: appID.trimmingCharacters(in: .whitespacesAndNewlines),
            secret: secret.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func update(_ value: BaiduTranslationService.Credentials?) {
        guard !isBusy else { return }
        isBusy = true
        errorMessage = nil
        Task {
            defer { isBusy = false }
            do {
                if let value {
                    try await BaiduTranslationService.save(value)
                } else {
                    try await BaiduTranslationService.clearCredentials()
                }
                appID = value?.appID ?? ""
                secret = value?.secret ?? ""
                hasCredentials = value != nil
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
