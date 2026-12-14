import SwiftUI

/// Jot's tail, peeking up from behind a line of text while Jot works: an ink stroke, thick at
/// the root and thin at the tip (with a small tuft), moved by a wave that starts at the root and
/// travels to the tip, the way a real tail moves. Each thing Jot does has its own gait, and it
/// eases from one to the next without a jump. It grows out when it appears.
public struct JotTail: View {
    public enum Gait: Sendable, Equatable {
        /// Slow and curious; the tip curls into a question mark and uncurls.
        case thinking
        /// A patient tick-tock from side to side, resting at each end.
        case reading
        /// A quick, happy wag.
        case writing
        /// Still, hooked at the tip, with a lazy flick now and then.
        case resting
    }

    private let gait: Gait
    private let size: CGFloat
    @State private var from: Gait
    @State private var changedAt = Date.distantPast
    @State private var appearedAt = Date.now
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameter size: The height of the tail; it is about as wide as it is tall.
    public init(_ gait: Gait, size: CGFloat = 18) {
        self.gait = gait
        self.size = size
        _from = State(initialValue: gait)
    }

    public var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            Canvas { context, canvas in
                let now = timeline.date
                let t = now.timeIntervalSinceReferenceDate
                let blend = Self.smooth(0, 0.7, now.timeIntervalSince(changedAt))
                let growth = reduceMotion ? 1 : Self.smooth(0, 0.55, now.timeIntervalSince(appearedAt))
                let shape = Self.tail(
                    from: Self.style(from), to: Self.style(gait), blend: blend,
                    time: reduceMotion ? 0 : t, growth: growth, in: canvas.size
                )
                context.fill(shape, with: .foreground)
            }
        }
        .frame(width: size * 1.05, height: size)
        .onChange(of: gait) { old, _ in
            from = old
            changedAt = .now
        }
        .onAppear { appearedAt = .now }
        .accessibilityHidden(true)
    }

    // MARK: - Motion

    /// How a gait moves, in degrees and hertz.
    struct Style {
        /// Lean of the whole tail from upright (positive leans right).
        var lean: Double
        /// The travelling wave: how far it swings, how fast, and how much of a wave fits along
        /// the tail (radians from root to tip).
        var amplitude: Double
        var frequency: Double
        var wavelength: Double
        /// The curl at the tip, how much it breathes, and how fast.
        var curl: Double
        var curlSwing: Double
        var curlFrequency: Double
        /// Above zero the swing pauses at each end (a tick-tock), the higher the longer.
        var dwell: Double
    }

    static func style(_ gait: Gait) -> Style {
        switch gait {
        case .thinking:
            Style(lean: 14, amplitude: 16, frequency: 0.42, wavelength: 2.6, curl: 95, curlSwing: 35, curlFrequency: 0.21, dwell: 0)
        case .reading:
            Style(lean: 8, amplitude: 20, frequency: 0.55, wavelength: 1.6, curl: 40, curlSwing: 10, curlFrequency: 0.55, dwell: 3.5)
        case .writing:
            Style(lean: 6, amplitude: 28, frequency: 1.7, wavelength: 3.4, curl: 30, curlSwing: 12, curlFrequency: 1.7, dwell: 0)
        case .resting:
            Style(lean: 24, amplitude: 4, frequency: 0.25, wavelength: 1.2, curl: 150, curlSwing: 20, curlFrequency: 0.12, dwell: 0)
        }
    }

    /// The direction of the tail at `s` (0 at the root, 1 at the tip), in degrees, upright at -90.
    static func heading(_ style: Style, at s: Double, time t: Double) -> Double {
        var wave = sin(2 * .pi * style.frequency * t - style.wavelength * s)
        if style.dwell > 0 { wave = tanh(style.dwell * wave) / tanh(style.dwell) }
        let curl = style.curl + style.curlSwing * sin(2 * .pi * style.curlFrequency * t - 1.2 * s)
        // The root barely moves; the swing grows toward the tip.
        return -90 + style.lean + style.amplitude * wave * (0.3 + 0.7 * s) + curl * smooth(0.45, 1, s)
    }

    /// The tail as a filled outline: a spine of short segments, each turned by the blended
    /// headings, then widened on both sides by the pen's pressure.
    static func tail(from: Style, to: Style, blend: Double, time: Double, growth: Double, in canvas: CGSize) -> Path {
        let segments = 26
        let length = canvas.height * 0.86 * growth
        guard length > 0.5 else { return Path() }
        let root = CGPoint(x: canvas.width * 0.34, y: canvas.height + canvas.height * 0.06)
        let thickness = canvas.height * 0.13

        var spine = [root]
        var point = root
        for index in 0..<segments {
            let s = (Double(index) + 0.5) / Double(segments)
            let degrees = heading(from, at: s, time: time) * (1 - blend) + heading(to, at: s, time: time) * blend
            let angle = degrees * .pi / 180
            point.x += cos(angle) * length / CGFloat(segments)
            point.y += sin(angle) * length / CGFloat(segments)
            spine.append(point)
        }

        var left: [CGPoint] = []
        var right: [CGPoint] = []
        for (index, point) in spine.enumerated() {
            let previous = spine[max(index - 1, 0)]
            let next = spine[min(index + 1, spine.count - 1)]
            let dx = next.x - previous.x, dy = next.y - previous.y
            let norm = max(hypot(dx, dy), 0.0001)
            let s = Double(index) / Double(spine.count - 1)
            let half = width(at: s) * thickness / 2
            left.append(CGPoint(x: point.x - dy / norm * half, y: point.y + dx / norm * half))
            right.append(CGPoint(x: point.x + dy / norm * half, y: point.y - dx / norm * half))
        }

        var path = Path()
        path.move(to: left[0])
        addSmooth(left, to: &path)
        // A round tip: a curve around the end, pushed out along the tail's last direction.
        let tip = spine[spine.count - 1]
        let before = spine[spine.count - 2]
        let reach = max(hypot(tip.x - before.x, tip.y - before.y), 0.0001)
        let tipRadius = width(at: 1) * thickness / 2
        let control = CGPoint(x: tip.x + (tip.x - before.x) / reach * tipRadius * 2,
                              y: tip.y + (tip.y - before.y) / reach * tipRadius * 2)
        path.addQuadCurve(to: right[right.count - 1], control: control)
        addSmooth(right.reversed(), to: &path)
        path.closeSubpath()
        return path
    }

    /// The pen's pressure along the tail: full at the root, thinning, with a small tuft near the tip.
    private static func width(at s: Double) -> CGFloat {
        CGFloat((1 - 0.5 * pow(s, 1.4)) * (1 + 0.35 * smooth(0.8, 0.97, s)))
    }

    /// Lines through the midpoints with the points as controls, so the edge has no corners.
    private static func addSmooth<C: Collection>(_ points: C, to path: inout Path) where C.Element == CGPoint {
        let points = Array(points)
        guard points.count > 2 else {
            points.forEach { path.addLine(to: $0) }
            return
        }
        path.addLine(to: points[0])
        for index in 1..<(points.count - 1) {
            let mid = CGPoint(x: (points[index].x + points[index + 1].x) / 2, y: (points[index].y + points[index + 1].y) / 2)
            path.addQuadCurve(to: mid, control: points[index])
        }
        path.addLine(to: points[points.count - 1])
    }

    private static func smooth(_ start: Double, _ end: Double, _ x: Double) -> Double {
        let x = min(max((x - start) / (end - start), 0), 1)
        return x * x * (3 - 2 * x)
    }
}
