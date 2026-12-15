import SwiftUI
import JotfolkDesign

// The painted touch of the screens that open from Account (`ImportPagesSheet`,
// `DeleteAccountSheet`), the same one as the tab bar's icons (`TabInk`): one mark per screen,
// colored in from inside with one of the menus' soft colors, uneven like watercolor and a little
// off the lines. When the screen opens a drop falls, splashes a few droplets and the mark bounces.
// With Reduce Motion the color is simply there.
//
// Drawn with SwiftUI, so it is the same on iPhone, iPad and Mac. Used once per screen, on its
// header, never on rows: the rows stay as quiet as Account's.

// MARK: - Colors

/// The paint: the menus' soft colors (Account's badges, Home's tiles, Jot's topics), made deep
/// enough to read as paint. Deeper in dark mode, so they hold on the dark page.
enum AccountInk {
    case honey, sage, sky, peach, rose, lavender, mist

    var paint: Color {
        switch self {
        case .honey: Color.dynamic(light: 0xEBCB86, dark: 0xA07C36)
        case .sage: Color.dynamic(light: 0xA8CF9E, dark: 0x5E8F62)
        case .sky: Color.dynamic(light: 0xA9C2F0, dark: 0x5677B8)
        case .peach: Color.dynamic(light: 0xF5BF8E, dark: 0xB9784A)
        case .rose: Color.dynamic(light: 0xF0B4BF, dark: 0xA55A68)
        case .lavender: Color.dynamic(light: 0xC9BEF0, dark: 0x6C5CA8)
        case .mist: Color.dynamic(light: 0xD9D5CC, dark: 0x6E6A62)
        }
    }

    /// The rim where the paint dried, and the darker pool inside it.
    var rim: Color {
        switch self {
        case .honey: Color.dynamic(light: 0xB8893A, dark: 0xE6C27A)
        case .sage: Color.dynamic(light: 0x5E9A62, dark: 0x9ED19A)
        case .sky: Color.dynamic(light: 0x5B83CC, dark: 0x9DB9F0)
        case .peach: Color.dynamic(light: 0xD9894F, dark: 0xEFAE7A)
        case .rose: Color.dynamic(light: 0xC9707F, dark: 0xE9A3B0)
        case .lavender: Color.dynamic(light: 0x7E6CC4, dark: 0xB9ACEC)
        case .mist: Color.dynamic(light: 0x9A958A, dark: 0xB8B3A8)
        }
    }

    /// Where the patch's edge waves, so no two colors lay the same shape.
    var phase: CGFloat {
        switch self {
        case .honey: 0.4
        case .sage: 1.3
        case .sky: 2.4
        case .peach: 0.9
        case .rose: 3.1
        case .lavender: 1.9
        case .mist: 2.8
        }
    }
}

// MARK: - The mark on a screen's header

/// A screen's mark, colored in from inside. It plays its drop once each time it appears.
///
/// - `splashes`: off for quiet screens (deleting the account): the drop lands and settles,
///   with no droplets and half the bounce.
struct InkMark<Mark: View>: View {
    private let ink: AccountInk
    private let size: CGFloat
    private let splashes: Bool
    private let mark: Mark
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start: Date?
    @State private var isSettled = false

    init(_ ink: AccountInk, size: CGFloat = 64, splashes: Bool = true, @ViewBuilder mark: () -> Mark) {
        self.ink = ink
        self.size = size
        self.splashes = splashes
        self.mark = mark()
    }

    var body: some View {
        TimelineView(.animation(paused: isSettled)) { timeline in
            let pose = InkPose(isSettled ? 1 : progress(at: timeline.date), calm: !splashes)
            mark
                .frame(width: size, height: size)
                .background {
                    // The paint gets room around the mark, so the droplets can fly past its edge.
                    Canvas { context, canvas in
                        InkPainter.drawDrop(in: &context, canvas: canvas, ink: ink, pose: pose)
                    }
                    .frame(width: size * InkPainter.bleed, height: size * InkPainter.bleed)
                    .allowsHitTesting(false)
                }
                // The whole mark squashes and springs from its foot.
                .scaleEffect(x: pose.squashX, y: pose.squashY, anchor: UnitPoint(x: 0.5, y: 21.0 / 24))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else {
                isSettled = true
                return
            }
            isSettled = false
            start = .now
        }
        .task(id: start) {
            guard start != nil else { return }
            try? await Task.sleep(for: .seconds(InkPose.duration + 0.05))
            isSettled = true
        }
    }

    private func progress(at date: Date) -> CGFloat {
        guard let start else { return 0 }
        return min(1, max(0, CGFloat(date.timeIntervalSince(start) / InkPose.duration)))
    }
}

extension InkMark where Mark == AnyView {
    /// A Glyphfolk icon, colored in.
    init(_ ink: AccountInk, glyph: Glyph, size: CGFloat = 64, splashes: Bool = true) {
        self.init(ink, size: size, splashes: splashes) {
            AnyView(GlyphIcon(glyph, size: size, weight: 1.2).foregroundStyle(Theme.ink))
        }
    }
}

// MARK: - A sheet's header

/// The top of a sheet about one page: the sheet's mark colored in, and the page it is about.
/// Goes in its own section at the top of the sheet's list, on the bare page.
struct InkSheetHeader: View {
    let ink: AccountInk
    let glyph: Glyph
    let title: String

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            InkMark(ink, glyph: glyph, size: 36)
            Text(verbatim: title)
                .font(.jfHeading3)
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, Theme.Space.xs)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: Theme.Space.xs, bottom: 0, trailing: Theme.Space.xs))
        .listRowSeparator(.hidden)
    }
}

// MARK: - A number on a dot of paint

/// A step's number on a small round dab of paint, for lists of steps.
struct InkDot: View {
    let ink: AccountInk
    let number: Int
    var size: CGFloat = AccountRowMetrics.badge

    var body: some View {
        Text(number, format: .number)
            .font(.jfLabel)
            .foregroundStyle(Theme.ink)
            .frame(width: size, height: size)
            .background {
                Canvas { context, canvas in
                    context.scaleBy(x: canvas.width / 24, y: canvas.height / 24)
                    let dab = InkPainter.patch(
                        center: CGPoint(x: 12, y: 12), radii: CGSize(width: 9.6, height: 9.2),
                        grow: 1, wobble: 0.07, drift: CGFloat(number) * 2, phase: ink.phase
                    )
                    context.fill(dab, with: .color(ink.paint.opacity(0.8)))
                }
            }
    }
}

// MARK: - A page filling with ink

/// A page that fills with ink from the foot as the work goes on, in place of a bar and a
/// percentage. While there is no telling how far it is, the ink sways low in the page.
/// The surface waves gently (still, with Reduce Motion).
struct PageInk: View {
    /// How far the work has gone, from 0 to 1, or `nil` when it isn't known yet.
    let progress: Double?
    var ink: AccountInk = .sky
    var size: CGFloat = 96
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            let fullness = level(at: time)
            let wave = swell(at: time)
            Canvas { context, canvas in
                context.scaleBy(x: canvas.width / 24, y: canvas.height / 24)
                let sheet = InkPainter.pageInside.boundingRect
                var inside = context
                inside.clip(to: InkPainter.pageInside)
                let y = sheet.maxY - sheet.height * fullness
                var surface = Path()
                surface.move(to: CGPoint(x: sheet.minX - 1, y: y))
                surface.addQuadCurve(to: CGPoint(x: sheet.midX, y: y), control: CGPoint(x: sheet.minX + sheet.width * 0.25, y: y - wave))
                surface.addQuadCurve(to: CGPoint(x: sheet.maxX + 1, y: y), control: CGPoint(x: sheet.minX + sheet.width * 0.75, y: y + wave))
                var water = surface
                water.addLine(to: CGPoint(x: sheet.maxX + 1, y: sheet.maxY + 1))
                water.addLine(to: CGPoint(x: sheet.minX - 1, y: sheet.maxY + 1))
                water.closeSubpath()
                inside.fill(water, with: .color(ink.paint.opacity(0.9)))
                inside.stroke(surface, with: .color(ink.rim.opacity(0.6)), lineWidth: 0.6)
            }
            .overlay { GlyphIcon(.fileText, size: size, weight: 1.2).foregroundStyle(Theme.ink) }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// How full the page is: a little ink to start, all of it at the end.
    private func level(at time: TimeInterval) -> CGFloat {
        if let progress {
            let done = CGFloat(min(max(progress, 0), 1))
            return 0.08 + 0.92 * done
        }
        if reduceMotion { return 0.14 }
        return 0.14 + 0.05 * CGFloat(sin(time * 1.6))
    }

    /// How high the surface's wave stands.
    private func swell(at time: TimeInterval) -> CGFloat {
        if reduceMotion { return 0.35 }
        return 0.6 * CGFloat(sin(time * 3.8))
    }
}

// MARK: - Motion

/// Where the drop is at a moment: falling, then the patch growing past its size and wobbling
/// back while the mark squashes and springs, and the droplets flying off and fading.
struct InkPose {
    /// The whole gesture, in seconds: the fall, then the splash.
    static let duration: Double = 1.15
    /// The share of the gesture the drop spends falling.
    private static let fallShare: CGFloat = 0.2
    /// The splash's length in seconds, for the spring's numbers.
    private static let splashSeconds: CGFloat = 0.9

    /// How far the drop has fallen, 0 to 1. Below 1 nothing has landed yet.
    var fall: CGFloat = 1
    var grow: CGFloat = 1
    var wobble: CGFloat = 0.05
    /// Where the edge's waves are: they keep the last place they moved to, so the patch at rest
    /// is the one the splash left.
    var drift: CGFloat = InkPose.splashSeconds * 7
    var squashX: CGFloat = 1
    var squashY: CGFloat = 1
    /// How far the droplets have flown (1 is gone).
    var drops: CGFloat = 1
    var calm = false

    init(_ t: CGFloat, calm: Bool) {
        self.calm = calm
        guard t < 1 else { return }
        if t < Self.fallShare {
            fall = t / Self.fallShare
            grow = 0
            drift = 0
            return
        }
        let s = (t - Self.fallShare) / (1 - Self.fallShare)
        let u = s * Self.splashSeconds
        let decay = exp(-5 * u)
        let spring = decay * sin(14 * u)
        let amount: CGFloat = calm ? 0.5 : 1
        grow = 1 - exp(-6 * u) * cos(12 * u) * (calm ? 0.6 : 1)
        wobble = 0.05 + 0.13 * decay * amount
        drift = u * 7
        squashX = 1 + 0.10 * spring * amount
        squashY = 1 - 0.14 * spring * amount
        drops = calm ? 1 : min(1, s / 0.6)
    }
}

// MARK: - Drawing

enum InkPainter {
    /// How much bigger than the mark the paint's canvas is, for the droplets.
    static let bleed: CGFloat = 1.5
    /// The patch on the 24 x 24 grid, a little low and right of the middle, like a hand's.
    private static let center = CGPoint(x: 12.3, y: 13.2)
    private static let radii = CGSize(width: 7.4, height: 7)
    /// The directions the droplets fly, in radians.
    private static let droplets: [CGFloat] = [-2.4, -1.2, 0, 1.3, 2.6]

    /// Inside the page glyph (`fileText`) on the grid, folded corner and all, a little in from
    /// its lines, for ink to fill.
    static let pageInside: Path = {
        var path = Path()
        path.move(to: CGPoint(x: 13, y: 3.6))
        path.addLine(to: CGPoint(x: 8, y: 3.6))
        path.addQuadCurve(to: CGPoint(x: 5.1, y: 6.5), control: CGPoint(x: 5.1, y: 3.6))
        path.addLine(to: CGPoint(x: 5.1, y: 17.5))
        path.addQuadCurve(to: CGPoint(x: 8, y: 20.4), control: CGPoint(x: 5.1, y: 20.4))
        path.addLine(to: CGPoint(x: 16, y: 20.4))
        path.addQuadCurve(to: CGPoint(x: 18.9, y: 17.5), control: CGPoint(x: 18.9, y: 20.4))
        path.addLine(to: CGPoint(x: 18.9, y: 9.9))
        path.closeSubpath()
        return path
    }()

    static func drawDrop(in context: inout GraphicsContext, canvas: CGSize, ink: AccountInk, pose: InkPose) {
        // The mark's 24 x 24 grid, in the middle of the larger canvas.
        let unit = canvas.width / (24 * bleed)
        let margin = 24 * (bleed - 1) / 2
        context.scaleBy(x: unit, y: unit)
        context.translateBy(x: margin, y: margin)

        if pose.fall < 1 {
            // The drop falls toward the middle, stretching as it speeds up.
            let f = pose.fall
            let y = -3 + f * f * (center.y + 1)
            let rx = 1.3 - 0.2 * f
            let ry = 1.6 + 0.6 * f
            context.fill(Path(ellipseIn: CGRect(x: center.x - rx, y: y - ry, width: rx * 2, height: ry * 2)),
                         with: .color(ink.paint))
            return
        }

        if pose.grow > 0.01 {
            let shape = patch(center: center, radii: radii, grow: pose.grow, wobble: pose.wobble, drift: pose.drift, phase: ink.phase)
            context.fill(shape, with: .color(ink.paint.opacity(0.92)))
            context.stroke(shape, with: .color(ink.rim.opacity(0.55)), lineWidth: 0.8)
            // A darker pool off center, so the color is uneven like real paint.
            let pool = patch(center: CGPoint(x: center.x - 1.2, y: center.y - 1), radii: radii,
                             grow: pose.grow * 0.55, wobble: pose.wobble * 1.4, drift: pose.drift + 2, phase: ink.phase)
            context.fill(pool, with: .color(ink.rim.opacity(0.18)))
        }

        if pose.drops < 1 {
            // Droplets fly out of the splash, rise a little and fade.
            let flight = 1 - pow(1 - pose.drops, 3)
            for (index, angle) in droplets.enumerated() {
                let distance: CGFloat = 3 + 9 * flight * (0.8 + 0.1 * CGFloat(index % 3))
                let x = center.x + cos(angle) * distance
                let y = center.y + sin(angle) * distance * 0.9 - 2 * sin(.pi * pose.drops)
                let radius: CGFloat = 0.2 + 0.9 * (1 - pose.drops)
                context.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                             with: .color(ink.paint.opacity(1 - pose.drops)))
            }
        }
    }

    /// A patch of paint: a soft rounded shape whose edge waves a little, as if laid by hand.
    static func patch(center: CGPoint, radii: CGSize, grow: CGFloat, wobble: CGFloat, drift: CGFloat, phase: CGFloat) -> Path {
        let count = 40
        var points: [CGPoint] = []
        points.reserveCapacity(count)
        for index in 0..<count {
            let angle = CGFloat(index) / CGFloat(count) * 2 * .pi
            let waves: CGFloat = 0.6 * sin(3 * angle + phase + drift)
                + 0.4 * sin(5 * angle + phase * 1.7 - drift * 1.3)
                + 0.25 * sin(2 * angle + phase * 0.5 + drift * 0.7)
            let reach = grow * (1 + wobble * waves)
            // A little squarer than an ellipse.
            let c = cos(angle), s = sin(angle)
            let x = center.x + radii.width * reach * signedPower(c, 0.8)
            let y = center.y + radii.height * reach * signedPower(s, 0.8)
            points.append(CGPoint(x: x, y: y))
        }
        // A smooth closed curve through the midpoints, bending at each point.
        var path = Path()
        func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        path.move(to: middle(points[count - 1], points[0]))
        for index in 0..<count {
            path.addQuadCurve(to: middle(points[index], points[(index + 1) % count]), control: points[index])
        }
        path.closeSubpath()
        return path
    }

    private static func signedPower(_ value: CGFloat, _ power: CGFloat) -> CGFloat {
        value < 0 ? -pow(-value, power) : pow(value, power)
    }
}
