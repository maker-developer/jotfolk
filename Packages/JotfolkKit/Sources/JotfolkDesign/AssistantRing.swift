import SwiftUI

/// The assistant's mark: a single ring, and nothing else. It has no face and no name; what it
/// is doing shows in how the line moves.
///
/// Drawn on the same 24-unit grid as Apple's symbols. The circle is 19.6 units across, a
/// touch larger than the squares beside it (round shapes look smaller than square ones of the
/// same size), and its line is as heavy as the symbols' line at the size it is drawn. Large
/// rings get a finer line than a straight scale would give, so they stay light.
///
/// States:
/// - `idle`: the whole ring, breathing almost unseen.
/// - `thinking`: a faint track with an arc running round it, longer and shorter as it goes;
///   the arc fades along its tail.
/// - `reading`: a short arc sweeping back and forth across the top, like eyes along a line.
/// - `writing`: the ring drawing itself clockwise from the top, over and over.
/// - `done`: the ring closes and gives one small lift.
/// - `resting`: the ring dimmed, breathing slowly.
/// - `stopped`: the ring opened at the bottom, in graphite.
/// - `celebrating`: the ring with a second one rippling out from it.
public struct AssistantRing: View {
    public enum State: String, CaseIterable, Sendable {
        case idle, thinking, reading, writing, done, resting, stopped, celebrating
    }

    private let state: State
    private let size: CGFloat
    private let isAnimated: Bool
    private let weight: CGFloat?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @SwiftUI.State private var changedAt = Date.now

    /// - Parameters:
    ///   - state: What the assistant is doing.
    ///   - size: The side of the square, in points.
    ///   - isAnimated: `false` for bars and menus, where the ring rests.
    ///   - weight: The line in points; `nil` takes the one made for `size`.
    public init(_ state: State = .idle, size: CGFloat = 24, isAnimated: Bool = true, weight: CGFloat? = nil) {
        self.state = state
        self.size = size
        self.isAnimated = isAnimated
        self.weight = weight
    }

    public var body: some View {
        Group {
            if isAnimated, !reduceMotion {
                TimelineView(.animation(minimumInterval: 1.0 / 60)) { timeline in
                    canvas(time: timeline.date.timeIntervalSince(changedAt), motion: true)
                }
            } else if isAnimated {
                // Reduced motion: no turning, only a slow change of strength while it works.
                TimelineView(.animation(minimumInterval: 1.0 / 20)) { timeline in
                    canvas(time: timeline.date.timeIntervalSince(changedAt), motion: false)
                }
            } else {
                canvas(time: 99, motion: false)
            }
        }
        .frame(width: size, height: size)
        .onChange(of: state) { changedAt = .now }
        .accessibilityHidden(true)
    }

    // MARK: - Geometry

    /// The line, in points, for a ring of this size: the symbols' weight up to bar sizes, then
    /// growing more slowly so a large ring stays a fine line.
    public static func lineWidth(for size: CGFloat) -> CGFloat {
        let symbolRatio: CGFloat = 1.75 / 24
        if size <= 30 { return size * symbolRatio }
        // Past 30 points, each further point adds a fifth as much line.
        return 30 * symbolRatio + (size - 30) * symbolRatio / 5
    }

    /// The circle's diameter on the 24-unit grid.
    static let diameter: CGFloat = 19.6

    private func canvas(time: TimeInterval, motion: Bool) -> some View {
        let state = state
        let line = weight ?? Self.lineWidth(for: size)
        return Canvas { context, canvasSize in
            let unit = canvasSize.width / 24
            let radius = Self.diameter / 2 * unit
            let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
            let ink = context.resolve(GraphicsContext.Shading.foreground)
            Self.draw(state, time: time, motion: motion, in: &context, center: center,
                      radius: radius, line: line, ink: ink)
        }
    }

    // MARK: - Drawing

    private static func circle(_ center: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    /// An arc from `start` to `end`, in turns, 0 at twelve o'clock, clockwise.
    private static func arc(_ center: CGPoint, _ radius: CGFloat, from start: Double, to end: Double) -> Path {
        var path = Path()
        path.addArc(center: center, radius: radius,
                    startAngle: .radians((start - 0.25) * 2 * .pi),
                    endAngle: .radians((end - 0.25) * 2 * .pi),
                    clockwise: false)
        return path
    }

    /// Smooth 0...1...0 over `period` seconds.
    private static func wave(_ time: TimeInterval, period: Double, phase: Double = 0) -> Double {
        (1 - cos((time / period + phase) * 2 * .pi)) / 2
    }

    private static func easeInOut(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }

    private static func easeOut(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return 1 - pow(1 - t, 3)
    }

    static func draw(_ state: State, time: TimeInterval, motion: Bool, in context: inout GraphicsContext,
                     center: CGPoint, radius: CGFloat, line: CGFloat, ink: GraphicsContext.Shading) {
        let round = StrokeStyle(lineWidth: line, lineCap: .round)
        let track = StrokeStyle(lineWidth: line)

        switch state {
        case .idle:
            // A breath of a fraction of a point, every five seconds.
            let breath = motion ? wave(time, period: 5) : 0
            let width = line * (1 + 0.06 * breath)
            context.stroke(circle(center, radius), with: ink, style: StrokeStyle(lineWidth: width))

        case .resting:
            let breath = motion ? wave(time, period: 7) : 0
            context.opacity = 0.34 + 0.12 * breath
            context.stroke(circle(center, radius), with: ink, style: track)

        case .stopped:
            // Open at the bottom: the line stops short either side of six o'clock.
            var stopped = context
            stopped.opacity = 0.55
            stopped.stroke(arc(center, radius, from: 0.56, to: 1.44), with: ink, style: round)

        case .thinking:
            var faint = context
            faint.opacity = 0.14
            faint.stroke(circle(center, radius), with: ink, style: track)
            guard motion else {
                context.opacity = 0.45 + 0.55 * wave(time, period: 1.6)
                context.stroke(circle(center, radius), with: ink, style: track)
                return
            }
            // The head turns steadily; the tail catches up and falls behind, so the arc
            // lengthens and shortens between a sixth and nearly half the ring.
            let head = time / 1.25
            let length = 0.16 + 0.26 * wave(time, period: 2.5)
            drawComet(in: &context, center: center, radius: radius, head: head, length: length,
                      line: line, ink: ink)

        case .reading:
            var faint = context
            faint.opacity = 0.14
            faint.stroke(circle(center, radius), with: ink, style: track)
            guard motion else {
                context.opacity = 0.45 + 0.55 * wave(time, period: 1.6)
                context.stroke(circle(center, radius), with: ink, style: track)
                return
            }
            // Across the top and back: from ten to two o'clock, easing at each end.
            let sweep = easeInOut(wave(time, period: 2.2))
            let middle = -0.17 + 0.34 * sweep
            let length = 0.17
            context.stroke(arc(center, radius, from: middle - length / 2, to: middle + length / 2),
                           with: ink, style: round)

        case .writing:
            var faint = context
            faint.opacity = 0.14
            faint.stroke(circle(center, radius), with: ink, style: track)
            guard motion else {
                context.opacity = 0.45 + 0.55 * wave(time, period: 1.6)
                context.stroke(circle(center, radius), with: ink, style: track)
                return
            }
            // Draws itself from twelve o'clock in 1.4 s, holds, and fades for the next pass.
            let cycle = 2.0
            let t = time.truncatingRemainder(dividingBy: cycle)
            let drawn = easeInOut(t / 1.4)
            var pen = context
            pen.opacity = t > 1.6 ? 1 - (t - 1.6) / 0.4 : 1
            if drawn > 0.002 {
                pen.stroke(arc(center, radius, from: 0, to: drawn), with: ink, style: round)
            }

        case .done:
            // Closes in 0.5 s from where the work left off, then a single lift.
            let closed = motion ? easeOut(time / 0.5) : 1
            let lift = motion ? sin(min(max((time - 0.4) / 0.5, 0), 1) * .pi) : 0
            var ringContext = context
            ringContext.translateBy(x: center.x, y: center.y)
            ringContext.scaleBy(x: 1 + 0.05 * lift, y: 1 + 0.05 * lift)
            ringContext.translateBy(x: -center.x, y: -center.y)
            if closed >= 0.999 {
                ringContext.stroke(circle(center, radius), with: ink, style: track)
            } else {
                ringContext.stroke(arc(center, radius, from: 0, to: closed), with: ink, style: round)
            }

        case .celebrating:
            // Ripples leave the ring one after another, each in a quiet color (sage, sky,
            // sand, rose: soft tones, never bright), growing a little and fading as they go.
            if motion {
                let period = 2.4
                for (index, color) in celebrationColors.enumerated() {
                    let offset = period * Double(index) / Double(celebrationColors.count)
                    let t = (time + period - offset).truncatingRemainder(dividingBy: period) / period
                    let grow = easeOut(t)
                    var ripple = context
                    ripple.opacity = (1 - grow) * 0.85
                    let r = radius * (1 + 0.2 * grow)
                    ripple.stroke(circle(center, r), with: .color(color),
                                  style: StrokeStyle(lineWidth: line * (1.1 - 0.5 * grow)))
                }
            }
            context.stroke(circle(center, radius), with: ink, style: track)
        }
    }

    /// An arc whose head is full ink and whose tail fades smoothly to nothing: one stroke,
    /// faded by a conic gradient that turns with it, so the fade has no steps. The head is
    /// rounded; the tail has a square end, which the fade hides.
    private static func drawComet(in context: inout GraphicsContext, center: CGPoint, radius: CGFloat,
                                  head: Double, length: Double, line: CGFloat, ink: GraphicsContext.Shading) {
        let tail = head - length
        let bounds = CGRect(x: center.x - radius - line, y: center.y - radius - line,
                            width: (radius + line) * 2, height: (radius + line) * 2)
        context.drawLayer { layer in
            layer.stroke(arc(center, radius, from: tail, to: head), with: ink,
                         style: StrokeStyle(lineWidth: line, lineCap: .butt))
            // Only the gradient's strength stays: clear at the tail, full at the head, eased
            // so most of the arc reads as line and the last part melts away.
            layer.blendMode = .destinationIn
            let stops: [Gradient.Stop] = [
                .init(color: .black.opacity(0), location: 0),
                .init(color: .black.opacity(0.18), location: length * 0.35),
                .init(color: .black.opacity(0.62), location: length * 0.7),
                .init(color: .black, location: length),
                .init(color: .black, location: 1),
            ]
            layer.fill(Path(bounds), with: .conicGradient(Gradient(stops: stops), center: center,
                                                          angle: .radians((tail - 0.25) * 2 * .pi)))
        }
        // The round head, drawn whole on top.
        let angle = (head - 0.25) * 2 * .pi
        let tip = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
        context.fill(circle(tip, line / 2), with: ink)
    }

    /// The celebration's tones: low in saturation, so the moment feels warm, not loud.
    static let celebrationColors: [Color] = [
        Color(red: 0.55, green: 0.67, blue: 0.60),  // sage
        Color(red: 0.55, green: 0.65, blue: 0.77),  // sky
        Color(red: 0.78, green: 0.68, blue: 0.50),  // sand
        Color(red: 0.77, green: 0.60, blue: 0.62),  // rose
    ]

    // MARK: - Colour

    /// The ring's own colour: watercolour tones going round it, sky through lavender, rose,
    /// sand and sage, and back to sky so the seam doesn't show. Soft, never loud.
    public static let paintColors: [Color] = [
        Color(red: 0.40, green: 0.57, blue: 0.82),  // sky
        Color(red: 0.58, green: 0.50, blue: 0.80),  // lavender
        Color(red: 0.86, green: 0.52, blue: 0.60),  // rose
        Color(red: 0.90, green: 0.68, blue: 0.42),  // sand
        Color(red: 0.45, green: 0.70, blue: 0.56),  // sage
        Color(red: 0.40, green: 0.57, blue: 0.82),  // sky again
    ]

    public static let paint = AngularGradient(
        colors: paintColors,
        center: .center,
        startAngle: .degrees(-90),
        endAngle: .degrees(270)
    )

    /// The resting ring in its colour, for the tab bar: drawn once and kept.
    @MainActor
    public static func colorImage(size: CGFloat = 24, weight: CGFloat? = nil) -> CGImage? {
        let key = "color/\(size)/\(weight ?? -1)"
        if let cached = imageCache[key] { return cached }
        let ring = AssistantRing(.idle, size: size, isAnimated: false, weight: weight)
        let renderer = ImageRenderer(content: ring.foregroundStyle(paint))
        renderer.scale = 3
        guard let cgImage = renderer.cgImage else { return nil }
        imageCache[key] = cgImage
        return cgImage
    }

    /// The coloured ring as an image drawn as it is, for lists and sidebars.
    @MainActor
    public static func colorIcon(size: CGFloat = 24, weight: CGFloat? = nil) -> Image {
        guard let cgImage = colorImage(size: size, weight: weight) else { return image(size: size, weight: weight) }
        return Image(decorative: cgImage, scale: 3).renderingMode(.original)
    }

    // MARK: - Image

    /// The resting ring as a template image, for places that only take an `Image` (the tab
    /// bar, toolbars, menus). It follows the tint like a symbol.
    @MainActor
    public static func image(size: CGFloat = 24, weight: CGFloat? = nil) -> Image {
        let scale: CGFloat = 3
        let key = "\(size)/\(weight ?? -1)"
        if let cached = imageCache[key] {
            return Image(decorative: cached, scale: scale).renderingMode(.template)
        }
        let ring = AssistantRing(.idle, size: size, isAnimated: false, weight: weight)
        let renderer = ImageRenderer(content: ring.foregroundStyle(Color.black))
        renderer.scale = scale
        guard let cgImage = renderer.cgImage else { return Image(systemName: "circle") }
        imageCache[key] = cgImage
        return Image(decorative: cgImage, scale: scale).renderingMode(.template)
    }

    @MainActor private static var imageCache: [String: CGImage] = [:]
}

#Preview("States") {
    let states = AssistantRing.State.allCases
    return VStack(spacing: 28) {
        ForEach(states, id: \.self) { state in
            HStack(spacing: 24) {
                AssistantRing(state, size: 22)
                AssistantRing(state, size: 44)
                AssistantRing(state, size: 88)
                Text(state.rawValue).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
    .padding()
}

extension AssistantRing.State {
    /// The ring's state for what the assistant is doing, as the app tracks it.
    public init(_ mood: JotCat.Mood) {
        switch mood {
        case .idle: self = .idle
        case .thinking: self = .thinking
        case .reading: self = .reading
        case .writing: self = .writing
        case .happy, .stretching: self = .done
        case .sleeping: self = .resting
        case .sad: self = .stopped
        case .celebrating: self = .celebrating
        }
    }
}
