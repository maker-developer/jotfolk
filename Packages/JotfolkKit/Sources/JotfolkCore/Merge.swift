import Foundation

// Three-way merge: when two devices changed the same record, both changes are combined
// against the version they both started from (the "base"), like git merges files.
//
// - Fields only one side changed take that side's value.
// - Text both sides changed is merged word by word: edits to different parts of a
//   paragraph both stay. Formatting is merged letter by letter on top of that.
// - When both changed the very same words differently, that's a conflict: the newer
//   change wins there, and the caller keeps the other version as a copy (see
//   `RecordMerge.Outcome.conflicted`), so nothing typed is ever lost.

/// Merges text, with or without its formatting.
public enum TextMerge {
    public struct Outcome: Equatable, Sendable {
        public var text: String
        public var rich: RichText
        /// Both sides changed the same words differently; `preferMine` decided.
        public var conflicted: Bool
    }

    /// Merges two changed versions of a text (and its formatting) made from `base`.
    /// - Parameter preferMine: Which side wins where both changed the same words.
    public static func merge(base: (text: String, rich: RichText),
                             mine: (text: String, rich: RichText),
                             theirs: (text: String, rich: RichText),
                             preferMine: Bool) -> Outcome {
        let b = tokens(base.text, base.rich)
        let m = tokens(mine.text, mine.rich)
        let t = tokens(theirs.text, theirs.rich)
        let merged = merge3(base: b.map(\.text), mine: m.map(\.text), theirs: t.map(\.text), preferMine: preferMine)

        var text = ""
        var perUnit: [TextMarks] = []
        for piece in merged.pieces {
            switch piece {
            case .stable(let i, let j, let k):
                text += m[j].text
                // Formatting: whichever side changed it; both, the preferred one.
                for unit in m[j].marks.indices {
                    let baseMarks = b[i].marks[unit], mineMarks = m[j].marks[unit], theirMarks = t[k].marks[unit]
                    if mineMarks == theirMarks || theirMarks == baseMarks {
                        perUnit.append(mineMarks)
                    } else if mineMarks == baseMarks {
                        perUnit.append(theirMarks)
                    } else {
                        perUnit.append(preferMine ? mineMarks : theirMarks)
                    }
                }
            case .mine(let j):
                text += m[j].text
                perUnit += m[j].marks
            case .theirs(let k):
                text += t[k].text
                perUnit += t[k].marks
            }
        }
        return Outcome(text: text, rich: RichText(perUnit: perUnit), conflicted: merged.conflicted)
    }

    /// Merges plain text (a title, a cell).
    public static func merge(base: String, mine: String, theirs: String, preferMine: Bool) -> (text: String, conflicted: Bool) {
        let outcome = merge(base: (base, .empty), mine: (mine, .empty), theirs: (theirs, .empty), preferMine: preferMine)
        return (outcome.text, outcome.conflicted)
    }

    // MARK: - Tokens

    /// A word (letters and digits together), or any other single character, with the marks of
    /// each of its UTF-16 units. Merging words rather than letters keeps a merge readable.
    struct Token {
        var text: String
        var marks: [TextMarks]
    }

    static func tokens(_ text: String, _ rich: RichText) -> [Token] {
        let perUnit = rich.expanded(textLength: text.utf16.count)
        var tokens: [Token] = []
        var offset = 0
        var word = ""
        var wordStart = 0
        func endWord() {
            guard !word.isEmpty else { return }
            let length = word.utf16.count
            tokens.append(Token(text: word, marks: Array(perUnit[wordStart..<wordStart + length])))
            word = ""
        }
        for character in text {
            let length = String(character).utf16.count
            if character.isLetter || character.isNumber {
                if word.isEmpty { wordStart = offset }
                word.append(character)
            } else {
                endWord()
                tokens.append(Token(text: String(character), marks: Array(perUnit[offset..<offset + length])))
            }
            offset += length
        }
        endWord()
        return tokens
    }

    // MARK: - diff3

    enum Piece: Equatable {
        /// The same token in all three (indices into base, mine, theirs).
        case stable(Int, Int, Int)
        case mine(Int)
        case theirs(Int)
    }

    /// The classic diff3: walks the three sequences between the places all of them agree on,
    /// and settles each stretch in between.
    static func merge3(base: [String], mine: [String], theirs: [String], preferMine: Bool) -> (pieces: [Piece], conflicted: Bool) {
        let toMine = matches(base, mine)
        let toTheirs = matches(base, theirs)
        var pieces: [Piece] = []
        var conflicted = false
        var i = 0, j = 0, k = 0
        while i < base.count || j < mine.count || k < theirs.count {
            if i < base.count, toMine[i] == j, toTheirs[i] == k {
                pieces.append(.stable(i, j, k))
                i += 1; j += 1; k += 1
                continue
            }
            var next = i
            while next < base.count, toMine[next] == nil || toTheirs[next] == nil { next += 1 }
            let mineEnd = next < base.count ? toMine[next]! : mine.count
            let theirsEnd = next < base.count ? toTheirs[next]! : theirs.count
            let baseSlice = base[i..<next], mineSlice = mine[j..<mineEnd], theirSlice = theirs[k..<theirsEnd]
            let takeMine = (j..<mineEnd).map(Piece.mine), takeTheirs = (k..<theirsEnd).map(Piece.theirs)
            if mineSlice.elementsEqual(baseSlice) {
                pieces += takeTheirs
            } else if theirSlice.elementsEqual(baseSlice) || mineSlice.elementsEqual(theirSlice) {
                pieces += takeMine
            } else if baseSlice.isEmpty {
                // Both added something at the same place: keep both.
                pieces += takeTheirs + takeMine
            } else {
                conflicted = true
                pieces += preferMine ? takeMine : takeTheirs
            }
            i = next; j = mineEnd; k = theirsEnd
        }
        return (pieces, conflicted)
    }

    /// For each element of `a`, the element of `b` it lines up with in a longest common
    /// subsequence. Common starts and ends are matched first; a middle too big to compare is
    /// treated as wholly replaced.
    static func matches(_ a: [String], _ b: [String]) -> [Int?] {
        var result = [Int?](repeating: nil, count: a.count)
        var prefix = 0
        while prefix < a.count, prefix < b.count, a[prefix] == b[prefix] {
            result[prefix] = prefix
            prefix += 1
        }
        var suffix = 0
        while suffix < a.count - prefix, suffix < b.count - prefix, a[a.count - 1 - suffix] == b[b.count - 1 - suffix] {
            result[a.count - 1 - suffix] = b.count - 1 - suffix
            suffix += 1
        }
        let n = a.count - prefix - suffix, m = b.count - prefix - suffix
        guard n > 0, m > 0, n * m <= 4_000_000 else { return result }

        // lengths[x][y]: the longest common subsequence of a's middle from x and b's from y.
        let width = m + 1
        var lengths = [Int32](repeating: 0, count: (n + 1) * width)
        for x in stride(from: n - 1, through: 0, by: -1) {
            for y in stride(from: m - 1, through: 0, by: -1) {
                lengths[x * width + y] = a[prefix + x] == b[prefix + y]
                    ? lengths[(x + 1) * width + y + 1] + 1
                    : max(lengths[(x + 1) * width + y], lengths[x * width + y + 1])
            }
        }
        var x = 0, y = 0
        while x < n, y < m {
            if a[prefix + x] == b[prefix + y] {
                result[prefix + x] = prefix + y
                x += 1; y += 1
            } else if lengths[(x + 1) * width + y] >= lengths[x * width + y + 1] {
                x += 1
            } else {
                y += 1
            }
        }
        return result
    }
}

/// Merges two changed versions of a synced record, field by field.
public enum RecordMerge {
    public struct Outcome: Equatable, Sendable {
        public var data: [String: JSONValue]
        /// Some text was changed differently on both sides; the newer side won there.
        public var conflicted: Bool
    }

    /// - Parameters:
    ///   - base: The record as both sides last agreed on it.
    ///   - mineIsNewer: Which side wins where both changed the same thing.
    public static func merge(_ kind: SyncKind, base: [String: JSONValue], mine: [String: JSONValue],
                             theirs: [String: JSONValue], mineIsNewer: Bool) -> Outcome {
        var data: [String: JSONValue] = [:]
        var conflicted = false
        var keys = Set(base.keys).union(mine.keys).union(theirs.keys)

        // A block's text and its formatting go together.
        if kind == .block {
            let fields = ["text", "rich"]
            let b = fields.map { base[$0] }, m = fields.map { mine[$0] }, t = fields.map { theirs[$0] }
            if m == t || t == b {
                fields.forEach { data[$0] = mine[$0] }
            } else if m == b {
                fields.forEach { data[$0] = theirs[$0] }
            } else {
                let outcome = TextMerge.merge(base: formatted(base), mine: formatted(mine), theirs: formatted(theirs),
                                              preferMine: mineIsNewer)
                data["text"] = .string(outcome.text)
                data["rich"] = SyncFields.bytes(outcome.rich.data)
                conflicted = outcome.conflicted
            }
            keys.subtract(fields)
        }

        for key in keys {
            let b = base[key], m = mine[key], t = theirs[key]
            if m == t || t == b {
                data[key] = m
            } else if m == b {
                data[key] = t
            } else if textFields(kind).contains(key), let mt = SyncFields.string(m), let tt = SyncFields.string(t) {
                let merged = TextMerge.merge(base: SyncFields.string(b) ?? "", mine: mt, theirs: tt, preferMine: mineIsNewer)
                data[key] = .string(merged.text)
                conflicted = conflicted || merged.conflicted
            } else if key == "updatedAt", let md = SyncFields.date(m), let td = SyncFields.date(t) {
                data[key] = SyncFields.date(max(md, td))
            } else if key == "payload" || key == "config", let merged = mergeObjects(b, m, t, mineIsNewer: mineIsNewer) {
                data[key] = merged
            } else {
                data[key] = mineIsNewer ? m : t
            }
        }
        return Outcome(data: data, conflicted: conflicted)
    }

    /// Fields holding text worth merging word by word.
    private static func textFields(_ kind: SyncKind) -> Set<String> {
        switch kind {
        case .page: ["title"]
        case .value: ["text"]
        case .property, .view: ["name"]
        default: []
        }
    }

    private static func formatted(_ data: [String: JSONValue]) -> (text: String, rich: RichText) {
        (SyncFields.string(data["text"]) ?? "", RichText(data: SyncFields.bytes(data["rich"]) ?? Data()))
    }

    /// A field holding a JSON object as bytes (a block's payload, a view's settings), merged
    /// one level deep: a due date set here and a table cell changed there both stay.
    private static func mergeObjects(_ base: JSONValue?, _ mine: JSONValue?, _ theirs: JSONValue?, mineIsNewer: Bool) -> JSONValue? {
        func object(_ value: JSONValue?) -> [String: JSONValue]? {
            guard let bytes = SyncFields.bytes(value) else { return value == nil || value == .null ? [:] : nil }
            if bytes.isEmpty { return [:] }
            return (try? JSONValue(data: bytes))?.objectValue
        }
        guard let b = object(base), let m = object(mine), let t = object(theirs) else { return nil }
        var merged: [String: JSONValue] = [:]
        for key in Set(b.keys).union(m.keys).union(t.keys) {
            let bv = b[key], mv = m[key], tv = t[key]
            let value = mv == tv || tv == bv ? mv : mv == bv ? tv : (mineIsNewer ? mv : tv)
            if let value { merged[key] = value }
        }
        guard !merged.isEmpty else { return SyncFields.bytes(Data()) }
        return (try? JSONValue.object(merged).data()).map(SyncFields.bytes)
    }
}

/// The other version of a block whose text two devices changed in the same words: kept as a
/// block of its own right after it, marked in its payload, until the person keeps or discards it.
public enum SyncConflict {
    public static let payloadKey = "syncConflict"

    /// The fields of the copy: `data` (the version that lost) as a new block at `sortKey`.
    public static func copy(of data: [String: JSONValue], sortKey: String, page: UUID, at date: Date) -> [String: JSONValue] {
        var copy = data
        copy["sortKey"] = .string(sortKey)
        copy["page"] = SyncFields.uuid(page)
        copy["createdAt"] = SyncFields.date(date)
        copy["updatedAt"] = SyncFields.date(date)
        let bytes = SyncFields.bytes(data["payload"]) ?? Data()
        var payload = bytes.isEmpty ? [:] : ((try? JSONValue(data: bytes))?.objectValue ?? [:])
        payload[payloadKey] = ["at": SyncFields.date(date)]
        copy["payload"] = SyncFields.bytes((try? JSONValue.object(payload).data()) ?? Data())
        return copy
    }
}
