import AppKit
import SwiftUI

struct LocalTransferView: View {
    @Environment(LocalTransferCoordinator.self) private var coordinator

    var body: some View {
        FocusPanel(title: String(localized: "Local Transfer"), symbol: "arrow.left.arrow.right",
                   close: coordinator.close) {
            if !coordinator.selectedFiles.isEmpty {
                if let session = coordinator.session, case .active(let url) = session.state {
                    LocalTransferPairingView(url: url, deadline: session.deadline).id(url)
                } else {
                    setupCard
                }
                selectionCard
            } else if let session = coordinator.session, case .active(let url) = session.state {
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                        LocalTransferPairingView(url: url, deadline: session.deadline).id(url)
                        HStack(alignment: .top, spacing: Theme.Spacing.xl) {
                            sendCard(session)
                            receiveCard(session)
                        }
                    }
                    .padding(.bottom, Theme.Spacing.sm)
                }
            } else {
                @Bindable var coordinator = coordinator
                setupCard
                UtilityEditorPane(
                    title: String(localized: "Text to Share"), text: $coordinator.draft, editable: true,
                    detail: String(localized: "Up to 32 MiB per file or 64 KiB of text."))
                Text("Your draft stays on this Mac until you choose Send Text.")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            if let error = coordinator.error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.destructive)
                    .textSelection(.enabled)
            }
            actions
            if let notice = coordinator.notice {
                Text(notice)
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .onChange(of: coordinator.session?.state) {
            if case .ended = coordinator.session?.state { coordinator.sessionDidEnd() }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)) { _ in
            coordinator.stop()
        }
    }

    private var selectionCard: some View {
        UtilityCard(title: Text("Selected in Finder"), detail: String(localized: "32 MiB per file, 64 MiB total")) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    ForEach(coordinator.selectedFiles.enumerated(), id: \.offset) { index, file in
                        HStack {
                            Text(verbatim: file.path(percentEncoded: false))
                                .font(.body.monospaced())
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button("Remove") { coordinator.removeFile(at: index) }
                                .disabled(coordinator.working)
                        }
                    }
                }
            }
        }
    }

    private var setupCard: some View {
        @Bindable var coordinator = coordinator
        return UtilityCard(title: Text("On This Network")) {
            switch coordinator.session?.state {
            case .starting:
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Starting local sharing…")
                }
            case .ended(.expired):
                Text("Session expired. Start sharing to get a new link.")
            case .ended(.networkUnavailable):
                Text("Local network unavailable. Check your network connection and Local Network access in System Settings.")
            case .ended(.stopped):
                Text("Sharing stopped.")
            case .active, nil:
                Text("Share files and text with a phone on the same Wi-Fi or Ethernet network.")
            }
            Text("Use a trusted local network. Transfers are not encrypted.")
                .foregroundStyle(Theme.Colors.textSecondary)
            if !coordinator.networks.isEmpty {
                Picker("Local Address", selection: $coordinator.selectedNetwork) {
                    ForEach(coordinator.networks, id: \.self) { network in
                        Text(verbatim: network.host).tag(Optional(network))
                    }
                }
                .disabled(coordinator.working || coordinator.session?.state == .starting)
            } else {
                Text("No local network found. Connect to Wi-Fi or Ethernet and try again.")
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
    }

    private func sendCard(_ session: LocalTransferSession) -> some View {
        @Bindable var coordinator = coordinator
        return UtilityCard(title: Text("Send to Phone")) {
            TextEditor(text: $coordinator.draft)
                .font(.body)
                .scrollContentBackground(.hidden)
                .frame(height: Theme.Size.utilityFocusPaneMinimum)
                .padding(Theme.Spacing.sm)
                .utilityCardSurface()
                .accessibilityLabel(Text("Text to Share"))
            Text("Up to 32 MiB per file or 64 KiB of text.")
                .font(.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
            ForEach(session.outgoing) { item in
                Divider()
                LocalTransferItemView(item: item) {
                    Button("Remove") { session.removeOutgoing(item.id) }
                }
            }
        }
    }

    private func receiveCard(_ session: LocalTransferSession) -> some View {
        UtilityCard(title: Text("Receive from Phone")) {
            if session.incoming.isEmpty {
                Text("Anything sent from the phone appears here.")
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(session.incoming) { item in
                LocalTransferItemView(item: item) {
                    if item.kind == .file {
                        Button("Save File…") { coordinator.save(item) }
                            .disabled(coordinator.working)
                    } else {
                        Button("Copy Text") { coordinator.copyText(item) }
                    }
                    Button("Dismiss") { session.removeIncoming(item.id) }
                        .disabled(coordinator.working)
                }
                if item.id != session.incoming.last?.id { Divider() }
            }
        }
    }

    private var actions: some View {
        UtilityActionBar {
            if !coordinator.selectedFiles.isEmpty {
                Button("Share Selected Files") { coordinator.shareSelection() }
                    .disabled(coordinator.working || coordinator.session?.state == .starting
                              || (coordinator.session?.isActive != true && coordinator.selectedNetwork == nil))
                Button("Cancel") { coordinator.clearSelection() }
                    .disabled(coordinator.working)
                if coordinator.session?.isActive != true {
                    Button("Refresh") { coordinator.refreshNetworks() }
                        .disabled(coordinator.working || coordinator.session?.state == .starting)
                }
            } else if let session = coordinator.session, case .active = session.state {
                Button("Send Text") { coordinator.shareText() }
                    .disabled(coordinator.working || !session.canShare
                              || coordinator.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Share File…") { coordinator.chooseFile() }
                    .disabled(coordinator.working || !session.canShare)
            } else if coordinator.session?.state != .starting {
                Button("Start Sharing") { coordinator.start() }
                    .disabled(coordinator.selectedNetwork == nil)
                    .keyboardShortcut(.return, modifiers: .command)
                Button("Refresh") { coordinator.refreshNetworks() }
                    .keyboardShortcut("r")
            }
        } actions: {
            if coordinator.session?.state == .starting {
                Button("Stop Sharing") { coordinator.stop() }
            } else if let session = coordinator.session, case .active(let url) = session.state {
                Button("Stop Sharing") { coordinator.stop() }
                Button("Copy Link") { coordinator.copyLink(url) }
            }
        }
    }
}
