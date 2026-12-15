import SwiftUI
import JotfolkDesign

// The watercolor touch of the bars at the top of screens and of the bell's sheet
// (`NotificationsView`), in the same paints as the tab bar, Jot's Details and Account's
// screens (`InkPaint`, `AccountInk`, `InkBlob`):
//
// - The bell swings from its top when tapped. When something new comes in, a drop of peach
//   falls beside it, squashes and settles, in place of the red dot. No number: VoiceOver still
//   hears how many.
// - The + turns a quarter with a little bounce and leaves a patch of paint that opens and dries.
// - In the sheet, each line wears its icon on a patch of paint; what is still unread blooms in
//   and its icon is drawn stroke by stroke.
//
// Drawn with SwiftUI shapes, so they work on iPhone, iPad and Mac and follow light and dark
// mode. With Reduce Motion everything is simply there, at rest.

// MARK: - The bell

/// The bell at the top of Home. Opens the sheet through `action`; `hasNews` lays the drop.
struct InkBellButton: View {
    let hasNews: Bool
    let action: () -> Void

    @State private var rings = 0
    @State private var drops = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            if !reduceMotion { rings += 1 }
            action()
        } label: {
            GlyphIcon(.bellClassic, size: Theme.Icon.l, weight: GlyphStroke.bar)
                // Lines in ink on a patch of Home's honey, like the open tab's icon, instead of
                // the bar's blue tint.
                .foregroundStyle(Theme.ink)
                .background { BellPaint().allowsHitTesting(false) }
                // The bell hangs from its loop, so it swings from there.
                .keyframeAnimator(initialValue: 0.0, trigger: rings) { bell, angle in
                    bell.rotationEffect(.degrees(angle), anchor: UnitPoint(x: 0.5, y: 3.0 / 24))
                } keyframes: { _ in
                    KeyframeTrack {
                        CubicKeyframe(-16, duration: 0.09)
                        CubicKeyframe(12, duration: 0.12)
                        CubicKeyframe(-7, duration: 0.12)
                        CubicKeyframe(3, duration: 0.11)
                        SpringKeyframe(0, duration: 0.2)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if hasNews {
                        NewsDrop(trigger: drops)
                            .offset(x: 3, y: -2)
                            .transition(.scale(scale: 0.2).combined(with: .opacity))
                    }
                }
                .animation(Theme.Motion.quick, value: hasNews)
        }
        .onAppear {
            // Home opening with something already new: the drop falls once.
            if hasNews, drops == 0, !reduceMotion { drops = 1 }
        }
        .onChange(of: hasNews) { was, now in
            // Something just came in: the drop falls and the bell gives one small ring.
            guard now, !was, !reduceMotion else { return }
            drops += 1
            rings += 1
        }
    }
}

/// The patch of honey under the bell, as the tab bar paints its open icon: uneven paint a
/// little off the lines, a rim where it dried and a darker pool off center.
private struct BellPaint: View {
    var body: some View {
        let paint = InkPaint.honey
        ZStack {
            InkBlob(variant: 1)
                .fill(paint.fill.opacity(0.92))
            InkBlob(variant: 1)
                .stroke(paint.rim.opacity(0.55), lineWidth: 0.9)
            InkBlob(variant: 2)
                .fill(paint.rim.opacity(0.18))
                .frame(width: Theme.Icon.l * 0.34, height: Theme.Icon.l * 0.3)
                .offset(x: -Theme.Icon.l * 0.06, y: -Theme.Icon.l * 0.05)
        }
        // The bell's body sits a little low in its square, so the paint does too.
        .frame(width: Theme.Icon.l * 0.66, height: Theme.Icon.l * 0.6)
        .offset(x: Theme.Icon.l * 0.02, y: Theme.Icon.l * 0.06)
        .accessibilityHidden(true)
    }
}

/// The drop beside the bell: a small patch of peach with its dried rim. Each time `trigger`
/// changes it falls from above, squashes flat as it lands and settles.
private struct NewsDrop: View {
    let trigger: Int

    private struct Fall {
        var y: CGFloat = 0
        var scaleX: CGFloat = 1
        var scaleY: CGFloat = 1
        var opacity: Double = 1
    }

    var body: some View {
        ZStack {
            InkBlob(variant: 0)
                .fill(InkPaint.peach.fill)
            InkBlob(variant: 0)
                .stroke(InkPaint.peach.rim, lineWidth: 1)
        }
        .frame(width: 9, height: 9)
        .keyframeAnimator(initialValue: Fall(), trigger: trigger) { drop, fall in
            drop
                .scaleEffect(x: fall.scaleX, y: fall.scaleY, anchor: .bottom)
                .offset(y: fall.y)
                .opacity(fall.opacity)
        } keyframes: { _ in
            KeyframeTrack(\.y) {
                CubicKeyframe(-10, duration: 0.001)
                CubicKeyframe(0, duration: 0.22)
            }
            KeyframeTrack(\.scaleX) {
                CubicKeyframe(0.5, duration: 0.001)
                CubicKeyframe(0.6, duration: 0.2)
                CubicKeyframe(1.35, duration: 0.09)
                CubicKeyframe(0.9, duration: 0.11)
                SpringKeyframe(1, duration: 0.2)
            }
            KeyframeTrack(\.scaleY) {
                CubicKeyframe(1.35, duration: 0.001)
                CubicKeyframe(1.25, duration: 0.2)
                CubicKeyframe(0.7, duration: 0.09)
                CubicKeyframe(1.1, duration: 0.11)
                SpringKeyframe(1, duration: 0.2)
            }
            KeyframeTrack(\.opacity) {
                LinearKeyframe(0, duration: 0.001)
                LinearKeyframe(1, duration: 0.12)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - The +

/// Every + that makes something new looks the same: ink lines on a patch of sky wide enough to
/// sit behind the whole +, so it reads as one painted button and not as a second icon.
struct InkPlusMark: View {
    var size: CGFloat = Theme.Icon.l
    var weight: CGFloat = GlyphStroke.bar

    var body: some View {
        GlyphIcon(.plus, size: size, weight: weight)
            .foregroundStyle(Theme.ink)
            .background {
                ZStack {
                    InkBlob(variant: 0).fill(InkPaint.sky.fill.opacity(0.92))
                    InkBlob(variant: 0).stroke(InkPaint.sky.rim.opacity(0.5), lineWidth: 0.9)
                }
                .frame(width: size * 1.05, height: size)
                .allowsHitTesting(false)
            }
    }
}

/// The + of a top bar: the painted + (`InkPlusMark`), a quarter turn with a bounce, and a wash
/// of the same sky that opens behind it and dries away.
struct InkPlusButton: View {
    let title: LocalizedStringKey
    var paint: InkPaint = .sky
    let action: () -> Void

    @State private var taps = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Turn {
        var angle: Double = 0
        var dab: CGFloat = 0.3
        var wet: Double = 0
    }

    var body: some View {
        Button {
            if !reduceMotion { taps += 1 }
            action()
        } label: {
            // Only the + in the bar: given a drawn icon in a label, the bar shows the words
            // instead. VoiceOver and the pointer's tip still say what it does.
            mark
        }
        .accessibilityLabel(Text(title))
        .help(Text(title))
    }

    private var mark: some View {
        InkPlusMark()
            .keyframeAnimator(initialValue: Turn(), trigger: taps) { plus, turn in
                plus
                    .rotationEffect(.degrees(turn.angle))
                    .background {
                        InkBlob(variant: 2)
                            .fill(paint.fill)
                            .overlay { InkBlob(variant: 2).stroke(paint.rim.opacity(0.5), lineWidth: 1) }
                            .frame(width: 30, height: 30)
                            .scaleEffect(turn.dab)
                            .opacity(turn.wet)
                            .allowsHitTesting(false)
                    }
            } keyframes: { _ in
                // A + looks the same a quarter turn on, so it can end there.
                KeyframeTrack(\.angle) {
                    CubicKeyframe(100, duration: 0.27)
                    SpringKeyframe(90, duration: 0.2)
                }
                KeyframeTrack(\.dab) {
                    CubicKeyframe(1.15, duration: 0.2)
                    CubicKeyframe(1.25, duration: 0.4)
                }
                KeyframeTrack(\.wet) {
                    CubicKeyframe(0.9, duration: 0.2)
                    CubicKeyframe(0, duration: 0.4)
                }
            }
    }
}

// MARK: - The sheet's paints

extension AccountInk {
    /// A deep shade of the paint, for an icon drawn on a patch of it.
    var noticeDeep: Color {
        switch self {
        case .honey: Color.dynamic(light: 0x6B4B12, dark: 0xFBEBC8)
        case .sage: Color.dynamic(light: 0x2F5E33, dark: 0xE8F5E4)
        case .sky: Color.dynamic(light: 0x1F3F7A, dark: 0xE3ECFC)
        case .peach: Color.dynamic(light: 0x7A3F14, dark: 0xFBE3CF)
        case .rose: Color.dynamic(light: 0x7A2E3B, dark: 0xFBE0E5)
        case .lavender: Color.dynamic(light: 0x3E2F7A, dark: 0xECE7FC)
        case .mist: Color.dynamic(light: 0x4A463E, dark: 0xF0EDE6)
        }
    }
}

enum NoticeMetrics {
    static let badge: CGFloat = 36
    static let horizontal: CGFloat = Theme.Space.m + Theme.Space.xxs
    /// Where a line's words start: past the padding, the badge and the space after it.
    static var textInset: CGFloat { horizontal + badge + Theme.Space.m }
}

// MARK: - Badge

/// A line's icon on a patch of paint. Unread lines bloom in past their size and settle, and
/// their icon is drawn stroke by stroke; lines already read wear a paler wash.
struct NoticeBadge: View {
    let ink: AccountInk
    let glyph: Glyph
    var variant = 0
    var isQuiet = false

    @State private var bloom: CGFloat
    @State private var drawsIcon: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ ink: AccountInk, glyph: Glyph, variant: Int = 0, isQuiet: Bool = false, isFresh: Bool = false) {
        self.ink = ink
        self.glyph = glyph
        self.variant = variant
        self.isQuiet = isQuiet
        _bloom = State(initialValue: isFresh ? 0 : 1)
        _drawsIcon = State(initialValue: isFresh)
    }

    var body: some View {
        let strength = isQuiet ? 0.45 : 1
        ZStack {
            InkBlob(variant: variant)
                .fill(ink.paint.opacity(0.92 * strength))
            InkBlob(variant: variant)
                .stroke(ink.rim.opacity(0.5 * strength), lineWidth: 1.1)
            NoticePool()
                .fill(ink.rim.opacity(0.18 * strength))
            Group {
                if drawsIcon, !reduceMotion {
                    InkGlyph(glyph, size: NoticeMetrics.badge * 0.48, weight: 1.8, delay: 0.16)
                } else {
                    GlyphIcon(glyph, size: NoticeMetrics.badge * 0.48, weight: 1.8)
                }
            }
            .foregroundStyle(ink.noticeDeep)
        }
        .frame(width: NoticeMetrics.badge, height: NoticeMetrics.badge)
        .scaleEffect(0.35 + 0.65 * bloom)
        .opacity(Double(min(1, bloom * 1.6)))
        .onAppear {
            guard bloom < 1 else { return }
            if reduceMotion {
                bloom = 1
            } else {
                withAnimation(Theme.Motion.lively.delay(0.08)) { bloom = 1 }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The darker pool off center that makes the paint uneven.
private struct NoticePool: Shape {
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

// MARK: - Group

/// Lines under a small label, on one paper card, with a hairline between them that starts
/// where the words do.
struct NoticeGroup<Content: View>: View {
    private let title: LocalizedStringKey?
    private let content: Content

    init(_ title: LocalizedStringKey? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if let title {
                SectionLabel(title)
                    .padding(.leading, Theme.Space.xs)
            }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        row
                        if row.id != rows.last?.id {
                            Rectangle()
                                .fill(Theme.line)
                                .frame(height: 0.5)
                                .padding(.leading, NoticeMetrics.textInset)
                        }
                    }
                }
            }
            .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        }
    }
}

// MARK: - Line

/// One line of the bell's sheet: the badge, what happened, a quieter line under it, and when
/// at the end. Unread lines are set a little firmer and keep a small drop of peach under the
/// time.
struct NoticeRow: View {
    let badge: NoticeBadge
    let title: String
    var subtitle: String?
    var when: String?
    var whenColor: Color = Theme.graphite
    var time: String?
    var isUnread = false

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            badge
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(isUnread ? Font.jfBody.weight(.semibold) : Font.jfBody)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let subtitle, !subtitle.isEmpty {
                    Text(verbatim: subtitle)
                        .font(.footnote)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: Theme.Space.s)
            VStack(alignment: .trailing, spacing: Theme.Space.xs) {
                if let when {
                    Text(verbatim: when)
                        .font(.caption)
                        .foregroundStyle(whenColor)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                if let time {
                    Text(verbatim: time)
                        .font(.caption)
                        .foregroundStyle(Theme.graphite)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                if isUnread {
                    InkBlob(variant: 1)
                        .fill(InkPaint.peach.fill)
                        .overlay { InkBlob(variant: 1).stroke(InkPaint.peach.rim, lineWidth: 1) }
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                }
            }
            .fixedSize()
        }
        .padding(.horizontal, NoticeMetrics.horizontal)
        .padding(.vertical, Theme.Space.row)
        .frame(minHeight: 60)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Turn on notifications

/// Shown while notifications are off: the bell on its patch and one line that opens Settings.
struct NoticePermissionCard: View {
    var body: some View {
        HStack(spacing: Theme.Space.m) {
            NoticeBadge(.peach, glyph: .bellClassic, variant: 2)
            Text("Turn on notifications to get reminders on time")
                .font(.jfBody)
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s)
            GlyphIcon(.chevronRight, size: Theme.Icon.s)
                .foregroundStyle(Theme.graphite.opacity(0.6))
        }
        .padding(.horizontal, NoticeMetrics.horizontal)
        .padding(.vertical, Theme.Space.m)
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        .contentShape(.rect)
    }
}

// MARK: - Nothing new

/// Nothing new: the bell colored in with a drop of honey, a title and one line.
struct NoticeEmptyState: View {
    var body: some View {
        VStack(spacing: Theme.Space.m) {
            InkMark(.honey, glyph: .bellClassic, size: 56)
                .padding(.bottom, Theme.Space.s)
            Text("No New Notifications")
                .font(.jfHeading3)
                .foregroundStyle(Theme.ink)
            Text("Reminders, to-dos that are due and new templates will show up here.")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)
        }
        .padding(.horizontal, Theme.Space.xxl)
        .padding(.bottom, Theme.Space.xxxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}
