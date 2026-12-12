import Testing
@testable import JotfolkCore

struct BlockEditingTests {
    typealias Shape = BlockEditing.Shape

    @Test func recognizesTypedShortcuts() {
        let cases: [(String, BlockType, String)] = [
            ("# Cell", .heading1, "Cell"),
            ("## Organelles", .heading2, "Organelles"),
            ("### Mitochondria", .heading3, "Mitochondria"),
            ("- ", .bulleted, ""),
            ("* item", .bulleted, "item"),
            ("1. First", .numbered, "First"),
            ("12) Twelfth", .numbered, "Twelfth"),
            ("[] Study", .todo, "Study"),
            ("[ ] ", .todo, ""),
            ("> What is ATP?", .toggle, "What is ATP?"),
            ("“ Quote", .quote, "Quote"),
            ("\" Quote", .quote, "Quote"),
            ("! Key idea", .callout, "Key idea"),
            ("---", .divider, ""),
            ("—-", .divider, ""),
            ("```", .code, ""),
        ]
        for (text, type, remainder) in cases {
            #expect(BlockEditing.shortcut(in: text) == .init(type: type, remainder: remainder), "\(text)")
        }
    }

    @Test func ignoresTextThatOnlyLooksLikeAShortcut() {
        for text in ["#hashtag", "-5 degrees", "1.5 mg", "2024. A year", "Hello", "--", ">", ""] {
            #expect(BlockEditing.shortcut(in: text) == nil, "\(text)")
        }
    }

    @Test func returnContinuesListsAndLeavesThemWhenEmpty() {
        #expect(BlockEditing.returnAction(for: Shape(.bulleted), text: "a") == .split(newType: .bulleted, newIndent: 0))
        #expect(BlockEditing.returnAction(for: Shape(.todo, indent: 2), text: "a") == .split(newType: .todo, newIndent: 2))
        #expect(BlockEditing.returnAction(for: Shape(.numbered), text: "") == .convert(to: .paragraph))
        #expect(BlockEditing.returnAction(for: Shape(.bulleted, indent: 1), text: "") == .outdent)
    }

    @Test func returnInAToggleStartsTheAnswerInside() {
        #expect(BlockEditing.returnAction(for: Shape(.toggle, indent: 1), text: "Q") == .split(newType: .paragraph, newIndent: 2))
        #expect(BlockEditing.returnAction(for: Shape(.toggle), text: "") == .convert(to: .paragraph))
    }

    @Test func returnAfterHeadingsAndQuotesStartsAParagraph() {
        #expect(BlockEditing.returnAction(for: Shape(.heading1), text: "Title") == .split(newType: .paragraph, newIndent: 0))
        #expect(BlockEditing.returnAction(for: Shape(.quote), text: "x") == .split(newType: .paragraph, newIndent: 0))
        #expect(BlockEditing.returnAction(for: Shape(.code), text: "let x") == .lineBreak)
    }

    @Test func backspaceUndoesFormattingBeforeMerging() {
        #expect(BlockEditing.backspaceAction(for: Shape(.heading2), previous: Shape(.paragraph)) == .convertToParagraph)
        #expect(BlockEditing.backspaceAction(for: Shape(.paragraph, indent: 1), previous: Shape(.bulleted)) == .outdent)
        #expect(BlockEditing.backspaceAction(for: Shape(.paragraph), previous: Shape(.heading1)) == .mergeIntoPrevious)
        #expect(BlockEditing.backspaceAction(for: Shape(.paragraph), previous: Shape(.divider)) == .deletePrevious)
        #expect(BlockEditing.backspaceAction(for: Shape(.paragraph), previous: Shape(.canvas)) == .nothing)
        #expect(BlockEditing.backspaceAction(for: Shape(.paragraph), previous: nil) == .nothing)
    }

    @Test func indentationGoesOneLevelBelowThePreviousBlock() {
        #expect(BlockEditing.allowedIndent(after: nil) == 0)
        #expect(BlockEditing.allowedIndent(after: Shape(.bulleted, indent: 2)) == 3)
        #expect(BlockEditing.allowedIndent(after: Shape(.bulleted, indent: 6)) == 6)
    }

    @Test func numbersListsPerLevel() {
        let shapes = [
            Shape(.numbered), Shape(.numbered),
            Shape(.numbered, indent: 1), Shape(.paragraph, indent: 1), Shape(.numbered, indent: 1),
            Shape(.numbered),
            Shape(.paragraph),
            Shape(.numbered),
        ]
        #expect(BlockEditing.listNumbers(shapes) == [1, 2, 1, nil, 1, 3, nil, 1])
    }

    @Test func collapsedTogglesHideTheirContent() {
        let shapes = [
            Shape(.toggle), Shape(.paragraph, indent: 1), Shape(.toggle, indent: 1), Shape(.paragraph, indent: 2),
            Shape(.paragraph),
        ]
        #expect(BlockEditing.hiddenBlocks(shapes, collapsed: [true, false, false, false, false]) == [false, true, true, true, false])
        #expect(BlockEditing.hiddenBlocks(shapes, collapsed: [false, false, true, false, false]) == [false, false, false, true, false])
    }
}
