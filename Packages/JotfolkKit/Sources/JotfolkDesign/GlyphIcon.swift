import JotfolkCore
import SwiftUI
import Foundation

// MARK: - Outline

/// Glyphfolk icons are drawn from vector outlines, not image assets: they stay sharp at any
/// size and the stroke weight is a design token instead of being baked into the artwork.
public enum GlyphStroke {
    /// Stroke width on the 24 x 24 grid. Glyphfolk publishes 1.5; Jotfolk draws slightly
    /// lighter for a calmer, more minimal page.
    public static let weight: CGFloat = 1.3
    /// The tab bar and the bars at the top of screens: a firmer line, so the icons people tap
    /// most hold their own next to the system's text and glass.
    public static let bar: CGFloat = 1.75
    /// The controls' line: menus, settings rows, the tab bar and the chat's icons. Open line
    /// drawings in ink, a touch firmer than the page's, the same everywhere a person taps.
    public static let control: CGFloat = 1.55
    /// The size controls draw their icons at, on the 24 grid (the drawing itself sits inside).
    public static let controlSize: CGFloat = 22
}

extension Glyph {
    /// The outline on the 24 x 24 grid, built from the generated drawing program.
    public var outline: Path {
        GlyphOutlineCache.shared.path(for: self)
    }

    /// Resolves a stored page icon name. Unknown names (or emoji) return `nil`.
    public init?(named name: String?) {
        guard let name else { return nil }
        self.init(rawValue: name)
    }

    /// The icon rendered as a template image, for places that only accept `Image`
    /// (menus, swipe actions, `Label` in system controls). Prefer `GlyphIcon` elsewhere.
    public func image(size: CGFloat = 20, weight: CGFloat = GlyphStroke.weight) -> Image {
        GlyphOutlineCache.shared.image(for: self, size: size, weight: weight)
    }

    /// Default-size template image. See `image(size:)`.
    public var image: Image { image() }
}

/// Parses drawing programs once and keeps the results.
final class GlyphOutlineCache: @unchecked Sendable {
    static let shared = GlyphOutlineCache()

    private let lock = NSLock()
    private var paths: [Glyph: Path] = [:]
    private var images: [String: CGImage] = [:]

    func path(for glyph: Glyph) -> Path {
        lock.lock()
        defer { lock.unlock() }
        if let path = paths[glyph] { return path }
        let path = Self.parse(glyph.program)
        paths[glyph] = path
        return path
    }

    func image(for glyph: Glyph, size: CGFloat, weight: CGFloat) -> Image {
        let scale: CGFloat = 3
        let key = "\(glyph.rawValue)@\(size)/\(weight)"
        lock.lock()
        let cached = images[key]
        lock.unlock()
        if let cached {
            return Image(decorative: cached, scale: scale).renderingMode(.template)
        }
        let outline = path(for: glyph)
        let pixels = Int((size * scale).rounded(.up))
        guard pixels > 0,
              let context = CGContext(
                data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return Image(systemName: "questionmark") }
        let unit = CGFloat(pixels) / 24
        // Core Graphics has a bottom-left origin; the outline uses top-left.
        context.translateBy(x: 0, y: CGFloat(pixels))
        context.scaleBy(x: unit, y: -unit)
        context.addPath(outline.cgPath)
        context.setLineWidth(weight)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.strokePath()
        guard let cgImage = context.makeImage() else { return Image(systemName: "questionmark") }
        lock.lock()
        images[key] = cgImage
        lock.unlock()
        return Image(decorative: cgImage, scale: scale).renderingMode(.template)
    }

    /// Interprets the program written by scripts/generate_glyphs.py (absolute M, L, C, Z, E, R).
    static func parse(_ program: String) -> Path {
        var path = Path()
        let tokens = program.split(separator: " ")
        var index = 0
        func number() -> CGFloat {
            defer { index += 1 }
            guard index < tokens.count, let value = Double(tokens[index]) else { return 0 }
            return CGFloat(value)
        }
        func point() -> CGPoint {
            let x = number()
            return CGPoint(x: x, y: number())
        }
        while index < tokens.count {
            let op = tokens[index]
            index += 1
            switch op {
            case "M": path.move(to: point())
            case "L": path.addLine(to: point())
            case "C":
                let c1 = point(), c2 = point()
                path.addCurve(to: point(), control1: c1, control2: c2)
            case "Z": path.closeSubpath()
            case "E":
                let center = point()
                let rx = number(), ry = number()
                path.addEllipse(in: CGRect(x: center.x - rx, y: center.y - ry, width: rx * 2, height: ry * 2))
            case "R":
                let origin = point()
                let width = number(), height = number(), radius = number()
                let rect = CGRect(origin: origin, size: CGSize(width: width, height: height))
                path.addRoundedRect(in: rect, cornerSize: CGSize(width: radius, height: radius), style: .circular)
            default:
                continue
            }
        }
        return path
    }
}

/// A glyph outline scaled to fit its frame.
public struct GlyphShape: Shape {
    public var glyph: Glyph

    public init(_ glyph: Glyph) {
        self.glyph = glyph
    }

    public func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let unit = side / 24
        let transform = CGAffineTransform(translationX: rect.midX - side / 2, y: rect.midY - side / 2)
            .scaledBy(x: unit, y: unit)
        return glyph.outline.applying(transform)
    }
}

// MARK: - Views

/// A Glyphfolk icon at a fixed size. Inherits the foreground style.
public struct GlyphIcon: View {
    private let glyph: Glyph
    private let size: CGFloat
    private let weight: CGFloat

    /// - Parameters:
    ///   - glyph: The icon.
    ///   - size: 16 for dense lists, 20 for the sidebar, 24 for toolbars, 32 for empty states.
    ///   - weight: Stroke width on the 24 x 24 grid.
    public init(_ glyph: Glyph, size: CGFloat = 20, weight: CGFloat = GlyphStroke.weight) {
        self.glyph = glyph
        self.size = size
        self.weight = weight
    }

    public var body: some View {
        GlyphShape(glyph)
            .stroke(style: StrokeStyle(lineWidth: weight * size / 24, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// A page's icon: a Glyphfolk icon, an emoji, or a default page glyph.
public struct PageIconView: View {
    private let icon: String?
    private let size: CGFloat
    private let weight: CGFloat

    public init(_ icon: String?, size: CGFloat = 20, weight: CGFloat = GlyphStroke.weight) {
        // Only the sign: its paint and its folder are the app's to draw.
        let mark = PageMark(icon)
        self.icon = mark.sign ?? (mark.isFolder ? "folder" : nil)
        self.size = size
        self.weight = weight
    }

    public var body: some View {
        // The catalog's own drawing first, so a project shows the very icon it was given.
        if let icon = GlyphCatalog.icon(named: icon) {
            CatalogIconView(icon, size: size, weight: weight)
        } else if let glyph = Glyph(named: icon) {
            GlyphIcon(glyph, size: size, weight: weight)
        } else if let icon, !icon.isEmpty {
            Text(icon)
                .font(.system(size: size * 0.85))
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            GlyphIcon(.fileText, size: size, weight: weight)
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
