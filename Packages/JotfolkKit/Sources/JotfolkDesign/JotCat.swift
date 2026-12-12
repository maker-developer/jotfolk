import SwiftUI

/// Jot's face: a small cat drawn in one calm line, in the same weight as the Glyphfolk icons.
///
/// The cat shows what Jot is really doing. Like good assistant characters, its life comes from
/// small changes (the eyes, the ears, a slight tilt) rather than big movements: alert, never
/// distracting. Moods blend into each other, so a change of state never jumps.
public struct JotCat: View {
    public enum Mood: String, CaseIterable, Sendable {
        /// Waiting. Breathes, blinks, and now and then flicks an ear.
        case idle
        /// Thinking. Looks up and around, ears take turns, a small spark pulses.
        case thinking
        /// Reading the notes. The eyes scan from side to side.
        case reading
        /// Writing or creating. Looks down and nods along.
        case writing
        /// Done, with something to show. Happy eyes and a little hop.
        case happy
        /// No key yet. Asleep, breathing slowly.
        case sleeping
        /// Stopped or something failed. Ears down.
        case sad
    }

    private let mood: Mood
    private let size: CGFloat
    private let isAnimated: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var previous: Mood?
    @State private var changedAt = Date.distantPast

    /// - Parameters:
    ///   - mood: What Jot is doing.
    ///   - size: The side of the square, in points. 20 for bars, 22 for headers, 56 and up for
    ///     greetings.
    ///   - isAnimated: Pass `false` for toolbars and menus, where the cat rests in its pose.
    public init(mood: Mood = .idle, size: CGFloat = 24, isAnimated: Bool = true) {
        self.mood = mood
        self.size = size
        self.isAnimated = isAnimated
    }

    public var body: some View {
        Group {
            if isAnimated, !reduceMotion {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                    face(pose(at: timeline.date))
                }
            } else {
                face(JotCatPose(mood, time: JotCatPose.restingTime))
            }
        }
        .frame(width: size, height: size)
        .onChange(of: mood) { old, _ in
            previous = old
            changedAt = .now
        }
        .accessibilityHidden(true)
    }

    /// The resting cat as a template image, for places that only take an `Image` (toolbars,
    /// menus). It follows the tint like a Glyphfolk icon.
    @MainActor
    public static func image(size: CGFloat = 22) -> Image {
        let scale: CGFloat = 3
        if let cached = imageCache[size] {
            return Image(decorative: cached, scale: scale).renderingMode(.template)
        }
        let renderer = ImageRenderer(content: JotCat(size: size, isAnimated: false).foregroundStyle(Color.black))
        renderer.scale = scale
        guard let cgImage = renderer.cgImage else { return Glyph.sparkle.image(size: size) }
        imageCache[size] = cgImage
        return Image(decorative: cgImage, scale: scale).renderingMode(.template)
    }

    @MainActor private static var imageCache: [CGFloat: CGImage] = [:]

    private func pose(at date: Date) -> JotCatPose {
        let time = date.timeIntervalSinceReferenceDate
        let target = JotCatPose(mood, time: time)
        guard let previous else { return target }
        let progress = min(1, max(0, date.timeIntervalSince(changedAt) / 0.45))
        guard progress < 1 else { return target }
        // Ease in and out, so the new mood settles instead of snapping.
        let eased = progress * progress * (3 - 2 * progress)
        return JotCatPose(previous, time: time).mixed(with: target, amount: eased)
    }

    private func face(_ pose: JotCatPose) -> some View {
        let accent = Theme.accent
        return Canvas { context, canvasSize in
            JotCatDrawing.draw(pose, in: &context, size: canvasSize, accent: accent)
        }
    }
}

// MARK: - Pose

/// Every moving part of the cat, on the 24 x 24 grid. Each mood is a function of time, so the
/// cat can blend from one mood into the next.
struct JotCatPose: Sendable {
    /// Where the eyes look, in grid units.
    var gazeX: CGFloat = 0
    var gazeY: CGFloat = 0
    /// 1 is a round open eye, 0 a line.
    var eyeOpen: CGFloat = 1
    /// Positive bends a closed eye up (happy), negative down (asleep).
    var eyeCurve: CGFloat = 0
    /// Half the eye's width.
    var eyeWidth: CGFloat = 0.48
    /// Ear angles in degrees. Positive droops outward, negative perks up.
    var earLeft: CGFloat = 0
    var earRight: CGFloat = 0
    /// Head tilt in degrees, a vertical offset, and a breathing scale.
    var tilt: CGFloat = 0
    var bob: CGFloat = 0
    var breathe: CGFloat = 1
    /// The thinking spark, 0 hidden to 1 full.
    var spark: CGFloat = 0
    /// The sleeping "z", 0 to 1 along its rise; `zee` is its opacity.
    var zeeRise: CGFloat = 0
    var zee: CGFloat = 0

    /// A moment where nothing is mid-blink or mid-twitch, for the still pose.
    static let restingTime: TimeInterval = 0.9

    init(_ mood: JotCat.Mood, time seconds: TimeInterval) {
        let t = CGFloat(seconds.truncatingRemainder(dividingBy: 10_000))
        breathe = 1 + 0.014 * sin(t * 2 * .pi / 4)

        switch mood {
        case .idle:
            eyeOpen = 1 - Self.blink(t, every: 4.2)
            gazeX = 0.22 * sin(t * 0.45)
            earRight = Self.pulse(t, every: 7.3, length: 0.28) * 9

        case .thinking:
            eyeOpen = 1 - Self.blink(t, every: 3.1)
            gazeX = 0.55 * sin(t * 1.3)
            gazeY = -0.65
            tilt = 4 * sin(t * 1.3 + 0.6)
            // The ears take turns, the way a face raises one brow and then the other.
            earLeft = -3 + 3.5 * sin(t * 2.6)
            earRight = -3 + 3.5 * sin(t * 2.6 + .pi)
            spark = 0.55 + 0.45 * sin(t * 2 * .pi / 1.2)

        case .reading:
            eyeOpen = 0.9 - 0.9 * Self.blink(t, every: 3.7)
            let line = (t / 1.6).truncatingRemainder(dividingBy: 1)
            // Left to right along a line, then a quick sweep back to the next one.
            gazeX = line < 0.8 ? -0.6 + 1.2 * (line / 0.8) : 0.6 - 1.2 * ((line - 0.8) / 0.2)
            gazeY = 0.35
            earLeft = -2
            earRight = -2
            tilt = -3

        case .writing:
            eyeOpen = 0.8 - 0.8 * Self.blink(t, every: 3.9)
            gazeX = 0.35 * sin(t * 3.4)
            gazeY = 0.75
            bob = 0.35 * abs(sin(t * .pi * 1.4))
            earLeft = -2
            earRight = -2
            tilt = 2

        case .happy:
            eyeOpen = 0
            eyeCurve = 1
            eyeWidth = 1.15
            bob = -0.55 * abs(sin(t * .pi * 1.3))
            earLeft = -5
            earRight = -5
            tilt = 3 * sin(t * 2.2)

        case .sleeping:
            eyeOpen = 0
            eyeCurve = -0.75
            eyeWidth = 1.1
            breathe = 1 + 0.03 * sin(t * 2 * .pi / 3.6)
            earLeft = 6
            earRight = 6
            tilt = -6
            bob = 0.3
            zeeRise = (t / 2.6).truncatingRemainder(dividingBy: 1)
            zee = sin(zeeRise * .pi)

        case .sad:
            eyeOpen = 0.7 - 0.7 * Self.blink(t, every: 5)
            gazeY = 0.6
            earLeft = 20
            earRight = 20
            tilt = -4
            bob = 0.5
        }
    }

    /// A quick close and open of the eyes, once per period.
    private static func blink(_ t: CGFloat, every period: CGFloat) -> CGFloat {
        pulse(t, every: period, length: 0.16)
    }

    /// 0 most of the time, a smooth bump to 1 and back for `length` seconds once per period.
    private static func pulse(_ t: CGFloat, every period: CGFloat, length: CGFloat) -> CGFloat {
        let phase = t.truncatingRemainder(dividingBy: period)
        return phase < length ? sin(phase / length * .pi) : 0
    }

    func mixed(with other: JotCatPose, amount a: CGFloat) -> JotCatPose {
        func mix(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * a }
        var result = self
        result.gazeX = mix(gazeX, other.gazeX)
        result.gazeY = mix(gazeY, other.gazeY)
        result.eyeOpen = mix(eyeOpen, other.eyeOpen)
        result.eyeCurve = mix(eyeCurve, other.eyeCurve)
        result.eyeWidth = mix(eyeWidth, other.eyeWidth)
        result.earLeft = mix(earLeft, other.earLeft)
        result.earRight = mix(earRight, other.earRight)
        result.tilt = mix(tilt, other.tilt)
        result.bob = mix(bob, other.bob)
        result.breathe = mix(breathe, other.breathe)
        result.spark = mix(spark, other.spark)
        result.zee = mix(zee, other.zee)
        result.zeeRise = a < 0.5 ? zeeRise : other.zeeRise
        return result
    }
}

// MARK: - Drawing

enum JotCatDrawing {
    static func draw(_ pose: JotCatPose, in context: inout GraphicsContext, size: CGSize, accent: Color) {
        let side = min(size.width, size.height)
        let unit = side / 24
        guard unit > 0 else { return }
        // Glyphfolk weight at icon sizes; lighter at greeting sizes so the cat stays delicate.
        let weight = min(1.4, 2.2 / unit)
        let line = StrokeStyle(lineWidth: weight, lineCap: .round, lineJoin: .round)
        let detail = StrokeStyle(lineWidth: weight * 0.85, lineCap: .round, lineJoin: .round)

        context.translateBy(x: (size.width - side) / 2, y: (size.height - side) / 2)
        context.scaleBy(x: unit, y: unit)

        // Extras that float beside the head stay level while the head moves.
        if pose.spark > 0.01 {
            let star = Glyph.sparkle.outline.applying(
                CGAffineTransform(translationX: 21.1, y: 3.1)
                    .scaledBy(x: 0.2 + 0.05 * pose.spark, y: 0.2 + 0.05 * pose.spark)
                    .translatedBy(x: -12, y: -11))
            context.fill(star, with: .color(accent.opacity(Double(pose.spark))))
        }
        if pose.zee > 0.01 {
            let s = 1.5 + 0.6 * pose.zeeRise
            let x = 19.2 + 1.6 * pose.zeeRise
            let y = 6.6 - 4.2 * pose.zeeRise
            var z = Path()
            z.move(to: CGPoint(x: x, y: y))
            z.addLine(to: CGPoint(x: x + s, y: y))
            z.addLine(to: CGPoint(x: x, y: y + s))
            z.addLine(to: CGPoint(x: x + s, y: y + s))
            var fading = context
            fading.opacity = Double(pose.zee)
            fading.stroke(z, with: .foreground, style: detail)
        }

        // The head turns around the middle of the face.
        let pivot = CGPoint(x: 12, y: 13.5)
        context.translateBy(x: pivot.x, y: pivot.y + pose.bob)
        context.rotate(by: .degrees(Double(pose.tilt)))
        context.scaleBy(x: pose.breathe, y: pose.breathe)
        context.translateBy(x: -pivot.x, y: -pivot.y)

        context.stroke(head(pose), with: .foreground, style: line)

        let eyes = eyePath(pose)
        context.fill(eyes, with: .foreground)
        context.stroke(eyes, with: .foreground, style: line)

        context.stroke(nose(), with: .foreground, style: detail)
        context.fill(nose(), with: .foreground)
        context.stroke(mouth(), with: .foreground, style: detail)
    }

    /// One closed line: chin, cheeks, ears and the top of the head.
    private static func head(_ pose: JotCatPose) -> Path {
        let leftOuter = CGPoint(x: 4.7, y: 9.8)
        let leftInner = CGPoint(x: 9.4, y: 7.6)
        let rightInner = CGPoint(x: 14.6, y: 7.6)
        let rightOuter = CGPoint(x: 19.3, y: 9.8)
        // A left ear droops by turning counterclockwise, a right ear clockwise.
        let leftTip = rotate(CGPoint(x: 5.3, y: 3.9), around: midpoint(leftOuter, leftInner), degrees: -pose.earLeft)
        let rightTip = rotate(CGPoint(x: 18.7, y: 3.9), around: midpoint(rightOuter, rightInner), degrees: pose.earRight)

        var path = Path()
        path.move(to: CGPoint(x: 12, y: 20.4))
        path.addCurve(to: CGPoint(x: 4.1, y: 13.8), control1: CGPoint(x: 7.4, y: 20.4), control2: CGPoint(x: 4.1, y: 17.8))
        path.addCurve(to: leftOuter, control1: CGPoint(x: 4.1, y: 12.2), control2: CGPoint(x: 4.3, y: 10.9))
        path.addLine(to: leftTip)
        path.addLine(to: leftInner)
        path.addCurve(to: rightInner, control1: CGPoint(x: 11.0, y: 7.15), control2: CGPoint(x: 13.0, y: 7.15))
        path.addLine(to: rightTip)
        path.addLine(to: rightOuter)
        path.addCurve(to: CGPoint(x: 19.9, y: 13.8), control1: CGPoint(x: 19.7, y: 10.9), control2: CGPoint(x: 19.9, y: 12.2))
        path.addCurve(to: CGPoint(x: 12, y: 20.4), control1: CGPoint(x: 19.9, y: 17.8), control2: CGPoint(x: 16.6, y: 20.4))
        path.closeSubpath()
        return path
    }

    /// Both eyes. Each is drawn from two curves between its corners, so the same shape can be a
    /// round dot, a blink line, a happy arc or a sleeping one.
    private static func eyePath(_ pose: JotCatPose) -> Path {
        var path = Path()
        let gazeX = max(-0.8, min(0.8, pose.gazeX))
        let gazeY = max(-0.8, min(0.9, pose.gazeY))
        for x in [9.1, 14.9] as [CGFloat] {
            let center = CGPoint(x: x + gazeX, y: 13.6 + gazeY)
            let w = pose.eyeWidth
            let open = max(0, min(1, pose.eyeOpen))
            let reach = w * (0.55 + 0.45 * open)
            let round = open * 1.33 * w
            let bend = -pose.eyeCurve * 1.25
            let left = CGPoint(x: center.x - w, y: center.y)
            let right = CGPoint(x: center.x + w, y: center.y)
            path.move(to: left)
            path.addCurve(to: right,
                          control1: CGPoint(x: center.x - reach, y: center.y - round + bend),
                          control2: CGPoint(x: center.x + reach, y: center.y - round + bend))
            path.addCurve(to: left,
                          control1: CGPoint(x: center.x + reach, y: center.y + round + bend),
                          control2: CGPoint(x: center.x - reach, y: center.y + round + bend))
            path.closeSubpath()
        }
        return path
    }

    private static func nose() -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 11.45, y: 15.75))
        path.addLine(to: CGPoint(x: 12.55, y: 15.75))
        path.addLine(to: CGPoint(x: 12, y: 16.35))
        path.closeSubpath()
        return path
    }

    private static func mouth() -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 12, y: 16.35))
        path.addCurve(to: CGPoint(x: 10.7, y: 17.15), control1: CGPoint(x: 12, y: 17.1), control2: CGPoint(x: 11.3, y: 17.5))
        path.move(to: CGPoint(x: 12, y: 16.35))
        path.addCurve(to: CGPoint(x: 13.3, y: 17.15), control1: CGPoint(x: 12, y: 17.1), control2: CGPoint(x: 12.7, y: 17.5))
        return path
    }

    private static func midpoint(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }

    private static func rotate(_ point: CGPoint, around pivot: CGPoint, degrees: CGFloat) -> CGPoint {
        let angle = degrees * .pi / 180
        let dx = point.x - pivot.x, dy = point.y - pivot.y
        return CGPoint(x: pivot.x + dx * cos(angle) - dy * sin(angle),
                       y: pivot.y + dx * sin(angle) + dy * cos(angle))
    }
}

// MARK: - Previews

#Preview("Jot's moods") {
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96))], spacing: 24) {
        ForEach(JotCat.Mood.allCases, id: \.self) { mood in
            VStack(spacing: 8) {
                JotCat(mood: mood, size: 56)
                Text(mood.rawValue).font(.caption).foregroundStyle(Theme.graphite)
            }
        }
    }
    .foregroundStyle(Theme.ink2)
    .padding()
}

#Preview("Sizes") {
    HStack(spacing: 16) {
        JotCat(size: 16)
        JotCat(size: 20)
        JotCat(size: 24)
        JotCat(size: 32)
        JotCat(size: 56)
        JotCat(size: 96)
    }
    .foregroundStyle(Theme.ink2)
    .padding()
}
