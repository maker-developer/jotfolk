import Foundation

/// Short names for a page's blocks, so the assistant can point at one ("edit block a3f9c")
/// without long ids: the start of each block's id, as long as needed to tell them apart in
/// the page. They stay the same between messages, since they come from the ids.
public enum BlockRefs {
    public static let minLength = 5

    /// A short name for each id.
    public static func refs(for ids: [UUID]) -> [UUID: String] {
        let hexes = ids.map { ($0, hex($0)) }
        var length = minLength
        while length < 32 {
            let prefixes = hexes.map { $0.1.prefix(length) }
            if Set(prefixes).count == prefixes.count { break }
            length += 1
        }
        return Dictionary(hexes.map { ($0.0, String($0.1.prefix(length))) }, uniquingKeysWith: { first, _ in first })
    }

    /// The id a short name (or a whole id) stands for among `ids`, if exactly one matches.
    public static func match(_ reference: String, in ids: [UUID]) -> UUID? {
        let cleaned = reference.lowercased().filter { $0.isHexDigit }
        guard cleaned.count >= 4 else { return nil }
        let found = ids.filter { hex($0).hasPrefix(cleaned) }
        return found.count == 1 ? found[0] : nil
    }

    private static func hex(_ id: UUID) -> String {
        id.uuidString.lowercased().replacingOccurrences(of: "-", with: "")
    }
}

/// What the assistant changed in a page: enough to put it back (the blocks it removed or
/// changed, as they were, and the order before) and the lines to show ("See changes").
public struct PageEdit: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case added, removed, changed, moved
    }

    public struct Line: Codable, Hashable, Sendable, Identifiable {
        /// The block's id.
        public var id: UUID
        public var kind: Kind
        /// The block's type (after the change; before it, for a removed block).
        public var type: String
        public var before: String
        public var after: String

        public init(id: UUID, kind: Kind, type: String, before: String, after: String) {
            self.id = id
            self.kind = kind
            self.type = type
            self.before = before
            self.after = after
        }
    }

    /// The page's blocks before, in order.
    public var order: [UUID]
    /// The blocks removed or changed, as they were.
    public var before: [PageSnapshot.Item]
    /// The blocks that are new.
    public var added: [UUID]
    public var lines: [Line]

    public var isEmpty: Bool { lines.isEmpty }

    /// Counts by kind, for "2 changed · 1 removed".
    public func count(_ kind: Kind) -> Int { lines.filter { $0.kind == kind }.count }

    public init(order: [UUID], before: [PageSnapshot.Item], added: [UUID], lines: [Line]) {
        self.order = order
        self.before = before
        self.added = added
        self.lines = lines
    }

    /// The edit between two states of a page's blocks.
    public init(before old: [PageSnapshot.Item], after new: [PageSnapshot.Item]) {
        let oldByID = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let newIDs = Set(new.map(\.id))
        let common = Set(oldByID.keys).intersection(newIDs)
        let changed = Set(new.filter { item in oldByID[item.id].map { $0 != item } ?? false }.map(\.id))
        let addedItems = new.filter { oldByID[$0.id] == nil }
        let kept = Self.longestCommon(old.map(\.id).filter(common.contains), new.map(\.id).filter(common.contains))
        let moved = common.subtracting(kept)

        // Removed blocks show after the block that was before them and is still there.
        var removedAfter: [UUID?: [PageSnapshot.Item]] = [:]
        var previous: UUID?
        for item in old {
            if newIDs.contains(item.id) {
                previous = item.id
            } else {
                removedAfter[previous, default: []].append(item)
            }
        }
        func removedLines(after id: UUID?) -> [Line] {
            (removedAfter[id] ?? []).map { Line(id: $0.id, kind: .removed, type: $0.type, before: $0.text, after: "") }
        }

        var lines = removedLines(after: nil)
        for item in new {
            if let was = oldByID[item.id] {
                if changed.contains(item.id) {
                    lines.append(Line(id: item.id, kind: .changed, type: item.type, before: was.text, after: item.text))
                } else if moved.contains(item.id) {
                    lines.append(Line(id: item.id, kind: .moved, type: item.type, before: was.text, after: item.text))
                }
            } else {
                lines.append(Line(id: item.id, kind: .added, type: item.type, before: "", after: item.text))
            }
            lines.append(contentsOf: removedLines(after: item.id))
        }
        self.init(
            order: old.map(\.id),
            before: old.filter { !newIDs.contains($0.id) || changed.contains($0.id) },
            added: addedItems.map(\.id),
            lines: lines
        )
    }

    /// The ids of the longest run both lists share in the same order.
    static func longestCommon(_ a: [UUID], _ b: [UUID]) -> Set<UUID> {
        guard !a.isEmpty, !b.isEmpty else { return [] }
        // Long pages: compare in place, without finding moves.
        guard a.count * b.count <= 400_000 else { return Set(a) }
        var table = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                table[i][j] = a[i] == b[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }
        var result = Set<UUID>()
        var i = 0, j = 0
        while i < a.count, j < b.count {
            if a[i] == b[j] {
                result.insert(a[i])
                i += 1
                j += 1
            } else if table[i + 1][j] >= table[i][j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        return result
    }
}

/// Two versions of a text, word by word: what stayed, what went and what came.
public enum WordDiff {
    public enum Kind: Sendable, Equatable {
        case same, removed, added
    }

    public struct Piece: Sendable, Equatable {
        public var text: String
        public var kind: Kind

        public init(_ text: String, _ kind: Kind) {
            self.text = text
            self.kind = kind
        }
    }

    /// The pieces in reading order, removed words before the ones that replace them. Words keep
    /// the spaces after them.
    public static func pieces(from old: String, to new: String) -> [Piece] {
        let a = words(old), b = words(new)
        guard a.count * b.count <= 250_000 else {
            return [Piece(old, .removed), Piece(new, .added)].filter { !$0.text.isEmpty }
        }
        var table = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                table[i][j] = key(a[i]) == key(b[j]) ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }
        var pieces: [Piece] = []
        func add(_ text: String, _ kind: Kind) {
            if let last = pieces.last, last.kind == kind {
                pieces[pieces.count - 1].text += text
            } else {
                pieces.append(Piece(text, kind))
            }
        }
        var i = 0, j = 0
        while i < a.count || j < b.count {
            if i < a.count, j < b.count, key(a[i]) == key(b[j]) {
                add(b[j], .same)
                i += 1
                j += 1
            } else if i < a.count, j == b.count || table[i + 1][j] >= table[i][j + 1] {
                add(a[i], .removed)
                i += 1
            } else {
                add(b[j], .added)
                j += 1
            }
        }
        return pieces
    }

    /// Words with the spaces after them.
    static func words(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inSpace = false
        for character in text {
            if character.isWhitespace {
                inSpace = true
                current.append(character)
            } else {
                if inSpace {
                    result.append(current)
                    current = ""
                    inSpace = false
                }
                current.append(character)
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    private static func key(_ word: String) -> Substring {
        word[...].trimmingSuffix { $0.isWhitespace }
    }
}

private extension Substring {
    func trimmingSuffix(while predicate: (Character) -> Bool) -> Substring {
        var end = endIndex
        while end > startIndex, predicate(self[index(before: end)]) { end = index(before: end) }
        return self[startIndex..<end]
    }
}
