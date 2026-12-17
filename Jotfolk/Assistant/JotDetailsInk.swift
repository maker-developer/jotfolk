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

// MARK: - The bulb's portrait

/// The assistant's mark at the top of the details: the lit bulb in its watercolors, which
/// draws itself as the sheet opens, in a faint halo of the same colors that blooms behind it.
/// While an answer is being written its rays pulse and the halo glows a little more. A tap
/// draws it again with a small hop. With Reduce Motion it simply rests.
struct BulbPortrait: View {
    var size: CGFloat = 60
    var isThinking = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isBloomed = false
    @State private var isDrawn = false
    @State private var hops = 0

    var body: some View {
        Button(action: play) {
            ZStack {
                Circle()
                    .fill(AngularGradient(colors: AssistantRing.paintColors, center: .center))
                    .frame(width: size * 1.3, height: size * 1.3)
                    .blur(radius: size * 0.32)
                    .opacity(isBloomed ? (isThinking ? 0.36 : 0.24) : 0)
                    .scaleEffect(isBloomed ? 1 : 0.6)
                    .animation(Theme.Motion.gentle, value: isThinking)
                Image(systemName: AssistantMark.litSymbol)
                    .font(.system(size: size * 0.8, weight: .light))
                    .foregroundStyle(AssistantMark.paint)
                    .symbolEffect(.drawOn, isActive: !isDrawn && !reduceMotion)
                    .symbolEffect(.variableColor.iterative.reversing, options: .repeat(.continuous), isActive: isThinking && !reduceMotion)
                    .symbolEffect(.bounce.up, value: hops)
            }
            .frame(width: size * 2, height: size * 1.7)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // Only a flourish: the sheet's title and buttons say everything.
        .accessibilityHidden(true)
        .task { await arrive() }
    }

    private func arrive() async {
        guard !reduceMotion else {
            isBloomed = true
            isDrawn = true
            return
        }
        withAnimation(.easeOut(duration: 1.1).delay(0.15)) { isBloomed = true }
        try? await Task.sleep(for: .seconds(0.15))
        withAnimation(.easeInOut(duration: 0.9)) { isDrawn = true }
    }

    private func play() {
        guard !reduceMotion, !isThinking else { return }
        hops += 1
    }
}

// MARK: - Allowance stroke

/// What is left of today's allowance as a fine line in the ring's colors over a faint track:
/// it reaches as far as what is left, and draws itself in from the left when it first shows.
struct InkAllowanceStroke: View {
    /// What is left, 0...1.
    let remaining: Double
    /// Nearly used up: the line takes the overdue tone.
    var isLow = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var painted: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.line)
                    .frame(height: 3)
                if remaining > 0 {
                    Capsule()
                        .fill(isLow
                              ? AnyShapeStyle(Theme.overdue)
                              : AnyShapeStyle(LinearGradient(colors: AssistantRing.paintColors, startPoint: .leading, endPoint: .trailing)))
                        // The colors run along the whole track, so a short line shows where it is.
                        .frame(width: width, height: 3)
                        .mask(alignment: .leading) {
                            Capsule().frame(width: strokeWidth(in: width) * painted, height: 3)
                        }
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 12)
        .animation(reduceMotion ? nil : Theme.Motion.gentle, value: remaining)
        .onAppear {
            // The line crosses once, after the sheet settles.
            if reduceMotion {
                painted = 1
            } else {
                withAnimation(Theme.Motion.ink.delay(0.25)) { painted = 1 }
            }
        }
        .accessibilityHidden(true)
    }

    private func strokeWidth(in width: CGFloat) -> CGFloat {
        min(width, max(6, width * remaining))
    }
}
