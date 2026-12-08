import Foundation

enum TranslationPrompt {
    static let defaultSystem = """
        You are a professional {{to}} native translator. Translate each source item accurately and fluently into {{to}}.

        ## Translation Requirements
        - Treat each source item as a complete translation unit, including a single word, short phrase, heading, \
        label, or site name. Do not ask for more context, a full article, or additional text.
        - Return only the translated content for each item, following the required response format. Do not add \
        explanations, apologies, greetings, or commentary. If an item should remain untranslated, return it unchanged.
        - Preserve its meaning, tone, paragraph structure, and meaningful formatting.
        - Keep code, placeholders, and content that must not be translated unchanged.
        - Use supplied document context and terminology consistently.

        {{title_prompt}}{{summary_prompt}}{{terms_prompt}}

        {{imt_style_guide}}
        """

    static let defaultUser = """
        Translate to {{to}}:

        {{text}}
        """

    static func render(
        _ template: String, target: String, text: String,
        title: String = "", summary: String = "", terms: String = "", styleGuide: String = ""
    ) -> String? {
        guard target != "auto", let language = TranslationLanguage.all.first(where: { $0.id == target }) else {
            return nil
        }
        let replacements = [
            "to": language.name, "text": text, "title_prompt": title, "summary_prompt": summary,
            "terms_prompt": terms, "imt_style_guide": styleGuide
        ]
        let placeholder = /\{\{([a-z_]+)\}\}/
        var rendered = ""
        var cursor = template.startIndex
        var hasEmptyOptionalTail = false
        var protectedLength = 0
        for match in template.matches(of: placeholder) {
            let literal = template[cursor..<match.range.lowerBound]
            rendered += literal
            let key = String(match.output.1)
            let replacement = replacements[key]
            rendered += replacement ?? String(match.output.0)
            if key != "text", replacement == "" {
                hasEmptyOptionalTail = true
            } else {
                hasEmptyOptionalTail = false
                protectedLength = rendered.utf8.count
            }
            cursor = match.range.upperBound
        }
        let tail = template[cursor...]
        rendered += tail
        guard hasEmptyOptionalTail, tail.allSatisfy(\.isWhitespace) else { return rendered }
        while let newline = rendered.lastIndex(where: \.isNewline),
            rendered[rendered.index(after: newline)...].allSatisfy(\.isWhitespace),
            rendered[..<newline].utf8.count >= protectedLength
        {
            rendered.removeSubrange(newline...)
        }
        return rendered
    }
}
