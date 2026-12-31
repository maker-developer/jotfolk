import SwiftUI
import JotfolkDesign

/// The app's controls speak one hand: Glyphfolk's open, rounded line drawings, in menus, bars and
/// buttons alike.
extension Glyph {
    /// The icon for a menu or a bar: the Glyphfolk drawing at the controls' line and size.
    var controlImage: Image {
        // The three dots are points, not lines: at the fine line they'd be specks.
        image(size: GlyphStroke.controlSize, weight: self == .moreHorizontal ? 3.2 : GlyphStroke.control)
    }
}

/// A control's icon at a given size, at the controls' line.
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
        let line: CGFloat = glyph == .moreHorizontal ? 3.2 : [.semibold, .bold, .heavy].contains(weight) ? 2.4 : weight == .medium ? 2 : GlyphStroke.control
        // Small, a line this fine would fade.
        GlyphIcon(glyph, size: size, weight: size < 16 ? max(line, 2.2) : line)
    }
}
