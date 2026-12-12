import Foundation

enum NoteTaskSelection {
    static func title(in source: String, selection: NSRange) -> String? {
        let text = source as NSString
        guard selection.location != NSNotFound, selection.location >= 0, selection.location <= text.length,
            selection.length >= 0, selection.length <= text.length - selection.location
        else { return nil }
        let range = selection.length == 0 ? text.lineRange(for: selection) : selection
        let line = text.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty, !line.contains(where: \.isNewline) else { return nil }
        let markdown = NoteMarkdownParser.parse(line)
        guard let first = markdown.lines.first else { return nil }
        let title = NoteTitle.visibleText(of: first, in: markdown, text: line as NSString)
        return title.isEmpty ? nil : title
    }
}
