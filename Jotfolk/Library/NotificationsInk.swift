import SwiftUI
import JotfolkDesign

// The bell at the top of Home and the pieces of its sheet (`NotificationsView`), in the quiet
// style of Pages, Today and Account:
//
// - The bell is Apple's own, with its badge only when something came in since it was last opened,
//   or someone waits for an answer; it wiggles when tapped or when something comes in. No number.
// - In the sheet, lines sit straight on the white page. What someone did shows who did it (their
//   initials, with a small symbol for what; an agent, its cursor) and blooms in while new. Tasks
//   can be checked off right there.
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
        .accessibilityLabel(Text("Notifications"))
        .accessibilityValue(hasNews ? Text("New") : Text(verbatim: ""))
        .onChange(of: hasNews) { was, now in
            // Something just came in: one small ring.
            guard now, !was, !reduceMotion else { return }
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
    static let check: CGFloat = 4
    /// The icon's column. With `check` before it, a task's checkbox sits under it and its words
    /// start on the same edge.
    static let icon: CGFloat = 34
}

/// Who did something: their initials, with a small symbol for what they did. While it's new it
/// blooms in past its size and settles.
struct NoticePerson: View {
    let name: String
    let symbol: String
    var isFresh = false

    var body: some View {
        AccountAvatar(name: name, size: NoticeMetrics.icon)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: symbol)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.ink2)
                    .frame(width: 17, height: 17)
                    .background(Theme.paper, in: .circle)
                    .overlay { Circle().strokeBorder(Theme.page, lineWidth: 1.5) }
                    .offset(x: 5, y: 4)
            }
            .modifier(Bloom(isFresh: isFresh))
            .accessibilityHidden(true)
    }
}

/// Something nobody did: its symbol, in ink on paper.
struct NoticeSymbol: View {
    let name: String
    var isFresh = false

    var body: some View {
        Image(systemName: name)
            .font(.system(size: 15))
            .foregroundStyle(Theme.ink2)
            .frame(width: NoticeMetrics.icon, height: NoticeMetrics.icon)
            .background(Theme.paper, in: .circle)
            .modifier(Bloom(isFresh: isFresh))
            .accessibilityHidden(true)
    }
}

private struct Bloom: ViewModifier {
    let isFresh: Bool
    @State private var bloom: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(isFresh: Bool) {
        self.isFresh = isFresh
        _bloom = State(initialValue: isFresh ? 0 : 1)
    }

    func body(content: Content) -> some View {
        content
            .scaleEffect(0.5 + 0.5 * bloom)
            .opacity(Double(min(1, bloom * 1.6)))
            .onAppear {
                guard bloom < 1 else { return }
                if reduceMotion { bloom = 1 } else { withAnimation(Theme.Motion.lively.delay(0.08)) { bloom = 1 } }
            }
    }
}

/// One line of the bell's sheet: the icon, what happened, a quieter line under it, and when at
/// the end. What's new is set a little firmer, with a small dot of the accent.
struct NoticeRow<Icon: View>: View {
    let title: String
    var subtitle: String?
    var when: String?
    var isUnread = false
    @ViewBuilder let icon: Icon

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            icon.frame(width: NoticeMetrics.icon, height: NoticeMetrics.icon)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(verbatim: title)
                    .font(isUnread ? Font.jfBody.weight(.semibold) : Font.jfBody)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                if let subtitle, !subtitle.isEmpty {
                    Text(verbatim: subtitle)
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(2)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: Theme.Space.s)
            VStack(alignment: .trailing, spacing: Theme.Space.xs + Theme.Space.xxs) {
                if let when {
                    Text(verbatim: when)
                        .font(.footnote)
                        .foregroundStyle(Theme.graphite)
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
        .padding(.vertical, Theme.Space.row)
        .frame(minHeight: 60)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isUnread ? Text("New") : Text(verbatim: ""))
    }
}

// MARK: - Turn on notifications

/// Shown only while iOS keeps the app quiet: one line, and the way to change it.
struct NoticePermissionRow: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.m) {
                Image(systemName: "bell.slash")
                    .font(.system(size: 17))
                    .foregroundStyle(Theme.graphite)
                Text("Reminders can't reach you")
                    .font(.jfBody)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: Theme.Space.s)
                Text("Turn On")
                    .font(.jfBody.weight(.semibold))
                    .foregroundStyle(Theme.accent)
            }
            .padding(.horizontal, Theme.Space.l)
            .frame(minHeight: 52)
            .background(Theme.paper, in: .capsule)
            .contentShape(.capsule)
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.pressableRow)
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
            Text("What your agents bring, your reminders and what people do in shared pages will show up here.")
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
