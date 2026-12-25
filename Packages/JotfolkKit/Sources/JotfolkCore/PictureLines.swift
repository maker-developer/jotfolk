import Foundation

/// Pictures said in Markdown, as an AI writes them: `![what it shows](where it is)`. Where it is can be
/// a picture's id, the file it's kept in, an address on the web or, after `draw:`, what's to be drawn.
public enum PictureLines {
    public struct Picture: Hashable, Sendable {
        /// What it shows.
        public var words: String
        public var source: String

        public init(words: String = "", source: String) {
            self.words = words
            self.source = source
        }

        /// What's to be drawn for it, when there's no picture yet.
        public var drawing: String? {
            guard let mark = source.range(of: "draw:", options: [.caseInsensitive, .anchored]) else { return nil }
            let said = source[mark.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            // With nothing after it, whatever it says it shows.
            return said.isEmpty ? (words.isEmpty ? nil : words) : said
        }

        public var markdown: String { "![\(words)](\(source))" }
    }

    public enum Piece: Hashable, Sendable {
        case words(String)
        case picture(Picture)
    }

    /// The text in order, its pictures apart from its words. Code is left as it is.
    public static func pieces(_ text: String) -> [Piece] {
        guard text.contains("![") else { return text.isEmpty ? [] : [.words(text)] }
        var pieces: [Piece] = [], words: [String] = [], isCode = false
        func flush() {
            let said = words.joined(separator: "\n").trimmingCharacters(in: .newlines)
            if !said.trimmingCharacters(in: .whitespaces).isEmpty { pieces.append(.words(said)) }
            words = []
        }
        for line in text.components(separatedBy: .newlines) {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { isCode.toggle() }
            var rest = line[...], hadOne = false
            while !isCode, let found = next(in: rest) {
                hadOne = true
                if !isOnlyMarks(rest[..<found.range.lowerBound]) { words.append(String(rest[..<found.range.lowerBound])) }
                flush()
                pieces.append(.picture(found.picture))
                rest = rest[found.range.upperBound...]
            }
            if !hadOne || !isOnlyMarks(rest) { words.append(String(rest)) }
        }
        flush()
        return pieces
    }

    public static func pictures(in text: String) -> [Picture] {
        pieces(text).compactMap { if case .picture(let picture) = $0 { picture } else { nil } }
    }

    /// The same text with each picture changed, or taken out.
    public static func replacing(in text: String, _ change: (Picture) -> Picture?) -> String {
        guard text.contains("![") else { return text }
        var isCode = false
        return text.components(separatedBy: "\n").map { line in
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { isCode.toggle() }
            guard !isCode else { return line }
            var out = "", rest = line[...]
            while let found = next(in: rest) {
                out += rest[..<found.range.lowerBound] + (change(found.picture)?.markdown ?? "")
                rest = rest[found.range.upperBound...]
            }
            return out + rest
        }.joined(separator: "\n")
    }

    /// The first picture of a line. What it's to be drawn from may have brackets of its own.
    private static func next(in line: Substring) -> (range: Range<Substring.Index>, picture: Picture)? {
        guard let open = line.range(of: "!["), !line[..<open.lowerBound].hasSuffix("`"),
              let middle = line.range(of: "](", range: open.upperBound..<line.endIndex) else { return nil }
        var depth = 1, at = middle.upperBound, end = line.lastIndex(of: ")")
        while at < line.endIndex {
            if line[at] == "(" { depth += 1 } else if line[at] == ")" {
                depth -= 1
                if depth == 0 { end = at; break }
            }
            at = line.index(after: at)
        }
        guard let end, end >= middle.upperBound else { return nil }
        var source = line[middle.upperBound..<end].trimmingCharacters(in: .whitespaces)
        // Markdown's own way of naming one: (address "name").
        if !source.lowercased().hasPrefix("draw:"), let name = source.range(of: #"\s+"[^"]*"$"#, options: .regularExpression) { source.removeSubrange(name) }
        guard !source.isEmpty else { return nil }
        return (open.lowerBound..<line.index(after: end), Picture(words: line[open.upperBound..<middle.lowerBound].trimmingCharacters(in: .whitespaces), source: source))
    }

    /// Nothing, or only what would make a list, a quote or a centered line of the picture.
    private static func isOnlyMarks(_ text: Substring) -> Bool {
        text.trimmingCharacters(in: .whitespaces).range(of: #"^([-*+•>]|\d+[.)]|\{[a-z]+\})?$"#, options: .regularExpression) != nil
    }
}
