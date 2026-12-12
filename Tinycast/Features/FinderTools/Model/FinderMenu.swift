import Foundation

enum FinderAction: String, Codable, CaseIterable, Sendable {
    case newFile, batch, fullPath, name, relativePath, plainText
    case terminal, vscode, cursor
    case move, copy, cut, paste
    case hashes, duplicates, dates, share, workflows
    case hidden, refresh, settings

    static let formats = ["txt", "md", "docx", "xlsx", "json"]
    static var configurable: [Self] { allCases.filter { $0 != .settings } }

    static func ordered(_ keys: [String]) -> [Self] {
        var remaining = configurable
        var result: [Self] = []
        for key in keys {
            if let index = remaining.firstIndex(where: { $0.rawValue == key }) {
                result.append(remaining.remove(at: index))
            }
        }
        return result + remaining
    }

    var needsSelection: Bool {
        switch self {
        case .batch, .move, .copy, .cut, .hashes, .dates, .share, .plainText: true
        default: false
        }
    }
}

struct FinderMenuItem: Codable, Equatable, Sendable {
    let action: FinderAction
    let title: String
    let symbol: String
    var argument: String?
    var children: [FinderMenuItem] = []

    func permits(_ command: FinderCommand) -> Bool {
        guard action == command.action, !title.isEmpty else { return false }
        if children.isEmpty { return argument == command.argument }
        return children.contains { $0.permits(command) }
    }
}

struct FinderCommand: Codable, Equatable, Sendable {
    let action: FinderAction
    let argument: String?
    let paths: [String]
    let folder: String
    let created: Date

    func isValid(in menu: [FinderMenuItem], now: Date) -> Bool {
        let age = now.timeIntervalSince(created)
        return age >= -1 && age < 45 && paths.count <= 10_000
            && (!action.needsSelection || !paths.isEmpty)
            && ([folder] + paths).allSatisfy { $0.hasPrefix("/") && !$0.utf8.contains(0) }
            && menu.contains { $0.permits(self) }
    }
}

enum FinderPath {
    static func relative(_ path: String, to root: String) -> String {
        let parts = path.split(separator: "/")
        let base = root.split(separator: "/")
        let common = zip(parts, base).prefix { $0 == $1 }.count
        let result = Array(repeating: "..", count: base.count - common)
            + parts.dropFirst(common).map(String.init)
        return result.isEmpty ? "." : result.joined(separator: "/")
    }

    static func folders(_ paths: [String], home: String) -> [String] {
        var seen: Set<String> = []
        return paths.compactMap { path in
            let full = path.hasPrefix("~/") ? home + String(path.dropFirst()) : path
            guard full.hasPrefix("/"), !full.utf8.contains(0), seen.insert(full).inserted else { return nil }
            return full
        }
    }
}
