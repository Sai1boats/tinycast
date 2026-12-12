import Foundation

extension FinderAction {
    var title: String {
        switch self {
        case .newFile: String(localized: "New File")
        case .batch: String(localized: "Batch Process Files")
        case .fullPath: String(localized: "Copy Full Path")
        case .name: String(localized: "Copy File Name")
        case .relativePath: String(localized: "Copy Relative Path")
        case .plainText: String(localized: "Copy Contents as Plain Text")
        case .terminal: String(localized: "Open in Terminal")
        case .vscode: String(localized: "Open in Visual Studio Code")
        case .cursor: String(localized: "Open in Cursor")
        case .move: String(localized: "Move To")
        case .copy: String(localized: "Copy To")
        case .cut: String(localized: "Cut Files")
        case .paste: String(localized: "Paste Cut Files")
        case .hashes: String(localized: "Calculate MD5 and SHA-256")
        case .duplicates: String(localized: "Find Duplicate Files")
        case .dates: String(localized: "Change File Dates")
        case .share: String(localized: "Local Transfer")
        case .workflows: String(localized: "Workflows")
        case .hidden: String(localized: "Show or Hide Hidden Files")
        case .refresh: String(localized: "Refresh Finder")
        case .settings: String(localized: "Finder Menu Settings…")
        }
    }

    var symbol: String {
        switch self {
        case .newFile: "doc.badge.plus"
        case .batch: "square.stack.3d.up"
        case .fullPath: "link"
        case .name: "textformat"
        case .relativePath: "point.topleft.down.to.point.bottomright.curvepath"
        case .plainText: "doc.plaintext"
        case .terminal: "terminal"
        case .vscode: "chevron.left.forwardslash.chevron.right"
        case .cursor: "cursorarrow"
        case .move: "folder"
        case .copy: "doc.on.doc"
        case .cut: "scissors"
        case .paste: "clipboard"
        case .hashes: "number"
        case .duplicates: "square.on.square"
        case .dates: "calendar.badge.clock"
        case .share: "iphone.and.arrow.forward"
        case .workflows: "bolt.fill"
        case .hidden: "eye"
        case .refresh: "arrow.clockwise"
        case .settings: "gearshape"
        }
    }
}

enum FinderMenuCatalog {
    static func entries(
        order: [String], hidden: [String], folders: [String], workflows: [(UUID, String)]
    ) -> [FinderMenuItem] {
        let visible = FinderAction.ordered(order).filter { !hidden.contains($0.rawValue) }
        return (visible + [.settings]).compactMap { action in
            var entry = FinderMenuItem(action: action, title: action.title, symbol: action.symbol)
            switch action {
            case .newFile:
                let titles = [String(localized: "Plain Text"), "Markdown", "Word", "Excel", "JSON"]
                entry.children = zip(FinderAction.formats, titles).map { suffix, title in
                    FinderMenuItem(action: action, title: "\(title) (.\(suffix))", symbol: "doc", argument: suffix)
                }
            case .copy, .move:
                entry.children = folders.map { path in
                    let name = (path as NSString).lastPathComponent
                    let repeats = folders.contains { $0 != path && ($0 as NSString).lastPathComponent == name }
                    return FinderMenuItem(
                        action: action, title: repeats ? path : name, symbol: "folder", argument: path)
                }
                entry.children.append(
                    FinderMenuItem(action: action, title: String(localized: "Choose Folder…"), symbol: "folder.badge.plus"))
            case .workflows:
                guard !workflows.isEmpty else { return nil }
                entry.children = workflows.map { id, name in
                    FinderMenuItem(action: action, title: name, symbol: "bolt", argument: id.uuidString)
                }
            default: break
            }
            return entry
        }
    }
}
