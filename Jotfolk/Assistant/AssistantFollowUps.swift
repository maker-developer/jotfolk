import Foundation

/// Answers used to end with a line of next things to ask, `[[follow-ups: one | two | three]]`. No
/// longer; but those kept from before still have it, and it's never shown, copied or shared.
enum FollowUps {
    static let marker = "[[follow-ups:"

    /// The answer's words without the line.
    static func without(_ text: String) -> String {
        guard let start = text.range(of: marker, options: .caseInsensitive) else { return text }
        return String(text[..<start.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// What shows while the answer comes: a model that read old answers may still start one.
    static func visible(_ text: String) -> String {
        let words = without(text)
        guard words == text, let open = text.range(of: "[[", options: .backwards), marker.hasPrefix(text[open.lowerBound...].lowercased()) else { return words }
        return String(text[..<open.lowerBound])
    }
}
