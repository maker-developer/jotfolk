import SwiftUI
import JotfolkDesign

// The watercolor touches of Jot's Details sheet, in the spirit of the tab bar's ink
// (`TabInk`): soft patches of the menus' colors laid by hand, a little uneven, with a darker
// rim where the paint dried. Drawn with SwiftUI shapes, so they work on iOS and macOS and
// follow light and dark mode. With Reduce Motion everything is simply there, at rest.

// MARK: - Colors

/// The paints, the same ones the tab bar uses: each a fill and the rim where it dried, deeper in
/// dark mode so they hold on the dark sheet.
enum InkPaint {
    /// Jot's own color, like the cat's badge in Account and the Jot tab.
    case peach
    /// Warm sand, like Home.
    case honey
    /// Like pages.
    case sky
    /// Like tasks and lists.
    case sage

    var fill: Color {
        switch self {
        case .peach: Color.dynamic(light: 0xF5BF8E, dark: 0xB9784A)
        case .honey: Color.dynamic(light: 0xEBCB86, dark: 0xA07C36)
        case .sky: Color.dynamic(light: 0xA9C2F0, dark: 0x5677B8)
        case .sage: Color.dynamic(light: 0xA8CF9E, dark: 0x5E8F62)
        }
    }

    var rim: Color {
        switch self {
        case .peach: Color.dynamic(light: 0xD9894F, dark: 0xEFAE7A)
        case .honey: Color.dynamic(light: 0xB8893A, dark: 0xE6C27A)
        case .sky: Color.dynamic(light: 0x5B83CC, dark: 0x9DB9F0)
        case .sage: Color.dynamic(light: 0x5E9A62, dark: 0x9ED19A)
        }
    }
}

// MARK: - Shapes

/// A patch of paint: a round shape that is never quite round. Each `variant` has its own edge, so
/// patches side by side don't look stamped.
struct InkBlob: Shape {
    var variant = 0

    func path(in rect: CGRect) -> Path {
        // Drawn on a 100 x 100 grid, then stretched to the rect.
        var path = Path()
        switch variant % 3 {
        case 1:
            path.move(to: p(48, 9))
            path.addCurve(to: p(91, 40), control1: p(66, 4), control2: p(90, 18))
            path.addCurve(to: p(56, 90), control1: p(93, 62), control2: p(80, 85))
            path.addCurve(to: p(9, 58), control1: p(34, 95), control2: p(12, 80))
            path.addCurve(to: p(48, 9), control1: p(6, 34), control2: p(28, 14))
        case 2:
            path.move(to: p(44, 8))
            path.addCurve(to: p(90, 44), control1: p(64, 6), control2: p(88, 20))
            path.addCurve(to: p(50, 90), control1: p(92, 66), control2: p(74, 88))
            path.addCurve(to: p(9, 50), control1: p(28, 92), control2: p(8, 74))
            path.addCurve(to: p(44, 8), control1: p(10, 28), control2: p(24, 10))
        default:
            path.move(to: p(52, 7))
            path.addCurve(to: p(92, 36), control1: p(70, 5), control2: p(88, 17))
            path.addCurve(to: p(77, 84), control1: p(96, 55), control2: p(90, 73))
            path.addCurve(to: p(25, 87), control1: p(63, 95), control2: p(41, 97))
            path.addCurve(to: p(8, 41), control1: p(11, 78), control2: p(4, 60))
            path.addCurve(to: p(52, 7), control1: p(12, 22), control2: p(33, 9))
        }
        path.closeSubpath()
        return path.applying(CGAffineTransform(scaleX: rect.width / 100, y: rect.height / 100)
            .concatenating(CGAffineTransform(translationX: rect.minX, y: rect.minY)))
    }

    private func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
}

/// The darker pool off center that makes the paint uneven.
private struct InkPool: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width / 100, y: rect.minY + y * rect.height / 100)
        }
        path.move(to: p(36, 28))
        path.addCurve(to: p(65, 41), control1: p(48, 21), control2: p(63, 27))
        path.addCurve(to: p(43, 61), control1: p(67, 54), control2: p(55, 63))
        path.addCurve(to: p(36, 28), control1: p(31, 59), control2: p(26, 37))
        path.closeSubpath()
        return path
    }
}

/// One stroke of a wide brush, left to right, a little thicker in the middle and ragged at the
/// end. Stretched to its rect.
struct InkStroke: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width / 300, y: rect.minY + y * rect.height / 20)
        }
        path.move(to: p(5, 8))
        path.addCurve(to: p(122, 7), control1: p(40, 4), control2: p(82, 6))
        path.addCurve(to: p(244, 6), control1: p(164, 9), control2: p(204, 5))
        path.addCurve(to: p(293, 9), control1: p(266, 6), control2: p(284, 7))
        path.addCurve(to: p(266, 15), control1: p(297, 12), control2: p(289, 15))
        path.addCurve(to: p(142, 15), control1: p(224, 14), control2: p(184, 16))
        path.addCurve(to: p(22, 15), control1: p(100, 14), control2: p(60, 17))
        path.addCurve(to: p(5, 8), control1: p(8, 15), control2: p(1, 12))
        path.closeSubpath()
        return path
    }
}

// MARK: - Patch

/// A patch of paint with its dried rim and, when `pooled`, a darker pool inside.
struct InkPatch: View {
    var paint: InkPaint
    var variant = 0
    var pooled = true
    /// How much paint: 1 is the full color, less for a pale wash.
    var strength: Double = 1

    var body: some View {
        ZStack {
            InkBlob(variant: variant)
                .fill(paint.fill.opacity(0.92 * strength))
            InkBlob(variant: variant)
                .stroke(paint.rim.opacity(0.5 * strength), lineWidth: 1.2)
            if pooled {
                InkPool()
                    .fill(paint.rim.opacity(0.18 * strength))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Jot's portrait

/// Jot at the top of the sheet: the cat on a patch of peach. When the sheet opens (and when
/// tapped) a drop falls, splashes a few droplets, the patch blooms past its size and settles,
/// and the cat squashes, springs back and smiles. About a second.
struct JotInkPortrait: View {
    var size: CGFloat = 112

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startedAt: Date?
    @State private var plays = 0

    /// The length of the gesture.
    private static let seconds: Double = 1.1
    /// When the drop lands, as a share of the gesture.
    private static let landing: CGFloat = 0.34
    /// The droplets' directions, in radians, and how far they fly (share of the size).
    private static let droplets: [(angle: CGFloat, reach: CGFloat, radius: CGFloat)] = [
        (-2.6, 0.52, 3.5), (-1.55, 0.5, 2.5), (-0.5, 0.55, 3), (0.35, 0.5, 2), (2.5, 0.42, 2.5),
    ]

    var body: some View {
        Button(action: play) {
            TimelineView(.animation(paused: startedAt == nil)) { timeline in
                portrait(at: progress(at: timeline.date))
            }
            .frame(width: size * 1.2, height: size * 1.1)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // Only a flourish: the sheet's title and buttons say everything.
        .accessibilityHidden(true)
        .onAppear { if plays == 0 { play() } }
    }

    private func play() {
        plays += 1
        guard !reduceMotion else { return }
        let start = Date.now
        startedAt = start
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.seconds + 0.05))
            // A tap while playing starts again; only the latest one stops the clock.
            if startedAt == start { startedAt = nil }
        }
    }

    private func progress(at date: Date) -> CGFloat {
        // Before the first play the paper is blank, so the patch doesn't flash in and out.
        guard let startedAt else { return plays == 0 && !reduceMotion ? 0 : 1 }
        return CGFloat(min(1, max(0, date.timeIntervalSince(startedAt) / Self.seconds)))
    }

    @ViewBuilder
    private func portrait(at t: CGFloat) -> some View {
        let landed = t >= Self.landing
        // After landing: seconds since the drop touched the paper.
        let u = max(0, t - Self.landing) * CGFloat(Self.seconds)
        let grow: CGFloat = t >= 1 ? 1 : (landed ? 1 - exp(-6 * u) * cos(12 * u) : 0)
        let spring = t >= 1 ? 0 : exp(-5 * u) * sin(14 * u)
        let tilt = t >= 1 ? 0 : -6 * exp(-4 * u) * cos(9 * u)
        ZStack {
            InkPatch(paint: .peach)
                .frame(width: size, height: size * 0.92)
                .scaleEffect(max(0, grow))
                .rotationEffect(.degrees(Double(landed ? tilt : 0)))

            if landed, t < 1 {
                // Droplets fly out of the splash and fade.
                let flight = min(1, (t - Self.landing) / 0.5)
                let eased = 1 - pow(1 - flight, 3)
                ForEach(Self.droplets.indices, id: \.self) { index in
                    let drop = Self.droplets[index]
                    Circle()
                        .fill(InkPaint.peach.fill)
                        .frame(width: drop.radius * 2 * (1 - flight * 0.7), height: drop.radius * 2 * (1 - flight * 0.7))
                        .offset(x: cos(drop.angle) * size * drop.reach * eased,
                                y: sin(drop.angle) * size * drop.reach * eased - 8 * sin(.pi * flight))
                        .opacity(Double(1 - flight))
                }
            }

            if t < Self.landing + 0.04 {
                // The drop, falling and stretching, then flattening as it lands.
                let fall = min(1, t / Self.landing)
                Ellipse()
                    .fill(InkPaint.peach.rim.opacity(0.85))
                    .frame(width: landed ? 18 : 11, height: landed ? 5 : 15)
                    .offset(y: -size * 0.7 * (1 - fall * fall))
                    .opacity(Double(min(1, fall * 4)))
            }

            AssistantRing(landed ? .done : .idle, size: size * 0.52)
                .foregroundStyle(AssistantRing.paint)
                .scaleEffect(x: 1 + 0.10 * spring, y: 1 - 0.14 * spring, anchor: .bottom)
        }
    }
}

// MARK: - Action button

/// A round glass button with a wash of its own color behind its glyph and its name below. When
/// it is on, the wash fills in with a little bloom.
struct InkActionButton: View {
    let glyph: Glyph
    let title: LocalizedStringKey
    let paint: InkPaint
    var variant = 0
    var isOn = false
    var isEnabled = true
    let perform: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: perform) {
            VStack(spacing: Theme.Space.xs + Theme.Space.xxs) {
                ZStack {
                    InkPatch(paint: paint, variant: variant, pooled: isOn, strength: isOn ? 1 : 0.6)
                        .frame(width: isOn ? 44 : 36, height: isOn ? 42 : 34)
                        .offset(x: isOn ? 0 : 1, y: isOn ? 0 : 1)
                    GlyphIcon(glyph, size: Theme.Icon.m)
                        .foregroundStyle(Theme.ink)
                        .scaleEffect(isOn && !reduceMotion ? 1.06 : 1)
                }
                .frame(width: 52, height: 52)
                .contentShape(.circle)
                .glassEffect(.regular.interactive(), in: .circle)
                .animation(reduceMotion ? nil : Theme.Motion.lively, value: isOn)
                Text(title)
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
                    .contentTransition(.opacity)
            }
            .frame(minWidth: 64)
        }
        .buttonStyle(.pressable)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
        .jfFeedback(.jfSelect, trigger: isOn)
    }
}

// MARK: - Allowance stroke

/// What is left of today's allowance as one brush stroke over a faint pencil line: the stroke
/// reaches as far as what is left. It paints itself in from the left when it first shows.
struct InkAllowanceStroke: View {
    /// What is left, 0...1.
    let remaining: Double
    /// Nearly used up: the stroke takes a deeper tone.
    var isLow = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var painted: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.line)
                    .frame(height: 1.5)
                    .padding(.horizontal, 2)
                if remaining > 0 {
                    InkStroke()
                        .fill((isLow ? InkPaint.peach.rim : InkPaint.peach.fill).opacity(0.92))
                        .overlay { InkStroke().stroke(InkPaint.peach.rim.opacity(0.5), lineWidth: 1) }
                        // Never thinner than a dab, so a little left still shows.
                        .frame(width: strokeWidth(in: width))
                        .mask(alignment: .leading) {
                            Rectangle().frame(width: strokeWidth(in: width) * painted)
                        }
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 18)
        .animation(reduceMotion ? nil : Theme.Motion.gentle, value: remaining)
        .onAppear {
            // The brush crosses the stroke once, after the sheet settles.
            if reduceMotion {
                painted = 1
            } else {
                withAnimation(Theme.Motion.ink.delay(0.25)) { painted = 1 }
            }
        }
        .accessibilityHidden(true)
    }

    private func strokeWidth(in width: CGFloat) -> CGFloat {
        min(width, max(14, width * remaining))
    }
}
