import Foundation

/// The next steps the assistant offers under its last answer ("For you to continue"). It writes
/// them in the same answer, as a last line `[[follow-ups: one | two | three]]`, so they cost no
/// extra call; the app takes that line out of the words it shows, copies and shares.
enum FollowUps {
    static let marker = "[[follow-ups:"
    static let maxCount = 3

    /// The answer's words without the line, and the follow-ups it held.
    static func split(_ text: String) -> (text: String, followUps: [String]) {
        guard let start = text.range(of: marker, options: .caseInsensitive) else { return (text, []) }
        let words = String(text[..<start.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        var rest = text[start.upperBound...]
        if let end = rest.range(of: "]]") { rest = rest[..<end.lowerBound] }
        let items = rest.split(separator: "|")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "\"“”")) }
            .filter { !$0.isEmpty && $0.count <= 90 }
        return (words, Array(items.prefix(maxCount)))
    }

    /// What shows while the answer streams in: the words up to the line, and none of its
    /// first characters as they arrive.
    static func visible(_ text: String) -> String {
        if let start = text.range(of: marker, options: .caseInsensitive) {
            return String(text[..<start.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        for length in stride(from: min(marker.count - 1, text.count), through: 1, by: -1) {
            if text.lowercased().hasSuffix(marker.prefix(length)) {
                return String(text.dropLast(length))
            }
        }
        return text
    }
}
