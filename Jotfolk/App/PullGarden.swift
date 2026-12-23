import SwiftUI
import JotfolkDesign

// Pull to refresh, as a small garden in ink and watercolor. Pulling grows it: stems rise with
// the finger, one after another, each with a tick in the hand. Past the line the buds open,
// and sway while the account syncs. Done, a breeze takes the petals off over the page. The
// flowers are picked anew every time, so no two pulls grow the same garden. Without a
// connection they droop instead.
//
// The pull itself is still the system's (`refreshable`): when it starts, the space it holds
// open and VoiceOver's action. Only its spinner is hidden (`JotfolkApp`), and drawn here.

extension View {
    /// Pull down to sync now: what changed on the account's other devices comes in.
    /// `overPaint`: it grows over a painted top, so it's drawn in its light inks.
    func pullToSync(overPaint: Bool = false) -> some View {
        modifier(PullToSync(overPaint: overPaint))
    }
}

private struct PullToSync: ViewModifier {
    let overPaint: Bool
    @Environment(\.colorScheme) private var scheme
    @State private var garden = PullGarden()

    func body(content: Content) -> some View {
        content
            .refreshable { [garden] in
                // On its own task: the screen redrawing under it must not cut it short.
                await Task {
                    await garden.refresh {
                        guard let sync = AccountSpaces.shared.current?.sync else { return true }
                        await sync.refresh()
                        switch sync.status {
                        case .offline, .failed: return false
                        case .idle, .syncing: return true
                        }
                    }
                }.value
            }
            #if os(iOS)
            .onScrollGeometryChange(for: PullGarden.Pull.self) { geometry in
                PullGarden.Pull(offset: geometry.contentOffset.y, inset: geometry.contentInsets.top)
            } action: { _, pull in
                garden.scrolled(pull)
            }
            .overlay(alignment: .top) { PullGardenView(garden: garden).environment(\.colorScheme, overPaint ? .dark : scheme) }
            #endif
    }
}

// MARK: - The garden

/// One pull: how far the page is down, what the garden is doing, and which flowers it grows.
@Observable
final class PullGarden {
    struct Pull: Equatable {
        let offset: CGFloat
        let inset: CGFloat
    }

    enum Phase { case pulling, open, done }

    struct Plant {
        /// From the middle, and its height against the tallest.
        let x: CGFloat
        let height: CGFloat
        /// How far into the pull it starts to rise, from 0 to 1.
        let start: CGFloat
        let kind: Flower
        let paint: InkPaint
        let heart: InkPaint
    }

    /// Petals in the air, from where their flowers stood.
    struct Breeze {
        let start: Date
        let gap: CGFloat
        /// How far over its usual ground the garden stood.
        let lift: CGFloat
        let plants: [Plant]
    }

    /// The space the pull has opened over the page.
    private(set) var gap: CGFloat = 0
    private(set) var phase = Phase.pulling
    private(set) var since = Date.now
    /// How grown it was when the refresh began: it finishes growing from there.
    private(set) var grownAtStart: CGFloat = 0
    private(set) var plants = PullGarden.sow()
    private(set) var breeze: Breeze?
    /// The refresh couldn't get through.
    private(set) var droops = false
    private(set) var bloomed = 0

    /// Where the page's top edge is on screen now, and where it was before the pull.
    private(set) var top: CGFloat = 0
    private(set) var restingTop: CGFloat = 0
    /// Under a search field the system opens the refresh's space over the field, not under it:
    /// the garden moves up there.
    private(set) var isOverSearch = false

    /// The height the refresh holds open, and that of a search field's row in the bar.
    static let held: CGFloat = 60
    static let searchRow: CGFloat = 52

    /// The scroll's own top inset, without the room the refresh holds open.
    @ObservationIgnored private var restingInset: CGFloat?
    @ObservationIgnored private var round = 0

    static let breezeLength: TimeInterval = 1.7
    /// Even an instant sync shows its flowers.
    private static let shortest: TimeInterval = 1.5

    /// How grown the pull alone makes it, from 0 to 1. Fully grown about where the system starts
    /// the refresh (some 165 points), so buds still short of it say to keep pulling.
    var pulled: CGFloat { min(1, max(0, (gap - 14) / 150)) }
    var isVisible: Bool { gap > 14 || breeze != nil }
    /// Stems out of the ground so far, for the ticks in the hand.
    var sprouted: Int { phase == .pulling ? plants.count { pulled > $0.start + 0.1 } : plants.count }

    func scrolled(_ pull: Pull) {
        if restingInset == nil || (phase == .pulling && pull.offset >= -pull.inset - 0.5) {
            restingInset = pull.inset
        }
        let now = max(0, -pull.offset - (restingInset ?? pull.inset))
        if abs(now - gap) > 0.1 || (now == 0 && gap != 0) { gap = now }
        // Closed again: the next pull grows other flowers.
        if phase == .done, gap <= 1 { sowAgain() }
    }

    func moved(top now: CGFloat) {
        top = now
        if phase == .pulling, gap < 1 { restingTop = now }
        if phase == .open, now - restingTop > Self.held / 2 { isOverSearch = true }
    }

    func refresh(_ work: @escaping () async -> Bool) async {
        round += 1
        let mine = round
        let began = Date.now
        grownAtStart = pulled
        droops = false
        since = began
        phase = .open
        bloomed += 1
        // The search field may have moved down just before this was called.
        moved(top: top)

        let arrived = await work()
        let left = Self.shortest - Date.now.timeIntervalSince(began)
        if left > 0 { try? await Task.sleep(for: .seconds(left)) }

        droops = !arrived
        since = .now
        phase = .done
        if arrived, gap > 14 { breeze = Breeze(start: .now, gap: gap, lift: isOverSearch ? Self.searchRow : 0, plants: plants) }
        // The petals let go, or the heads bow, before the page closes over them.
        try? await Task.sleep(for: .seconds(arrived ? 0.3 : 0.7))
        Task {
            try? await Task.sleep(for: .seconds(Self.breezeLength))
            guard mine == round else { return }
            breeze = nil
            if phase == .done { sowAgain() }
        }
    }

    private func sowAgain() {
        phase = .pulling
        droops = false
        isOverSearch = false
        restingTop = top
        plants = Self.sow()
    }

    private static func sow() -> [Plant] {
        let kinds = Flower.allCases.shuffled()
        let paints: [InkPaint] = [.peach, .sky, .honey].shuffled()
        let places: [(x: CGFloat, height: CGFloat, start: CGFloat)] = [
            (0, 1, 0), (-42, 0.76, 0.14), (43, 0.82, 0.24), (-80, 0.52, 0.38), (81, 0.56, 0.48),
        ]
        return places.enumerated().map { index, place in
            let paint = paints[index % paints.count]
            return Plant(
                x: place.x + .random(in: -4...4), height: place.height * .random(in: 0.92...1.04), start: place.start,
                kind: kinds[index % kinds.count], paint: paint, heart: paint == .honey ? .peach : .honey
            )
        }
    }
}

/// The flowers it can grow, by their petals.
enum Flower: CaseIterable {
    case daisy, cosmos, poppy, tulip, dandelion

    var petals: Int {
        switch self {
        case .daisy: 11
        case .cosmos: 6
        case .poppy: 4
        case .tulip: 3
        case .dandelion: 15
        }
    }

    /// Half a petal's width against its length.
    var width: CGFloat {
        switch self {
        case .daisy: 0.2
        case .cosmos: 0.42
        case .poppy: 0.66
        case .tulip: 0.4
        case .dandelion: 0
        }
    }

    /// How far around the petals open, in degrees. A tulip stays a cup.
    var spread: CGFloat { self == .tulip ? 100 : 360 }
}

// MARK: - Drawing it

#if os(iOS)
private struct PullGardenView: View {
    let garden: PullGarden
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let above: CGFloat = 140

    var body: some View {
        ZStack {
            if garden.isVisible {
                TimelineView(.animation) { timeline in
                    Canvas { context, size in
                        PullGardenPainter(garden: garden, now: timeline.date, still: reduceMotion)
                            .paint(&context, size: size)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        // Taller than its place, so petals can ride up under the bar.
        .frame(height: Self.above + 300)
        .offset(y: -Self.above)
        .background(alignment: .top) {
            Color.clear.frame(height: 1)
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { garden.moved(top: $0 + Self.above) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .jfFeedback(.jfSelect, trigger: garden.sprouted) { old, new in new > old && garden.phase == .pulling }
        .jfFeedback(.jfDone, trigger: garden.bloomed)
    }
}

private struct PullGardenPainter {
    let garden: PullGarden
    let now: Date
    let still: Bool

    private var clock: Double { now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000) }
    private var elapsed: Double { max(0, now.timeIntervalSince(garden.since)) }

    /// How grown the whole garden is: with the finger, then on its own once it's refreshing.
    private var grown: CGFloat {
        guard garden.phase != .pulling else { return garden.pulled }
        let rest = smooth(elapsed / 0.4)
        return garden.phase == .done ? 1 : garden.grownAtStart + (1 - garden.grownAtStart) * rest
    }

    private var rise: CGFloat {
        guard garden.isOverSearch else { return 0 }
        return garden.phase == .open ? smooth(elapsed / 0.35) : 1
    }

    /// The space there is to grow in: all of the pull, or what is held open over the search field.
    private var gap: CGFloat { garden.gap - max(0, garden.gap - PullGarden.held) * rise }

    func paint(_ context: inout GraphicsContext, size: CGSize) {
        let middle = size.width / 2
        // From the top of the page as it was before the pull, whatever has moved since.
        let moved = garden.phase == .pulling ? 0 : garden.restingTop - garden.top
        context.translateBy(x: 0, y: PullGardenView.above + moved)
        if let breeze = garden.breeze, !still {
            var air = context
            air.translateBy(x: 0, y: -breeze.lift)
            paintBreeze(breeze, middle: middle, in: &air)
        }
        // Up behind the search field, to the space over it.
        context.translateBy(x: 0, y: -PullGarden.searchRow * rise)
        if gap > 14 {
            paintGround(&context, middle: middle)
            for (index, plant) in garden.plants.enumerated() {
                paintPlant(plant, index: index, middle: middle, in: &context)
            }
        }
    }

    private func paintGround(_ context: inout GraphicsContext, middle: CGFloat) {
        let y = gap - 5
        let reach = 108 * grown
        context.drawLayer { wash in
            wash.addFilter(.blur(radius: 2))
            wash.fill(inkBlob(CGPoint(x: middle, y: y - 1), reach, 6, [0.06, -0.07, 0.1, -0.04, 0.05, 0.08, -0.06, 0.03]),
                      with: .color(InkPaint.sage.fill.opacity(0.4)))
        }
        var line = Path()
        line.move(to: CGPoint(x: middle - reach, y: y + 0.6))
        line.addCurve(to: CGPoint(x: middle + reach, y: y),
                      control1: CGPoint(x: middle - reach * 0.4, y: y - 1.6), control2: CGPoint(x: middle + reach * 0.4, y: y + 1.6))
        // Blades of grass between the stems.
        for (x, tall) in [(-62.0, 7.0), (-57, 5), (-20, 6), (22, 5), (27, 8), (63, 6)] where abs(x) < reach {
            let lean = still ? 1 : sin(clock * 2 + x) * 1.6
            line.move(to: CGPoint(x: middle + x, y: y))
            line.addQuadCurve(to: CGPoint(x: middle + x + lean, y: y - tall * grown), control: CGPoint(x: middle + x, y: y - tall * 0.5))
        }
        context.stroke(line, with: .color(Theme.ink.opacity(0.75)), style: Self.pen(1.2))
    }

    /// Where a flower's head stands, `growth` of its way up in a space `gap` high.
    private func head(of plant: PullGarden.Plant, growth: CGFloat, gap: CGFloat, lean: CGFloat, middle: CGFloat) -> (point: CGPoint, radius: CGFloat) {
        let tallest = min(gap - 11, 92)
        let radius = max(3, tallest * 0.23 * (0.55 + 0.45 * plant.height)) * min(1, growth * 1.4)
        // A tulip's cup stands taller than an open flower.
        let above = radius * (plant.kind == .tulip ? 1.4 : 1.05)
        let stem = max(0, tallest * plant.height - above) * growth
        return (CGPoint(x: middle + plant.x + lean, y: gap - 5 - stem), radius)
    }

    private func paintPlant(_ plant: PullGarden.Plant, index: Int, middle: CGFloat, in context: inout GraphicsContext) {
        let growth = smooth((grown - plant.start) / (1 - plant.start))
        guard growth > 0.02 else { return }

        // How open the flower is: a bud under the finger, then it springs open in its turn.
        var open = 0.22 * smooth((growth - 0.6) / 0.4)
        if garden.phase != .pulling {
            let turn = garden.phase == .open ? (elapsed - Double(index) * 0.09) / 0.55 : 1
            open += (1 - open) * (still ? smooth(turn) : spring(turn))
        }
        let bow = garden.droops && garden.phase == .done ? smooth(elapsed / 0.6) : 0
        open *= 1 - bow * 0.75

        let sway = still ? 0 : sin(clock * 2.1 + Double(index) * 1.3) * 2.4 * growth
        let gust = garden.phase == .done && bow == 0 && !still ? 7 * smooth(elapsed / 0.3) : 0
        let base = CGPoint(x: middle + plant.x, y: gap - 5)
        var (top, radius) = head(of: plant, growth: growth, gap: gap, lean: sway + gust, middle: middle)
        let tall = base.y - top.y
        top.x += bow * 12
        top.y += bow * tall * 0.35

        // The stem, bending with the wind, and its two leaves.
        let bend = CGPoint(x: base.x - (index.isMultiple(of: 2) ? 3 : -3), y: base.y - tall * (0.55 + bow * 0.5))
        var stem = Path()
        stem.move(to: base)
        stem.addQuadCurve(to: top, control: bend)
        for (at, side) in [(0.34, -1.0), (0.52, 1.0)] {
            let size = tall * 0.3 * smooth((growth - at) / 0.4)
            guard size > 1.5 else { continue }
            let point = along(base, bend, top, at)
            let angle = (side < 0 ? -145 : -35) + (still ? 0 : sin(clock * 2 + at * 9) * 5) + bow * 30 * side
            let leaf = petal(length: size, half: size * 0.34)
                .applying(CGAffineTransform(translationX: point.x, y: point.y).rotated(by: angle * .pi / 180))
            context.fill(leaf, with: .color(InkPaint.sage.fill.opacity(0.85)))
            context.stroke(leaf, with: .color(Theme.ink.opacity(0.8)), style: Self.pen(0.9))
        }
        context.stroke(stem, with: .color(Theme.ink), style: Self.pen(1.3))

        // Once the breeze has them, only the heart is left.
        let isBare = garden.breeze != nil && garden.phase == .done && !still
        if !isBare {
            // Wet paint around an open flower.
            context.fill(Path(ellipseIn: CGRect(x: top.x - radius * 1.25, y: top.y - radius * 1.25, width: radius * 2.5, height: radius * 2.5)),
                         with: .color(plant.paint.fill.opacity(0.2 * min(1, open))))
            // Open flowers turn slowly while it works.
            let turning = still || garden.phase != .open || plant.kind == .tulip ? 0 : max(0, elapsed - 0.5) * 28
            for number in 0..<plant.kind.petals {
                let angle = petalAngle(number, of: plant.kind, open: open) + turning + bow * 110
                paintPetal(of: plant, radius: radius * (0.62 + 0.38 * open), at: top, angle: angle, opacity: 1, in: &context)
            }
        }
        if plant.kind != .tulip || isBare {
            let heart = radius * 0.27 * min(1, 0.3 + open)
            let dot = Path(ellipseIn: CGRect(x: top.x - heart, y: top.y - heart, width: heart * 2, height: heart * 2))
            context.fill(dot, with: .color(plant.heart.fill))
            context.stroke(dot, with: .color(Theme.ink), style: Self.pen(1))
        }
    }

    /// The petals let go from where they were and ride the breeze to the right, tumbling.
    private func paintBreeze(_ breeze: PullGarden.Breeze, middle: CGFloat, in context: inout GraphicsContext) {
        let t = max(0, now.timeIntervalSince(breeze.start))
        for (index, plant) in breeze.plants.enumerated() {
            let (top, radius) = head(of: plant, growth: 1, gap: breeze.gap, lean: 4, middle: middle)
            for number in 0..<plant.kind.petals {
                let luck = chance(index * 31 + number)
                let other = chance(index * 57 + number * 3 + 11)
                let life = PullGarden.breezeLength * (0.65 + 0.35 * luck)
                let flown = max(0, t - other * 0.16)
                guard flown < life else { continue }
                let angle = petalAngle(number, of: plant.kind, open: 1)
                let out = 16 * smooth(flown / 0.5)
                let point = CGPoint(
                    x: top.x + cos(angle * .pi / 180) * out + (28 + 95 * luck) * flown + sin(flown * 5 + other * 6) * 7 * min(1, flown * 2),
                    y: top.y + sin(angle * .pi / 180) * out - 26 * other * flown + (22 + 46 * other) * flown * flown
                )
                let fade = 1 - smooth((flown / life - 0.45) / 0.55)
                paintPetal(of: plant, radius: radius, at: point, angle: angle + flown * (90 + 220 * luck), opacity: fade, in: &context)
            }
        }
    }

    private func paintPetal(of plant: PullGarden.Plant, radius: CGFloat, at point: CGPoint, angle: CGFloat, opacity: CGFloat, in context: inout GraphicsContext) {
        let place = CGAffineTransform(translationX: point.x, y: point.y).rotated(by: angle * .pi / 180)
        if plant.kind == .dandelion {
            // A seed: a thread of ink with a tuft of paint.
            var thread = Path()
            thread.move(to: .zero)
            thread.addLine(to: CGPoint(x: radius * 0.92, y: 0))
            let tuft = Path(ellipseIn: CGRect(x: radius * 0.8, y: -radius * 0.16, width: radius * 0.32, height: radius * 0.32))
            context.stroke(thread.applying(place), with: .color(Theme.ink.opacity(0.6 * opacity)), style: Self.pen(0.8))
            context.fill(tuft.applying(place), with: .color(plant.paint.rim.opacity(0.9 * opacity)))
            return
        }
        let length = plant.kind == .tulip ? radius * 1.35 : radius
        let shape = petal(length: length, half: length * plant.kind.width).applying(place)
        context.fill(shape, with: .color(plant.paint.fill.opacity(0.82 * opacity)))
        context.stroke(shape, with: .color(Theme.ink.opacity(0.85 * opacity)), style: Self.pen(0.9))
    }

    // MARK: Shapes and numbers

    private static func pen(_ width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    }

    /// A petal lying to the right of its root, broader toward its round tip.
    private func petal(length: CGFloat, half: CGFloat) -> Path {
        var path = Path()
        path.move(to: .zero)
        path.addCurve(to: CGPoint(x: length, y: 0), control1: CGPoint(x: length * 0.3, y: -half), control2: CGPoint(x: length * 0.95, y: -half * 1.1))
        path.addCurve(to: .zero, control1: CGPoint(x: length * 0.95, y: half * 1.1), control2: CGPoint(x: length * 0.3, y: half))
        path.closeSubpath()
        return path
    }

    /// Folded upward in the bud, all the way around once open.
    private func petalAngle(_ number: Int, of kind: Flower, open: CGFloat) -> CGFloat {
        let place = (CGFloat(number) + 0.5) / CGFloat(kind.petals) - 0.5
        return -90 + place * kind.spread * (0.12 + 0.88 * open)
    }

    private func along(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ t: CGFloat) -> CGPoint {
        let u = 1 - t
        return CGPoint(x: u * u * a.x + 2 * u * t * b.x + t * t * c.x, y: u * u * a.y + 2 * u * t * b.y + t * t * c.y)
    }

    private func smooth(_ value: CGFloat) -> CGFloat {
        let x = min(1, max(0, value))
        return x * x * (3 - 2 * x)
    }

    /// From 0 to 1, a little past it and back.
    private func spring(_ value: CGFloat) -> CGFloat {
        let x = min(1, max(0, value)) - 1
        return 1 + 2.7 * x * x * x + 1.7 * x * x
    }

    private func chance(_ seed: Int) -> CGFloat {
        let value = sin(CGFloat(seed) * 12.9898 + 4.1) * 43758.5453
        return value - value.rounded(.down)
    }
}
#endif
