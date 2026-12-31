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
        .accessibilityLabel(Text(day.date(), format: .written.weekday(.wide).day().month(.wide)))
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
            context.draw(Text(verbatim: day.date().formatted(.written.month(.wide)).localizedCapitalized).font(.system(size: 9.4, weight: .semibold)).foregroundStyle(Self.ink.opacity(0.62)), at: Self.p(50, 86), anchor: .center)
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
        context.draw(Text(verbatim: day.date().formatted(.written.weekday(.abbreviated)).replacingOccurrences(of: ".", with: "").uppercased()).font(.system(size: 11.5, weight: .bold)).foregroundStyle(PageFormat.cream), at: Self.p(50, 21), anchor: .center)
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

    /// Around the words, the bar's title and the tear-off calendar, never behind them.
    private static let places: [(CGFloat, CGFloat, CGFloat, Double)] = [
        (0.06, 0.13, 0.85, 12), (0.245, 0.09, 0.5, 60), (0.76, 0.08, 0.55, 50), (0.94, 0.09, 0.75, -30), (0.655, 0.43, 0.6, 35),
        (0.615, 0.63, 0.95, -20), (0.7, 0.8, 0.5, 80), (0.52, 0.83, 0.65, 25), (0.36, 0.86, 0.5, -40), (0.985, 0.36, 0.5, 15),
    ]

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

/// How far the days have gone up under the painted top, as far as it gives.
@MainActor @Observable
final class CalendarSlide {
    var y: CGFloat = 0
}

/// The painted top of the calendar: the season of the month looked at, over which its name stands in
/// the bar's own line, with the day on its tear-off calendar and the way to the next ones. It's a
/// fifth of the screen at rest; as the days go up it gives way, and only the name and the day stay.
struct CalendarBanner<Foot: View>: View {
    let title: String
    let line: Text
    let day: DueDay
    let today: DueDay
    let isForward: Bool
    let isDone: Bool
    let margin: CGFloat
    /// What an iPhone lying down keeps free at each side: the paint goes over it.
    let side: CGFloat
    /// The bar's height, when the name can stand in it: where its first place is taken, zero.
    let bar: CGFloat
    let slide: CalendarSlide
    let backToToday: () -> Void
    @ViewBuilder let foot: Foot

    /// How much of it is under the bar at rest, and how much of that it gives.
    static func height(bar: CGFloat) -> CGFloat { bar > 0 ? 52 : 104 }
    static func give(bar: CGFloat) -> CGFloat { 40 }

    private static var pad: CGFloat { 64 }
    /// The paint goes on this far over the top.
    private static var over: CGFloat { 220 }

    var body: some View {
        let give = Self.give(bar: bar), height = Self.height(bar: bar), gone = min(1, max(0, slide.y / give))
        let paint = day.monthPaint, pad = Self.pad, small: CGFloat = 0.56
        // The middle of the bar's buttons.
        let middle: CGFloat = bar > 0 ? 23 - bar : 27
        ZStack(alignment: .topLeading) {
            Button(action: backToToday) { TearOff(day: day, width: pad, behind: paint, isForward: isForward, isDone: isDone) }
                .buttonStyle(.pressable)
                .accessibilityHint(day == today ? Text(verbatim: "") : Text("Go to Today"))
                .scaleEffect(1 - (1 - small) * gone, anchor: .topLeading)
                .offset(y: middle - 16 - 4 * gone)
            Text(verbatim: title)
                .font(.system(.title, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .contentTransition(.numericText())
                .frame(maxWidth: .infinity, minHeight: 36, maxHeight: 36, alignment: .leading)
                // Clear of the bar's buttons, on its line.
                .padding(.trailing, bar > 0 ? 116 : 0)
                .scaleEffect(1 - 0.24 * gone, anchor: .leading)
                .offset(x: (pad + Theme.Space.m) * (1 - (1 - small) * gone), y: middle - 18)
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .center, spacing: Theme.Space.s) {
                line.font(.subheadline).foregroundStyle(PageFormat.cream.opacity(0.9)).lineLimit(1).contentTransition(.numericText())
                    .offset(y: -8)
                Spacer(minLength: 0)
                foot.offset(y: 4)
            }
            .frame(height: 36)
            .padding(.leading, pad + Theme.Space.m)
            .offset(y: middle + 24 - 12 * gone)
            .opacity(1 - Double(gone) * 1.8)
            .allowsHitTesting(gone < 0.4)
        }
        .foregroundStyle(PageFormat.cream)
        .padding(.horizontal, margin)
        .frame(maxWidth: 1240, alignment: .topLeading)
        .frame(maxWidth: .infinity)
        .frame(height: height, alignment: .top)
        // The bar's own things are of one size: this shares its line.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .background(alignment: .top) {
            GeometryReader { proxy in
                field(paint, CGSize(width: proxy.size.width + side * 2, height: height + Self.over), seen: height + 62 + max(bar, 54))
                    .offset(x: -side, y: -Self.over - give * gone)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func field(_ paint: Gouache, _ size: CGSize, seen: CGFloat) -> some View {
        ZStack {
            Swoop().fill(paint.under)
            ZStack(alignment: .bottom) {
                paint.paint
                // The clock and the title are read over the lightest paints too.
                VStack(spacing: 0) {
                    Color.black.opacity(0.16)
                    LinearGradient(colors: [.black.opacity(0.16), .black.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: seen)
                }
                SeasonFlecks(month: day.month)
                    .frame(height: seen)
                    .id(day.month)
                    .transition(AnyTransition.asymmetric(insertion: .offset(y: -26).combined(with: .opacity), removal: .offset(y: 26).combined(with: .opacity)).jfMotion())
            }
            .frame(width: size.width, height: size.height)
            .clipShape(Swoop())
            .offset(y: -3)
        }
        .frame(width: size.width, height: size.height)
        .animation(Theme.Motion.gentle, value: day.month)
        .accessibilityHidden(true)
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

// MARK: - The year

/// A small month: its days in numbers, on a drop of paint when there's something to do, the fuller
/// the more there is; in a ring when all of it is done.
struct MonthInDrops: View {
    let month: DueDay
    let index: CalendarIndex
    let echoes: [DueDay: [CalendarTask]]
    let width: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let weeks = CalendarDays.weeks(ofMonth: month), today = index.today, paint = month.monthPaint
        let isNow = month.year == today.year && month.month == today.month, isDark = colorScheme == .dark
        VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: month.date().formatted(.written.month(.wide)).localizedCapitalized)
                .font(.footnote.weight(isNow ? .bold : .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(isNow ? Theme.ink : Theme.ink2)
            Canvas { context, size in
                let step = size.width / 7, drop = step * 0.94
                func number(_ day: DueDay, _ color: Color, _ weight: Font.Weight, in box: CGRect) {
                    context.draw(Text(verbatim: "\(day.day)").font(.system(size: step * 0.6, weight: weight).monospacedDigit()).foregroundStyle(color),
                                 at: CGPoint(x: box.midX, y: box.midY), anchor: .center)
                }
                for (row, week) in weeks.enumerated() {
                    for (column, day) in week.enumerated() where day.month == month.month {
                        let box = CGRect(x: CGFloat(column) * step + (step - drop) / 2, y: CGFloat(row) * step + (step - drop) / 2, width: drop, height: drop)
                        let tasks = index.tasks(day), open = tasks.count { !$0.isDone } + (echoes[day]?.count ?? 0)
                        let shape = InkBlob(variant: day.day).path(in: box)
                        let plain: Color = day == today ? .today : day < today ? Theme.graphite : Theme.ink
                        if open > 0, day < today {
                            context.fill(shape, with: .color(Theme.overdue.opacity(0.85)))
                            number(day, .white, .semibold, in: box)
                        } else if open > 0 {
                            // A wash for one or two, solid from three: nothing in between, where a number doesn't read.
                            let isFull = open > 2
                            context.fill(shape, with: .color(isDark ? paint.paint.opacity(isFull ? 1 : open == 2 ? 0.75 : 0.55) : isFull ? paint.under : paint.paint.opacity(open == 2 ? 0.3 : 0.18)))
                            number(day, isDark || isFull ? .white : Theme.ink, .semibold, in: box)
                        } else {
                            if !tasks.isEmpty { context.stroke(InkBlob(variant: day.day).path(in: box.insetBy(dx: 0.6, dy: 0.6)), with: .color(paint.paint), lineWidth: 1.2) }
                            number(day, plain, day == today ? .heavy : .medium, in: box)
                        }
                        if day == today { context.stroke(InkBlob(variant: 1).path(in: box.insetBy(dx: -step * 0.05, dy: -step * 0.05)), with: .color(.today), lineWidth: max(1.4, step * 0.08)) }
                    }
                }
            }
            .frame(width: width, height: width / 7 * 6)
        }
        .frame(width: width, alignment: .topLeading)
    }
}
