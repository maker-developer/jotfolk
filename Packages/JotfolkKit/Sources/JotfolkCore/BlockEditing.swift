/// The editing rules of the block editor, kept free of UI so they can be tested.
///
/// The editor asks these functions what a keystroke means (a typed shortcut, Return,
/// Backspace at the start of a block) and applies the answer to the data.
public enum BlockEditing {
    /// The deepest indentation a block can have.
    public static let maxIndent = 6

    /// A block's type and indentation: all the rules need to know about its neighbors.
    public struct Shape: Equatable, Sendable {
        public var type: BlockType
        public var indent: Int

        public init(_ type: BlockType, indent: Int = 0) {
            self.type = type
            self.indent = indent
        }
    }

    // MARK: - Typed shortcuts

    /// A shortcut typed at the start of a plain paragraph.
    public struct Shortcut: Equatable, Sendable {
        public var type: BlockType
        /// The text left after removing the shortcut characters.
        public var remainder: String
    }

    /// Recognizes Markdown-like prefixes: `# `, `## `, `### `, `- `, `* `, `1. `, `[] `, `> `,
    /// `" `, `! `, `---` and three backticks. Smart punctuation variants count too (“ and —).
    public static func shortcut(in text: String) -> Shortcut? {
        let prefixes: [(String, BlockType)] = [
            ("### ", .heading3), ("## ", .heading2), ("# ", .heading1),
            ("- ", .bulleted), ("* ", .bulleted), ("• ", .bulleted),
            ("[] ", .todo), ("[ ] ", .todo),
            ("> ", .toggle),
            ("\" ", .quote), ("“ ", .quote), ("” ", .quote), ("| ", .quote),
            ("! ", .callout),
        ]
        for (prefix, type) in prefixes where text.hasPrefix(prefix) {
            return Shortcut(type: type, remainder: String(text.dropFirst(prefix.count)))
        }
        // "1. " or "1) " with any number.
        let digits = text.prefix(while: \.isNumber)
        if !digits.isEmpty, digits.count <= 3 {
            let rest = text.dropFirst(digits.count)
            if rest.hasPrefix(". ") || rest.hasPrefix(") ") {
                return Shortcut(type: .numbered, remainder: String(rest.dropFirst(2)))
            }
        }
        // Whole-text shortcuts. iOS turns "--" into an em dash as you type.
        if ["---", "—-", "——", "–-", "***", "___"].contains(text) {
            return Shortcut(type: .divider, remainder: "")
        }
        if text == "```" {
            return Shortcut(type: .code, remainder: "")
        }
        return nil
    }

    // MARK: - Return

    public enum ReturnAction: Equatable, Sendable {
        /// Keep the text before the caret here; put the rest in a new block below.
        case split(newType: BlockType, newIndent: Int)
        /// Leave the list (or toggle): the empty block becomes this type instead.
        case convert(to: BlockType)
        /// Move an empty nested list item one level out.
        case outdent
        /// Insert a line break inside the block (code).
        case lineBreak
    }

    /// What Return does at the caret of a block whose whole text is `text`.
    public static func returnAction(for shape: Shape, text: String) -> ReturnAction {
        let isEmpty = text.isEmpty
        switch shape.type {
        case .bulleted, .numbered, .todo:
            if isEmpty {
                return shape.indent > 0 ? .outdent : .convert(to: .paragraph)
            }
            return .split(newType: shape.type, newIndent: shape.indent)
        case .toggle:
            if isEmpty { return .convert(to: .paragraph) }
            // The answer goes inside the toggle.
            return .split(newType: .paragraph, newIndent: min(shape.indent + 1, maxIndent))
        case .quote, .callout:
            if isEmpty { return .convert(to: .paragraph) }
            return .split(newType: .paragraph, newIndent: shape.indent)
        case .code:
            return .lineBreak
        default:
            return .split(newType: .paragraph, newIndent: shape.indent)
        }
    }

    // MARK: - Backspace at the start

    public enum BackspaceAction: Equatable, Sendable {
        /// Turn a heading, list item, quote... back into plain text, keeping its words.
        case convertToParagraph
        case outdent
        /// Append this block's text to the previous text block and remove this one.
        case mergeIntoPrevious
        /// Remove the previous block (a divider, or anything without text).
        case deletePrevious
        case nothing
    }

    /// What Backspace does with the caret at the very start of a block.
    public static func backspaceAction(for shape: Shape, previous: Shape?) -> BackspaceAction {
        if shape.type != .paragraph && shape.type.hasText {
            return .convertToParagraph
        }
        if shape.indent > 0 {
            return .outdent
        }
        guard let previous else { return .nothing }
        // A canvas holds handwriting: never lose it to a stray backspace.
        if previous.type == .canvas { return .nothing }
        return previous.type.hasText ? .mergeIntoPrevious : .deletePrevious
    }

    // MARK: - Indentation

    /// How deep a block may go: one level below the block before it.
    public static func allowedIndent(after previous: Shape?) -> Int {
        guard let previous else { return 0 }
        return min(previous.indent + 1, maxIndent)
    }

    // MARK: - Layout

    /// The number shown before each numbered item (`nil` for other blocks). Numbering restarts
    /// after any block at the same level that is not numbered; nested blocks don't break it.
    public static func listNumbers(_ shapes: [Shape]) -> [Int?] {
        var result: [Int?] = []
        // Running count per indentation level.
        var counters: [Int: Int] = [:]
        for shape in shapes {
            // Leaving a level ends the lists nested deeper than the current block.
            counters = counters.filter { $0.key <= shape.indent }
            if shape.type == .numbered {
                let next = (counters[shape.indent] ?? 0) + 1
                counters[shape.indent] = next
                result.append(next)
            } else {
                counters[shape.indent] = nil
                result.append(nil)
            }
        }
        return result
    }

    /// Which blocks are hidden inside collapsed toggles: everything after a collapsed toggle
    /// that is indented deeper than it, until the indentation comes back.
    /// `folds` says which blocks fold what is indented under them (toggles by default; also
    /// toggle headings and column groups, which the app knows from the payload).
    public static func hiddenBlocks(_ shapes: [Shape], collapsed: [Bool], folds: [Bool]? = nil) -> [Bool] {
        var result: [Bool] = []
        var hideDeeperThan: Int?
        for (index, shape) in shapes.enumerated() {
            if let level = hideDeeperThan, shape.indent > level {
                result.append(true)
                continue
            }
            hideDeeperThan = nil
            result.append(false)
            let canFold = folds.map { index < $0.count && $0[index] } ?? (shape.type == .toggle)
            if canFold, index < collapsed.count, collapsed[index] {
                hideDeeperThan = shape.indent
            }
        }
        return result
    }
}
