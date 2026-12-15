import SwiftUI
import JotfolkDesign

#if os(iOS)

// MARK: - Ink in the tab bar

/// The tab bar's icons, each with an ink of its own. The open tab shows its icon in color, after a
/// short gesture of its own when it opens; the other tabs keep the plain template the bar grays.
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

/// Draws the colored icons and their gestures. Each tab has its own pair of tones, taken from the
/// app's colors, and its own way of taking the ink:
///
/// - Home, "late light": apricot to cinnamon, rising from the floor like ink soaking into paper,
///   while the house lifts a little.
/// - Today, "ink that writes": the green of Done to a blue green; a pen traces the calendar and
///   ends on the check, which hops.
/// - Pages, "paper shine": the ink blue to sky; the sheet straightens, the blue crosses it on the
///   diagonal and a glint follows.
/// - Jot, "the cat smiles": the blue of the logo to lavender, blooming from the middle while the
///   cat squashes, springs back and smiles with its eyes.
/// - Marketplace (hidden for now): rose to peach, blooming from the middle.
enum TabInkArt {
    static let frameCount = 23
    static var lastFrame: Int { frameCount - 1 }
    static let frameDuration: Duration = .milliseconds(33)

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

    private enum Gesture {
        case rise, write, sweep, bloom
    }

    private struct Style {
        /// Two tones for light mode and two for dark, where they are lighter to read on the glass.
        var light: (UInt32, UInt32)
        var dark: (UInt32, UInt32)
        /// The line the tones run along, on the 24 x 24 grid.
        var from: CGPoint
        var to: CGPoint
        var gesture: Gesture
    }

    private static func styleFor(_ tab: AppTab) -> Style {
        switch tab {
        case .home:
            Style(light: (0xE39B5F, 0xA0532F), dark: (0xF6C08F, 0xE08C5C),
                  from: CGPoint(x: 0, y: 0), to: CGPoint(x: 0, y: 24), gesture: .rise)
        case .today:
            Style(light: (0x45B37C, 0x1F7A74), dark: (0x74D9A3, 0x4DBDB2),
                  from: CGPoint(x: 3, y: 3), to: CGPoint(x: 21, y: 21), gesture: .write)
        case .pages:
            Style(light: (0x2F5B8C, 0x5E95D8), dark: (0x8FB4E0, 0xC8DBF7),
                  from: CGPoint(x: 4, y: 3), to: CGPoint(x: 20, y: 21), gesture: .sweep)
        case .marketplace:
            Style(light: (0xC25B7A, 0xE0905C), dark: (0xF0A0B8, 0xF6C08F),
                  from: CGPoint(x: 3, y: 3), to: CGPoint(x: 21, y: 21), gesture: .bloom)
        case .jot:
            Style(light: (0x2B3BFF, 0x8B6FD0), dark: (0x8E98FF, 0xC9B0F8),
                  from: CGPoint(x: 4, y: 4), to: CGPoint(x: 20, y: 20), gesture: .bloom)
        }
    }

    /// The color of the parts the ink has not reached yet, close to the bar's own icon color.
    private static func neutral(dark: Bool) -> CGColor {
        color(dark ? 0xEEEEEE : 0x1A1A1A)
    }

    // MARK: Shapes

    private enum Shape {
        /// A Glyphfolk outline on the 24 x 24 grid, stroked like the bar's icons.
        case outline(Path)
        /// A drawing that fills the canvas (the cat).
        case picture(CGImage)
    }

    private static func drawingFor(_ tab: AppTab, progress t: CGFloat) -> Shape? {
        switch tab {
        case .home: return Shape.outline(Glyph.home.outline)
        case .today: return Shape.outline(Glyph.calendarCheck.outline)
        case .pages: return Shape.outline(Glyph.fileText.outline)
        case .marketplace: return Shape.outline(Glyph.store.outline)
        case .jot:
            guard let image = cat(t < 0.55 ? .idle : .happy) else { return nil }
            return Shape.picture(image)
        }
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

    // MARK: Frames

    private static func draw(_ tab: AppTab, progress t: CGFloat, dark: Bool) -> CGImage? {
        guard let shape = drawingFor(tab, progress: t) else { return nil }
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

        let tones = dark ? style.dark : style.light
        let ink: (CGContext) -> Void = { context in
            guard let tint = makeGradient([color(tones.0), color(tones.1)]) else { return }
            context.drawLinearGradient(tint, start: style.from, end: style.to,
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        let plain: (CGContext) -> Void = { context in
            context.setFillColor(neutral(dark: dark))
            context.fill(CGRect(x: -8, y: -8, width: 40, height: 40))
        }
        let resting = t >= 1

        switch style.gesture {
        case .rise:
            // The ink climbs from below the floor to above the roof; the house lifts and settles.
            let level: CGFloat = 26 - 30 * easeOut(t)
            let lift: CGFloat = -1.3 * sin(CGFloat.pi * t)
            context.translateBy(x: 0, y: lift)
            if !resting { layer(context, shape: shape, paint: plain) }
            var reveal: ((CGContext) -> Void)?
            if !resting {
                reveal = { context in
                    guard let fade = alphaGradient([0, 1]) else { return }
                    context.drawLinearGradient(fade, start: CGPoint(x: 0, y: level - 5), end: CGPoint(x: 0, y: level),
                                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                }
            }
            layer(context, shape: shape, paint: ink, mask: reveal)

        case .write:
            // A pen traces the outline in its drawing order (the calendar, its rings, the check),
            // then the whole icon hops once.
            let traced = easeInOut(min(1, t / 0.82))
            let hop: CGFloat = min(1, max(0, (t - 0.78) / 0.22))
            let pop: CGFloat = 1 + 0.1 * sin(CGFloat.pi * hop)
            pivot(context, at: CGPoint(x: 12, y: 12), scaleX: pop, scaleY: pop)
            if !resting { layer(context, shape: shape, paint: plain) }
            layer(context, shape: shape, trim: traced, paint: ink)

        case .sweep:
            // The sheet straightens with a small sway, the blue crosses it corner to corner, and a
            // glint follows.
            let turn = easeOut(min(1, t / 0.7))
            let sway: CGFloat = (1 - turn) * cos(turn * 4)
            let angle: CGFloat = -9 * sway * CGFloat.pi / 180
            context.translateBy(x: 12, y: 21)
            context.rotate(by: angle)
            context.translateBy(x: -12, y: -21)
            let front = -6 + 40 * turn
            if !resting { layer(context, shape: shape, paint: plain) }
            var reveal: ((CGContext) -> Void)?
            if !resting {
                reveal = { context in
                    guard let fade = alphaGradient([1, 0]) else { return }
                    context.drawLinearGradient(fade, start: CGPoint(x: front - 6, y: front - 6), end: CGPoint(x: front, y: front),
                                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                }
            }
            layer(context, shape: shape, paint: ink, mask: reveal)
            let glint = min(1, max(0, (t - 0.45) / 0.55))
            if glint > 0, glint < 1 {
                let at = -8 + 40 * easeOut(glint)
                let strength: CGFloat = dark ? 0.55 : 0.75
                layer(context, shape: shape, paint: { context in
                    let white = { (alpha: CGFloat) in CGColor(srgbRed: 1, green: 1, blue: 1, alpha: alpha) }
                    guard let shine = makeGradient([white(0), white(strength), white(0)], locations: [0, 0.5, 1]) else { return }
                    context.drawLinearGradient(shine, start: CGPoint(x: at - 4, y: at - 4), end: CGPoint(x: at + 4, y: at + 4),
                                               options: [])
                })
            }

        case .bloom:
            // The color opens from the middle while the drawing squashes and springs back.
            let radius = -1 + 26 * easeOut(t)
            let spring: CGFloat = sin(t * 2 * CGFloat.pi) * (1 - t)
            pivot(context, at: CGPoint(x: 12, y: 20.4), scaleX: 1 + 0.08 * spring, scaleY: 1 - 0.1 * spring)
            if !resting { layer(context, shape: shape, paint: plain) }
            var reveal: ((CGContext) -> Void)?
            if !resting {
                reveal = { context in
                    guard let fade = alphaGradient([1, 0]) else { return }
                    let center = CGPoint(x: 12, y: 13)
                    context.drawRadialGradient(fade, startCenter: center, startRadius: max(0, radius - 5),
                                               endCenter: center, endRadius: max(radius, 0.01),
                                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                }
            }
            layer(context, shape: shape, paint: ink, mask: reveal)
        }
        return context.makeImage()
    }

    /// Draws the shape filled with `paint`, seen through `mask` (its alpha keeps the ink).
    private static func layer(_ context: CGContext, shape: Shape, trim: CGFloat = 1,
                              paint: (CGContext) -> Void, mask: ((CGContext) -> Void)? = nil) {
        guard trim > 0 else { return }
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.saveGState()
        stamp(shape, in: context, trim: trim)
        context.setBlendMode(.sourceIn)
        paint(context)
        if let mask {
            context.setBlendMode(.destinationIn)
            mask(context)
        }
        context.restoreGState()
        context.endTransparencyLayer()
    }

    /// The shape in black, so a blend can color it.
    private static func stamp(_ shape: Shape, in context: CGContext, trim: CGFloat) {
        switch shape {
        case .outline(let path):
            let drawn = trim >= 1 ? path : path.trimmedPath(from: 0, to: trim)
            context.addPath(drawn.cgPath)
            context.setLineWidth(weight)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.setStrokeColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
            context.strokePath()
        case .picture(let image):
            // The grid is flipped, so the picture is flipped back to stand upright.
            context.saveGState()
            context.translateBy(x: 0, y: 24)
            context.scaleBy(x: 1, y: -1)
            context.draw(image, in: CGRect(x: 0, y: 0, width: 24, height: 24))
            context.restoreGState()
        }
    }

    // MARK: Helpers

    private static func pivot(_ context: CGContext, at point: CGPoint, scaleX: CGFloat, scaleY: CGFloat) {
        context.translateBy(x: point.x, y: point.y)
        context.scaleBy(x: scaleX, y: scaleY)
        context.translateBy(x: -point.x, y: -point.y)
    }

    private static func color(_ hex: UInt32) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1)
    }

    private static func makeGradient(_ colors: [CGColor], locations: [CGFloat] = [0, 1]) -> CGGradient? {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray,
                   locations: locations)
    }

    /// A fade in alpha only, for masks.
    private static func alphaGradient(_ alphas: [CGFloat]) -> CGGradient? {
        makeGradient(alphas.map { CGColor(srgbRed: 0, green: 0, blue: 0, alpha: $0) })
    }

    private static func easeOut(_ t: CGFloat) -> CGFloat {
        1 - pow(1 - min(max(t, 0), 1), 3)
    }

    private static func easeInOut(_ t: CGFloat) -> CGFloat {
        let t = min(max(t, 0), 1)
        return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }
}

#endif
