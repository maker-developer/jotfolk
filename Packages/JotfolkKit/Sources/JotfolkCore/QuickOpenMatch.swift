import Foundation

/// How well a title answers what was typed in Quick Open (⌘K): nil when it doesn't, higher
/// when it answers better. Case and accents don't matter.
///
/// A title that starts with the words ranks first, then one with a word that starts with
/// them, then one that holds them anywhere, then one whose words begin with the letters in
/// order ("pe" finds "Plan de estudio" by its initials).
public enum QuickOpenMatch {
    public static func score(_ title: String, query: String) -> Int? {
        let title = fold(title)
        let query = fold(query).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, !title.isEmpty else { return nil }
        if title == query { return 1000 }
        if title.hasPrefix(query) { return 800 - min(title.count, 200) }
        let words = title.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        if words.contains(where: { $0.hasPrefix(query) }) { return 600 - min(title.count, 200) }
        if title.contains(query) { return 400 - min(title.count, 200) }
        // Every word typed starts a word of the title, in any order.
        let parts = query.split(separator: " ")
        if parts.count > 1, parts.allSatisfy({ part in words.contains { $0.hasPrefix(part) } }) {
            return 300 - min(title.count, 200)
        }
        // Initials: each letter typed begins a later word.
        let initials = words.compactMap(\.first)
        if query.count > 1, !query.contains(" "), isSubsequence(Array(query), of: initials) {
            return 100
        }
        return nil
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    private static func isSubsequence(_ needle: [Character], of haystack: [Character]) -> Bool {
        var index = haystack.startIndex
        for character in needle {
            guard let found = haystack[index...].firstIndex(of: character) else { return false }
            index = haystack.index(after: found)
        }
        return true
    }
}
