#if os(iOS)
import JotfolkCore
import JotfolkDesign
import SwiftUI
import UIKit

/// A presentation being shown: where it is, what's been touched. One for the screen in the hand and
/// for the one the audience looks at.
@Observable
final class DeckShow: Identifiable {
    /// How one slide gave way to another, for every screen to do it at its own size.
    struct Turn: Equatable {
        var from: Int
        var to: Int
        var kind: SlideChange
        var isBack = false
        var serial = 0
    }

    struct Stroke: Equatable { var points: [CGPoint]; var color: UInt32 }

    let id = UUID()
    let shots: [SlideShot]
    let ids: [UUID]
    let began = Date.now
    /// The slides that are shown: hidden ones are skipped, unless it starts on one.
    let shown: [Int]
    /// Which of them is up, and how many touches in.
    private(set) var place: Int
    private(set) var step = 0
    private(set) var turn: Turn
    private(set) var isOver = false
    var isBlack = false
    /// Where the laser points, on the slide.
    var laser: CGPoint?
    /// What's drawn on each slide while it's shown. It goes with the show.
    var strokes: [Int: [Stroke]] = [:]
    var isDrawing = false
    /// Goes up when it's over and touched once more.
    private(set) var isLeft = false

    /// The slide the last show ended on, for the canvas to be there.
    static var left: UUID?

    init(shots: [SlideShot], ids: [UUID], start: Int) {
        self.shots = shots
        self.ids = ids
        var shown = shots.indices.filter { !shots[$0].slide.isHidden || $0 == start && start > 0 }
        if shown.isEmpty { shown = Array(shots.indices) }
        self.shown = shown
        place = shown.firstIndex(of: start) ?? 0
        turn = Turn(from: -1, to: 0, kind: .none)
        turn.to = place
        Self.left = ids[shown[place]]
    }

    var setup: DeckSetup { shots[0].setup }
    var count: Int { shown.count }
    func shot(_ place: Int) -> SlideShot { shots[shown[min(max(place, 0), shown.count - 1)]] }
    var current: SlideShot { shot(place) }
    var steps: Int { current.slide.steps }

    func next() {
        if isBlack { isBlack = false; return }
        if isOver { isLeft = true; return }
        if step < steps { step += 1; return }
        guard place < count - 1 else { isOver = true; laser = nil; return }
        go(to: place + 1, kind: shot(place + 1).slide.transition ?? setup.transition)
    }

    func back() {
        if isBlack { isBlack = false; return }
        if isOver { isOver = false; return }
        if step > 0 { step -= 1; return }
        guard place > 0 else { return }
        go(to: place - 1, kind: .dissolve, isBack: true)
        step = steps
    }

    func jump(to new: Int) {
        isOver = false
        isBlack = false
        if new != place { go(to: new, kind: .dissolve) }
    }

    func leave() { isLeft = true }

    private func go(to new: Int, kind: SlideChange, isBack: Bool = false) {
        turn = Turn(from: place, to: new, kind: kind, isBack: isBack, serial: turn.serial + 1)
        place = new
        step = 0
        laser = nil
        Self.left = ids[shown[new]]
    }

    var ink: UInt32 {
        let palette = setup.palette(current.slide.layout)
        return SlideInk.isDark(palette.background) ? 0xFFD54A : 0xE1251B
    }
}

// MARK: - The slide, as it's seen

/// The slide that's up, as big as there's room for, and how it gives way to the next.
struct ShowStage: View {
    let show: DeckShow
    @State private var from: Int?
    @State private var to = -1
    @State private var kind = SlideChange.none
    @State private var isBack = false
    @State private var t: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        GeometryReader { room in
            let shape = show.setup.shape, zoom = min(room.size.width / shape.width, room.size.height / shape.height)
            let size = CGSize(width: shape.width * zoom, height: shape.height * zoom)
            ZStack {
                if to >= 0 {
                    if kind == .morph, let from {
                        MorphView(from: show.shot(from), to: show.shot(to), zoom: zoom, scale: displayScale, t: t)
                    } else {
                        if let from { slide(from, step: isBack ? 0 : .max, zoom).modifier(Leaving(kind: kind, t: t, width: size.width)) }
                        slide(to, step: show.place == to ? show.step : .max, zoom).modifier(Coming(kind: kind, t: t, width: size.width)).zIndex(1)
                    }
                    over(zoom).zIndex(2)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            .frame(width: room.size.width, height: room.size.height)
            .onAppear { if to < 0 { to = show.place } }
            .onChange(of: show.turn) { _, turn in start(turn) }
            .task(id: show.place) { await ShowPress.shared.prepare([show.place + 1, show.place - 1].filter { $0 >= 0 && $0 < show.count }.map { show.shot($0) }, zoom: zoom, scale: displayScale) }
        }
    }

    private func slide(_ place: Int, step: Int, _ zoom: CGFloat) -> some View { ShowSlide(shot: show.shot(place), step: step, zoom: zoom, scale: displayScale).id(place) }

    private func start(_ turn: DeckShow.Turn) {
        // With less movement everything's a plain dissolve.
        let kind = reduceMotion && turn.kind != .none ? .dissolve : turn.kind
        still {
            to = turn.to
            isBack = turn.isBack
            self.kind = kind
            from = kind == .none ? nil : turn.from
            t = kind == .none ? 1 : 0
        }
        guard kind != .none else { return }
        let animation: Animation = switch kind {
        case .morph: .smooth(duration: 0.95)
        case .push, .cover: .smooth(duration: 0.55)
        case .zoom: .smooth(duration: 0.6)
        default: .easeInOut(duration: turn.isBack ? 0.22 : 0.42)
        }
        // Once the start has been drawn: both at once would leave nothing to move.
        DispatchQueue.main.async {
            guard show.turn.serial == turn.serial else { return }
            withAnimation(animation, completionCriteria: .logicallyComplete) { t = 1 } completion: { if show.turn.serial == turn.serial { still { from = nil } } }
        }
    }

    private func still(_ change: () -> Void) {
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet, change)
    }

    /// What's drawn while showing, and the laser.
    private func over(_ zoom: CGFloat) -> some View {
        ZStack {
            Canvas { context, _ in
                for stroke in show.strokes[show.place] ?? [] {
                    var path = Path()
                    path.addLines(stroke.points.map { CGPoint(x: $0.x * zoom, y: $0.y * zoom) })
                    context.stroke(path, with: .color(Color(uiColor: UIColor(slide: stroke.color))), style: StrokeStyle(lineWidth: 5 * zoom, lineCap: .round, lineJoin: .round))
                }
            }
            if let laser = show.laser {
                Circle().fill(Color(red: 1, green: 0.12, blue: 0.1)).overlay { Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1.5 * zoom) }
                    .frame(width: 17 * zoom, height: 17 * zoom)
                    .shadow(color: .red.opacity(0.9), radius: 9 * zoom)
                    .position(x: laser.x * zoom, y: laser.y * zoom)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: show.laser == nil)
        .allowsHitTesting(false)
    }

    private struct Coming: ViewModifier {
        let kind: SlideChange, t: CGFloat, width: CGFloat
        func body(content: Content) -> some View {
            switch kind {
            case .none, .morph: content
            case .dissolve: content.opacity(t)
            case .push: content.offset(x: width * (1 - t))
            case .cover: content.shadow(color: .black.opacity(0.35 * (1 - t)), radius: 18).offset(x: width * (1 - t))
            case .zoom: content.scaleEffect(0.82 + 0.18 * t).opacity(t)
            }
        }
    }

    private struct Leaving: ViewModifier {
        let kind: SlideChange, t: CGFloat, width: CGFloat
        func body(content: Content) -> some View {
            switch kind {
            case .none, .morph, .dissolve: content
            case .push: content.offset(x: -width * t)
            case .cover: content.brightness(-0.25 * t)
            case .zoom: content.scaleEffect(1 + 0.22 * t).opacity(1 - t)
            }
        }
    }
}

/// A slide in as few pictures as it can be: what's always there in one, and each thing that comes
/// in with a touch in its own.
struct ShowSlide: View {
    let shot: SlideShot
    let step: Int
    let zoom: CGFloat
    let scale: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ForEach(ShowPress.layers(shot, zoom: zoom, scale: scale)) { layer in
                let isIn = layer.step.map { step >= $0 } ?? true
                Image(uiImage: layer.image).resizable()
                    .frame(width: layer.rect.width * zoom, height: layer.rect.height * zoom)
                    .position(x: layer.rect.midX * zoom, y: layer.rect.midY * zoom)
                    .opacity(isIn ? 1 : 0)
                    .offset(y: isIn || reduceMotion ? 0 : 16 * zoom)
                    .animation(.smooth(duration: isIn ? 0.42 : 0.2), value: isIn)
            }
        }
        .frame(width: shot.setup.shape.width * zoom, height: shot.setup.shape.height * zoom)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: shot.slide.items.map(\.text).filter { !$0.isEmpty }.joined(separator: ". ")))
    }
}

/// Paints the slides of the show ahead of time, so a touch finds the next one ready.
actor ShowPress {
    static let shared = ShowPress()

    struct Layer: Identifiable, @unchecked Sendable {
        let id: Int
        /// The part of the slide it takes.
        let rect: CGRect
        let step: Int?
        let image: UIImage
    }

    private final class Box { let layers: [Layer]; init(_ layers: [Layer]) { self.layers = layers } }
    nonisolated(unsafe) private static let cache: NSCache<NSNumber, Box> = {
        let cache = NSCache<NSNumber, Box>()
        cache.countLimit = 8
        return cache
    }()

    func prepare(_ shots: [SlideShot], zoom: CGFloat, scale: CGFloat) { for shot in shots where !Task.isCancelled { _ = Self.layers(shot, zoom: zoom, scale: scale) } }

    nonisolated static func layers(_ shot: SlideShot, zoom: CGFloat, scale: CGFloat) -> [Layer] {
        guard zoom > 0.01 else { return [] }
        let key = shot.key(zoom * scale * 1000) as NSNumber
        if let known = cache.object(forKey: key) { return known.layers }
        let made = paint(shot, zoom: zoom, scale: scale)
        cache.setObject(Box(made), forKey: key)
        return made
    }

    nonisolated static func picture(_ rect: CGRect, zoom: CGFloat, scale: CGFloat, isOpaque: Bool = false, _ draw: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = isOpaque
        return UIGraphicsImageRenderer(size: CGSize(width: max(1, rect.width * zoom), height: max(1, rect.height * zoom)), format: format).image { context in
            context.cgContext.scaleBy(x: zoom, y: zoom)
            context.cgContext.translateBy(x: -rect.minX, y: -rect.minY)
            draw(context.cgContext)
        }
    }

    private nonisolated static func paint(_ shot: SlideShot, zoom: CGFloat, scale: CGFloat) -> [Layer] {
        let slide = shot.slide, painter = SlidePainter(setup: shot.setup, slide: slide, pictures: shot.pictures, density: zoom * scale)
        let whole = CGRect(origin: .zero, size: painter.size), isTitled = SlidePainter.hasTitle(slide)
        let ink = shot.ink.flatMap { SlidePicture.inkImage($0, shape: shot.setup.shape, scale: min(4, zoom * scale)) }
        var layers: [Layer] = [], still: [SlideItem] = []
        func flush(isLast: Bool) {
            guard !still.isEmpty || layers.isEmpty || isLast && ink != nil else { return }
            let isFirst = layers.isEmpty, items = still
            still = []
            layers.append(Layer(id: layers.count, rect: whole, step: nil, image: picture(whole, zoom: zoom, scale: scale, isOpaque: isFirst) { context in
                if isFirst { painter.paintBack(in: context); painter.paintFoot(shot.number, in: context) }
                for item in items { painter.paint(item, in: context, isTitled: isTitled) }
                if isLast, let ink { UIGraphicsPushContext(context); ink.draw(in: whole); UIGraphicsPopContext() }
            }))
        }
        for item in slide.items {
            guard let step = item.step, step > 0 else { still.append(item); continue }
            flush(isLast: false)
            let rect = DeckCanvas.box(painter.frame(item), item.angle).insetBy(dx: -26, dy: -26).intersection(whole.insetBy(dx: -60, dy: -60))
            guard !rect.isNull, rect.width > 0 else { continue }
            if item.stepsLines, item.paragraphs.count > 1 {
                // What's behind the words comes in with the first of them.
                for line in item.paragraphs.indices {
                    layers.append(Layer(id: layers.count, rect: rect, step: step + line, image: picture(rect, zoom: zoom, scale: scale) { context in
                        if line == 0 { painter.paint(item, in: context, writes: false) }
                        painter.paint(item, in: context, only: line)
                    }))
                }
            } else {
                layers.append(Layer(id: layers.count, rect: rect, step: step, image: picture(rect, zoom: zoom, scale: scale) { painter.paint(item, in: $0, isTitled: isTitled) }))
            }
        }
        flush(isLast: true)
        return layers
    }
}

// MARK: - Morph

/// Halfway between two slides: what both have goes from its place in one to its place in the other;
/// the rest fades.
struct MorphView: View, Animatable {
    let from: SlideShot
    let to: SlideShot
    let zoom: CGFloat
    let scale: CGFloat
    var t: CGFloat

    var animatableData: CGFloat { get { t } set { t = newValue } }

    private var a: SlidePainter { SlidePainter(setup: from.setup, slide: from.slide, pictures: from.pictures, density: zoom * scale) }
    private var b: SlidePainter { SlidePainter(setup: to.setup, slide: to.slide, pictures: to.pictures, density: zoom * scale) }

    var body: some View {
        let a = a, b = b, whole = CGRect(origin: .zero, size: a.size), old = Dictionary(from.slide.items.map { ($0.id, $0) }, uniquingKeysWith: { x, _ in x }), kept = Set(to.slide.items.map(\.id))
        ZStack {
            still("back a", whole, from) { a.paintBack(in: $0); a.paintFoot(from.number, in: $0) }
            still("back b", whole, to) { b.paintBack(in: $0); b.paintFoot(to.number, in: $0) }.opacity(t)
            ForEach(from.slide.items.filter { !kept.contains($0.id) || old[$0.id]?.kind != to.slide[$0.id]?.kind }) { item in one(item, a, from, "a").opacity(1 - min(1, t * 1.6)) }
            ForEach(to.slide.items) { item in
                if let was = old[item.id], was.kind == item.kind, (item.step ?? 0) == 0 { travelling(was, item, a, b) } else if (item.step ?? 0) == 0 { one(item, b, to, "b").opacity(max(0, t * 1.6 - 0.6)) }
            }
            if let ink = from.ink, ink != to.ink, let image = ShowInk.image(ink, from.setup.shape) { Image(uiImage: image).resizable().opacity(1 - t) }
            if let ink = to.ink, let image = ShowInk.image(ink, to.setup.shape) { Image(uiImage: image).resizable().opacity(ink == from.ink ? 1 : t) }
        }
        .frame(width: whole.width * zoom, height: whole.height * zoom)
    }

    private func still(_ name: String, _ rect: CGRect, _ shot: SlideShot, _ draw: @escaping (CGContext) -> Void) -> some View {
        Image(uiImage: MorphPictures.image(name, shot, rect, zoom, scale, draw)).resizable()
            .frame(width: rect.width * zoom, height: rect.height * zoom)
            .position(x: rect.midX * zoom, y: rect.midY * zoom)
    }

    /// An item as it is in its own slide.
    private func one(_ item: SlideItem, _ painter: SlidePainter, _ shot: SlideShot, _ side: String) -> some View {
        let rect = DeckCanvas.box(painter.frame(item), item.angle).insetBy(dx: -24, dy: -24)
        return still("\(side) \(item.id)", rect, shot) { painter.paint(item, in: $0, isTitled: SlidePainter.hasTitle(shot.slide)) }
    }

    private func mix(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * t }

    @ViewBuilder
    private func travelling(_ was: SlideItem, _ item: SlideItem, _ a: SlidePainter, _ b: SlidePainter) -> some View {
        let ra = a.frame(was), rb = b.frame(item), turn = was.angle + (item.angle - was.angle).remainder(dividingBy: 2 * .pi) * t
        let rect = CGRect(x: mix(ra.minX, rb.minX), y: mix(ra.minY, rb.minY), width: mix(ra.width, rb.width), height: mix(ra.height, rb.height))
        switch item.kind {
        case .shape, .line:
            // Drawn anew at every moment: its edges stay sharp and its color goes from one to the other.
            Canvas { context, _ in
                context.withCGContext { cg in
                    cg.scaleBy(x: zoom, y: zoom)
                    cg.translateBy(x: rect.midX, y: rect.midY)
                    cg.rotate(by: turn)
                    cg.translateBy(x: -rect.midX, y: -rect.midY)
                    if was.shape != item.shape || was.isRising != item.isRising {
                        cg.saveGState()
                        cg.setAlpha(1 - t)
                        a.paint(was, on: rect, in: cg, writes: false)
                        cg.restoreGState()
                        cg.setAlpha(t)
                    }
                    b.paint(blend(was, item, a, b), on: rect, in: cg, writes: false)
                }
            }
            .opacity(mix(was.opacity, item.opacity))
            if !was.isEmpty && !was.text.isEmpty || !item.text.isEmpty { words(was, item, a, b, rect, turn) }
        case .text:
            if was.fill != nil || item.fill != nil || item.stroke != nil || was.stroke != nil {
                Canvas { context, _ in context.withCGContext { cg in cg.scaleBy(x: zoom, y: zoom); b.paint(blend(was, item, a, b), on: rect, in: cg, writes: false) } }.opacity(mix(was.opacity, item.opacity))
            }
            words(was, item, a, b, rect, turn)
        case .picture where was.picture == item.picture && was.fits == item.fits && item.picture != nil:
            if let key = item.picture, let data = b.pictures[key], let image = SlidePhotos.image(key, data, longest: max(ra.width, rb.width, ra.height, rb.height) * zoom * scale) {
                Image(uiImage: image).resizable().aspectRatio(contentMode: item.fits ? .fit : .fill)
                    .frame(width: rect.width * zoom, height: rect.height * zoom)
                    .clipShape(.rect(cornerRadius: mix(was.corner, item.corner) * zoom))
                    .rotationEffect(.radians(turn))
                    .position(x: rect.midX * zoom, y: rect.midY * zoom)
                    .opacity(mix(was.opacity, item.opacity))
            }
        default:
            ForEach(0..<2, id: \.self) { side in
                let one = side == 0 ? was : item, painter = side == 0 ? a : b, own = side == 0 ? ra : rb, shot = side == 0 ? from : to
                Image(uiImage: MorphPictures.image("t\(side) \(one.id)", shot, own.insetBy(dx: -24, dy: -24), zoom, scale) { painter.paint(one, on: own, in: $0) }).resizable()
                    .frame(width: (rect.width + 48) * zoom, height: (rect.height + 48) * zoom)
                    .rotationEffect(.radians(turn))
                    .position(x: rect.midX * zoom, y: rect.midY * zoom)
                    .opacity(side == 0 ? min(1, 2 - 2 * t) : min(1, 2 * t))
            }
        }
    }

    /// Words grow and travel as a whole: laying them out again on the way would make the lines jump.
    private func words(_ was: SlideItem, _ item: SlideItem, _ a: SlidePainter, _ b: SlidePainter, _ rect: CGRect, _ turn: Double) -> some View {
        let sides = [(was, a, from), (item, b, to)].map { item, painter, shot -> (image: UIImage, rect: CGRect, size: CGFloat, hold: CGPoint, frame: CGRect) in
            let frame = painter.frame(item), room = SlidePainter.room(item, in: frame), style = painter.style(item)
            let laid = SlideWords.laid(item.paragraphs, style, painter.palette, in: room.size), top = SlideWords.top(style.anchor, laid.height, in: room)
            let box = CGRect(x: frame.minX, y: min(top, frame.minY), width: frame.width, height: max(laid.height, frame.height)).insetBy(dx: -24, dy: -24)
            let image = MorphPictures.image("w \(item.id)\(shot.number ?? 0)", shot, box, zoom, scale) { context in
                UIGraphicsPushContext(context)
                laid.draw(style.anchor, in: room)
                UIGraphicsPopContext()
            }
            // What stays put as it grows: the edge its lines start from.
            let x = style.align == .center ? room.midX : style.align == .right ? room.maxX : room.minX
            return (image, box, style.size * laid.scale, CGPoint(x: x, y: top), frame)
        }
        let first = sides[0], second = sides[1], size = mix(first.size, second.size), hold = CGPoint(x: mix(first.hold.x, second.hold.x), y: mix(first.hold.y, second.hold.y))
        // The same words are held through the way; other ones leave before the new ones come.
        let isSame = was.text == item.text, gone = isSame ? min(1, 2 - 2 * t) : max(0, 1 - 2.2 * t), come = isSame ? min(1, 2 * t) : max(0, 2.2 * t - 1.2)
        return ForEach(0..<2, id: \.self) { side in
            let one = sides[side], k = size / max(one.size, 1)
            Image(uiImage: one.image).resizable()
                .frame(width: one.rect.width * k * zoom, height: one.rect.height * k * zoom)
                .position(x: (hold.x + (one.rect.midX - one.hold.x) * k) * zoom, y: (hold.y + (one.rect.midY - one.hold.y) * k) * zoom)
                .rotationEffect(.radians(turn), anchor: UnitPoint(x: rect.midX / from.setup.shape.width, y: rect.midY / from.setup.shape.height))
                .opacity(side == 0 ? gone * was.opacity : come * item.opacity)
        }
    }

    /// The item with its colors and edges part way.
    private func blend(_ was: SlideItem, _ item: SlideItem, _ a: SlidePainter, _ b: SlidePainter) -> SlideItem {
        var new = item
        func paint(_ x: SlidePaint?, _ y: SlidePaint?) -> SlidePaint? {
            guard let x, let y else { return y ?? (t < 0.5 ? x : nil) }
            return .hex(SlideInk.mix(x.value(a.palette), y.value(b.palette), t))
        }
        new.fill = paint(was.fill, item.fill)
        new.stroke = paint(was.stroke, item.stroke)
        new.strokeWidth = mix(was.strokeWidth, item.strokeWidth)
        new.corner = mix(was.corner, item.corner)
        return new
    }
}

/// The pieces of a morph, painted once for all its moments.
private enum MorphPictures {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 60
        return cache
    }()

    static func image(_ name: String, _ shot: SlideShot, _ rect: CGRect, _ zoom: CGFloat, _ scale: CGFloat, _ draw: (CGContext) -> Void) -> UIImage {
        let key = "\(name) \(shot.number ?? 0) \(shot.setup.hashValue) \(Int(rect.minX)) \(Int(rect.minY)) \(Int(rect.width)) \(Int(rect.height)) \(Int(zoom * 1000))" as NSString
        if let known = cache.object(forKey: key) { return known }
        let made = ShowPress.picture(rect, zoom: zoom, scale: scale, draw)
        cache.setObject(made, forKey: key)
        return made
    }

    static func forget() { cache.removeAllObjects() }
}

private enum ShowInk {
    private static let cache = NSCache<NSNumber, UIImage>()
    static func image(_ data: Data, _ shape: DeckShape) -> UIImage? {
        let key = data.hashValue &+ data.count as NSNumber
        if let known = cache.object(forKey: key) { return known }
        guard let made = SlidePicture.inkImage(data, shape: shape, scale: 3) else { return nil }
        cache.setObject(made, forKey: key)
        return made
    }
}

// MARK: - In the hand

/// The show on this device: the slides alone, or, with a screen for the audience, what helps to present.
struct DeckShowView: View {
    let show: DeckShow
    @Environment(\.dismiss) private var dismiss
    @State private var controls = false
    @State private var hiding: Task<Void, Never>?
    @State private var showsNotes = false
    @State private var showsAll = false
    @State private var wasAwake = false
    private var audience: DeckAudience { DeckAudience.shared }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if audience.isThere || DeckAudience.pretends {
                PresenterView(show: show) { showsAll = true }
            } else {
                alone
            }
            if showsAll { ShowSlides(show: show) { showsAll = false }.transition(.opacity) }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .animation(.easeOut(duration: 0.22), value: controls)
        .animation(.smooth(duration: 0.3), value: showsNotes)
        .animation(.easeOut(duration: 0.2), value: showsAll)
        .onChange(of: show.isLeft) { dismiss() }
        .onChange(of: show.place) { Haptics.tick() }
        .onAppear {
            wasAwake = UIApplication.shared.isIdleTimerDisabled
            UIApplication.shared.isIdleTimerDisabled = true
            audience.begin(show)
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = wasAwake
            audience.end()
        }
        #if DEBUG
        .onAppear { if DeckStates.showsControls { controls = true }; if DeckStates.showsShowNotes { showsNotes = true; controls = true }; if DeckStates.showsAllSlides { showsAll = true } }
        #endif
    }

    private var alone: some View {
        GeometryReader { room in
            let isUpright = room.size.height > room.size.width
            VStack(spacing: 0) {
                ZStack {
                    ShowStage(show: show).opacity(show.isBlack || show.isOver ? 0 : 1).animation(.easeInOut(duration: 0.3), value: show.isBlack || show.isOver)
                    if show.isOver { Text("The End").font(.system(size: 17, weight: .medium)).foregroundStyle(.white.opacity(0.55)).transition(.opacity) }
                    ShowTouches(show: show, onTop: { flash() }) { touched($0, in: $1) }
                }
                if showsNotes {
                    ShowNotes(show: show).frame(height: isUpright ? room.size.height * 0.34 : 118).background(Color(white: 0.09)).transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        // The slide takes all the room; the bar comes over it.
        .ignoresSafeArea(edges: showsNotes ? [.top, .horizontal] : .all)
        .overlay(alignment: .top) { if controls { bar.transition(.move(edge: .top).combined(with: .opacity)) } }
        .overlay(alignment: .bottom) { if show.isDrawing, !showsNotes { pen.padding(.bottom, Theme.Space.m) } }
    }

    private func touched(_ point: CGPoint, in size: CGSize) {
        if point.y < min(80, size.height * 0.18) { flash(); return }
        if controls { controls = false }
        if point.x < size.width * 0.2 { show.back() } else { show.next() }
    }

    /// The controls, for a moment.
    private func flash() {
        controls = true
        hiding?.cancel()
        hiding = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { controls = false }
        }
    }

    private var bar: some View {
        HStack(spacing: Theme.Space.s) {
            ShowButton(.close, "End Show") { show.leave() }.glassEffect(.showBar.interactive(), in: .circle)
            Spacer(minLength: 0)
            ShowClock(show: show).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(.white).padding(.horizontal, Theme.Space.m).frame(height: 44).glassEffect(.showBar, in: .capsule)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                ShowButton(.fileText, "Notes", isOn: showsNotes) { showsNotes.toggle(); flash() }
                ShowButton(symbol: "eye.slash", "Black Screen", isOn: show.isBlack) { show.isBlack.toggle(); controls = false }
                ShowButton(.grid, "All Slides") { showsAll = true }
                ShowButton(.pencil, "Draw", isOn: show.isDrawing) { show.isDrawing.toggle(); controls = false }
            }
            .glassEffect(.showBar.interactive(), in: .capsule)
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.top, Theme.Space.s)
        .frame(maxWidth: 640)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private var pen: some View {
        HStack(spacing: 0) {
            ShowButton(.undo, "Undo") { if show.strokes[show.place]?.isEmpty == false { show.strokes[show.place]?.removeLast() } }
            ShowButton(.trash, "Erase") { show.strokes[show.place] = nil }
            Button("Done") { show.isDrawing = false }.font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).buttonStyle(.pressable).padding(.horizontal, Theme.Space.l).frame(height: 44)
        }
        .glassEffect(.showBar.interactive(), in: .capsule)
    }
}

extension Glass {
    /// Dark whatever the slide is behind: its marks are white.
    static var showBar: Glass { .regular.tint(.black.opacity(0.55)) }
}

struct ShowButton: View {
    private let glyph: Glyph?
    private let symbol: String
    private let name: LocalizedStringKey
    private let isOn: Bool
    private let action: () -> Void

    init(_ glyph: Glyph, _ name: LocalizedStringKey, isOn: Bool = false, action: @escaping () -> Void) { self.glyph = glyph; symbol = ""; self.name = name; self.isOn = isOn; self.action = action }
    init(symbol: String, _ name: LocalizedStringKey, isOn: Bool = false, action: @escaping () -> Void) { glyph = nil; self.symbol = symbol; self.name = name; self.isOn = isOn; self.action = action }

    var body: some View {
        Button(action: action) {
            Group { if let glyph { GlyphIcon(glyph, size: 20, weight: GlyphStroke.control) } else { Image(systemName: symbol).font(.system(size: 16, weight: .medium)) } }
                .foregroundStyle(isOn ? Color(red: 0.5, green: 0.72, blue: 1) : .white).frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(name))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Which slide, and how long it's been.
struct ShowClock: View {
    let show: DeckShow

    var body: some View {
        TimelineView(.periodic(from: show.began, by: 1)) { moment in
            HStack(spacing: 10) {
                Text(verbatim: "\(show.place + 1)/\(show.count)")
                Text(verbatim: Self.say(moment.date.timeIntervalSince(show.began))).opacity(0.7)
            }
            .monospacedDigit()
        }
    }

    static func say(_ seconds: TimeInterval) -> String { Duration.seconds(max(0, seconds.rounded())).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond)) }
}

/// What to say, big enough to be read at a glance.
struct ShowNotes: View {
    let show: DeckShow
    var size: CGFloat = 20

    var body: some View {
        let notes = show.current.slide.notes
        ScrollView {
            Text(verbatim: notes.isEmpty ? "" : notes).font(.system(size: size)).lineSpacing(size * 0.22).foregroundStyle(.white.opacity(0.92)).frame(maxWidth: .infinity, alignment: .leading).padding(Theme.Space.l)
            if notes.isEmpty { Text("Nothing written for this slide").font(.system(size: 15)).foregroundStyle(.white.opacity(0.4)).frame(maxWidth: .infinity) }
        }
        .id(show.place)
    }
}

/// Every slide, to go to one.
private struct ShowSlides: View {
    let show: DeckShow
    let onClose: () -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color(white: 0.06).ignoresSafeArea()
            ScrollViewReader { reader in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: Theme.Space.m)], spacing: Theme.Space.m) {
                        ForEach(0..<show.count, id: \.self) { place in
                            Button { show.jump(to: place); onClose() } label: {
                                VStack(spacing: 2) {
                                    GeometryReader { room in SlideThumb(shot: show.shot(place), width: room.size.width - 7).slideEdge(isOn: place == show.place, corner: 7) }.aspectRatio(show.setup.shape.width / show.setup.shape.height, contentMode: .fit)
                                    Text(verbatim: "\(place + 1)").font(.system(size: 12, design: .rounded)).monospacedDigit().foregroundStyle(.white.opacity(place == show.place ? 1 : 0.55))
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.pressable)
                            .id(place)
                            .accessibilityLabel(Text("Slide \(place + 1): \(show.shot(place).slide.name)"))
                        }
                    }
                    .padding(Theme.Space.l)
                    .padding(.top, 44)
                }
                .onAppear { reader.scrollTo(show.place, anchor: .center) }
            }
            ShowButton(.close, "Close", action: onClose).glassEffect(.showBar.interactive(), in: .circle).padding(Theme.Space.m)
        }
    }
}

// MARK: - Fingers and keys

/// Touches and keys of the show: they go on or back, point, draw and call the controls.
struct ShowTouches: UIViewRepresentable {
    let show: DeckShow
    let onTop: () -> Void
    let onTap: (CGPoint, CGSize) -> Void

    func makeUIView(context: Context) -> Pad { Pad(show) }
    func updateUIView(_ view: Pad, context: Context) { view.onTop = onTop; view.onTap = onTap; view.isDrawing = show.isDrawing }

    final class Pad: UIView {
        private let show: DeckShow
        var onTop: () -> Void = {}
        var onTap: (CGPoint, CGSize) -> Void = { _, _ in }
        var isDrawing = false { didSet { for gesture in gestureRecognizers ?? [] { gesture.isEnabled = (gesture === pen) == isDrawing } } }
        private lazy var pen = UIPanGestureRecognizer(target: self, action: #selector(drew(_:)))

        init(_ show: DeckShow) {
            self.show = show
            super.init(frame: .zero)
            for (way, action) in [(UISwipeGestureRecognizer.Direction.left, #selector(forward)), (.right, #selector(backward)), (.down, #selector(pulled))] {
                let swipe = UISwipeGestureRecognizer(target: self, action: action)
                swipe.direction = way
                addGestureRecognizer(swipe)
            }
            addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
            hold.minimumPressDuration = 0.3
            addGestureRecognizer(hold)
            pen.maximumNumberOfTouches = 1
            pen.isEnabled = false
            addGestureRecognizer(pen)
            isAccessibilityElement = true
            accessibilityLabel = String(localized: "Slide")
            accessibilityHint = String(localized: "Goes on to the next")
            accessibilityTraits = .button
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) isn't used") }

        override func accessibilityActivate() -> Bool { show.next(); return true }
        override var canBecomeFirstResponder: Bool { true }
        override func didMoveToWindow() { super.didMoveToWindow(); if window != nil { DispatchQueue.main.async { self.becomeFirstResponder() } } }

        @objc private func forward() { show.next() }
        @objc private func backward() { show.back() }
        @objc private func pulled() { onTop() }
        @objc private func tapped(_ gesture: UITapGestureRecognizer) { onTap(gesture.location(in: self), bounds.size) }

        private func point(_ gesture: UIGestureRecognizer) -> CGPoint {
            let shape = show.setup.shape, zoom = max(0.01, min(bounds.width / shape.width, bounds.height / shape.height)), at = gesture.location(in: self)
            return CGPoint(x: min(max(0, (at.x - (bounds.width - shape.width * zoom) / 2) / zoom), shape.width), y: min(max(0, (at.y - (bounds.height - shape.height * zoom) / 2) / zoom), shape.height))
        }

        @objc private func held(_ gesture: UILongPressGestureRecognizer) {
            switch gesture.state {
            case .began, .changed:
                if gesture.state == .began { Haptics.tick() }
                var at = point(gesture)
                // A little above the finger, or it would hide it.
                at.y = max(0, at.y - 26 / max(0.2, bounds.width / show.setup.shape.width) * 0.5)
                show.laser = at
            default: show.laser = nil
            }
        }

        @objc private func drew(_ gesture: UIPanGestureRecognizer) {
            let at = point(gesture)
            if gesture.state == .began { show.strokes[show.place, default: []].append(.init(points: [at], color: show.ink)) } else if gesture.state == .changed, let last = show.strokes[show.place]?.indices.last {
                show.strokes[show.place]?[last].points.append(at)
            }
        }

        /// A keyboard, and clickers, which are keyboards with two or three keys.
        override var keyCommands: [UIKeyCommand]? {
            let on = [UIKeyCommand.inputRightArrow, UIKeyCommand.inputDownArrow, UIKeyCommand.inputPageDown, " ", "\r", "n"], back = [UIKeyCommand.inputLeftArrow, UIKeyCommand.inputUpArrow, UIKeyCommand.inputPageUp, "\u{8}", "p"]
            return (on.map { UIKeyCommand(input: $0, modifierFlags: [], action: #selector(forward)) } + back.map { UIKeyCommand(input: $0, modifierFlags: [], action: #selector(backward)) }
                + [UIKeyCommand(input: "b", modifierFlags: [], action: #selector(black)), UIKeyCommand(input: ".", modifierFlags: [], action: #selector(black)), UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(leave)),
                   UIKeyCommand(input: UIKeyCommand.inputHome, modifierFlags: [], action: #selector(first)), UIKeyCommand(input: UIKeyCommand.inputEnd, modifierFlags: [], action: #selector(last))]).map { $0.wantsPriorityOverSystemBehavior = true; return $0 }
        }

        @objc private func black() { show.isBlack.toggle() }
        @objc private func leave() { show.leave() }
        @objc private func first() { show.jump(to: 0) }
        @objc private func last() { show.jump(to: show.count - 1) }
    }
}
#endif
