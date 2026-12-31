import Foundation

/// The lines of a long text around some words: what's read of a page or a meeting when only one thing
/// in it matters.
public enum LineFind {
    /// - Parameters:
    ///   - around: how many lines before and after each go with it.
    ///   - most: the letters it may take, whole lines.
    /// - Returns: the lines, with "…" where some were left out, and in how many the words are.
    public static func around(_ words: String, in text: String, lines around: Int = 2, most: Int = 8_000) -> (text: String, count: Int) {
        let lines = text.components(separatedBy: "\n")
        let whole = fold(words), terms = whole.split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 }
        let folded = lines.map(fold)
        // The very words; or, when nobody said them so, every one of them in the line or near it.
        var hits = folded.indices.filter { folded[$0].contains(whole) }
        if hits.isEmpty, terms.count > 1 { hits = folded.indices.filter { index in terms.allSatisfy { folded[index].contains($0) } } }
        if hits.isEmpty, terms.count > 1 {
            hits = folded.indices.filter { index in
                let near = folded[max(0, index - 1)...min(folded.count - 1, index + 1)].joined(separator: " ")
                return terms.contains { folded[index].contains($0) } && terms.allSatisfy { near.contains($0) }
            }
        }
        guard !hits.isEmpty else { return ("", 0) }
        var kept = IndexSet()
        for hit in hits { kept.insert(integersIn: max(0, hit - around)...min(lines.count - 1, hit + around)) }
        var out: [String] = [], count = 0, last = -1
        for index in kept {
            let line = lines[index]
            guard count + line.count < most else { out.append("… and more: look for words that are only there."); break }
            if index > last + 1 { out.append("…") }
            out.append(line)
            count += line.count + 1
            last = index
        }
        return (out.joined(separator: "\n"), hits.count)
    }

    private static func fold(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil) }
}
