import SwiftUI

extension Glyph {
    /// The icon as a template image, tinted by the foreground style.
    public var image: Image {
        Image(rawValue, bundle: .module)
    }

    /// Resolves a stored page icon name. Unknown names (or emoji) return `nil`.
    public init?(named name: String?) {
        guard let name else { return nil }
        self.init(rawValue: name)
    }
}

/// A Glyphfolk icon at a fixed size. Inherits the foreground style.
public struct GlyphIcon: View {
    private let glyph: Glyph
    private let size: CGFloat

    /// - Parameters:
    ///   - glyph: The icon.
    ///   - size: 16 for dense lists, 20 for the sidebar, 24 for toolbars, 32 for empty states.
    public init(_ glyph: Glyph, size: CGFloat = 20) {
        self.glyph = glyph
        self.size = size
    }

    public var body: some View {
        glyph.image
            .resizable()
            .renderingMode(.template)
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// A page's icon: a Glyphfolk icon, an emoji, or a default page glyph.
public struct PageIconView: View {
    private let icon: String?
    private let size: CGFloat

    public init(_ icon: String?, size: CGFloat = 20) {
        self.icon = icon
        self.size = size
    }

    public var body: some View {
        if let glyph = Glyph(named: icon) {
            GlyphIcon(glyph, size: size)
        } else if let icon, !icon.isEmpty {
            Text(icon)
                .font(.system(size: size * 0.85))
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            GlyphIcon(.fileText, size: size)
        }
    }
}

#Preview("Glyphs") {
    ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 72))], spacing: 16) {
            ForEach(Glyph.allCases, id: \.self) { glyph in
                VStack(spacing: 6) {
                    GlyphIcon(glyph, size: 24)
                    Text(glyph.rawValue).font(.caption2).foregroundStyle(Theme.graphite)
                }
            }
        }
        .padding()
    }
}
