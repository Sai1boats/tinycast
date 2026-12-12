import Foundation

@main
struct TranslationTests {
    static func main() throws {
        let credentials = BaiduTranslationService.Credentials(appID: "2015063000000001", secret: "12345678")
        let request = try BaiduTranslationService.request(
            text: "apple", source: "en", target: "zh", credentials: credentials, salt: "1435660288")
        let body = String(bytes: request.httpBody ?? Data(), encoding: .utf8) ?? ""
        precondition(request.httpMethod == "POST")
        precondition(request.url?.scheme == "https")
        precondition(body.contains("sign=f89f9594663708c1605f3d736d01d2d4"))
        precondition(!body.contains("12345678"))
        let original = "你好 & + ? #\nworld"
        let unicodeRequest = try BaiduTranslationService.request(
            text: original, source: "auto", target: "en", credentials: credentials, salt: "test")
        var components = URLComponents()
        components.percentEncodedQuery = String(bytes: unicodeRequest.httpBody ?? Data(), encoding: .utf8)
        precondition(components.queryItems?.first { $0.name == "q" }?.value == original)
        precondition(components.percentEncodedQuery?.contains("%2B") == true)
        try BaiduTranslation.validate(String(repeating: "中", count: 2000), source: "auto", target: "zh")
        try BaiduTranslation.validateDocument(String(repeating: "中", count: 20000), source: "auto", target: "auto")
        for (text, target) in [("  \n ", "zh"), (String(repeating: "中", count: 20001), "zh"), ("hi", "invalid")] {
            do {
                try BaiduTranslation.validateDocument(text, source: "auto", target: target)
                preconditionFailure("Invalid document accepted")
            } catch is BaiduTranslation.Failure { }
        }
        for (text, source, target) in [(" ", "auto", "zh"), (String(repeating: "中", count: 2001), "auto", "zh"),
            ("hello", "auto", "auto"), ("hello", "invalid", "en")] {
            do {
                try BaiduTranslation.validate(text, source: source, target: target)
                preconditionFailure("Invalid translation request accepted")
            } catch is BaiduTranslation.Failure { }
        }
        let data = Data(#"{"from":"en","to":"zh","trans_result":[{"dst":"你好"},{"dst":"世界"}]}"#.utf8)
        let result = try BaiduTranslation.decode(data, original: "hello\nworld")
        precondition(result.text == "你好\n世界")
        precondition(result.source == "en" && result.target == "zh" && result.provider == .baidu)
        precondition(result.paragraphs.map(\.source) == ["hello", "world"])
        let spaced = try BaiduTranslation.decode(
            Data(#"{"from":"en","to":"zh","trans_result":[{"src":"a","dst":"甲"},{"src":"b","dst":"乙"}]}"#.utf8),
            original: "a\n\n  \nb")
        precondition(spaced.text == "甲\n\n\n乙", "blank source lines survive as blank paragraphs")
        let mixed = try BaiduTranslation.decode(data, original: "\r\nhello\r\n\rworld\n")
        precondition(mixed.text == "\r\n你好\r\n\r世界\n")
        let sameLine = try BaiduTranslation.decode(data, original: "one line\r\n")
        precondition(sameLine.text == "你好世界\r\n", "multiple provider segments can belong to one source line")
        try testChunks()
        testFallbackPolicy()
        testPrompts()
        testLanguages()
        for invalid in ["{}", "null", #"{"error_code":"54001"}"#,
            #"{"from":"en","to":"zh","trans_result":[]}"#,
            #"{"from":"en","to":"zh","trans_result":[{"dst":123}]}"#] {
            do {
                _ = try BaiduTranslation.decode(Data(invalid.utf8), original: "test")
                preconditionFailure("Invalid response accepted")
            } catch is BaiduTranslation.Failure { }
        }
        precondition(TranslationLanguage.automaticTarget(detectedSource: "zh") == "en")
        precondition(TranslationLanguage.automaticTarget(detectedSource: "cht") == "en")
        precondition(TranslationLanguage.automaticTarget(detectedSource: "yue") == "en")
        precondition(TranslationLanguage.automaticTarget(detectedSource: "jp") == "zh")
        var history = TranslationHistory()
        precondition(history.move(older: true) == nil)
        for index in 0..<25 {
            history.append(TranslationResult(
                original: "\(index)", paragraphs: [.init(source: "\(index)", text: "result")],
                source: "en", target: "zh", provider: .baidu))
        }
        precondition(history.entries.count == 20)
        precondition(history.move(older: true)?.original == "24")
        precondition(history.move(older: true)?.original == "23")
        precondition(history.move(older: false)?.original == "24")
        precondition(history.move(older: false) == nil && !history.canMove(older: false))
        for _ in 0..<19 { _ = history.move(older: true) }
        precondition(history.move(older: true)?.original == "5" && !history.canMove(older: true))
        history.append(result)
        history.append(result)
        precondition(history.entries.filter { $0 == result }.count == 1)
        precondition(history.index == nil)
        print("Translation signing, encoding, validation, responses, language selection and history passed")
    }

    static func testChunks() throws {
        let short = try TranslationChunks.split("short\ntext")
        precondition(short == ["short\ntext"])
        let blank = try TranslationChunks.split(" \n\t")
        precondition(blank.isEmpty, "blank text sends nothing")
        let regression = String(repeating: "a", count: 5901)
        let nearlyFull = try TranslationChunks.split(regression)
        precondition(nearlyFull == [regression])

        let paragraph = String(repeating: "句子。", count: 400)
        let document = (0..<12).map { _ in paragraph }.joined(separator: "\n\n")
        let line = String(repeating: "word ", count: 1500) + "end."
        let uneven = Array(repeating: String(repeating: "x", count: 3001), count: 19).joined(separator: "\n")
        let sentences = String(repeating: "很长的一句话。", count: 400)
        let sentenceChunks = try TranslationChunks.split(sentences)
        precondition(sentenceChunks.dropLast().allSatisfy { $0.hasSuffix("。") })
        let emoji = String(repeating: "👩‍💻", count: 1000)
        let padded = String(repeating: "\n", count: 12_001) + line + String(repeating: " \r\n", count: 5_000)
        let mixed = String(repeating: "word\r\n\r\n ", count: 2000) + line + "\r"
        for input in [document, line, uneven, sentences, emoji, padded, mixed] {
            let chunks = try TranslationChunks.split(input)
            precondition(chunks.count > 1 && chunks.count <= TranslationChunks.maximumChunks)
            precondition(chunks.allSatisfy { !$0.isEmpty && $0.utf8.count <= TranslationChunks.requestLimit })
            precondition(Array(chunks.joined().utf8) == Array(input.utf8), "chunking preserves every original byte")
            precondition(chunks.flatMap(Array.init) == Array(input), "chunking preserves grapheme clusters")
        }
        let wideGrapheme = "a" + String(repeating: "\u{301}", count: 3000)
        let indivisible = String(repeating: "👩‍💻", count: 5454) + "abcdef"
        for input in [wideGrapheme, indivisible, String(repeating: "a", count: 60_001)] {
            do {
                _ = try TranslationChunks.split(input)
                preconditionFailure("An out-of-bounds document escaped preflight")
            } catch BaiduTranslation.Failure.tooLong { }
        }
        var joined: [TranslationResult.Paragraph] = []
        TranslationResult.append([.init(source: "he", text: "你")], to: &joined)
        TranslationResult.append([.init(source: "llo", text: "好", lineEnding: "\r\n")], to: &joined)
        TranslationResult.append([.init(source: "", text: "", lineEnding: "\n"),
                                  .init(source: "world", text: "世界")], to: &joined)
        precondition(joined.map(\.textWithEnding).joined() == "你好\r\n\n世界")
        precondition(joined.first?.source == "hello", "a split inside a line must still produce a single paragraph")
    }

    static func testFallbackPolicy() {
        precondition(TranslationEngine.resolve(override: nil, defaultEngine: .ai) == .ai)
        precondition(TranslationEngine.resolve(override: .baidu, defaultEngine: .apple) == .baidu)
        let unavailable = BaiduTranslation.Failure.unavailable
        precondition(TranslationEngine.ai.fallback(
            after: unavailable, aiFallbackEnabled: true, hasBaiduCredentials: true) == .baidu)
        precondition(TranslationEngine.ai.fallback(
            after: unavailable, aiFallbackEnabled: true, hasBaiduCredentials: false) == .apple)
        precondition(TranslationEngine.ai.fallback(
            after: unavailable, aiFallbackEnabled: false, hasBaiduCredentials: true) == nil)
        precondition(TranslationEngine.baidu.fallback(
            after: unavailable, aiFallbackEnabled: false, hasBaiduCredentials: true) == .apple)
        precondition(TranslationEngine.apple.fallback(
            after: unavailable, aiFallbackEnabled: true, hasBaiduCredentials: true) == nil)
        precondition(TranslationEngine.ai.fallback(
            after: CancellationError(), aiFallbackEnabled: true, hasBaiduCredentials: true) == nil)
        for failure: BaiduTranslation.Failure in [.credentials, .authentication, .rateLimit, .balance, .unavailable,
            .malformed, .tooLong] {
            precondition(BaiduTranslation.allowsFallback(after: failure), "\(failure) falls back")
        }
        precondition(!BaiduTranslation.allowsFallback(after: BaiduTranslation.Failure.empty))
        precondition(!BaiduTranslation.allowsFallback(after: BaiduTranslation.Failure.language))
        precondition(!BaiduTranslation.allowsFallback(after: CancellationError()))
        precondition(!BaiduTranslation.allowsFallback(after: URLError(.cancelled)))
        precondition(BaiduTranslation.allowsFallback(after: URLError(.notConnectedToInternet)))
        precondition(BaiduTranslation.allowsFallback(after: URLError(.timedOut)))
    }

    static func testPrompts() {
        let expectedSystem = """
        You are a professional Japanese native translator. Translate each source item accurately and fluently into Japanese.

        ## Translation Requirements
        - Treat each source item as a complete translation unit, including a single word, short phrase, heading, \
        label, or site name. Do not ask for more context, a full article, or additional text.
        - Return only the translated content for each item, following the required response format. Do not add \
        explanations, apologies, greetings, or commentary. If an item should remain untranslated, return it unchanged.
        - Preserve its meaning, tone, paragraph structure, and meaningful formatting.
        - Keep code, placeholders, and content that must not be translated unchanged.
        - Use supplied document context and terminology consistently.
        """
        precondition(TranslationPrompt.render(
            TranslationPrompt.defaultSystem, target: "jp", text: "Hello") == expectedSystem)
        precondition(TranslationPrompt.render(
            TranslationPrompt.defaultUser, target: "zh", text: "Hello \n{{to}}\n") ==
            "Translate to Simplified Chinese:\n\nHello \n{{to}}\n")
        precondition(TranslationPrompt.render(
            "{{title_prompt}}{{summary_prompt}}{{terms_prompt}}\n\n{{imt_style_guide}}",
            target: "en", text: "", title: "Title\n", summary: "Summary\n", terms: "Terms", styleGuide: "Style") ==
            "Title\nSummary\nTerms\n\nStyle")
        precondition(TranslationPrompt.render("{{to}}", target: "auto", text: "") == nil)
        precondition(TranslationPrompt.render(
            "Start\n\n  {{imt_style_guide}}", target: "en", text: "") == "Start")
        precondition(TranslationPrompt.render(
            "{{text}}\n\n{{terms_prompt}}", target: "en", text: "End\n") == "End\n")
        precondition(TranslationPrompt.render(
            "{{terms_prompt}}Hello\n", target: "en", text: "") == "Hello\n")
        precondition(TranslationPrompt.render("{{unknown}}", target: "en", text: "") == "{{unknown}}")
        let original = "First\n\nSecond"
        let translated = "一\n\n二"
        let result = TranslationResult.ai(
            original: original, text: translated, source: "en", target: "zh", modelLabel: nil, align: true)
        precondition(result.text == translated && result.paragraphs.map(\.source) == ["First", "", "Second"])
    }

    static func testLanguages() {
        precondition(TranslationLanguage.apple(for: "zh") == "zh-Hans")
        precondition(TranslationLanguage.apple(for: "jp") == "ja")
        precondition(TranslationLanguage.apple(for: "yue") == nil && TranslationLanguage.apple(for: "auto") == nil)
        for (tag, code) in [("zh-Hans", "zh"), ("zh-Hant", "cht"), ("zh-TW", "cht"), ("ja", "jp"), ("ko", "kor"),
            ("en-US", "en"), ("pt-BR", "pt"), ("es", "spa"), ("fr", "fra"), ("ar", "ara"), ("vi", "vie")] {
            precondition(TranslationLanguage.code(forLanguageTag: tag) == code, "\(tag) reads as \(code)")
        }
        for language in TranslationLanguage.all {
            guard let apple = language.apple else { continue }
            precondition(TranslationLanguage.code(forLanguageTag: apple) == language.id, "\(apple) round-trips")
        }
    }
}
