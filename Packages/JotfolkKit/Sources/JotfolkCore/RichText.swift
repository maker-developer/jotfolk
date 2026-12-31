import Foundation

/// Inline formatting a run of text can have.
public struct TextMarks: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let bold = TextMarks(rawValue: 1 << 0)
    public static let italic = TextMarks(rawValue: 1 << 1)
    /// The study highlighter.
    public static let highlight = TextMarks(rawValue: 1 << 2)
    public static let strikethrough = TextMarks(rawValue: 1 << 3)
    /// A date mentioned with @ ("@tomorrow"), shown in the accent colour.
    public static let date = TextMarks(rawValue: 1 << 4)

    public static let underline = TextMarks(rawValue: 1 << 5)
    public static let superscript = TextMarks(rawValue: 1 << 6)
    public static let `subscript` = TextMarks(rawValue: 1 << 7)

    // Documents and slides: bits 16–23 hold the size in half points (0 = the style's own) and
    // 24–27 the face, as the number of a `PaperFace` (0 = the style's own).
    static let sizeMask = 0xFF << 16
    static let faceMask = 0xF << 24

    /// The text's own size in points, over its style's.
    public var size: Double? {
        let half = (rawValue >> 16) & 0xFF
        return half == 0 ? nil : Double(half) / 2
    }

    public var face: PaperFace? { PaperFace(rawValue: (rawValue >> 24) & 0xF) }

    public func with(size: Double?) -> TextMarks {
        let half = size.map { min(max(Int(($0 * 2).rounded()), 1), 255) } ?? 0
        return TextMarks(rawValue: (rawValue & ~Self.sizeMask) | (half << 16))
    }

    public func with(face: PaperFace?) -> TextMarks {
        TextMarks(rawValue: (rawValue & ~Self.faceMask) | ((face?.rawValue ?? 0) << 24))
    }

    /// Bits 8–11 hold the text colour and 12–15 the background colour, each as the position
    /// of an `OptionColor` plus one (0 = none), so a run keeps a single Int.
    static let colorMask = 0xF << 8
    static let backgroundMask = 0xF << 12

    public var color: OptionColor? { Self.color(at: (rawValue >> 8) & 0xF) }
    public var background: OptionColor? { Self.color(at: (rawValue >> 12) & 0xF) }

    /// These marks with the text (or, with `background`, the background) colour replaced.
    public func with(_ color: OptionColor?, background: Bool) -> TextMarks {
        let shift = background ? 12 : 8
        let index = color.flatMap { OptionColor.allCases.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
        return TextMarks(rawValue: (rawValue & ~(0xF << shift)) | (index << shift))
    }

    /// Bold, italic, highlight, strikethrough, date, underline and scripts, without the colours, size or face.
    public var styles: TextMarks { TextMarks(rawValue: rawValue & 0xFF) }

    private static func color(at index: Int) -> OptionColor? {
        index > 0 && index <= OptionColor.allCases.count ? OptionColor.allCases[index - 1] : nil
    }
}

/// A block's inline formatting: marked runs over its plain text, measured in UTF-16 units so
/// they map directly onto the platform text views.
///
/// Stored as compact JSON in `Block.richText`. Plain text stays in `Block.plainText`, so a
/// block without formatting has no runs at all.
public struct RichText: Codable, Hashable, Sendable {
    public struct Run: Codable, Hashable, Sendable {
        public var location: Int
        public var length: Int
        public var marks: TextMarks

        public init(location: Int, length: Int, marks: TextMarks) {
            self.location = location
            self.length = length
            self.marks = marks
        }

        enum CodingKeys: String, CodingKey {
            case location = "l"
            case length = "n"
            case marks = "m"
        }

        var end: Int { location + length }
    }

    public private(set) var runs: [Run]

    public init(runs: [Run] = []) {
        self.runs = runs
    }

    public static let empty = RichText()

    public var isEmpty: Bool { runs.isEmpty }

    // MARK: Storage

    public init(data: Data) {
        guard !data.isEmpty, let decoded = try? JSONDecoder().decode(RichText.self, from: data) else {
            self.runs = []
            return
        }
        self = decoded
    }

    public var data: Data {
        guard !runs.isEmpty else { return Data() }
        return (try? JSONEncoder().encode(self)) ?? Data()
    }

    // MARK: Queries

    /// The marks on every UTF-16 unit of a text of `length`, run by run.
    public func marks(at offset: Int) -> TextMarks {
        runs.first { offset >= $0.location && offset < $0.end }?.marks ?? []
    }

    /// Whether every unit in `range` carries `mark`.
    public func allHave(_ mark: TextMarks, in range: Range<Int>) -> Bool {
        guard !range.isEmpty else { return false }
        return range.allSatisfy { marks(at: $0).contains(mark) }
    }

    // MARK: Changes

    /// Adds `mark` to `range`, or removes it when the whole range already has it (the toolbar
    /// buttons behave like any text editor's).
    public func toggling(_ mark: TextMarks, in range: Range<Int>, textLength: Int) -> RichText {
        let range = range.clamped(to: 0..<max(textLength, 0))
        guard !range.isEmpty else { return self }
        let adding = !allHave(mark, in: range)
        var perUnit = expanded(textLength: textLength)
        for offset in range {
            if adding { perUnit[offset].insert(mark) } else { perUnit[offset].remove(mark) }
        }
        return RichText(perUnit: perUnit)
    }

    /// Drops runs past the end of the text, merges neighbors with equal marks and removes runs
    /// without marks.
    public func normalized(textLength: Int) -> RichText {
        RichText(perUnit: expanded(textLength: textLength))
    }

    /// The formatting of a part of the text, starting at 0 (for splitting a block).
    public func slice(_ range: Range<Int>) -> RichText {
        let perUnit = expanded(textLength: range.upperBound)
        return RichText(perUnit: Array(perUnit[range.clamped(to: 0..<perUnit.count)]))
    }

    /// Sets the text (or background) colour of `range`; `nil` removes it.
    public func coloring(_ color: OptionColor?, background: Bool, in range: Range<Int>, textLength: Int) -> RichText {
        let range = range.clamped(to: 0..<max(textLength, 0))
        guard !range.isEmpty else { return self }
        var perUnit = expanded(textLength: textLength)
        for offset in range { perUnit[offset] = perUnit[offset].with(color, background: background) }
        return RichText(perUnit: perUnit)
    }

    /// Replaces `range` of a text of `textLength` with `length` units that all have `marks`.
    public func replacing(_ range: Range<Int>, textLength: Int, with length: Int, marks: TextMarks) -> RichText {
        var perUnit = expanded(textLength: textLength)
        let clamped = range.clamped(to: 0..<perUnit.count)
        perUnit.replaceSubrange(clamped, with: Array(repeating: marks, count: length))
        return RichText(perUnit: perUnit)
    }

    /// This formatting (over a text of `length`) followed by `other` (for merging blocks).
    public func appending(_ other: RichText, length: Int, otherLength: Int) -> RichText {
        RichText(perUnit: expanded(textLength: length) + other.expanded(textLength: otherLength))
    }

    /// The text cut where its marks change: each piece with the marks it has.
    public func segments(of text: String) -> [(text: String, marks: TextMarks)] {
        let units = Array(text.utf16)
        let perUnit = expanded(textLength: units.count)
        var result: [(text: String, marks: TextMarks)] = []
        var start = 0
        while start < units.count {
            var end = start + 1
            while end < units.count, perUnit[end] == perUnit[start] { end += 1 }
            let piece = String(utf16CodeUnits: Array(units[start..<end]), count: end - start)
            result.append((piece, perUnit[start]))
            start = end
        }
        return result
    }

    // MARK: Helpers

    func expanded(textLength: Int) -> [TextMarks] {
        var perUnit = [TextMarks](repeating: [], count: max(textLength, 0))
        for run in runs {
            let lower = max(run.location, 0)
            let upper = min(run.end, perUnit.count)
            guard lower < upper else { continue }
            for offset in lower..<upper { perUnit[offset].formUnion(run.marks) }
        }
        return perUnit
    }

    /// Builds runs from one set of marks per UTF-16 unit.
    public init(perUnit: [TextMarks]) {
        var runs: [Run] = []
        for (offset, marks) in perUnit.enumerated() where !marks.isEmpty {
            if var last = runs.last, last.end == offset, last.marks == marks {
                last.length += 1
                runs[runs.count - 1] = last
            } else {
                runs.append(Run(location: offset, length: 1, marks: marks))
            }
        }
        self.runs = runs
    }
}
