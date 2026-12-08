import SwiftUI

struct RemoteSyncSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(RemoteSyncStore.self) private var sync
    @Environment(\.openURL) private var openURL
    @State private var token = ""
    @State private var savedToken = ""
    @State private var message: String?
    @State private var testID: UUID?
    @State private var testing = false
    @State private var saving = false
    @State private var saveID: UUID?

    var body: some View {
        @Bindable var settings = settings
        Section {
            Toggle("Enable Remote Sync", isOn: $settings.remoteSyncEnabled)
            TextField("Server URL", text: $settings.remoteSyncServerURL)
                .autocorrectionDisabled()
            LabeledContent {
                RevealableSecureField(title: String(localized: "Sync Token"), text: $token)
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.leading)
                    .onSubmit(requestSave)
                Button("Save", action: requestSave).disabled(
                    saving || token == savedToken || settings.remoteSyncConfig.credentialScope == nil)
            } label: {
                SettingsRowTitle(.backupRemoteSync, "Sync Token")
            }
            TextField(
                "Trusted Certificate SHA-256", text: $settings.remoteSyncPinnedCertSHA256,
                prompt: Text("Optional")
            )
            .autocorrectionDisabled()
            TextField("Device Name", text: $settings.remoteSyncDeviceName)
            Toggle("Sync Notes", isOn: $settings.remoteSyncNotes)
            Toggle("Sync Todos", isOn: $settings.remoteSyncTodos)
            LabeledContent("Status") {
                VStack(alignment: .trailing, spacing: Theme.Spacing.xs) {
                    Label(sync.status.title, systemImage: sync.status.symbol)
                    if let detail = message ?? sync.lastError
                        ?? sync.lastSyncedAt.map({ _ in sync.statusDetail })
                    {
                        Text(verbatim: detail).font(.caption).foregroundStyle(Theme.Colors.textSecondary)
                    }
                }
            }
            HStack {
                Button("Test Connection") {
                    testing = true
                    message = nil
                    testID = UUID()
                }
                .disabled(testing || token != savedToken)
                Button("Sync Now", action: sync.syncNow)
                    .disabled(!sync.isEnabled || !sync.hasToken || sync.isSyncing)
            }
            HStack {
                Button("Open Notes PWA") { if let url = settings.remoteSyncConfig.notesPWA { openURL(url) } }
                Button("Open Todos PWA") { if let url = settings.remoteSyncConfig.todosPWA { openURL(url) } }
            }
            .disabled(settings.remoteSyncConfig.origin == nil)
        } header: {
            SettingsSectionHeader(.backupRemoteSync)
        }
        .task(id: settings.remoteSyncConfig.credentialScope) {
            testID = nil
            saveID = nil
            testing = false
            saving = false
            message = nil
            token = ""
            savedToken = ""
            sync.configure(settings.remoteSyncConfig)
            do {
                let existing = try await sync.storedToken()
                guard !Task.isCancelled else { return }
                savedToken = existing
                if token.isEmpty { token = existing }
            } catch {
                if !Task.isCancelled { message = error.localizedDescription }
            }
        }
        .task(id: saveID) {
            guard let id = saveID, let scope = settings.remoteSyncConfig.credentialScope else { return }
            let value = token.trimmingCharacters(in: .whitespacesAndNewlines)
            defer { if id == saveID { saving = false } }
            do {
                try await sync.saveToken(value, for: scope)
                guard !Task.isCancelled, settings.remoteSyncConfig.credentialScope == scope else { return }
                savedToken = value
                message = nil
            } catch {
                if !Task.isCancelled { message = error.localizedDescription }
            }
        }
        .task(id: testID) {
            guard let id = testID else { return }
            defer { if id == testID { testing = false } }
            do {
                let result = try await sync.testConnection()
                guard !Task.isCancelled, id == testID else { return }
                if result.verified {
                    message = String(localized: "Connected to Tinycast Sync \(result.health.version)")
                } else {
                    message = RemoteSyncClient.Failure.token.localizedDescription
                }
            } catch {
                if !Task.isCancelled, id == testID { message = error.localizedDescription }
            }
        }
    }

    private func requestSave() {
        guard !saving, settings.remoteSyncConfig.credentialScope != nil else { return }
        saving = true
        saveID = UUID()
    }
}
