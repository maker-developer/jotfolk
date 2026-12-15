import SwiftUI
import JotfolkDesign

#if os(iOS)

// MARK: - Ink in the tab bar

/// The tab bar's icons, each filled from inside with a color of its own. The open tab shows its icon
/// colored in, after a drop lands, splashes and the icon bounces; the other tabs keep the plain
/// template the bar grays.
///
/// The system tab bar only takes an `Image`, so each gesture is a run of frames, drawn once and
/// kept, that the label swaps about 30 times a second for under a second. Then the icon rests in
/// its color. With Reduce Motion the color is there at once.
@Observable
final class TabInk {
    /// The tab whose gesture is playing, or played last.
    private(set) var playing: AppTab?
    /// The frame of that gesture on screen; the last one is the icon at rest.
    private(set) var frame = TabInkArt.lastFrame
    @ObservationIgnored private var task: Task<Void, Never>?

    /// Plays the gesture of the tab that just opened.
    func play(_ tab: AppTab, animated: Bool) {
        task?.cancel()
        playing = tab
        guard animated else {
            frame = TabInkArt.lastFrame
            return
        }
        frame = 0
        task = Task { [weak self] in
            for next in 1...TabInkArt.lastFrame {
                try? await Task.sleep(for: TabInkArt.frameDuration)
                guard !Task.isCancelled, let self else { return }
                self.frame = next
            }
        }
    }

    /// The icon for a tab's label: in color when it is the open tab, the template otherwise.
    func icon(for tab: AppTab, current: AppTab, dark: Bool) -> Image {
        guard tab == current else { return TabInkArt.template(tab) }
        let frame = playing == tab ? frame : TabInkArt.lastFrame
        return TabInkArt.image(tab, frame: frame, dark: dark)
    }
}

// MARK: - Drawing

/// Draws the colored icons and their gestures. Each tab takes one of the soft colors the menus
/// already use (Account's badges, Home's tiles, Jot's topics), laid inside the outline by hand: an
/// uneven watercolor patch a little off the lines, with a darker rim where the paint dried.
///
/// - Home: honey, the menus' sand made warmer. The paint follows the house's shape without
///   tracing it, the door stays clear, and at the end a light comes on in the doorway.
/// - Today: sage, like tasks and lists. Pages: sky, like pages.
///   Jot: peach, like the cat's badge in Account. Marketplace (hidden for now): mint.
///
/// When the tab opens, a drop lands in the middle, splashes a few droplets, and the patch grows past
/// its size and wobbles back while the whole icon squashes and springs (about 0.9 seconds).
enum TabInkArt {
    static let frameCount = 27
    static var lastFrame: Int { frameCount - 1 }
    static let frameDuration: Duration = .milliseconds(33)
    /// The length of the gesture, in seconds, for the spring's numbers.
    private static let seconds: CGFloat = 0.9

    private static let size = Theme.Icon.l
    private static let weight = GlyphStroke.bar
    private static let scale: CGFloat = 3
    private static var frames: [String: CGImage] = [:]
    private static var cats: [JotCat.Mood: CGImage] = [:]

    /// The icon as the bar had it before: a template image it tints itself.
    static func template(_ tab: AppTab) -> Image {
        switch tab {
        case .home: Glyph.home.image(size: size, weight: weight)
        case .today: Glyph.calendarCheck.image(size: size, weight: weight)
        case .pages: Glyph.fileText.image(size: size, weight: weight)
        case .marketplace: Glyph.store.image(size: size, weight: weight)
        case .jot: JotCat.image(size: size, weight: weight)
        }
    }

    /// One frame of a tab's gesture, in its own colors (the bar does not tint it).
    static func image(_ tab: AppTab, frame: Int, dark: Bool) -> Image {
        let frame = min(max(frame, 0), lastFrame)
        let key = "\(tab)/\(dark)/\(frame)"
        if let cached = frames[key] {
            return Image(decorative: cached, scale: scale).renderingMode(.original)
        }
        let progress = CGFloat(frame) / CGFloat(lastFrame)
        guard let drawn = draw(tab, progress: progress, dark: dark) else { return template(tab) }
        frames[key] = drawn
        return Image(decorative: drawn, scale: scale).renderingMode(.original)
    }

    // MARK: Styles

    private struct Style {
        /// The paint, light and dark (deeper in dark mode, so it holds on the dark glass).
        var fill: (UInt32, UInt32)
        /// The rim where the paint dried, light and dark.
        var rim: (UInt32, UInt32)
        /// The patch on the 24 x 24 grid: its middle, its half width and height, and how square
        /// it is (2 is an ellipse, 4 a soft rounded square).
        var center: CGPoint
        var radii: CGSize
        var squareness: CGFloat
        /// Where the patch's waves sit, so each icon's edge is its own.
        var phases: (CGFloat, CGFloat, CGFloat)
        /// The directions the droplets fly, in radians.
        var drops: [CGFloat]
        /// A patch that follows a shape, in place of the soft rounded one: its corners, measured
        /// from `center` on the grid and set a little off the lines.
        var polygon: [CGPoint]? = nil
        /// A light that comes on in the doorway, light and dark (Home only).
        var glow: (UInt32, UInt32)? = nil
    }

    private static func styleFor(_ tab: AppTab) -> Style {
        switch tab {
        case .home:
            Style(fill: (0xEBCB86, 0xA07C36), rim: (0xB8893A, 0xE6C27A),
                  center: CGPoint(x: 12.4, y: 14), radii: CGSize(width: 7, height: 6.5), squareness: 2.6,
                  phases: (0.4, 2.1, 4.0), drops: [-2.2, -0.9, 0.5, 1.7, 2.8],
                  polygon: [CGPoint(x: 0.1, y: -8.9), CGPoint(x: 7.1, y: -3.1), CGPoint(x: 7.3, y: 5.9),
                            CGPoint(x: -7.1, y: 6.0), CGPoint(x: -7.3, y: -3.0)],
                  glow: (0xF4C24F, 0xF7D26A))
        case .today:
            Style(fill: (0xA8CF9E, 0x5E8F62), rim: (0x5E9A62, 0x9ED19A),
                  center: CGPoint(x: 12.5, y: 13.4), radii: CGSize(width: 8.2, height: 7.4), squareness: 4,
                  phases: (1.3, 0.2, 2.9), drops: [-2.6, -1.4, 0.2, 1.2, 2.4])
        case .pages:
            Style(fill: (0xA9C2F0, 0x5677B8), rim: (0x5B83CC, 0x9DB9F0),
                  center: CGPoint(x: 12.4, y: 12.6), radii: CGSize(width: 6.6, height: 8.2), squareness: 4,
                  phases: (2.4, 3.3, 0.8), drops: [-2.9, -1.8, -0.3, 1.0, 2.2])
        case .marketplace:
            Style(fill: (0x9EDCC9, 0x4C9C86), rim: (0x4FA58C, 0x8FD8C2),
                  center: CGPoint(x: 12.4, y: 14), radii: CGSize(width: 7.6, height: 6.5), squareness: 3.5,
                  phases: (3.1, 1.1, 0.3), drops: [-2.5, -1.1, 0.4, 1.5, 2.7])
        case .jot:
            Style(fill: (0xF5BF8E, 0xB9784A), rim: (0xD9894F, 0xEFAE7A),
                  center: CGPoint(x: 12.4, y: 14.4), radii: CGSize(width: 7.2, height: 6.2), squareness: 2.4,
                  phases: (0.9, 1.7, 3.6), drops: [-2.4, -1.2, 0, 1.4, 2.6])
        }
    }

    /// The lines, close to the bar's own icon color.
    private static func line(dark: Bool) -> CGColor {
        color(dark ? 0xEEEEEE : 0x1A1A1A)
    }

    // MARK: Motion

    /// Where the gesture is at a moment: the patch's size and wobble, the icon's squash, and how
    /// far the droplets have flown (1 is gone).
    private struct Pose {
        var grow: CGFloat = 1
        var wobble: CGFloat = 0.05
        var drift: CGFloat = 0
        var squashX: CGFloat = 1
        var squashY: CGFloat = 1
        var drops: CGFloat = 1
    }

    private static func poseAt(_ t: CGFloat) -> Pose {
        guard t < 1 else { return Pose() }
        let u = t * seconds
        let decay = exp(-5 * u)
        let spring = decay * sin(14 * u)
        return Pose(grow: 1 - exp(-6 * u) * cos(12 * u),
                    wobble: 0.05 + 0.13 * decay,
                    drift: u * 7,
                    squashX: 1 + 0.10 * spring,
                    squashY: 1 - 0.14 * spring,
                    drops: min(1, t / 0.6))
    }

    // MARK: Frames

    private static func draw(_ tab: AppTab, progress t: CGFloat, dark: Bool) -> CGImage? {
        let style = styleFor(tab)
        let pixels = Int((size * scale).rounded(.up))
        guard pixels > 0,
              let context = CGContext(
                data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        // Draw on the 24 x 24 grid with the origin at the top left, like the outlines.
        let unit = CGFloat(pixels) / 24
        context.translateBy(x: 0, y: CGFloat(pixels))
        context.scaleBy(x: unit, y: -unit)

        let pose = poseAt(t)
        let paint = color(dark ? style.fill.1 : style.fill.0)
        let rim = color(dark ? style.rim.1 : style.rim.0)

        // The whole icon squashes and springs from its foot.
        context.translateBy(x: 12, y: 21)
        context.scaleBy(x: pose.squashX, y: pose.squashY)
        context.translateBy(x: -12, y: -21)

        if pose.grow > 0.01 {
            // The patch, with its dried rim.
            context.addPath(patch(style, grow: pose.grow, wobble: pose.wobble, drift: pose.drift).cgPath)
            context.setFillColor(paint.copy(alpha: 0.92) ?? paint)
            context.setStrokeColor(rim.copy(alpha: 0.55) ?? rim)
            context.setLineWidth(0.9)
            context.drawPath(using: .fillStroke)
            // A darker pool off center, so the color is uneven like real paint.
            var pool = style
            pool.center = CGPoint(x: style.center.x - 1.2, y: style.center.y - 1)
            context.addPath(patch(pool, grow: pose.grow * 0.55, wobble: pose.wobble * 1.4, drift: pose.drift + 2).cgPath)
            context.setFillColor(rim.copy(alpha: 0.18) ?? rim)
            context.fillPath()
            if let glow = style.glow {
                // The doorway stays clear of paint, then a light comes on there, with a flicker.
                context.saveGState()
                context.setBlendMode(.clear)
                context.addPath(doorway.cgPath)
                context.fillPath()
                context.restoreGState()
                let on: CGFloat = t >= 1 ? 1 : min(1, max(0, (t - 0.55) / 0.25))
                let settle: CGFloat = min(1, max(0, (t - 0.8) / 0.2))
                let flicker: CGFloat = t >= 1 ? 1 : 1 - 0.35 * max(0, sin(t * 40)) * (1 - settle)
                if on > 0 {
                    let light = color(dark ? glow.1 : glow.0)
                    context.addPath(doorway.cgPath)
                    context.setFillColor(light.copy(alpha: 0.9 * on * flicker) ?? light)
                    context.fillPath()
                }
            }
        }

        if pose.drops < 1 {
            // Droplets fly out of the splash, rise a little and fade.
            let flight = easeOut(pose.drops)
            for (index, angle) in style.drops.enumerated() {
                let distance: CGFloat = 3 + 9 * flight * (0.8 + 0.1 * CGFloat(index % 3))
                let x = style.center.x + cos(angle) * distance
                let y = style.center.y + sin(angle) * distance * 0.9 - 2 * sin(CGFloat.pi * pose.drops)
                let radius: CGFloat = 0.2 + 0.9 * (1 - pose.drops)
                context.setFillColor(paint.copy(alpha: 1 - pose.drops) ?? paint)
                context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
            }
        }

        // The lines on top, as the bar draws them.
        switch tab {
        case .jot:
            // The cat opens its eyes into a smile as the paint lands.
            guard let face = cat(t < 0.45 ? .idle : .happy) else { return nil }
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.saveGState()
            context.translateBy(x: 0, y: 24)
            context.scaleBy(x: 1, y: -1)
            context.draw(face, in: CGRect(x: 0, y: 0, width: 24, height: 24))
            context.restoreGState()
            context.saveGState()
            context.setBlendMode(.sourceIn)
            context.setFillColor(line(dark: dark))
            context.fill(CGRect(x: -8, y: -8, width: 40, height: 40))
            context.restoreGState()
            context.endTransparencyLayer()
        default:
            context.addPath(outline(tab).cgPath)
            context.setLineWidth(weight)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.setStrokeColor(line(dark: dark))
            context.strokePath()
        }
        return context.makeImage()
    }

    private static func outline(_ tab: AppTab) -> Path {
        switch tab {
        case .home: Glyph.home.outline
        case .today: Glyph.calendarCheck.outline
        case .pages: Glyph.fileText.outline
        case .marketplace: Glyph.store.outline
        case .jot: Path()
        }
    }

    /// Inside Home's door, within its lines.
    private static let doorway: Path = {
        var path = Path()
        path.move(to: CGPoint(x: 9.9, y: 20))
        path.addLine(to: CGPoint(x: 9.9, y: 16.6))
        path.addCurve(to: CGPoint(x: 12, y: 14.4), control1: CGPoint(x: 9.9, y: 15.4), control2: CGPoint(x: 10.8, y: 14.4))
        path.addCurve(to: CGPoint(x: 14.1, y: 16.6), control1: CGPoint(x: 13.2, y: 14.4), control2: CGPoint(x: 14.1, y: 15.4))
        path.addLine(to: CGPoint(x: 14.1, y: 20))
        path.closeSubpath()
        return path
    }()

    /// The patch of paint: a soft rounded shape (or the style's own shape) whose edge waves a
    /// little, as if laid by hand.
    private static func patch(_ style: Style, grow: CGFloat, wobble: CGFloat, drift: CGFloat) -> Path {
        let count = 48
        let power = 2 / style.squareness
        var points: [CGPoint] = []
        points.reserveCapacity(count)
        func waves(_ angle: CGFloat) -> CGFloat {
            0.6 * sin(3 * angle + style.phases.0 + drift)
                + 0.4 * sin(5 * angle + style.phases.1 - drift * 1.3)
                + 0.25 * sin(2 * angle + style.phases.2 + drift * 0.7)
        }
        if let polygon = style.polygon, polygon.count > 2 {
            // Walk the shape's edge in even steps, each step pushed in or out by the waves.
            for step in along(polygon, count: count) {
                let reach = grow * (1 + wobble * waves(atan2(step.y, step.x)))
                points.append(CGPoint(x: style.center.x + step.x * reach, y: style.center.y + step.y * reach))
            }
        }
        for index in 0..<(points.isEmpty ? count : 0) {
            let angle = CGFloat(index) / CGFloat(count) * 2 * CGFloat.pi
            let c = cos(angle), s = sin(angle)
            let reach = grow * (1 + wobble * waves(angle))
            let x = style.center.x + style.radii.width * reach * signed(c, power)
            let y = style.center.y + style.radii.height * reach * signed(s, power)
            points.append(CGPoint(x: x, y: y))
        }
        // A smooth closed curve through the midpoints, bending at each point.
        var path = Path()
        let total = points.count
        guard total > 2 else { return path }
        func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        path.move(to: middle(points[total - 1], points[0]))
        for index in 0..<total {
            path.addQuadCurve(to: middle(points[index], points[(index + 1) % total]), control: points[index])
        }
        path.closeSubpath()
        return path
    }

    /// `count` points spaced evenly along a closed shape's edge.
    private static func along(_ corners: [CGPoint], count: Int) -> [CGPoint] {
        let sides = corners.indices.map { (corners[$0], corners[($0 + 1) % corners.count]) }
        let lengths = sides.map { hypot($0.1.x - $0.0.x, $0.1.y - $0.0.y) }
        let total = lengths.reduce(0, +)
        guard total > 0 else { return corners }
        var result: [CGPoint] = []
        result.reserveCapacity(count)
        for index in 0..<count {
            var distance = CGFloat(index) / CGFloat(count) * total
            for (side, length) in zip(sides, lengths) {
                if distance <= length, length > 0 {
                    let f = distance / length
                    result.append(CGPoint(x: side.0.x + (side.1.x - side.0.x) * f, y: side.0.y + (side.1.y - side.0.y) * f))
                    break
                }
                distance -= length
            }
        }
        return result
    }

    /// `value` raised to `power`, keeping its sign.
    private static func signed(_ value: CGFloat, _ power: CGFloat) -> CGFloat {
        value < 0 ? -pow(-value, power) : pow(value, power)
    }

    /// The cat in a mood, resting, in black on clear, to be colored.
    private static func cat(_ mood: JotCat.Mood) -> CGImage? {
        if let cached = cats[mood] { return cached }
        let drawing = JotCat(mood: mood, size: size, isAnimated: false, strokeScale: weight / GlyphStroke.weight)
            .foregroundStyle(Color.black)
        let renderer = ImageRenderer(content: drawing)
        renderer.scale = scale
        guard let image = renderer.cgImage else { return nil }
        cats[mood] = image
        return image
    }

    // MARK: Helpers

    private static func color(_ hex: UInt32) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1)
    }

    private static func easeOut(_ t: CGFloat) -> CGFloat {
        1 - pow(1 - min(max(t, 0), 1), 3)
    }
}

#endif
