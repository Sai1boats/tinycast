import SwiftUI

@MainActor
protocol RemoteSyncReporting: AnyObject {
    var isEnabled: Bool { get }
    var status: RemoteSyncStatus { get }
    var statusDetail: String { get }
    func syncNow()
}

enum RemoteSyncStatus {
    case disabled, setup, ready, syncing, synced, failed

    var title: String {
        switch self {
        case .disabled: String(localized: "Off")
        case .setup: String(localized: "Setup required")
        case .ready: String(localized: "Ready")
        case .syncing: String(localized: "Syncing…")
        case .synced: String(localized: "Synced")
        case .failed: String(localized: "Sync failed")
        }
    }

    var symbol: String {
        switch self {
        case .setup, .failed: "exclamationmark.icloud"
        case .synced: "checkmark.icloud"
        default: "arrow.triangle.2.circlepath"
        }
    }
}

struct RemoteSyncIndicator: View {
    let store: (any RemoteSyncReporting)?

    var body: some View {
        if let store, store.isEnabled {
            let failed = store.status == .failed
            let setup = store.status == .setup
            Button(action: store.syncNow) {
                HStack(spacing: Theme.Spacing.xs) {
                    Image(systemName: store.status.symbol)
                    if failed || setup {
                        Text(failed ? String(localized: "Retry") : store.status.title).lineLimit(1)
                    }
                }
                .font(.caption)
                .foregroundStyle(failed || setup ? Color.orange : Theme.Colors.textSecondary)
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, Theme.Spacing.xs)
                .background(Theme.Colors.controlSurface, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(store.status == .syncing || setup)
            .help(store.statusDetail)
            .accessibilityLabel(failed ? String(localized: "Retry") : String(localized: "Sync Now"))
            .accessibilityValue(store.statusDetail)
        }
    }
}
