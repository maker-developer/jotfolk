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
        /// Waking up: stretches, yawns wide, then settles into waiting. Plays once, from the
        /// moment the mood starts.
        case stretching
        /// Everything for today is done. Hops, cheers with its paws, and sparkles twinkle.
        case celebrating
    }

    /// How much of the cat shows.
    public enum Form: Sendable {
        /// Just the face, on a square. For bars, menus and icons.
        case face
        /// The whole cat lying down, its front paws and tail hanging over the edge it lies on
        /// (the bottom of the drawing marks that edge). Wider than tall.
        case lying

        /// The drawing's grid, in the units the face is drawn in.
        var grid: CGSize {
            switch self {
            case .face: CGSize(width: 24, height: 24)
            case .lying: CGSize(width: 40, height: 26)
            }
        }
    }

    /// Where the surface the lying cat rests on sits, as a fraction of its height from the top:
    /// what lies below it (paws, the tail) hangs over the edge.
    public static let lyingSurface: CGFloat = 20 / 26

    private let mood: Mood
    private let size: CGFloat
    private let form: Form
    private let fill: Color?
    private let isAnimated: Bool
    private let look: CGPoint?
    /// Thicker than 1 in the tab bar, to match the bar's glyphs.
    private let strokeScale: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var previous: Mood?
    @State private var changedAt = Date.distantPast
    @State private var appearedAt = Date.now
    @State private var lookFrom = LookBlend()
    @State private var lookTo = LookBlend()
    @State private var lookChangedAt = Date.distantPast

    /// Where the eyes are drawn toward, and how much (0 is the mood's own gaze).
    private struct LookBlend: Equatable {
        var point = CGPoint.zero
        var weight: CGFloat = 0
    }

    /// - Parameters:
    ///   - mood: What Jot is doing.
    ///   - size: The side of the square, in points. 20 for bars, 22 for headers, 56 and up for
    ///     greetings. For the lying cat, its width.
    ///   - form: Just the face, or the whole cat lying down.
    ///   - fill: The color inside the lines, usually the color behind the cat, so whatever it
    ///     lies on doesn't show through it (and a thin border of it rings the cat, like a
    ///     sticker). `nil` leaves it see-through.
    ///   - isAnimated: Pass `false` for toolbars and menus, where the cat rests in its pose.
    ///   - look: Where to look, on a -1...1 square around the eyes (x to the right, y down),
    ///     for following something such as what is being typed. `nil` lets the mood decide.
    public init(mood: Mood = .idle, size: CGFloat = 24, form: Form = .face, fill: Color? = nil,
                isAnimated: Bool = true, look: CGPoint? = nil, strokeScale: CGFloat = 1) {
        self.strokeScale = strokeScale
        self.mood = mood
        self.size = size
        self.form = form
        self.fill = fill
        self.isAnimated = isAnimated
        self.look = look
    }

    public var body: some View {
        Group {
            if isAnimated, !reduceMotion {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                    face(pose(at: timeline.date))
                }
            } else {
                face(JotCatPose(mood, time: JotCatPose.restingTime, since: 99))
            }
        }
        .frame(width: size, height: size * form.grid.height / form.grid.width)
        .onChange(of: mood) { old, _ in
            previous = old
            changedAt = .now
        }
        .onChange(of: look) { _, new in
            let now = Date.now
            let current = lookBlend(at: now)
            lookFrom = current
            lookTo = LookBlend(point: new ?? current.point, weight: new == nil ? 0 : 1)
            lookChangedAt = now
        }
        .onAppear {
            if let look { lookTo = LookBlend(point: look, weight: 1); lookFrom = lookTo }
        }
        .accessibilityHidden(true)
    }

    /// The resting cat as a template image, for places that only take an `Image` (toolbars,
    /// menus). It follows the tint like a Glyphfolk icon.
    @MainActor
    public static func image(size: CGFloat = 22, weight: CGFloat = GlyphStroke.weight) -> Image {
        let scale: CGFloat = 3
        let key = "\(size)/\(weight)"
        if let cached = imageCache[key] {
            return Image(decorative: cached, scale: scale).renderingMode(.template)
        }
        let cat = JotCat(size: size, isAnimated: false, strokeScale: weight / GlyphStroke.weight)
        let renderer = ImageRenderer(content: cat.foregroundStyle(Color.black))
        renderer.scale = scale
        guard let cgImage = renderer.cgImage else { return Glyph.sparkle.image(size: size, weight: weight) }
        imageCache[key] = cgImage
        return Image(decorative: cgImage, scale: scale).renderingMode(.template)
    }

    @MainActor private static var imageCache: [String: CGImage] = [:]

    private func pose(at date: Date) -> JotCatPose {
        let time = date.timeIntervalSinceReferenceDate
        let since = date.timeIntervalSince(changedAt == .distantPast ? appearedAt : changedAt)
        var result = JotCatPose(mood, time: time, since: since)
        if let previous {
            let progress = min(1, max(0, since / 0.45))
            if progress < 1 {
                // Ease in and out, so the new mood settles instead of snapping.
                let eased = progress * progress * (3 - 2 * progress)
                result = JotCatPose(previous, time: time, since: 99).mixed(with: result, amount: eased)
            }
        }
        // Following something: the eyes go there, and the head leans a little with them.
        let blend = lookBlend(at: date)
        if blend.weight > 0.001, mood != .sleeping, mood != .stretching {
            let w = blend.weight
            result.gazeX += (blend.point.x * 0.75 - result.gazeX) * w
            result.gazeY += (blend.point.y * 0.8 - result.gazeY) * w
            result.tilt += blend.point.x * 3 * w
        }
        return result
    }

    private func lookBlend(at date: Date) -> LookBlend {
        let progress = min(1, max(0, date.timeIntervalSince(lookChangedAt) / 0.22))
        let eased = progress * progress * (3 - 2 * progress)
        return LookBlend(
            point: CGPoint(x: lookFrom.point.x + (lookTo.point.x - lookFrom.point.x) * eased,
                           y: lookFrom.point.y + (lookTo.point.y - lookFrom.point.y) * eased),
            weight: lookFrom.weight + (lookTo.weight - lookFrom.weight) * eased)
    }

    private func face(_ pose: JotCatPose) -> some View {
        let accent = Theme.accent
        let form = form
        let fill = fill
        let strokeScale = strokeScale
        return Canvas { context, canvasSize in
            JotCatDrawing.draw(pose, in: &context, size: canvasSize, accent: accent, form: form, fill: fill,
                               strokeScale: strokeScale)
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
    /// The lying cat's tail, in degrees from rest: positive hangs lower, negative lifts it.
    var tail: CGFloat = 0
    /// How far each front paw is lifted, 0 to 1, for the lying cat.
    var pawLeft: CGFloat = 0
    var pawRight: CGFloat = 0
    /// How wide the mouth is open, 0 (the small "w") to 1 (a full yawn).
    var mouthOpen: CGFloat = 0
    /// An open, happy smile, 0 to 1.
    var smile: CGFloat = 0
    /// How far the lying cat stretches: paws reach down, back and rump rise.
    var reach: CGFloat = 0
    /// Celebration sparkles around the head, 0 none to 1 all, and where they are in their
    /// twinkle.
    var cheer: CGFloat = 0
    var twinkle: CGFloat = 0

    /// A moment where nothing is mid-blink or mid-twitch, for the still pose.
    static let restingTime: TimeInterval = 0.9

    /// - Parameters:
    ///   - time: The clock, for the moods that loop.
    ///   - since: Seconds since the mood started, for the ones that play once.
    init(_ mood: JotCat.Mood, time seconds: TimeInterval, since: TimeInterval = 99) {
        let t = CGFloat(seconds.truncatingRemainder(dividingBy: 10_000))
        breathe = 1 + 0.014 * sin(t * 2 * .pi / 4)

        switch mood {
        case .idle:
            eyeOpen = 1 - Self.blink(t, every: 4.2)
            gazeX = 0.22 * sin(t * 0.45)
            earRight = Self.pulse(t, every: 7.3, length: 0.28) * 9
            tail = 7 * sin(t * 0.9)

        case .thinking:
            eyeOpen = 1 - Self.blink(t, every: 3.1)
            gazeX = 0.55 * sin(t * 1.3)
            gazeY = -0.65
            tilt = 4 * sin(t * 1.3 + 0.6)
            // The ears take turns, the way a face raises one brow and then the other.
            earLeft = -3 + 3.5 * sin(t * 2.6)
            earRight = -3 + 3.5 * sin(t * 2.6 + .pi)
            spark = 0.55 + 0.45 * sin(t * 2 * .pi / 1.2)
            // The tip flicks while it thinks.
            tail = 9 * sin(t * 1.8) + 4 * Self.pulse(t, every: 2.3, length: 0.3)

        case .reading:
            eyeOpen = 0.9 - 0.9 * Self.blink(t, every: 3.7)
            let line = (t / 1.6).truncatingRemainder(dividingBy: 1)
            // Left to right along a line, then a quick sweep back to the next one.
            gazeX = line < 0.8 ? -0.6 + 1.2 * (line / 0.8) : 0.6 - 1.2 * ((line - 0.8) / 0.2)
            gazeY = 0.35
            earLeft = -2
            earRight = -2
            tilt = -3
            tail = 4 * sin(t * 0.7)

        case .writing:
            eyeOpen = 0.8 - 0.8 * Self.blink(t, every: 3.9)
            gazeX = 0.35 * sin(t * 3.4)
            gazeY = 0.75
            bob = 0.35 * abs(sin(t * .pi * 1.4))
            earLeft = -2
            earRight = -2
            tilt = 2
            tail = 6 * sin(t * 2.4)
            // The paws take turns tapping, as if typing.
            pawLeft = max(0, sin(t * 2 * .pi * 1.4))
            pawRight = max(0, sin(t * 2 * .pi * 1.4 + .pi))

        case .happy:
            eyeOpen = 0
            eyeCurve = 1
            eyeWidth = 1.15
            bob = -0.55 * abs(sin(t * .pi * 1.3))
            earLeft = -5
            earRight = -5
            tilt = 3 * sin(t * 2.2)
            // Tail up and wagging.
            tail = -14 + 12 * sin(t * 2 * .pi * 1.6)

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
            tail = 16 + 2 * sin(t * 2 * .pi / 3.6)

        case .sad:
            eyeOpen = 0.7 - 0.7 * Self.blink(t, every: 5)
            gazeY = 0.6
            earLeft = 20
            earRight = 20
            tilt = -4
            bob = 0.5
            tail = 26

        case .stretching:
            // Waiting underneath, so it settles straight into it when the stretch ends.
            self = JotCatPose(.idle, time: seconds)
            let p = CGFloat(since)
            let stretch = Self.envelope(p, rise: (0, 0.45), fall: (1.5, 2.1))
            let yawn = Self.envelope(p, rise: (0.25, 0.7), fall: (1.35, 1.75))
            eyeOpen = max(0, eyeOpen * (1 - stretch)) * (1 - Self.envelope(p, rise: (2.25, 2.33), fall: (2.33, 2.42)))
            eyeCurve = 0.35 * stretch
            eyeWidth = 0.48 + 0.55 * stretch
            earLeft = 12 * stretch
            earRight = 12 * stretch
            tilt = -7 * stretch
            bob = -0.5 * stretch
            breathe = breathe + 0.035 * stretch
            gazeX *= 1 - stretch
            tail = tail * (1 - stretch) - 30 * stretch
            reach = stretch
            mouthOpen = yawn

        case .celebrating:
            eyeOpen = 0
            eyeCurve = 1
            eyeWidth = 1.15
            bob = -1.1 * abs(sin(t * .pi * 2.2))
            earLeft = -8
            earRight = -8
            tilt = 5 * sin(t * 4.4)
            tail = -20 + 14 * sin(t * 2 * .pi * 2.4)
            // Paws up in turn, cheering.
            pawLeft = max(0, sin(t * 2 * .pi * 2.2))
            pawRight = max(0, sin(t * 2 * .pi * 2.2 + .pi))
            smile = 1
            cheer = 1
            twinkle = t
        }
    }

    /// 0, easing up to 1 over `rise`, holding, and easing back to 0 over `fall` (in seconds).
    private static func envelope(_ x: CGFloat, rise: (CGFloat, CGFloat), fall: (CGFloat, CGFloat)) -> CGFloat {
        func ease(_ v: CGFloat) -> CGFloat { let c = max(0, min(1, v)); return c * c * (3 - 2 * c) }
        if x <= rise.1 { return ease((x - rise.0) / max(0.001, rise.1 - rise.0)) }
        return 1 - ease((x - fall.0) / max(0.001, fall.1 - fall.0))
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
        result.tail = mix(tail, other.tail)
        result.pawLeft = mix(pawLeft, other.pawLeft)
        result.pawRight = mix(pawRight, other.pawRight)
        result.mouthOpen = mix(mouthOpen, other.mouthOpen)
        result.smile = mix(smile, other.smile)
        result.reach = mix(reach, other.reach)
        result.cheer = mix(cheer, other.cheer)
        result.twinkle = other.cheer > cheer ? other.twinkle : twinkle
        result.zeeRise = a < 0.5 ? zeeRise : other.zeeRise
        return result
    }
}

// MARK: - Drawing

enum JotCatDrawing {
    /// Where the face sits in the lying cat's grid, relative to the face's own grid.
    private static let lyingHead = CGPoint(x: -1, y: -0.8)

    static func draw(_ pose: JotCatPose, in context: inout GraphicsContext, size: CGSize, accent: Color,
                     form: JotCat.Form = .face, fill: Color? = nil, strokeScale: CGFloat = 1) {
        let grid = form.grid
        let unit = min(size.width / grid.width, size.height / grid.height)
        guard unit > 0 else { return }
        // Glyphfolk weight at icon sizes; lighter at greeting sizes so the cat stays delicate.
        let weight = min(1.4, 2.2 / unit) * strokeScale
        let line = StrokeStyle(lineWidth: weight, lineCap: .round, lineJoin: .round)
        let detail = StrokeStyle(lineWidth: weight * 0.85, lineCap: .round, lineJoin: .round)

        context.translateBy(x: (size.width - grid.width * unit) / 2, y: (size.height - grid.height * unit) / 2)
        context.scaleBy(x: unit, y: unit)

        if form == .lying {
            drawLying(pose, in: context, line: line, detail: detail, accent: accent, fill: fill)
            return
        }
        drawFace(pose, in: &context, line: line, detail: detail, accent: accent, fill: fill)
    }

    /// The lying cat, back to front: a thin border of the fill around everything, the body and
    /// tail, the paws hanging from the chest, then the face in front.
    private static func drawLying(_ pose: JotCatPose, in context: GraphicsContext, line: StrokeStyle,
                                  detail: StrokeStyle, accent: Color, fill: Color?) {
        let back = bodyOutline(pose)
        let tail = tailPath(pose)
        // The paws come from the chest, beside the head, not from under the chin.
        let paws = [paw(centerX: 17.9, lift: pose.pawLeft, reach: pose.reach),
                    paw(centerX: 21.7, lift: pose.pawRight, reach: pose.reach)]

        var headContext = context
        headContext.translateBy(x: lyingHead.x, y: lyingHead.y)

        if let fill {
            // The sticker's border: wide strokes of the fill under every part.
            var halo = line
            halo.lineWidth = line.lineWidth * 3.4
            context.stroke(back.closed, with: .color(fill), style: halo)
            context.stroke(tail, with: .color(fill), style: halo)
            for paw in paws { context.stroke(paw.shape, with: .color(fill), style: halo) }
            var haloHead = headContext
            applyHeadMotion(pose, to: &haloHead)
            haloHead.stroke(head(pose), with: .color(fill), style: halo)

            context.fill(back.closed, with: .color(fill))
        }
        context.stroke(back.line, with: .foreground, style: line)
        context.stroke(haunch(), with: .foreground, style: detail)
        context.stroke(tail, with: .foreground, style: line)

        // Paws before the head, so where they meet the cheek the head is in front.
        for paw in paws {
            if let fill { context.fill(paw.shape, with: .color(fill)) }
            context.stroke(paw.line, with: .foreground, style: line)
            context.stroke(paw.toe, with: .foreground, style: detail)
        }

        drawFace(pose, in: &headContext, line: line, detail: detail, accent: accent, fill: fill)
    }

    private static func drawFace(_ pose: JotCatPose, in context: inout GraphicsContext, line: StrokeStyle,
                                 detail: StrokeStyle, accent: Color, fill: Color?) {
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

        if pose.cheer > 0.01 {
            // Three sparkles twinkling out of step around the head.
            let spots: [(CGFloat, CGFloat, CGFloat)] = [(2.6, 4.2, 0), (21.6, 2.4, 2.1), (23.0, 9.6, 4.2)]
            for (x, y, offset) in spots {
                let pulse = 0.5 + 0.5 * sin(pose.twinkle * 5.2 + offset)
                let scale = (0.12 + 0.12 * pulse) * pose.cheer
                let star = Glyph.sparkle.outline.applying(
                    CGAffineTransform(translationX: x, y: y).scaledBy(x: scale, y: scale).translatedBy(x: -12, y: -11))
                context.fill(star, with: .color(accent.opacity(Double(0.4 + 0.6 * pulse) * Double(pose.cheer))))
            }
        }

        applyHeadMotion(pose, to: &context)

        if let fill { context.fill(head(pose), with: .color(fill)) }
        context.stroke(head(pose), with: .foreground, style: line)

        let eyes = eyePath(pose)
        context.fill(eyes, with: .foreground)
        context.stroke(eyes, with: .foreground, style: line)

        context.stroke(nose(), with: .foreground, style: detail)
        context.fill(nose(), with: .foreground)
        if pose.smile > 0.04 {
            // A wide open smile: flat on top, round below.
            let w = 1.1 + 0.6 * pose.smile
            var grin = Path()
            grin.move(to: CGPoint(x: 12 - w, y: 16.75))
            grin.addLine(to: CGPoint(x: 12 + w, y: 16.75))
            grin.addCurve(to: CGPoint(x: 12 - w, y: 16.75),
                          control1: CGPoint(x: 12 + w * 0.9, y: 16.75 + 1.9 * pose.smile),
                          control2: CGPoint(x: 12 - w * 0.9, y: 16.75 + 1.9 * pose.smile))
            grin.closeSubpath()
            var inside = context
            inside.opacity = 0.85
            inside.fill(grin, with: .foreground)
            context.stroke(grin, with: .foreground, style: detail)
        } else if pose.mouthOpen > 0.04 {
            // An open mouth: a smile when a little open, a yawn when wide.
            let m = min(1, pose.mouthOpen)
            let width = 1.3 + 0.9 * m
            let height = 0.7 + 2.1 * m
            let oval = Path(ellipseIn: CGRect(x: 12 - width / 2, y: 16.5, width: width, height: height))
            var inside = context
            inside.opacity = 0.85
            inside.fill(oval, with: .foreground)
            context.stroke(oval, with: .foreground, style: detail)
        } else {
            context.stroke(mouth(), with: .foreground, style: detail)
        }
    }

    /// The head turns around the middle of the face.
    private static func applyHeadMotion(_ pose: JotCatPose, to context: inout GraphicsContext) {
        let pivot = CGPoint(x: 12, y: 13.5)
        context.translateBy(x: pivot.x, y: pivot.y + pose.bob)
        context.rotate(by: .degrees(Double(pose.tilt)))
        context.scaleBy(x: pose.breathe, y: pose.breathe)
        context.translateBy(x: -pivot.x, y: -pivot.y)
    }

    // MARK: Lying cat (on the 40 x 26 grid; the surface is at y = 20)

    /// The back, from behind the head to the rump and down to the surface. `line` is what is
    /// drawn; `closed` runs back along the surface, for the fill. It breathes upward from the
    /// surface.
    private static func bodyOutline(_ pose: JotCatPose) -> (line: Path, closed: Path) {
        let rise = (pose.breathe - 1) * 9 + pose.reach * 1.6
        var line = Path()
        line.move(to: CGPoint(x: 15.4, y: 10.2))
        line.addCurve(to: CGPoint(x: 27.4, y: 8.6 - rise),
                      control1: CGPoint(x: 19.4, y: 8.3 - rise), control2: CGPoint(x: 23.4, y: 8.0 - rise))
        line.addCurve(to: CGPoint(x: 35.5, y: 15.2),
                      control1: CGPoint(x: 31.7, y: 9.2 - rise), control2: CGPoint(x: 35.0, y: 11.6))
        line.addCurve(to: CGPoint(x: 33.4, y: 20),
                      control1: CGPoint(x: 35.9, y: 17.5), control2: CGPoint(x: 35.2, y: 19.4))
        var closed = line
        closed.addLine(to: CGPoint(x: 15.4, y: 20))
        closed.closeSubpath()
        return (line, closed)
    }

    /// A soft curve for the folded back leg.
    private static func haunch() -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 27.8, y: 19.9))
        path.addCurve(to: CGPoint(x: 32.3, y: 15.6),
                      control1: CGPoint(x: 27.9, y: 17.2), control2: CGPoint(x: 30.1, y: 15.4))
        return path
    }

    /// The tail, out from the rump and curling down over the edge, swinging from its root.
    private static func tailPath(_ pose: JotCatPose) -> Path {
        let root = CGPoint(x: 35.3, y: 16.6)
        var path = Path()
        path.move(to: root)
        path.addCurve(to: CGPoint(x: 38.5, y: 20.6),
                      control1: CGPoint(x: 37.5, y: 16.6), control2: CGPoint(x: 38.7, y: 18.4))
        path.addCurve(to: CGPoint(x: 36.3, y: 24.1),
                      control1: CGPoint(x: 38.3, y: 22.6), control2: CGPoint(x: 37.5, y: 23.9))
        let swing = CGAffineTransform(translationX: root.x, y: root.y)
            .rotated(by: pose.tail * .pi / 180)
            .translatedBy(x: -root.x, y: -root.y)
        return path.applying(swing)
    }

    /// A front paw hanging over the edge from the chest: its outline (open at the top,
    /// where it goes into the body), its shape for the fill, and a small toe line.
    private static func paw(centerX x: CGFloat, lift: CGFloat, reach: CGFloat = 0) -> (line: Path, shape: Path, toe: Path) {
        let r: CGFloat = 1.35
        let top: CGFloat = 18.1
        let bottom = 23.0 - 0.9 * max(0, min(1, lift)) + 1.3 * reach
        var line = Path()
        line.move(to: CGPoint(x: x - r, y: top))
        line.addLine(to: CGPoint(x: x - r, y: bottom - r))
        line.addArc(center: CGPoint(x: x, y: bottom - r), radius: r,
                    startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
        line.addLine(to: CGPoint(x: x + r, y: top))
        var shape = line
        shape.closeSubpath()
        var toe = Path()
        toe.move(to: CGPoint(x: x, y: bottom - 0.95))
        toe.addLine(to: CGPoint(x: x, y: bottom - 0.3))
        return (line, shape, toe)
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

#Preview("Lying") {
    VStack(spacing: 0) {
        JotCat(mood: .idle, size: 96, form: .lying, fill: Theme.page)
            .zIndex(1)
        Capsule().fill(Theme.well).frame(width: 110, height: 36)
            .padding(.top, -96 * 26 / 40 * (1 - JotCat.lyingSurface))
    }
    .foregroundStyle(Theme.ink2)
    .padding()
    .background(Theme.page)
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
