import SwiftUI

struct UtilityWindowView: View {
    @Environment(UtilityCoordinator.self) private var coordinator
    let tool: UtilityTool
    var developerSession: DeveloperToolSession?

    private var symbol: String {
        switch tool {
        case .json: "curlybraces"
        case .timestamp: "clock.arrow.2.circlepath"
        case .currency: "dollarsign.arrow.circlepath"
        case .urlCodec: "link"
        case .base64: "arrow.left.arrow.right"
        case .uuid: "number"
        case .hash: "number.square"
        case .jwt: "key.horizontal"
        case .textDiff: "doc.text.magnifyingglass"
        }
    }

    var body: some View {
        FocusPanel(
            title: NSLocalizedString(tool.title, comment: "Utility title"), symbol: symbol,
            close: { coordinator.close(tool) }
        ) {
            switch tool {
            case .json: JSONToolView()
            case .timestamp: TimestampToolView()
            case .currency: CurrencyToolView()
            case .urlCodec, .base64, .uuid, .hash, .jwt, .textDiff:
                if let developerSession { DeveloperToolView(tool: tool).environment(developerSession) }
            }
        }
        .onDisappear { if !tool.isDeveloperTool { coordinator.disappear(tool) } }
    }
}
