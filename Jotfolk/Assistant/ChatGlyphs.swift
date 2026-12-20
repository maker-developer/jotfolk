import SwiftUI
import JotfolkDesign

/// The chat's icons are Glyphfolk lines, like the rest of the app's controls: thin, in ink,
/// with round ends. The assistant's screens still name them as Apple's symbols (and the
/// suggestions a study writes keep those names), so each name maps to its glyph here; the few
/// with none fall back to the symbol itself.
extension Glyph {
    init?(chatSymbol name: String) {
        switch name {
        case "checkmark": self = .check
        case "checkmark.circle": self = .checkCircle
        case "xmark": self = .close
        case "plus": self = .plus
        case "minus": self = .minus
        case "pin", "pin.slash": self = .pin
        case "chevron.down": self = .chevronDown
        case "chevron.right": self = .chevronRight
        case "chevron.left": self = .chevronLeft
        case "doc.text", "subpage": self = .fileText
        case "pencil", "pencil.line", "writing": self = .pencil
        case "scissors": self = .scissors
        case "arrow.clockwise": self = .refresh
        case "arrow.uturn.backward", "arrow.uturn.backward.circle": self = .undo
        case "rectangle.on.rectangle": self = .duplicate
        case "text.alignleft": self = .menu
        case "arrow.down": self = .arrowDown
        case "arrow.up": self = .arrowUp
        case "arrow.up.right": self = .arrowUpRight
        case "globe": self = .globe
        case "doc.text.magnifyingglass": self = .fileSearch
        case "text.magnifyingglass", "magnifyingglass", "reading": self = .searchSoft
        case "arrow.turn.down.right": self = .cornerDownRight
        case "square.and.pencil": self = .compose
        case "waveform": self = .waveform
        case "play.rectangle": self = .play
        case "photo": self = .image
        case "camera": self = .camera
        case "square.and.arrow.up": self = .upload
        case "lightbulb", "thinking": self = .bulb
        case "calendar": self = .calendar
        case "calendar.badge.clock": self = .calendarDays
        case "checklist": self = .listTodo
        case "list.bullet.clipboard": self = .clipboardList
        case "questionmark.circle": self = .helpCircle
        case "graduationcap": self = .graduationCap
        case "chart.bar": self = .barChart
        case "clock": self = .clock
        case "flag": self = .flag
        case "book": self = .book
        case "text.append": self = .list
        case "text.quote": self = .quote
        case "arrow.triangle.branch": self = .gitBranch
        case "target": self = .target
        case "heart": self = .heart
        case "trash", "file.tag.deleted": self = .trash
        case "folder", "questionmark.folder": self = .folder
        case "tablecells", "table", "database": self = .table
        case "link": self = .link
        case "bookmark": self = .bookmark
        case "character.cursor.ibeam": self = .textCursor
        case "info.circle": self = .info
        case "ellipsis": self = .moreHorizontal
        case "bubble.left", "bubble.left.and.bubble.right": self = .message
        case "mic": self = .mic
        case "curlybraces", "terminal", "swift": self = .code
        case "shippingbox": self = .archive
        case "equation": self = .sigma
        case "file.tag.new", "creating": self = .filePlus
        case "canvas": self = .penNib
        case "doc.on.doc": self = .copy
        case "doc.richtext": self = .fileText
        case "doc.plaintext": self = .file
        case "eye.slash": self = .eye
        case "checkmark.seal": self = .checkCircle
        case "slider.horizontal.3", "gearshape": self = .settings
        case "chevron.left.forwardslash.chevron.right", "curlybraces.square", "hammer",
             "point.3.connected.trianglepath.dotted", "cylinder", "paintbrush": self = .code
        case "cup.and.saucer": self = .code
        case "key": self = .key
        case "lock": self = .lock
        case "number": self = .hash
        case "chart.xyaxis.line": self = .barChart
        case "repeat": self = .sync
        case "clock.arrow.circlepath": self = .history
        case "list.bullet.indent": self = .indent
        case "list.bullet": self = .list
        case "square.stack.3d.up": self = .layout
        case "doc.zipper": self = .archive
        case "function": self = .function
        case "squareshape.split.3x3": self = .grid
        case "alarm": self = .alarm
        case "bell": self = .bellClassic
        case "play": self = .play
        default: return nil
        }
    }
}

extension Font.Weight {
    /// The stroke on the 24 grid that reads like this weight of a symbol: regular is the
    /// controls' line.
    var glyphStroke: CGFloat {
        switch self {
        case .ultraLight, .thin, .light: GlyphStroke.control - 0.25
        case .medium: GlyphStroke.control + 0.25
        case .semibold: GlyphStroke.control + 0.5
        case .bold, .heavy, .black: GlyphStroke.control + 0.8
        default: GlyphStroke.control
        }
    }
}
