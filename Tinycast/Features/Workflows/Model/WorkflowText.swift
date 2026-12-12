import Foundation

enum WorkflowText {
    static let maximumBytes = 1_048_576

    static func finderInput(_ files: [URL]) throws -> String {
        guard !files.isEmpty else { throw WorkflowFailure.unavailableInput }
        var text = ""
        for file in files {
            guard file.isFileURL else { throw WorkflowFailure.unavailableInput }
            let path = file.path(percentEncoded: false)
            if !text.isEmpty { text.append("\n") }
            guard text.utf8.count + path.utf8.count <= maximumBytes else { throw WorkflowFailure.textTooLarge }
            text.append(path)
        }
        return text
    }

    @concurrent
    static func transform(_ text: String, using kind: WorkflowStep.Kind) async -> String {
        guard !text.isEmpty else { return text }
        var lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        let hasTrailingNewline = lines.last?.isEmpty == true
        if hasTrailingNewline { lines.removeLast() }
        switch kind {
        case .removeBlankLines:
            lines = lines.filter { !$0.allSatisfy(\.isWhitespace) }
        case .removeDuplicateLines:
            var seen: Set<Substring> = []
            lines = lines.filter { seen.insert($0).inserted }
        case .sortLines:
            lines.sort()
        default:
            return text
        }
        if hasTrailingNewline, !lines.isEmpty { lines.append("") }
        return lines.joined(separator: "\n")
    }
}
