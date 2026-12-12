import Foundation

struct TranslationResult: Equatable, Sendable {
    struct Paragraph: Equatable, Sendable {
        let source: String
        let text: String
        var lineEnding = ""

        var textWithEnding: String { text + lineEnding }
    }

    struct Line {
        let content: String
        let ending: String

        var isBlank: Bool { content.allSatisfy(\.isWhitespace) }
    }

    let original: String
    let paragraphs: [Paragraph]
    let source: String
    let target: String
    let provider: TranslationEngine
    var modelLabel: String?

    var text: String { paragraphs.map(\.textWithEnding).joined() }

    static func ai(
        original: String, text: String, source: String, target: String, modelLabel: String?, align: Bool = false
    ) -> Self {
        var paragraphs = [Paragraph(source: original, text: text)]
        if align {
            let lines = lines(in: original)
            let translated = Self.lines(in: text)
            if lines.count == translated.count {
                paragraphs = zip(lines, translated).map {
                    Paragraph(source: $0.content, text: $1.content, lineEnding: $1.ending)
                }
            }
        }
        return Self(
            original: original, paragraphs: paragraphs, source: source, target: target,
            provider: .ai, modelLabel: modelLabel)
    }

    static func lines(in text: String) -> [Line] {
        var lines: [Line] = []
        var start = text.startIndex
        var index = start
        while index < text.endIndex {
            let next = text.index(after: index)
            if text[index].isNewline {
                lines.append(Line(content: String(text[start..<index]), ending: String(text[index..<next])))
                start = next
            }
            index = next
        }
        if start < index { lines.append(Line(content: String(text[start..<index]), ending: "")) }
        return lines
    }

    static func append(_ next: [Paragraph], to paragraphs: inout [Paragraph]) {
        guard let first = next.first, let last = paragraphs.last, last.lineEnding.isEmpty else {
            paragraphs.append(contentsOf: next)
            return
        }
        paragraphs[paragraphs.count - 1] = Paragraph(
            source: last.source + first.source, text: last.text + first.text, lineEnding: first.lineEnding)
        paragraphs.append(contentsOf: next.dropFirst())
    }
}
