import SwiftUI
import JotfolkCore
import JotfolkDesign

#if os(iOS)
typealias PlatformFont = UIFont
typealias PlatformColor = UIColor
#else
typealias PlatformFont = NSFont
typealias PlatformColor = NSColor
#endif

/// How each block type looks: font, spacing above and the hint shown while it is empty.
enum BlockStyle {
    /// Base size and weight on the Large text size; scaled with Dynamic Type on iPhone and iPad.
    private static func metrics(_ type: BlockType) -> (size: CGFloat, weight: PlatformFont.Weight, textStyle: Font.TextStyle) {
        switch type {
        case .heading1: (28, .bold, .title)
        case .heading2: (22, .semibold, .title2)
        case .heading3: (19, .semibold, .title3)
        case .code: (15, .regular, .callout)
        default: (17, .regular, .body)
        }
    }

    /// The platform font for a block's text.
    static func platformFont(_ type: BlockType) -> PlatformFont {
        let m = metrics(type)
        let base: PlatformFont = type == .code
            ? .monospacedSystemFont(ofSize: m.size, weight: m.weight)
            : .systemFont(ofSize: m.size, weight: m.weight)
        #if os(iOS)
        return UIFontMetrics(forTextStyle: uiTextStyle(m.textStyle)).scaledFont(for: base)
        #else
        return base
        #endif
    }

    /// The SwiftUI font matching `platformFont`.
    static func font(_ type: BlockType) -> Font {
        Font(platformFont(type))
    }

    /// The same at its own size, whatever the person's: for a page seen small.
    static func stillFont(_ type: BlockType) -> Font {
        let m = metrics(type)
        return Font((type == .code ? PlatformFont.monospacedSystemFont(ofSize: m.size, weight: m.weight) : .systemFont(ofSize: m.size, weight: m.weight)) as CTFont)
    }

    /// Height of one line of text, used to center markers (bullets, checkboxes) on the first line.
    static func lineHeight(_ type: BlockType) -> CGFloat {
        let font = platformFont(type)
        #if os(iOS)
        return ceil(font.lineHeight)
        #else
        return ceil(font.ascender - font.descender + font.leading)
        #endif
    }

    /// Letter spacing: large headings sit a little tighter, like display type.
    static func kern(_ type: BlockType) -> CGFloat {
        switch type {
        case .heading1: -0.5
        case .heading2: -0.35
        case .heading3: -0.2
        default: 0
        }
    }

    /// Space above the block: headings get room to breathe, list items stay tight.
    static func topSpacing(_ type: BlockType) -> CGFloat {
        switch type {
        case .heading1: Theme.Space.xl
        case .heading2: Theme.Space.l
        case .heading3: Theme.Space.m
        case .callout, .code, .quote: Theme.Space.s
        default: 2
        }
    }

    static func textColor(_ type: BlockType, isChecked: Bool) -> Color {
        if isChecked { return Theme.graphite }
        return type == .quote ? Theme.ink2 : Theme.ink
    }

    /// The hint for an empty block. Paragraphs only show it while focused.
    static func placeholder(_ type: BlockType) -> String {
        switch type {
        case .heading1: String(localized: "Heading 1")
        case .heading2: String(localized: "Heading 2")
        case .heading3: String(localized: "Heading 3")
        case .bulleted, .numbered: String(localized: "List")
        case .todo: String(localized: "To-do")
        case .toggle: String(localized: "Question or title")
        case .quote: String(localized: "Quote")
        case .callout: String(localized: "Key idea")
        case .code: String(localized: "Code")
        default: String(localized: "Write, or type # - [] > for formats")
        }
    }

    #if os(iOS)
    private static func uiTextStyle(_ style: Font.TextStyle) -> UIFont.TextStyle {
        switch style {
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .callout: .callout
        default: .body
        }
    }
    #endif
}

/// The block types offered in the editor toolbar, in menu order.
struct BlockTypeOption: Identifiable {
    let type: BlockType
    let title: LocalizedStringKey
    let glyph: Glyph
    var id: BlockType { type }

    static let all: [BlockTypeOption] = [
        .init(type: .paragraph, title: "Text", glyph: .pilcrow),
        .init(type: .heading1, title: "Heading 1", glyph: .heading1),
        .init(type: .heading2, title: "Heading 2", glyph: .heading2),
        .init(type: .heading3, title: "Heading 3", glyph: .heading3),
        .init(type: .bulleted, title: "Bulleted List", glyph: .list),
        .init(type: .numbered, title: "Numbered List", glyph: .listOrdered),
        .init(type: .todo, title: "To-do", glyph: .listTodo),
        .init(type: .toggle, title: "Toggle", glyph: .chevronRight),
        .init(type: .quote, title: "Quote", glyph: .quote),
        .init(type: .callout, title: "Callout", glyph: .bulbSoft),
        .init(type: .code, title: "Code", glyph: .code),
        .init(type: .divider, title: "Divider", glyph: .minus),
    ]
}
