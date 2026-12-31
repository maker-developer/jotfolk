import Foundation

/// Words looked for in something that was said: where they are, with a little of what's around them.
/// Accents and capitals don't count, and every word has to be there.
public struct SaidMatch: Equatable, Sendable {
    public var before: String
    public var words: String
    public var after: String
    /// The words are there as they were looked for, together and from where a word begins. What's
    /// found that way goes first: "lesson 3" before "lesson 13".
    public var isWhole: Bool

    public init(before: String, words: String, after: String, isWhole: Bool = true) {
        self.before = before
        self.words = words
        self.after = after
        self.isWhole = isWhole
    }

    private static let alike: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    public static func find(_ query: String, in text: String, around room: Int = 60) -> SaidMatch? {
        let wanted = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !wanted.isEmpty, wanted.allSatisfy({ text.range(of: $0, options: alike) != nil }) else { return nil }
        // The words as they were written, when they're together; otherwise the longest of them.
        let together = place(of: wanted.joined(separator: " "), in: text)
        guard let said = (together ?? wanted.max { $0.count < $1.count }.flatMap { place(of: $0, in: text) })?.range else { return nil }
        // What comes before is short, so that the words are in sight on the first line.
        return SaidMatch(before: ending(text[..<said.lowerBound], room / 2), words: line(text[said]), after: beginning(text[said.upperBound...], room * 2), isWhole: together?.begins == true)
    }

    /// Where it is: from where a word begins, if it's there that way anywhere.
    private static func place(of words: String, in text: String) -> (range: Range<String.Index>, begins: Bool)? {
        var from = text.startIndex, first: Range<String.Index>?
        while let range = text.range(of: words, options: alike, range: from..<text.endIndex) {
            guard range.lowerBound > text.startIndex else { return (range, true) }
            let before = text[text.index(before: range.lowerBound)]
            if !before.isLetter, !before.isNumber { return (range, true) }
            first = first ?? range
            from = text.index(after: range.lowerBound)
        }
        return first.map { ($0, false) }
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
