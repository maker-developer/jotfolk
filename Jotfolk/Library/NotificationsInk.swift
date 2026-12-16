import SwiftUI
import JotfolkDesign

// The bell at the top of Home and the pieces of its sheet (`NotificationsView`), in the quiet
// style of Pages, Today and Account:
//
// - The bell is Apple's own, with its badge when something is new; it wiggles when tapped or
//   when something comes in. No number: VoiceOver still hears how many.
// - In the sheet, lines sit straight on the white page under plain gray headings. What someone
//   did shows who did it (their initials, with a small symbol for what), and blooms in while
//   unread; a reminder shows its bell or alarm on paper. Tasks can be checked off right there.
// - With nothing new, a sleeping bell in ink and watercolor.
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
            // Apple's own bell at the bar's size; with something new, the bell with its badge.
            // It gives a small wiggle when tapped or when something comes in.
            Image(systemName: hasNews ? "bell.badge" : "bell")
                .symbolEffect(.wiggle, value: rings)
                .contentTransition(.symbolEffect(.replace))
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

    // Apple's own plus, at the bar's size.
    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
        }
        .accessibilityLabel(Text(title))
        .help(Text(title))
    }
}

// MARK: - The sheet's lines

enum NoticeMetrics {
    /// The icon's column, as wide as the checkboxes and icons of Today and Account, so every
    /// line's words start on the same edge.
    static let icon: CGFloat = 30
}

/// What a line wears on its left: an outline Apple symbol on paper, or the initials of the
/// person who did something with a small symbol for what they did.
enum NoticeMark {
    case symbol(String)
    case person(name: String, symbol: String)
}

/// A line's icon. Unread lines bloom in past their size and settle, and their symbol draws in.
struct NoticeIcon: View {
    let mark: NoticeMark
    var isFresh = false

    @State private var bloom: CGFloat
    @State private var drawn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ mark: NoticeMark, isFresh: Bool = false) {
        self.mark = mark
        self.isFresh = isFresh
        _bloom = State(initialValue: isFresh ? 0 : 1)
        _drawn = State(initialValue: !isFresh)
    }

    var body: some View {
        Group {
            switch mark {
            case .symbol(let name):
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Theme.paper)
                    .overlay {
                        Image(systemName: name)
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.ink2)
                            .symbolEffect(.drawOn, isActive: !drawn)
                    }
            case .person(let name, let symbol):
                AccountAvatar(name: name, size: NoticeMetrics.icon)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: symbol)
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(Theme.ink2)
                            .symbolEffect(.drawOn, isActive: !drawn)
                            .frame(width: 15, height: 15)
                            .background(Theme.paper, in: .circle)
                            .overlay { Circle().strokeBorder(Theme.page, lineWidth: 1.5) }
                            .offset(x: 4, y: 3)
                    }
            }
        }
        .frame(width: NoticeMetrics.icon, height: NoticeMetrics.icon)
        .scaleEffect(0.5 + 0.5 * bloom)
        .opacity(Double(min(1, bloom * 1.6)))
        .onAppear {
            guard bloom < 1 else { return }
            if reduceMotion {
                bloom = 1
                drawn = true
            } else {
                withAnimation(Theme.Motion.lively.delay(0.08)) { bloom = 1 }
                withAnimation(.easeOut(duration: 0.5).delay(0.2)) { drawn = true }
            }
        }
        .accessibilityHidden(true)
    }
}

/// One line of the bell's sheet: the icon, what happened, a quieter line under it, and when at
/// the end. Unread lines are set a little firmer and keep a small dot of the accent.
struct NoticeRow: View {
    let icon: NoticeIcon
    let title: String
    var subtitle: String?
    var when: String?
    var whenColor: Color = Theme.graphite
    var time: String?
    var isUnread = false

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            icon
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(verbatim: title)
                    .font(isUnread ? Font.jfBody.weight(.semibold) : Font.jfBody)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let subtitle, !subtitle.isEmpty {
                    Text(verbatim: subtitle)
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: Theme.Space.s)
            VStack(alignment: .trailing, spacing: Theme.Space.xs) {
                if let when {
                    Text(verbatim: when)
                        .font(.jfLabel)
                        .foregroundStyle(whenColor)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                if let time {
                    Text(verbatim: time)
                        .font(.jfLabel)
                        .foregroundStyle(Theme.accent)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                if isUnread {
                    Circle()
                        .fill(Theme.accent)
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                }
            }
            .fixedSize()
        }
        .padding(.vertical, Theme.Space.s)
        .frame(minHeight: 52)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Turn on notifications

/// Shown while notifications are off: a quiet line with the bell crossed out and a way to Settings.
struct NoticePermissionRow: View {
    var body: some View {
        HStack(spacing: Theme.Space.m) {
            NoticeIcon(.symbol("bell.slash"))
            Text("Turn on notifications to get reminders on time")
                .font(.jfBody)
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s)
            Text("Turn On")
                .font(.jfBody.weight(.semibold))
                .foregroundStyle(Theme.accent)
        }
        .padding(.vertical, Theme.Space.s)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Nothing new

/// Nothing new: a bell asleep on the ground, in ink and watercolor, a title and one line.
struct NoticeEmptyState: View {
    var body: some View {
        VStack(spacing: Theme.Space.s) {
            InkSceneView(scene: .sleepingBell, width: 230)
                .padding(.bottom, Theme.Space.xs)
            Text("You're all caught up")
                .font(.jfHeading3)
                .foregroundStyle(Theme.ink)
            Text("Reminders, to-dos that are due and what people do in shared pages will show up here.")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 290)
        }
        .padding(.horizontal, Theme.Space.xl)
        .padding(.bottom, Theme.Space.xxxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .jfArrival(0)
        .accessibilityElement(children: .combine)
    }
}

extension InkScene {
    /// A bell tipped over and asleep, its "z z z" rising, on the ground with a few specks.
    static let sleepingBell: InkScene = {
        let tilt = inkTurn(-10, about: CGPoint(x: 150, y: 128))
        var bell = Path()
        // The knob on top.
        bell.addEllipse(in: CGRect(x: 144, y: 46, width: 12, height: 12))
        // The body, flaring at its mouth.
        bell.move(to: CGPoint(x: 150, y: 60))
        bell.addCurve(to: CGPoint(x: 186, y: 104), control1: CGPoint(x: 172, y: 60), control2: CGPoint(x: 186, y: 80))
        bell.addLine(to: CGPoint(x: 188, y: 140))
        bell.addCurve(to: CGPoint(x: 204, y: 162), control1: CGPoint(x: 189, y: 152), control2: CGPoint(x: 196, y: 158))
        bell.addLine(to: CGPoint(x: 96, y: 162))
        bell.addCurve(to: CGPoint(x: 112, y: 140), control1: CGPoint(x: 104, y: 158), control2: CGPoint(x: 111, y: 152))
        bell.addLine(to: CGPoint(x: 114, y: 104))
        bell.addCurve(to: CGPoint(x: 150, y: 60), control1: CGPoint(x: 114, y: 80), control2: CGPoint(x: 128, y: 60))
        bell.closeSubpath()
        // The clapper under its mouth, and a line of shine on the side.
        bell.move(to: CGPoint(x: 140, y: 163))
        bell.addCurve(to: CGPoint(x: 160, y: 163), control1: CGPoint(x: 140, y: 177), control2: CGPoint(x: 160, y: 177))
        bell.move(to: CGPoint(x: 126, y: 92))
        bell.addCurve(to: CGPoint(x: 124, y: 120), control1: CGPoint(x: 123, y: 100), control2: CGPoint(x: 123, y: 110))

        var path = Path()
        // The ground.
        path.move(to: CGPoint(x: 44, y: 196))
        path.addCurve(to: CGPoint(x: 282, y: 195), control1: CGPoint(x: 120, y: 194), control2: CGPoint(x: 210, y: 197))
        // Three z's, rising and shrinking.
        for (x, y, size) in [(206.0, 92.0, 16.0), (230.0, 64.0, 12.0), (250.0, 42.0, 9.0)] {
            path.move(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x + size, y: y))
            path.addLine(to: CGPoint(x: x, y: y + size))
            path.addLine(to: CGPoint(x: x + size, y: y + size))
        }
        // Specks.
        path.move(to: CGPoint(x: 72, y: 82))
        path.addLine(to: CGPoint(x: 72, y: 94))
        path.move(to: CGPoint(x: 66, y: 88))
        path.addLine(to: CGPoint(x: 78, y: 88))
        path.addEllipse(in: CGRect(x: 80.5, y: 140.5, width: 7, height: 7))
        path.addPath(bell.applying(tilt))

        let wobble: [CGFloat] = [0.06, -0.07, 0.08, -0.04, 0.05, 0.09, -0.06, 0.03, -0.08, 0.04]
        let calm: [CGFloat] = [-0.05, 0.05, -0.03, 0.07, -0.06, 0.03, 0.08, -0.04, 0.02, -0.07]
        return InkScene(
            grid: CGSize(width: 320, height: 240),
            patches: [
                Patch(paint: .honey,
                      base: inkBlob(CGPoint(x: 148, y: 120), 44, 38, wobble),
                      inner: inkBlob(CGPoint(x: 144, y: 116), 24, 20, calm)),
                Patch(paint: .sky,
                      base: inkBlob(CGPoint(x: 230, y: 70), 26, 22, calm),
                      inner: inkBlob(CGPoint(x: 232, y: 68), 13, 11, wobble)),
                Patch(paint: .peach,
                      base: inkBlob(CGPoint(x: 80, y: 140), 13, 12, wobble),
                      inner: inkBlob(CGPoint(x: 80, y: 140), 6, 6, calm)),
            ],
            lines: path
        )
    }()
}
