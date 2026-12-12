import AppKit

@MainActor
enum WorkflowSystemActions {
    static func openApplication(_ bundleID: String) async throws {
        let workspace = NSWorkspace.shared
        guard let app = workspace.urlForApplication(withBundleIdentifier: bundleID) else {
            throw WorkflowFailure.appUnavailable
        }
        do {
            _ = try await workspace.openApplication(at: app, configuration: .init())
        } catch {
            throw WorkflowFailure.appOpenFailed
        }
    }

    static func openWebsite(_ url: URL) async throws {
        do {
            _ = try await NSWorkspace.shared.open(url, configuration: .init())
        } catch {
            throw WorkflowFailure.websiteOpenFailed
        }
    }
}
