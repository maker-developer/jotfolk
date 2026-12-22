import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The calendar's own pictures, in the same gouache as the folders: a tear-off calendar that
// loses a sheet with each day, the painted top with the season falling on it, and the year in
// drops of paint.

extension DueDay {
    /// Each month has its jar.
    var monthPaint: Gouache {
        [.sky, .plum, .mint, .leaf, .rose, .honey, .coral, .sea, .cocoa, .brick, .slate, .night][(month - 1) % 12]
    }

    /// The same, thin: the darkest ones only leave gray.
    var monthWash: Gouache { [.night, .slate].contains(monthPaint) ? .sky : monthPaint }
}

extension Color {
    /// Today, wherever it's written: a brick red, quiet on paper and on night.
    static let today = Color.dynamic(light: 0xB9483F, dark: 0xE58A7C)
}

// MARK: - The tear-off calendar

struct TearOff: View {
    let day: DueDay
    var width: CGFloat = 96
    /// The paint of what's behind it, so its band stands out.
    var behind: Gouache?
    var isForward = true
    /// All that was due that day is done.
    var isDone = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let ratio: CGFloat = 1.06

    var body: some View {
        ZStack {
            Canvas { context, _ in Self.pad(&context, unit: width / 100) }
            sheet
                .id(day)
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: isForward ? .identity : .modifier(active: Torn(amount: 1), identity: Torn(amount: 0)),
                    removal: isForward ? .modifier(active: Torn(amount: 1), identity: Torn(amount: 0)) : .opacity
                ))
                // The one that falls goes over the one it uncovers.
                .zIndex(1 + (isForward ? -1 : 1) * Double(day.year * 400 + day.month * 32 + day.day) / 2_000_000)
            Canvas { context, _ in band(&context, unit: width / 100) }.zIndex(3).allowsHitTesting(false)
        }
        .frame(width: width, height: width * Self.ratio)
        .accessibilityElement()
        .accessibilityLabel(Text(day.date(), format: .dateTime.weekday(.wide).day().month(.wide)))
    }

    private static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    private static let paper = HandCut.tile(p(9, 14), p(91, 14.6), p(90, 95), p(9.6, 94.4), radius: 6, bow: 0.5)
    private static let strip = HandCut.tile(p(5, 9), p(95, 8.4), p(94.4, 34), p(5.6, 33), radius: 8, bow: 0.6)
    private static let cream = Color(red: 1, green: 0.98, blue: 0.937)
    private static let ink = Color(red: 0.13, green: 0.14, blue: 0.2)

    private static func pad(_ context: inout GraphicsContext, unit: CGFloat) {
        context.scaleBy(x: unit, y: unit)
        var ground = context
        ground.addFilter(.blur(radius: 3))
        ground.fill(Path(ellipseIn: CGRect(x: 10, y: 92, width: 82, height: 11)), with: .color(.black.opacity(0.28)))
        // The sheets to come.
        for (index, shade) in [0.74, 0.82, 0.9].enumerated() {
            var under = context
            under.translateBy(x: CGFloat(2 - index) * 0.7, y: CGFloat(3 - index) * 2)
            under.fill(paper, with: .color(Color(red: shade, green: shade * 0.965, blue: shade * 0.89)))
        }
    }

    private var sheet: some View {
        Canvas { context, _ in
            context.scaleBy(x: width / 100, y: width / 100)
            context.fill(Self.paper, with: .color(Self.cream))
            context.draw(Text(verbatim: "\(day.day)").font(.system(size: 45, weight: .bold, design: .rounded)).foregroundStyle(Self.ink), at: Self.p(50, 60), anchor: .center)
            context.draw(Text(verbatim: day.date().formatted(.dateTime.month(.wide)).localizedCapitalized).font(.system(size: 9.4, weight: .semibold)).foregroundStyle(Self.ink.opacity(0.62)), at: Self.p(50, 86), anchor: .center)
            if isDone {
                context.translateBy(x: 70, y: 66)
                context.rotate(by: .degrees(-8))
                context.fill(InkBlob(variant: 1).path(in: CGRect(x: 0, y: 0, width: 23, height: 23)), with: .color(Gouache.leaf.paint))
                SignPainter.draw(Glyph.check.rawValue, in: &context, center: Self.p(11.5, 11.5), side: 14, weight: 2.6)
            }
        }
        .frame(width: width, height: width * Self.ratio)
    }

    private func band(_ context: inout GraphicsContext, unit: CGFloat) {
        let paint: Gouache = switch behind { case .coral, .rose, .brick, .honey: .night; default: .coral }
        context.scaleBy(x: unit, y: unit)
        HandCut.coat(&context, body: Self.strip, paint: paint.paint, under: paint.under, isSmall: width < 40, streaks: [], lift: 2)
        context.draw(Text(verbatim: day.date().formatted(.dateTime.weekday(.abbreviated)).replacingOccurrences(of: ".", with: "").uppercased()).font(.system(size: 11.5, weight: .bold)).foregroundStyle(PageFormat.cream), at: Self.p(50, 21), anchor: .center)
        // The two rings it hangs from.
        for x in [22.0, 78.0] {
            context.fill(Path(ellipseIn: CGRect(x: x - 3.6, y: 14.5, width: 7.2, height: 7.2)), with: .color(paint.under))
            context.fill(Path(roundedRect: CGRect(x: x - 1.9, y: 2.5, width: 3.8, height: 16), cornerRadius: 1.9), with: .color(Color(red: 0.93, green: 0.91, blue: 0.86)))
            context.fill(Path(roundedRect: CGRect(x: x + 0.5, y: 3.5, width: 1.1, height: 14), cornerRadius: 0.5), with: .color(.black.opacity(0.16)))
        }
    }

    /// A sheet pulled off by its corner, falling out of sight.
    private struct Torn: ViewModifier, Animatable {
        var amount: CGFloat
        var animatableData: CGFloat { get { amount } set { amount = newValue } }

        func body(content: Content) -> some View {
            content
                .rotation3DEffect(.degrees(Double(min(1, amount * 1.6)) * 34), axis: (x: 1, y: 0.25, z: 0), anchor: .top, perspective: 0.7)
                .rotationEffect(.degrees(Double(amount) * 26), anchor: .topLeading)
                .offset(x: amount * 16, y: amount * amount * 96)
                .opacity(Double(1 - max(0, amount - 0.55) / 0.45))
        }
    }
}

// MARK: - The season

/// What falls in each season, brushed thin over the paint.
struct SeasonFlecks: View {
    let month: Int

    private static let places: [(CGFloat, CGFloat, CGFloat, Double)] = [(0.5, 0.16, 0.9, 12), (0.56, 0.5, 0.7, 60), (0.63, 0.14, 0.55, -20), (0.45, 0.86, 0.5, 35), (0.68, 0.84, 0.9, -40), (0.94, 0.12, 0.7, 25), (0.965, 0.7, 0.55, 80), (0.34, 0.09, 0.45, -10)]

    var body: some View {
        Canvas { context, size in
            for (index, spot) in Self.places.enumerated() {
                var fleck = context
                fleck.translateBy(x: spot.0 * size.width, y: spot.1 * size.height)
                fleck.rotate(by: .degrees(spot.3))
                let scale = spot.2 * min(size.height / 130, 1.3)
                fleck.scaleBy(x: scale, y: scale)
                let color = GraphicsContext.Shading.color(.white.opacity(index.isMultiple(of: 2) ? 0.2 : 0.13))
                switch month {
                case 12, 1, 2: Self.flake(&fleck, color)
                case 3, 4, 5: Self.blossom(&fleck, color)
                case 6, 7, 8: Self.sun(&fleck, color)
                default: Self.leaf(&fleck, color)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static func flake(_ context: inout GraphicsContext, _ color: GraphicsContext.Shading) {
        var path = Path()
        for arm in 0..<6 {
            let turn = CGAffineTransform(rotationAngle: CGFloat(arm) * .pi / 3)
            var line = Path()
            line.move(to: .zero)
            line.addLine(to: CGPoint(x: 0, y: -10))
            line.move(to: CGPoint(x: -3, y: -8.6))
            line.addLine(to: CGPoint(x: 0, y: -5.6))
            line.addLine(to: CGPoint(x: 3, y: -8.6))
            path.addPath(line, transform: turn)
        }
        context.stroke(path, with: color, style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
    }

    private static func blossom(_ context: inout GraphicsContext, _ color: GraphicsContext.Shading) {
        for petal in 0..<5 {
            let angle = CGFloat(petal) / 5 * 2 * .pi
            context.fill(Path(ellipseIn: CGRect(x: cos(angle) * 5.4 - 4, y: sin(angle) * 5.4 - 4, width: 8, height: 8)), with: color)
        }
    }

    private static func sun(_ context: inout GraphicsContext, _ color: GraphicsContext.Shading) {
        context.fill(InkBlob(variant: 1).path(in: CGRect(x: -5, y: -5, width: 10, height: 10)), with: color)
        var rays = Path()
        for ray in 0..<8 {
            let angle = CGFloat(ray) / 8 * 2 * .pi
            rays.move(to: CGPoint(x: cos(angle) * 8, y: sin(angle) * 8))
            rays.addLine(to: CGPoint(x: cos(angle) * 11.4, y: sin(angle) * 11.4))
        }
        context.stroke(rays, with: color, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
    }

    private static func leaf(_ context: inout GraphicsContext, _ color: GraphicsContext.Shading) {
        var body = Path()
        body.move(to: CGPoint(x: 0, y: -11))
        body.addQuadCurve(to: CGPoint(x: 0, y: 9), control: CGPoint(x: 11, y: -1))
        body.addQuadCurve(to: CGPoint(x: 0, y: -11), control: CGPoint(x: -10, y: -1))
        context.fill(body, with: color)
        var stem = Path()
        stem.move(to: CGPoint(x: 0, y: -5))
        stem.addLine(to: CGPoint(x: 0.6, y: 13))
        context.stroke(stem, with: color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
    }
}

// MARK: - The painted top

/// What's being looked at, over a card of the month's paint, with the tear-off calendar at its
/// edge: touched, it goes back to today.
struct CalendarBanner<Foot: View>: View {
    let title: String
    let line: Text
    let day: DueDay
    let today: DueDay
    let isForward: Bool
    let isDone: Bool
    let isWide: Bool
    let backToToday: () -> Void
    @ViewBuilder let foot: Foot
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .title) private var letters: CGFloat = 1

    var body: some View {
        let paint = day.monthPaint, size: CGFloat = isWide ? 118 : type.isAccessibilitySize ? 84 : 102
        HStack(alignment: .center, spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: title)
                    .font(.system(size: (isWide ? 34 : 28) * letters, weight: .bold))
                    .tracking(-0.5)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText())
                line.font(.subheadline).foregroundStyle(PageFormat.cream.opacity(0.9)).lineLimit(2).contentTransition(.numericText())
                foot.padding(.top, 6)
            }
            .foregroundStyle(PageFormat.cream)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: backToToday) { TearOff(day: day, width: size, behind: paint, isForward: isForward, isDone: isDone) }
                .buttonStyle(.pressable)
                .accessibilityHint(day == today ? Text(verbatim: "") : Text("Go to Today"))
        }
        .padding(.leading, isWide ? 26 : 18)
        .padding(.trailing, isWide ? 26 : 14)
        .padding(.vertical, 14)
        .frame(minHeight: isWide ? 152 : 136)
        .background {
            ZStack {
                WidgetPaper(paint: paint)
                SeasonFlecks(month: day.month)
                    .id(day.month)
                    .transition(.asymmetric(insertion: .offset(y: -26).combined(with: .opacity), removal: .offset(y: 26).combined(with: .opacity)))
            }
            .clipShape(.rect(cornerRadius: WidgetMetrics.radius, style: .continuous))
            .animation(Theme.Motion.gentle, value: day.month)
        }
        .accessibilityElement(children: .contain)
    }
}

/// Cream words or a sign on the painted top.
struct BannerChip: View {
    var title: LocalizedStringKey?
    var glyph: Glyph?
    let label: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if let glyph { GlyphIcon(glyph, size: 17, weight: 2.4) } else if let title { Text(title).font(.footnote.weight(.semibold)).padding(.horizontal, 6) }
            }
            .foregroundStyle(PageFormat.cream)
            .padding(.horizontal, 8)
            .frame(minWidth: 36, minHeight: 32)
            .background(PageFormat.cream.opacity(0.2), in: .capsule)
            .contentShape(.rect.inset(by: -6))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(label))
    }
}

/// How much of it is done.
struct BannerBar: View {
    let done: Int
    let total: Int

    var body: some View {
        HStack(spacing: 9) {
            Capsule().fill(PageFormat.cream.opacity(0.24)).frame(height: 7)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in Capsule().fill(PageFormat.cream).frame(width: done == 0 ? 0 : max(7, proxy.size.width * CGFloat(done) / CGFloat(max(total, 1)))) }
                }
                .frame(maxWidth: 170)
            Text("\(done) of \(total) done").font(.footnote).monospacedDigit().foregroundStyle(PageFormat.cream.opacity(0.92)).lineLimit(1).fixedSize().contentTransition(.numericText(value: Double(done)))
        }
        .animation(Theme.Motion.gentle, value: done)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - The year

/// A month in drops of paint, the fuller the more there is to do.
struct MonthInDrops: View {
    let month: DueDay
    let index: CalendarIndex
    let echoes: [DueDay: [CalendarTask]]
    let width: CGFloat

    static func height(_ width: CGFloat) -> CGFloat { width * 0.94 + 26 }

    var body: some View {
        let weeks = CalendarDays.weeks(ofMonth: month), today = index.today, paint = month.monthPaint
        let isNow = month.year == today.year && month.month == today.month
        VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: month.date().formatted(.dateTime.month(.wide)).localizedCapitalized)
                .font(.footnote.weight(isNow ? .bold : .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(isNow ? Theme.ink : Theme.ink2)
            Canvas { context, size in
                let step = size.width / 7, drop = step * 0.76
                for (row, week) in weeks.enumerated() {
                    for (column, day) in week.enumerated() where day.month == month.month {
                        let box = CGRect(x: CGFloat(column) * step + (step - drop) / 2, y: CGFloat(row) * step + (step - drop) / 2, width: drop, height: drop)
                        let tasks = index.tasks(day), open = tasks.count { !$0.isDone } + (echoes[day]?.count ?? 0)
                        let shape = InkBlob(variant: day.day).path(in: box)
                        if open > 0, day < today {
                            context.fill(shape, with: .color(Theme.overdue.opacity(0.75)))
                        } else if tasks.isEmpty, open == 0 {
                            context.fill(shape, with: .color(month.monthWash.paint.opacity(day < today ? 0.16 : 0.24)))
                        } else {
                            context.fill(shape, with: .color(paint.paint.opacity(open == 0 ? 1 : min(1, 0.32 + Double(open) * 0.17))))
                            if open == 0, drop > 9 { SignPainter.draw(Glyph.check.rawValue, in: &context, center: CGPoint(x: box.midX, y: box.midY), side: drop * 0.66, weight: drop * 0.13) }
                        }
                        if day == today { context.stroke(InkBlob(variant: 1).path(in: box.insetBy(dx: -step * 0.1, dy: -step * 0.1)), with: .color(.today), lineWidth: max(1.6, step * 0.11)) }
                    }
                }
            }
            .frame(width: width, height: width / 7 * 6)
        }
        .frame(width: width, alignment: .topLeading)
    }
}
