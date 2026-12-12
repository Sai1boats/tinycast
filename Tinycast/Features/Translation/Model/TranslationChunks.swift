import Foundation

enum TranslationChunks {
    static let requestLimit = 6000
    static let maximumChunks = 10
    static let totalLimit = requestLimit * maximumChunks

    static func split(_ text: String) throws -> [String] {
        guard text.utf8.count <= totalLimit else { throw BaiduTranslation.Failure.tooLong }
        guard !text.allSatisfy(\.isWhitespace) else { return [] }
        if let chunks = split(text, prefersBreaks: true) ?? split(text, prefersBreaks: false) { return chunks }
        throw BaiduTranslation.Failure.tooLong
    }

    private static func split(_ text: String, prefersBreaks: Bool) -> [String]? {
        var chunks: [String] = []
        var start = text.startIndex
        while start < text.endIndex {
            guard chunks.count < maximumChunks else { return nil }
            var end = start
            var size = 0
            var lineBreak: String.Index?
            var sentenceBreak: String.Index?
            while end < text.endIndex {
                let next = text.index(after: end)
                size += text[end..<next].utf8.count
                guard size <= requestLimit else { break }
                let character = text[end]
                if prefersBreaks {
                    if character.isNewline { lineBreak = next }
                    if "。！？；.!?;".contains(character) { sentenceBreak = next }
                }
                end = next
            }
            guard start < end else { return nil }
            let breakAt = end == text.endIndex ? end : lineBreak ?? sentenceBreak ?? end
            chunks.append(String(text[start..<breakAt]))
            start = breakAt
        }
        return chunks
    }
}
