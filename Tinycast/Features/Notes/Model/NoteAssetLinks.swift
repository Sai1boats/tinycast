import Foundation

enum NoteAssetLinks {
    static func assetPaths(in markdown: String) -> Set<String> {
        var paths = Set<String>()
        _ = replacingAssetPaths(in: markdown) { path in
            paths.insert(path)
            return path
        }
        return paths
    }

    static func replacingAssetPaths(in markdown: String, with replacement: (String) -> String) -> String {
        var fence: Substring?
        return markdown.components(separatedBy: "\n").map { line in
            let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
            if let marker = trimmed.first, marker == "`" || marker == "~" {
                let run = trimmed.prefix(while: { $0 == marker })
                if run.count >= 3 {
                    if let open = fence {
                        if marker == open.first, run.count >= open.count,
                            trimmed.dropFirst(run.count).allSatisfy(\.isWhitespace)
                        {
                            fence = nil
                        }
                    } else {
                        fence = run
                    }
                    return line
                }
            }
            guard fence == nil else { return line }
            var result = line
            let pattern = #/(`+).*?\1|!\[(?:\\.|[^\]\\])*\]\(<?(assets/[^()<>\r\n]+?)>?(?:[ \t]+"[^"]*")?\)/#
            for match in line.matches(of: pattern).reversed() {
                guard let path = match.output.2,
                    line[..<match.range.lowerBound].reversed().prefix(while: { $0 == "\\" }).count.isMultiple(
                        of: 2),
                    path.split(separator: "/", omittingEmptySubsequences: false)
                        .allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") && !$0.contains("\\") }),
                    !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
                else { continue }
                result.replaceSubrange(path.startIndex..<path.endIndex, with: replacement(String(path)))
            }
            return result
        }.joined(separator: "\n")
    }
}
