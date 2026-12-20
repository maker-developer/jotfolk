import SwiftUI
import JotfolkDesign

/// The app's controls speak Apple's outline symbols, like the tab bar and the toolbars. Each
/// Glyphfolk glyph a menu or a bar uses maps to its SF Symbol here; the few with no Apple
/// equivalent (the H1, H2 and H3 marks, the sparkle) keep their own drawing. Page icons, which
/// are the person's own choice, are content and stay Glyphfolk.
extension Glyph {
    var appleSymbol: String? {
        switch self {
        case .trash: "trash"
        case .plus: "plus"
        case .fileText: "doc.text"
        case .file: "doc"
        case .share: "square.and.arrow.up"
        case .layout: "rectangle.stack"
        case .check: "checkmark"
        case .arrowDown: "arrow.down"
        case .arrowUp: "arrow.up"
        case .arrowRight: "arrow.right"
        case .pencil: "pencil.and.scribble"
        case .minus: "minus"
        case .globe: "globe"
        case .externalLink: "arrow.up.right.square"
        case .copy: "doc.on.doc"
        case .bellClassic: "bell"
        case .users: "person.2"
        case .message: "bubble.left"
        case .lock: "lock"
        case .listTodo: "checklist.unchecked"
        case .link: "link"
        case .highlighter: "highlighter"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .clock: "clock"
        case .chevronRight: "chevron.right"
        case .chevronLeft: "chevron.left"
        case .calendar, .calendarDays: "calendar"
        case .calendarCheck: "calendar.badge.checkmark"
        case .type: "textformat"
        case .table: "tablecells"
        case .alignLeft: "text.alignleft"
        case .alignCenter: "text.aligncenter"
        case .alignRight: "text.alignright"
        case .sync: "repeat"
        case .settings: "gearshape"
        case .searchSoft: "magnifyingglass"
        case .pilcrow: "text.alignleft"
        case .list: "list.bullet"
        case .listOrdered: "list.number"
        case .lasso: "lasso"
        case .images: "photo.on.rectangle"
        case .image: "photo"
        case .camera: "camera"
        case .folder: "folder"
        case .eraser: "eraser"
        case .close: "xmark"
        case .checkSquare: "checkmark.square"
        case .undo: "arrow.uturn.backward"
        case .redo: "arrow.uturn.forward"
        case .toggle: "chevron.down.circle"
        case .bold: "bold"
        case .italic: "italic"
        case .strikethrough: "strikethrough"
        case .star: "star"
        case .reply: "arrowshape.turn.up.left"
        case .quote: "text.quote"
        case .penNib: "pencil.tip"
        case .logOut: "rectangle.portrait.and.arrow.right"
        case .layoutList: "list.bullet.rectangle"
        case .gripVertical: "line.3.horizontal"
        case .grid: "square.grid.3x3"
        case .clipboardList: "list.clipboard"
        case .bulbSoft: "lightbulb"
        case .bookmark: "bookmark"
        case .chevronDown: "chevron.down"
        case .textCursor: "character.cursor.ibeam"
        case .keyboard: "chevron.down"
        case .moreHorizontal: "ellipsis"
        case .indent: "increase.indent"
        case .outdent: "decrease.indent"
        default: nil
        }
    }

    /// The icon for a menu or a bar: the Glyphfolk drawing at the controls' line and size.
    var controlImage: Image {
        // The three dots are points, not lines: at the fine line they'd be specks.
        image(size: GlyphStroke.controlSize, weight: self == .moreHorizontal ? 3.2 : GlyphStroke.control)
    }
}

/// A control's icon at a given size: the outline SF Symbol when there is one, otherwise the
/// Glyphfolk drawing at the same optical size.
struct ControlSymbol: View {
    let glyph: Glyph
    var size: CGFloat = Theme.Icon.l
    var weight: Font.Weight = .regular

    init(_ glyph: Glyph, size: CGFloat = Theme.Icon.l, weight: Font.Weight = .regular) {
        self.glyph = glyph
        self.size = size
        self.weight = weight
    }

    var body: some View {
        if let symbol = glyph.appleSymbol {
            Image(systemName: symbol)
                .font(.system(size: size * 0.86, weight: weight))
                .frame(width: size, height: size)
        } else {
            GlyphIcon(glyph, size: size)
        }
    }
}
