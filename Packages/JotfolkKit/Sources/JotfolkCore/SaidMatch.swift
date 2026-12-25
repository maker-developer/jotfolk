import Foundation

/// Words looked for in something that was said: where they are, with a little of what's around them.
/// Accents and capitals don't count, and every word has to be there.
public struct SaidMatch: Equatable, Sendable {
    public var before: String
    public var words: String
    public var after: String

    public init(before: String, words: String, after: String) {
        self.before = before
        self.words = words
        self.after = after
    }

    private static let alike: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    public static func find(_ query: String, in text: String, around room: Int = 60) -> SaidMatch? {
        let wanted = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !wanted.isEmpty, wanted.allSatisfy({ text.range(of: $0, options: alike) != nil }) else { return nil }
        // The words as they were written, when they're together; otherwise the longest of them.
        let said = text.range(of: wanted.joined(separator: " "), options: alike) ?? wanted.max { $0.count < $1.count }.flatMap { text.range(of: $0, options: alike) }
        guard let said else { return nil }
        // What comes before is short, so that the words are in sight on the first line.
        return SaidMatch(before: ending(text[..<said.lowerBound], room / 2), words: line(text[said]), after: beginning(text[said.upperBound...], room * 2))
    }

    /// The word to ask a server for: the longest says the most.
    public static func key(_ query: String) -> String? {
        query.split { !$0.isLetter && !$0.isNumber }.map(String.init).max { $0.count < $1.count }.flatMap { $0.count < 2 ? nil : $0 }
    }

    /// In one line, as it's shown in a list.
    private static func line(_ text: Substring) -> String { String(text.map { $0.isNewline ? " " : $0 }) }

    private static func ending(_ text: Substring, _ room: Int) -> String {
        guard text.count > room else { return line(text) }
        let cut = text.suffix(room)
        // From a whole word on.
        return "…" + line(cut.firstIndex(where: \.isWhitespace).map { cut[cut.index(after: $0)...] } ?? cut)
    }

    private static func beginning(_ text: Substring, _ room: Int) -> String {
        text.count > room ? line(text.prefix(room)) + "…" : line(text)
    }
}
