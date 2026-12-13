import Foundation

/// Watches an answer while it streams and says when the model has lost the thread: the same
/// emoji or words over and over, an answer far longer than Jot ever writes, or a switch to a
/// script the person doesn't use (small models sometimes slide into Chinese). Jot then stops
/// the stream and keeps only the sound part.
public enum RunawayGuard {
    public enum Verdict: Equatable, Sendable {
        case fine
        /// It loops: keep the text up to `keep` characters, where the loop starts.
        case repeating(keep: Int)
        /// Far too long for Jot: keep the first `keep` characters.
        case tooLong(keep: Int)
        /// It writes in a script the person doesn't use: drop it and ask again.
        case wrongScript
    }

    /// Longer than any real answer of Jot's, whose replies are a few sentences or a short list.
    public static let maxCharacters = 6000
    /// More emoji than this in one answer is a flood: Jot's instructions allow none.
    public static let maxEmoji = 24

    public static func check(_ text: String, personText: String) -> Verdict {
        let characters = Array(text)
        if let keep = loopStart(in: characters) { return .repeating(keep: keep) }
        if let keep = emojiFloodStart(in: characters) { return .repeating(keep: keep) }
        if isWrongScript(text, personText: personText) { return .wrongScript }
        if characters.count > maxCharacters { return .tooLong(keep: maxCharacters) }
        return .fine
    }

    /// The text cut to what a verdict keeps, without a half-written last line.
    public static func trimmed(_ text: String, keeping keep: Int) -> String {
        var kept = String(text.prefix(keep))
        // Back to the end of the last sentence or line, when there is one close by.
        if let end = kept.lastIndex(where: { ".!?\n".contains($0) }), kept.distance(from: end, to: kept.endIndex) < 200 {
            kept = String(kept[...end])
        }
        return kept.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Loops

    /// Where a loop at the end of the text starts: a piece of 1 to 80 characters said 6 times
    /// or more in a row (a single character 12 times, so "......" or "!!!" stay fine). Returns
    /// the index after the piece's first time.
    static func loopStart(in characters: [Character]) -> Int? {
        let count = characters.count
        guard count >= 12 else { return nil }
        for length in 1...min(80, count / 6) {
            let needed = length == 1 ? 12 : 6
            guard count >= length * needed else { continue }
            let unit = characters[(count - length)...]
            // A blank piece (spaces, line breaks) is layout, and a table's rule row "|---|---|"
            // repeats on purpose: neither is a loop.
            if unit.allSatisfy({ $0.isWhitespace || "-|:=_*".contains($0) }) { continue }
            var repeats = 1
            var start = count - length
            while start - length >= 0, characters[(start - length)..<start].elementsEqual(unit) {
                repeats += 1
                start -= length
            }
            if repeats >= needed { return start + length }
        }
        return nil
    }

    /// Where an emoji flood starts: past `maxEmoji` emoji, the index of the first one too many.
    static func emojiFloodStart(in characters: [Character]) -> Int? {
        var seen = 0
        for (index, character) in characters.enumerated() where isEmoji(character) {
            seen += 1
            if seen > maxEmoji { return index }
        }
        return nil
    }

    static func isEmoji(_ character: Character) -> Bool {
        character.unicodeScalars.contains { scalar in
            scalar.properties.isEmojiPresentation || (scalar.properties.isEmoji && scalar.value > 0x238C)
        }
    }

    // MARK: - Script

    /// True when a good part of the answer is Chinese, Japanese or Korean and the person wrote
    /// none of it.
    static func isWrongScript(_ text: String, personText: String) -> Bool {
        if personText.unicodeScalars.contains(where: isCJK) { return false }
        var cjk = 0
        var letters = 0
        for scalar in text.unicodeScalars where scalar.properties.isAlphabetic {
            letters += 1
            if isCJK(scalar) { cjk += 1 }
        }
        return cjk >= 12 && Double(cjk) / Double(max(letters, 1)) > 0.2
    }

    static func isCJK(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3040...0x30FF, // Hiragana, Katakana
             0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, // Han
             0xAC00...0xD7AF, 0x1100...0x11FF, // Hangul
             0x20000...0x2FA1F:
            true
        default:
            false
        }
    }
}
