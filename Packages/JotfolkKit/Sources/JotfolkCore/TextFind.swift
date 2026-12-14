import Foundation

/// Finding words in a page and replacing them. Matches ignore case and accents ("corazon"
/// finds "Corazón"), and offsets are UTF-16, like the rest of the editor's text.
public enum TextFind {
    /// Where `query` appears in `text`, in order and without overlaps.
    public static func ranges(of query: String, in text: String) -> [Range<Int>] {
        let query = query.trimmingCharacters(in: .newlines)
        guard !query.isEmpty, !text.isEmpty else { return [] }
        let source = text as NSString
        var found: [Range<Int>] = []
        var start = 0
        while start < source.length {
            let match = source.range(
                of: query,
                options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                range: NSRange(location: start, length: source.length - start)
            )
            guard match.location != NSNotFound, match.length > 0 else { break }
            found.append(match.location..<match.location + match.length)
            start = match.location + match.length
        }
        return found
    }

    /// `text` with each of `ranges` replaced, and its formatting kept in step: the new words
    /// take the formatting the old ones started with.
    public static func replacing(
        _ ranges: [Range<Int>],
        in text: String,
        rich: RichText,
        with replacement: String
    ) -> (text: String, rich: RichText) {
        var result = text as NSString
        var formatting = rich
        let inserted = (replacement as NSString).length
        // From the end, so earlier offsets stay right.
        for range in ranges.sorted(by: { $0.lowerBound > $1.lowerBound }) {
            let length = result.length
            guard range.lowerBound >= 0, range.upperBound <= length else { continue }
            let marks = formatting.marks(at: range.lowerBound)
            formatting = formatting.replacing(range, textLength: length, with: inserted, marks: marks)
            result = result.replacingCharacters(in: NSRange(location: range.lowerBound, length: range.count), with: replacement) as NSString
        }
        return (result as String, formatting.normalized(textLength: result.length))
    }
}
