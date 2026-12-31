#if os(iOS)
import JotfolkCore
import JotfolkDesign
import PencilKit
import SwiftUI
import UIKit

/// The slide being worked on. Each thing on it is a view of its own, so moving one moves only that
/// one; all of them are drawn by `SlidePainter`, as everywhere. What the fingers hold (corners,
/// guides) is drawn over them in the screen's own points, the same size at any zoom.
final class DeckCanvas: UIView, UIScrollViewDelegate, UIGestureRecognizerDelegate, PKCanvasViewDelegate, UIDropInteractionDelegate {
    let model: DeckModel
    private let scroll = UIScrollView()
    private let stage = UIView()
    private let back = SlideBack()
    private let inkView = UIImageView()
    private let marks = SlideMarks()
    private var pieces: [UUID: SlidePiece] = [:]
    private(set) var field: SlideField?
    private var paper: PKCanvasView?
    /// The ink the drawing canvas shows, as it's kept.
    private var paperInk: Data?
    private var shownInk: Data?
    private var look = 0
    private var fit: CGFloat = 0
    private var isFitted = true
    private var lastTap = (time: 0.0, isEmpty: false)
    private lazy var mover = UIPanGestureRecognizer(target: self, action: #selector(moved(_:)))
    private lazy var holder = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
    /// A place waiting for a photo, a table or a chart was touched.
    var onAsk: (SlideItem) -> Void = { _ in }

    init(model: DeckModel) {
        self.model = model
        super.init(frame: .zero)
        clipsToBounds = true
        scroll.delegate = self
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.bouncesZoom = true
        scroll.delaysContentTouches = false
        addSubview(scroll)
        scroll.addSubview(stage)
        stage.addSubview(back)
        inkView.isUserInteractionEnabled = false
        inkView.layer.zPosition = 10_000
        stage.addSubview(inkView)
        stage.layer.shadowColor = UIColor.black.cgColor
        stage.layer.shadowOpacity = 0.10
        marks.isUserInteractionEnabled = false
        addSubview(marks)

        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        mover.maximumNumberOfTouches = 1
        holder.minimumPressDuration = 0.26
        holder.allowableMovement = 8
        let left = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:))), right = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))
        left.direction = .left
        right.direction = .right
        for gesture in [tap, mover, holder, left, right] as [UIGestureRecognizer] {
            gesture.delegate = self
            addGestureRecognizer(gesture)
        }
        scroll.panGestureRecognizer.require(toFail: mover)
        let other = SecondFinger { [weak self] in self?.alsoPick(at: $0) }
        other.delegate = self
        addGestureRecognizer(other)
        if model.canEdit { addInteraction(UIDropInteraction(delegate: self)) }
        slideChanged()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) isn't used") }

    // MARK: - Life

    override var canBecomeFirstResponder: Bool { true }
    private weak var navigation: UINavigationController?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else {
            navigation?.interactiveContentPopGestureRecognizer?.isEnabled = true
            return
        }
        // Moving something to the right isn't going back.
        var next: UIResponder? = self
        while let current = next, !(current is UINavigationController) { next = current.next }
        navigation = next as? UINavigationController ?? navigation
        navigation?.interactiveContentPopGestureRecognizer?.isEnabled = false
        becomeFirstResponder()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 40, bounds.height > 20 else { return }
        scroll.frame = bounds
        marks.frame = bounds
        paper?.frame = bounds
        let size = slideSize, edge: CGFloat = traitCollection.horizontalSizeClass == .compact ? 12 : 20
        let new = min((bounds.width - edge * 2) / size.width, (bounds.height - edge * 2) / size.height)
        // The keyboard takes most of a phone lying down: the slide keeps its size and moves instead.
        if field != nil, new < fit * 0.86 { center(); reveal(); return }
        guard abs(new - fit) > 0.0001 else { center(); return }
        fit = max(0.05, new)
        scroll.minimumZoomScale = fit
        scroll.maximumZoomScale = fit * 7
        if isFitted || scroll.zoomScale < fit { scroll.zoomScale = fit; isFitted = true }
        center()
        sharpen()
    }

    private var slideSize: CGSize { CGSize(width: model.setup.shape.width, height: model.setup.shape.height) }
    var zoom: CGFloat { max(0.01, scroll.zoomScale) }

    /// In the middle while it's smaller than the room there is.
    private func center() {
        let size = CGSize(width: slideSize.width * zoom, height: slideSize.height * zoom)
        let x = max(0, (bounds.width - size.width) / 2), y = max(0, (bounds.height - size.height) / 2)
        scroll.contentInset = UIEdgeInsets(top: y, left: x, bottom: field == nil ? y : max(y, bounds.height * 0.7), right: x)
        follow()
    }

    /// Everything over the slide goes where the slide goes.
    private func follow() {
        scroll.panGestureRecognizer.isEnabled = zoom > fit * 1.02 || field != nil
        placeField()
        mark()
    }

    private func slidePoint(_ point: CGPoint) -> CGPoint { CGPoint(x: (point.x + scroll.contentOffset.x) / zoom, y: (point.y + scroll.contentOffset.y) / zoom) }
    private func screen(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * zoom - scroll.contentOffset.x, y: point.y * zoom - scroll.contentOffset.y) }

    /// Painted again at the size it's seen, once it rests.
    private func sharpen() {
        let scale = zoom * traitCollection.displayScale
        back.sharpen(scale)
        for piece in pieces.values { piece.sharpen(scale) }
        shownInk = nil
        showInk()
        stage.layer.shadowRadius = 9 / zoom
        stage.layer.shadowOffset = CGSize(width: 0, height: 2 / zoom)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { scrollView === scroll ? stage : nil }
    func scrollViewDidScroll(_ scrollView: UIScrollView) { if scrollView === scroll { follow() } else { copyCamera() } }
    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        guard scrollView === scroll else { copyCamera(); return }
        isFitted = zoom < fit * 1.02
        center()
    }
    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        if zoom < fit * 1.06, scrollView === scroll { scroll.setZoomScale(fit, animated: true); isFitted = true }
        sharpen()
    }

    // MARK: - What the model asks

    private var painter: SlidePainter { model.painter(density: min(zoom * traitCollection.displayScale, 4)) }

    /// Shows the slide as it is now, touching only what's different.
    func slideChanged() {
        let slide = model.slide, painter = painter, size = slideSize
        var hasher = Hasher()
        hasher.combine(model.setup)
        hasher.combine(slide.layout)
        hasher.combine(slide.background)
        hasher.combine(SlidePainter.hasTitle(slide))
        hasher.combine(model.current)
        hasher.combine(painter.pictures.count)
        let look = hasher.finalize(), isNew = look != self.look
        self.look = look
        if stage.bounds.size != size {
            stage.bounds.size = size
            scroll.contentSize = CGSize(width: size.width * zoom, height: size.height * zoom)
            stage.center = CGPoint(x: size.width * zoom / 2, y: size.height * zoom / 2)
            fit = 0
            isFitted = true
            setNeedsLayout()
        }
        stage.layer.shadowPath = CGPath(rect: CGRect(origin: .zero, size: size), transform: nil)
        back.frame = CGRect(origin: .zero, size: size)
        inkView.frame = back.frame
        back.show(painter, number: model.index + 1, isNew: isNew)
        let scale = zoom * traitCollection.displayScale, isTitled = SlidePainter.hasTitle(slide)
        for (index, item) in slide.items.enumerated() {
            let piece = pieces[item.id] ?? {
                let new = SlidePiece()
                new.sharpen(scale)
                pieces[item.id] = new
                stage.addSubview(new)
                return new
            }()
            piece.show(item, painter, isTitled: isTitled, writes: model.writing != item.id, isNew: isNew)
            piece.layer.zPosition = CGFloat(index + 1)
            piece.onActivate = { [weak self] in self?.pick(item.id) }
        }
        let ids = Set(slide.items.map(\.id))
        for (id, piece) in pieces where !ids.contains(id) { piece.removeFromSuperview(); pieces[id] = nil }
        accessibilityElements = slide.items.compactMap { pieces[$0.id] }
        showInk()
        if let field, let item = model.writing.flatMap({ slide[$0] }) { field.restyle(item, painter) }
        placeField()
        mark()
    }

    private func showInk() {
        let ink = model.state.ink[model.current]
        if let paper {
            inkView.image = nil
            shownInk = nil
            if ink != paperInk {
                paperInk = ink
                paper.drawing = ink.flatMap { try? PKDrawing(data: $0) } ?? PKDrawing()
            }
        } else if ink != shownInk || ink == nil {
            shownInk = ink
            inkView.image = ink.flatMap { SlidePicture.inkImage($0, shape: model.setup.shape, scale: min(zoom * traitCollection.displayScale, 4)) }
        }
    }

    func selectionChanged() { mark() }

    // MARK: - Marks

    private func mark() {
        guard model.canEdit, model.writing == nil, !model.isDrawing else {
            // While it's written, a faint frame a little off the words.
            if let id = model.writing, let item = model.slide[id] { marks.show([outline(item, grown: 7)], grips: [], turner: nil, isFaint: true) } else { marks.show([], grips: [], turner: nil) }
            return
        }
        let picked = model.picked
        guard picked.count == 1, let item = picked.first else { marks.show(picked.map(outline), grips: [], turner: nil); return }
        if item.kind == .line {
            let ends = ends(of: item)
            marks.show([], grips: [screen(ends.0), screen(ends.1)], turner: nil)
            return
        }
        let corners = grips(of: item)
        marks.show([outline(item)], grips: hasSides(item) ? corners : Array(corners.prefix(4)), turner: turner(item))
    }

    private func frame(_ item: SlideItem) -> CGRect { model.setup.frame(of: item, in: model.slide.layout).cgRect }

    private func outline(_ item: SlideItem) -> CGPath { outline(item, grown: 0) }

    private func outline(_ item: SlideItem, grown: CGFloat) -> CGPath {
        let path = CGMutablePath()
        if grown > 0 {
            let r = frame(item), middle = CGPoint(x: r.midX, y: r.midY), big = r.insetBy(dx: -grown / zoom, dy: -grown / zoom)
            var way = CGAffineTransform(translationX: -scroll.contentOffset.x, y: -scroll.contentOffset.y).scaledBy(x: zoom, y: zoom).translatedBy(x: middle.x, y: middle.y).rotated(by: item.angle).translatedBy(x: -middle.x, y: -middle.y)
            return CGPath(roundedRect: big, cornerWidth: min(6 / zoom, big.width / 2), cornerHeight: min(6 / zoom, big.height / 2), transform: &way)
        }
        if item.kind == .line {
            let ends = ends(of: item)
            path.addLines(between: [screen(ends.0), screen(ends.1)])
        } else {
            path.addLines(between: grips(of: item).prefix(4).map { $0 })
            path.closeSubpath()
        }
        return path
    }

    /// The corners and then the middles of the sides, on screen, turned with the item.
    private func grips(of item: SlideItem) -> [CGPoint] {
        let r = frame(item)
        return [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY),
                CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.maxX, y: r.midY), CGPoint(x: r.midX, y: r.maxY), CGPoint(x: r.minX, y: r.midY)]
            .map { screen(Self.turn($0, item.angle, around: CGPoint(x: r.midX, y: r.midY))) }
    }

    /// Small things have only corners: there'd be no room to touch the rest.
    private func hasSides(_ item: SlideItem) -> Bool {
        let r = frame(item)
        return min(r.width, r.height) * zoom > 58 || item.kind == .text && r.width * zoom > 58
    }

    private func turner(_ item: SlideItem) -> CGPoint? {
        // What's in its place isn't there to be turned: one thing less over the slide.
        guard item.kind != .table, item.kind != .chart, item.role == nil || item.frame != nil || item.angle != 0 else { return nil }
        let r = frame(item), middle = CGPoint(x: r.midX, y: r.midY)
        let low = screen(Self.turn(CGPoint(x: r.midX, y: r.maxY), item.angle, around: middle)), way = CGPoint(x: -sin(item.angle), y: cos(item.angle))
        let below = CGPoint(x: low.x + way.x * 28, y: low.y + way.y * 28)
        if bounds.insetBy(dx: 8, dy: 8).contains(below) { return below }
        // Off the screen underneath: over it.
        let high = screen(Self.turn(CGPoint(x: r.midX, y: r.minY), item.angle, around: middle))
        return CGPoint(x: high.x - way.x * 28, y: high.y - way.y * 28)
    }

    private func ends(of item: SlideItem) -> (CGPoint, CGPoint) {
        let r = frame(item), ends = SlidePainter.ends(item, r), middle = CGPoint(x: r.midX, y: r.midY)
        return (Self.turn(ends.0, item.angle, around: middle), Self.turn(ends.1, item.angle, around: middle))
    }

    nonisolated static func turn(_ point: CGPoint, _ angle: Double, around center: CGPoint) -> CGPoint {
        guard angle != 0 else { return point }
        let dx = point.x - center.x, dy = point.y - center.y
        return CGPoint(x: center.x + dx * cos(angle) - dy * sin(angle), y: center.y + dx * sin(angle) + dy * cos(angle))
    }

    // MARK: - What's under a finger

    private func hits(_ item: SlideItem, _ point: CGPoint) -> Bool {
        let slop = 8 / zoom
        if item.kind == .line {
            let (a, b) = ends(of: item), length = max(1, hypot(b.x - a.x, b.y - a.y))
            let t = max(0, min(1, ((point.x - a.x) * (b.x - a.x) + (point.y - a.y) * (b.y - a.y)) / (length * length)))
            return hypot(point.x - a.x - (b.x - a.x) * t, point.y - a.y - (b.y - a.y) * t) < 16 / zoom
        }
        let r = frame(item), local = Self.turn(point, -item.angle, around: CGPoint(x: r.midX, y: r.midY))
        return r.insetBy(dx: -slop, dy: -slop).contains(local)
    }

    private func item(at point: CGPoint) -> SlideItem? {
        let items = model.slide.items.reversed()
        // Of two things one over the other, a shape lets through what's touched beyond its corners.
        return items.first { item in
            guard hits(item, point) else { return false }
            guard item.kind == .shape, item.shape != .rectangle else { return true }
            let r = frame(item), local = Self.turn(point, -item.angle, around: CGPoint(x: r.midX, y: r.midY))
            return SlidePainter.path(item, in: r.insetBy(dx: -6 / zoom, dy: -6 / zoom)).contains(local)
        }
    }

    // MARK: - Moving

    private struct Move {
        enum Kind { case items, corner(Int), turn, end(Int), marquee }
        var kind: Kind
        var start: Slide
        var from: CGPoint
        var ids: Set<UUID> = []
        var guides: [SlideGuide] = []
        var stop: Double?
        var hasMoved = false
    }

    private var move: Move?

    private func grip(at point: CGPoint) -> Move.Kind? {
        guard let item = model.single else { return nil }
        func near(_ other: CGPoint, _ reach: CGFloat) -> Bool { hypot(point.x - other.x, point.y - other.y) < reach }
        if item.kind == .line {
            let (a, b) = ends(of: item)
            if near(screen(b), 24) { return .end(1) }
            if near(screen(a), 24) { return .end(0) }
            return nil
        }
        if let turner = turner(item), near(turner, 22) { return .turn }
        let grips = grips(of: item), count = hasSides(item) ? 8 : 4
        // In something small the corners give way to moving it by its middle.
        let reach = min(22, max(10, min(frame(item).width, frame(item).height) * zoom * 0.3))
        return grips.prefix(count).firstIndex { near($0, reach) }.map { .corner($0) }
    }

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard !model.isDrawing else { return false }
        let point = gesture.location(in: self)
        if let field, field.frame.insetBy(dx: -10, dy: -10).contains(point), gesture is UISwipeGestureRecognizer || gesture === mover || gesture === holder { return false }
        if gesture === mover {
            guard model.canEdit else { return false }
            let from = CGPoint(x: point.x - mover.translation(in: self).x, y: point.y - mover.translation(in: self).y)
            if grip(at: from) != nil { return true }
            let hit = slidePoint(from)
            if model.picked.contains(where: { hits($0, hit) }) { return true }
            // With a mouse or a pencil anything moves at once; with a finger, first it's touched.
            return isPointer
        }
        if gesture === holder { return model.canEdit && move == nil }
        if gesture is UISwipeGestureRecognizer {
            return isFitted && move == nil && grip(at: point) == nil && !model.picked.contains { hits($0, slidePoint(point)) }
        }
        return true
    }

    private var isPointer = false

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if gesture === mover { isPointer = touch.type == .indirectPointer || touch.type == .pencil }
        if let field, let view = touch.view, view.isDescendant(of: field) { return false }
        return true
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        gesture is SecondFinger || other is SecondFinger
    }

    @objc private func moved(_ gesture: UIPanGestureRecognizer) {
        let point = gesture.location(in: self)
        if gesture.state == .began {
            let shift = gesture.translation(in: self)
            begin(at: CGPoint(x: point.x - shift.x, y: point.y - shift.y))
        }
        track(gesture.state, point)
    }

    /// Held: what's under the finger comes along, or, with nothing there, a frame opens to pick several.
    @objc private func held(_ gesture: UILongPressGestureRecognizer) {
        if gesture.state == .began {
            begin(at: gesture.location(in: self), isHeld: true)
            if Haptics.isEnabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        }
        track(gesture.state, gesture.location(in: self))
    }

    private func begin(at point: CGPoint, isHeld: Bool = false) {
        model.stopWriting()
        becomeFirstResponder()
        let from = slidePoint(point)
        var move = Move(kind: grip(at: point) ?? .marquee, start: model.slide, from: from)
        if case .marquee = move.kind {
            if model.picked.contains(where: { hits($0, from) }) {
                move.kind = .items
            } else if let hit = item(at: from) {
                model.selection = [hit.id]
                move.kind = .items
            } else {
                model.selection = []
            }
        }
        move.ids = model.selection
        model.isBusy = true
        self.move = move
    }

    private func track(_ state: UIGestureRecognizer.State, _ point: CGPoint) {
        guard move != nil else { return }
        switch state {
        case .changed: drag(to: slidePoint(point))
        case .ended: finish(at: slidePoint(point))
        case .cancelled, .failed:
            model.letGo()
            finish(at: slidePoint(point))
        default: break
        }
    }

    private func finish(at point: CGPoint) {
        guard let move else { return }
        self.move = nil
        marks.guides([])
        marks.marquee(nil)
        if case .marquee = move.kind, move.hasMoved {
            let rect = CGRect(x: min(point.x, move.from.x), y: min(point.y, move.from.y), width: abs(point.x - move.from.x), height: abs(point.y - move.from.y))
            model.selection = Set(model.slide.items.filter { Self.box(frame($0), $0.angle).intersects(rect) && !frame($0).contains(rect) }.map(\.id))
        }
        if case .corner = move.kind { model.livePicked { model.snugIfText(&$0) } }
        model.settle()
        model.isBusy = false
        for id in model.selection { pieces[id]?.sharpen(zoom * traitCollection.displayScale) }
        mark()
    }

    #if DEBUG
    fileprivate func pretendTouch(_ point: CGPoint, adds: Bool) { lastTap.time = 0; touched(at: screen(point), adds: adds) }
    /// Whether a finger put there would move something, or be left for turning slides.
    fileprivate func wouldMove(_ point: CGPoint) -> Bool { grip(at: screen(point)) != nil || model.picked.contains { hits($0, point) } }
    /// Where the handles are, on the slide.
    fileprivate func handles() -> (turner: CGPoint?, ends: (CGPoint, CGPoint)?) {
        guard let item = model.single else { return (nil, nil) }
        return (turner(item).map(slidePoint), item.kind == .line ? ends(of: item) : nil)
    }

    fileprivate func pretendDrag(_ from: CGPoint, _ to: CGPoint) {
        begin(at: screen(from))
        for step in 1...8 {
            let t = CGFloat(step) / 8
            drag(to: CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
        }
        finish(at: to)
    }
    #endif

    /// The upright rectangle something turned takes.
    nonisolated static func box(_ rect: CGRect, _ angle: Double) -> CGRect {
        guard angle != 0 else { return rect }
        let middle = CGPoint(x: rect.midX, y: rect.midY)
        let all = [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)].map { turn($0, angle, around: middle) }
        let xs = all.map(\.x), ys = all.map(\.y)
        return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }

    private func drag(to point: CGPoint) {
        guard var move else { return }
        move.hasMoved = true
        let shape = model.setup.shape, layout = move.start.layout, setup = model.setup
        let had = move.guides
        switch move.kind {
        case .items:
            var dx = point.x - move.from.x, dy = point.y - move.from.y
            let boxes = move.start.items.filter { move.ids.contains($0.id) }.map { Self.box(setup.frame(of: $0, in: layout).cgRect, $0.angle) }
            guard let first = boxes.first else { return }
            let box = boxes.dropFirst().reduce(first) { $0.union($1) }.offsetBy(dx: dx, dy: dy)
            let snap = SlideGuide.snap(box, to: targets(move), shape, within: 6 / zoom)
            dx += snap.shift.width
            dy += snap.shift.height
            move.guides = snap.guides
            let start = move.start, ids = move.ids
            model.live { slide in
                for index in slide.items.indices where ids.contains(slide.items[index].id) {
                    guard let item = start[slide.items[index].id] else { continue }
                    var frame = setup.frame(of: item, in: layout)
                    frame.x += dx
                    frame.y += dy
                    slide.items[index].frame = frame
                }
            }
        case .corner(let corner):
            guard let id = move.ids.first, let item = move.start[id] else { return }
            var at = point
            move.guides = []
            if item.angle == 0 {
                // The side being pulled lines up with what's around.
                let snap = SlideGuide.snap(point: point, x: ![4, 6].contains(corner), y: ![5, 7].contains(corner), to: targets(move), shape, within: 6 / zoom)
                at = snap.point
                if !keepsShape(item, corner) { move.guides = snap.guides }
            }
            let new = resized(item, corner: corner, to: at)
            model.live { $0[id] = new }
        case .turn:
            guard let id = move.ids.first, let item = move.start[id] else { return }
            let rect = setup.frame(of: item, in: layout).cgRect
            let way = atan2(point.y - rect.midY, point.x - rect.midX), from = atan2(move.from.y - rect.midY, move.from.x - rect.midX)
            var angle = (item.angle + way - from).remainder(dividingBy: 2 * .pi)
            let straight = (angle / (.pi / 4)).rounded() * .pi / 4, stop = abs(angle - straight) < 0.07 ? straight : nil
            if let stop { angle = stop.remainder(dividingBy: 2 * .pi) }
            if stop != nil, stop != move.stop { Haptics.tick() }
            move.stop = stop
            model.live { $0[id]?.angle = abs(angle) < 0.001 ? 0 : angle }
        case .end(let end):
            guard let id = move.ids.first, let item = move.start[id] else { return }
            let still = { () -> CGPoint in
                let rect = setup.frame(of: item, in: layout).cgRect, ends = SlidePainter.ends(item, rect), middle = CGPoint(x: rect.midX, y: rect.midY)
                return Self.turn(end == 0 ? ends.1 : ends.0, item.angle, around: middle)
            }()
            var at = point
            // Nearly flat or nearly upright, it's meant to be.
            if abs(at.y - still.y) < 7 / zoom { at.y = still.y } else if abs(at.x - still.x) < 7 / zoom { at.x = still.x }
            let isStraight = at.y == still.y || at.x == still.x
            if isStraight, move.stop == nil { Haptics.tick() }
            move.stop = isStraight ? 1 : nil
            let new = Self.line(item, from: end == 0 ? at : still, to: end == 0 ? still : at)
            model.live { $0[id] = new }
        case .marquee:
            let a = screen(move.from), b = screen(point)
            marks.marquee(CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)))
        }
        if move.guides.contains(where: { guide in !had.contains { $0.isSame(guide) } }) { Haptics.tick() }
        marks.guides(move.guides.map { guide in
            let a = guide.isUpright ? CGPoint(x: guide.at, y: guide.from) : CGPoint(x: guide.from, y: guide.at), b = guide.isUpright ? CGPoint(x: guide.at, y: guide.to) : CGPoint(x: guide.to, y: guide.at)
            return (screen(a), screen(b))
        })
        self.move = move
    }

    /// What's on the slide that isn't moving, to line up with.
    private func targets(_ move: Move) -> [CGRect] {
        move.start.items.filter { !move.ids.contains($0.id) && $0.kind != .line && !($0.isEmpty && $0.role != nil) }.map { Self.box(model.setup.frame(of: $0, in: move.start.layout).cgRect, $0.angle) }
    }

    /// A line between two points: which way it goes is kept in its turn and its slope.
    static func line(_ item: SlideItem, from a: CGPoint, to b: CGPoint) -> SlideItem {
        var item = item
        item.frame = BoardRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
        let isBack = b.x < a.x
        item.angle = isBack ? .pi : 0
        item.isRising = isBack ? b.y > a.y : b.y < a.y
        return item
    }

    private func keepsShape(_ item: SlideItem, _ corner: Int) -> Bool { corner < 4 && (item.kind == .picture && item.role == nil || item.kind == .shape && item.shape != .rectangle && item.shape != .pill || item.kind == .picture) }

    /// Pulled by a corner or a side, what's opposite staying where it is.
    private func resized(_ item: SlideItem, corner: Int, to point: CGPoint) -> SlideItem {
        var item = item
        let rect = model.setup.frame(of: item, in: model.slide.layout).cgRect, middle = CGPoint(x: rect.midX, y: rect.midY)
        let local = Self.turn(point, -item.angle, around: middle)
        // -1: the left or top side moves; 1: the right or bottom; 0: neither.
        let sx: CGFloat = [0, 3, 7].contains(corner) ? -1 : [1, 2, 5].contains(corner) ? 1 : 0, sy: CGFloat = [0, 1, 4].contains(corner) ? -1 : [2, 3, 6].contains(corner) ? 1 : 0
        let fixed = CGPoint(x: sx < 0 ? rect.maxX : rect.minX, y: sy < 0 ? rect.maxY : rect.minY)
        let least: CGFloat = item.kind == .text ? 40 : 16
        var width = sx == 0 ? rect.width : max(least, (local.x - fixed.x) * sx), height = sy == 0 ? rect.height : max(item.kind == .text ? 20 : least, (local.y - fixed.y) * sy)
        if keepsShape(item, corner), rect.width > 0, rect.height > 0 {
            let scale = max(width / rect.width, height / rect.height)
            width = rect.width * scale
            height = rect.height * scale
        }
        let new = CGRect(x: sx < 0 ? rect.maxX - width : rect.minX, y: sy < 0 ? rect.maxY - height : rect.minY, width: width, height: height)
        // Turned things turn around their middle, which has moved: the far corner is put back.
        let anchor = CGPoint(x: sx == 0 ? rect.midX : fixed.x, y: sy == 0 ? rect.midY : fixed.y), was = Self.turn(anchor, item.angle, around: middle), now = Self.turn(anchor, item.angle, around: CGPoint(x: new.midX, y: new.midY))
        item.frame = BoardRect(slide: new.offsetBy(dx: was.x - now.x, dy: was.y - now.y))
        return item
    }

    // MARK: - Touching

    @objc private func tapped(_ gesture: UITapGestureRecognizer) { touched(at: gesture.location(in: self), adds: !gesture.modifierFlags.isDisjoint(with: [.command, .shift])) }

    private func touched(at point: CGPoint, adds: Bool) {
        let at = slidePoint(point), now = CACurrentMediaTime()
        let isSecond = now - lastTap.time < 0.32
        let hit = item(at: at)
        defer { lastTap = (now, hit == nil) }
        if model.writing != nil, hit?.id != model.writing { model.stopWriting() }
        becomeFirstResponder()
        guard let hit else {
            if isSecond, lastTap.isEmpty { zoomAround(at) }
            model.selection = []
            return
        }
        guard model.canEdit else { if isSecond { zoomAround(at) }; return }
        if adds { toggle(hit.id); return }
        if hit.isEmpty, hit.kind != .text {
            model.selection = [hit.id]
            onAsk(hit)
            return
        }
        // A place that's waiting for words is written at once; what has something, with a second touch.
        if hit.kind == .text, hit.isEmpty { model.write(in: hit.id); return }
        guard model.selection == [hit.id] else { model.selection = [hit.id]; Haptics.tick(); return }
        switch hit.kind {
        case .text, .shape:
            model.write(in: hit.id)
            field?.placeCaret(at: point, in: self)
        case .table, .chart: onAsk(hit)
        default: break
        }
    }

    private func pick(_ id: UUID) {
        guard let item = model.slide[id] else { return }
        if item.isEmpty, item.kind != .text { onAsk(item) } else if model.selection == [id] || item.isEmpty { model.write(in: id) } else { model.selection = [id] }
    }

    private func toggle(_ id: UUID) {
        if model.selection.contains(id) { model.selection.remove(id) } else { model.selection.insert(id) }
        Haptics.tick()
    }

    /// Another finger touches while one holds something: that comes too.
    private func alsoPick(at point: CGPoint) {
        guard model.canEdit, !model.isDrawing, model.writing == nil, let hit = item(at: slidePoint(point)), !model.selection.isEmpty, move?.hasMoved != true else { return }
        toggle(hit.id)
        move?.ids = model.selection
    }

    private func zoomAround(_ point: CGPoint) {
        if isFitted {
            let size = CGSize(width: bounds.width / (fit * 2.2), height: bounds.height / (fit * 2.2))
            scroll.zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
        } else { fitAgain() }
    }

    func fitAgain() {
        isFitted = true
        scroll.setZoomScale(fit, animated: !UIAccessibility.isReduceMotionEnabled)
    }

    @objc private func swiped(_ gesture: UISwipeGestureRecognizer) {
        let step = gesture.direction == .left ? 1 : -1
        guard model.state.order.indices.contains(model.index + step) else { return }
        if !UIAccessibility.isReduceMotionEnabled {
            let push = CATransition()
            push.type = .push
            push.subtype = step > 0 ? .fromRight : .fromLeft
            push.duration = 0.26
            push.timingFunction = CAMediaTimingFunction(name: .easeOut)
            stage.layer.add(push, forKey: "turn")
        }
        model.turn(by: step)
    }

    // MARK: - Writing

    var words: [SlideParagraph]? { field?.words }

    func beginWriting(_ id: UUID, selectingAll: Bool) {
        endWriting()
        guard let item = model.slide[id] else { return }
        let field = SlideField(model: model)
        self.field = field
        insertSubview(field, belowSubview: marks)
        slideChanged()
        field.begin(item, painter, zoom: zoom)
        placeField()
        field.becomeFirstResponder()
        if selectingAll { field.selectAll(nil) }
        center()
        setNeedsLayout()
    }

    func endWriting() {
        guard let field else { return }
        self.field = nil
        field.close()
        field.removeFromSuperview()
        becomeFirstResponder()
        fit = 0
        isFitted = true
        setNeedsLayout()
    }

    /// The field lies on the item it writes, as big as it's seen and turned with it.
    private func placeField() {
        guard let field, let item = model.writing.flatMap({ model.slide[$0] }) else { return }
        let rect = frame(item), room = SlidePainter.room(item, in: rect), middle = CGPoint(x: rect.midX, y: rect.midY)
        field.zoom = zoom
        field.fit(width: room.width * zoom)
        let height = max(field.tall / zoom, 8), top = SlideWords.top(painter.style(item).anchor, height, in: room)
        let center = screen(Self.turn(CGPoint(x: room.midX, y: top + height / 2), item.angle, around: middle))
        field.transform = .identity
        field.bounds = CGRect(x: 0, y: 0, width: (room.width * zoom).rounded(.up), height: height * zoom)
        field.center = center
        field.transform = CGAffineTransform(rotationAngle: item.angle)
    }

    /// The line being written stays in sight over the keyboard.
    func reveal() {
        guard let field, let caret = field.selectedTextRange.map({ field.caretRect(for: $0.end) }), caret.minY.isFinite, bounds.height > 30 else { return }
        let rect = field.convert(caret, to: self), room = bounds.insetBy(dx: 0, dy: min(12, bounds.height * 0.1))
        var shift: CGFloat = 0
        if rect.maxY > room.maxY { shift = rect.maxY - room.maxY } else if rect.minY < room.minY { shift = rect.minY - room.minY }
        guard abs(shift) > 1 else { return }
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: max(-scroll.contentInset.top, scroll.contentOffset.y + shift)), animated: true)
    }

    // MARK: - Drawing by hand

    var ink: PKTool = PKInkingTool(.pen, color: .black, width: 4) { didSet { paper?.tool = ink } }

    func drawingChanged() {
        if model.isDrawing {
            guard paper == nil else { return }
            let paper = PKCanvasView(frame: bounds)
            paper.backgroundColor = .clear
            paper.isOpaque = false
            // Black is black on a slide, whatever the device's colors.
            paper.overrideUserInterfaceStyle = .light
            paper.drawingPolicy = UIDevice.current.userInterfaceIdiom == .pad ? .default : .anyInput
            paper.contentInsetAdjustmentBehavior = .never
            paper.showsVerticalScrollIndicator = false
            paper.showsHorizontalScrollIndicator = false
            paper.minimumZoomScale = fit
            paper.maximumZoomScale = fit * 7
            paper.tool = ink
            paperInk = nil
            paper.drawing = model.state.ink[model.current].flatMap { try? PKDrawing(data: $0) } ?? PKDrawing()
            paperInk = model.state.ink[model.current]
            insertSubview(paper, belowSubview: marks)
            // Its size first and then its zoom: the other way round it only paints a corner.
            paper.contentSize = slideSize
            paper.zoomScale = zoom
            paper.contentInset = scroll.contentInset
            paper.contentOffset = scroll.contentOffset
            paper.delegate = self
            self.paper = paper
            model.selection = []
        } else {
            paper?.removeFromSuperview()
            paper = nil
        }
        shownInk = nil
        showInk()
        mark()
    }

    /// While it's drawn on, the drawing canvas is the one that's pinched, and the slide follows.
    private func copyCamera() {
        guard let paper, abs(paper.zoomScale - zoom) > 0.0005 || paper.contentOffset != scroll.contentOffset else { return }
        if abs(paper.zoomScale - zoom) > 0.0005 {
            scroll.zoomScale = paper.zoomScale
            paper.contentInset = scroll.contentInset
        }
        scroll.contentOffset = paper.contentOffset
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard canvasView === paper else { return }
        let data = canvasView.drawing.strokes.isEmpty ? nil : canvasView.drawing.dataRepresentation()
        guard data != paperInk else { return }
        paperInk = data
        model.setInk(canvasView.drawing)
    }

    // MARK: - Keys

    override var keyCommands: [UIKeyCommand]? {
        guard field == nil else { return nil }
        func key(_ input: String, _ flags: UIKeyModifierFlags = [], _ action: Selector) -> UIKeyCommand {
            let command = UIKeyCommand(input: input, modifierFlags: flags, action: action)
            command.wantsPriorityOverSystemBehavior = true
            return command
        }
        var all = [UIKeyCommand.inputLeftArrow, UIKeyCommand.inputRightArrow, UIKeyCommand.inputUpArrow, UIKeyCommand.inputDownArrow].map { key($0, [], #selector(arrowKey(_:))) }
        guard model.canEdit else { return all }
        all += [UIKeyCommand.inputLeftArrow, UIKeyCommand.inputRightArrow, UIKeyCommand.inputUpArrow, UIKeyCommand.inputDownArrow].map { key($0, .shift, #selector(arrowKey(_:))) }
        all += [key(UIKeyCommand.inputDelete, [], #selector(deleteKey)), key("\u{8}", [], #selector(deleteKey)), key("d", .command, #selector(duplicateKey)), key("z", .command, #selector(undoKey)),
                key("z", [.command, .shift], #selector(redoKey)), key("\r", [], #selector(returnKey)), key(UIKeyCommand.inputEscape, [], #selector(escapeKey))]
        return all
    }

    @objc private func arrowKey(_ command: UIKeyCommand) {
        let step: Double = command.modifierFlags.contains(.shift) ? 10 : 1
        let way: (Double, Double) = switch command.input {
        case UIKeyCommand.inputLeftArrow: (-1, 0)
        case UIKeyCommand.inputRightArrow: (1, 0)
        case UIKeyCommand.inputUpArrow: (0, -1)
        default: (0, 1)
        }
        if model.selection.isEmpty { model.turn(by: way.0 + way.1 > 0 ? 1 : -1) } else { model.shift(way.0 * step, way.1 * step) }
    }

    @objc private func deleteKey() { if model.selection.isEmpty { model.delete(model.current) } else { model.deletePicked() } }
    @objc private func duplicateKey() { if model.selection.isEmpty { model.duplicate(model.current) } else { model.duplicatePicked() } }
    @objc private func undoKey() { model.undo() }
    @objc private func redoKey() { model.redo() }
    @objc private func returnKey() { if let item = model.single { model.write(in: item.id) } }
    @objc private func escapeKey() { if model.isDrawing { model.isDrawing = false } else { model.selection = [] } }

    override func selectAll(_ sender: Any?) { model.selection = Set(model.slide.items.map(\.id)) }
    override func copy(_ sender: Any?) { if model.selection.isEmpty { model.copy(model.current) } else { model.copyPicked() } }
    override func cut(_ sender: Any?) { model.copyPicked(); model.deletePicked() }
    override func paste(_ sender: Any?) { model.paste() }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        switch action {
        case #selector(copy(_:)): true
        case #selector(cut(_:)): model.canEdit && !model.selection.isEmpty
        case #selector(paste(_:)): model.canEdit && model.canPaste
        case #selector(selectAll(_:)): model.canEdit
        default: super.canPerformAction(action, withSender: sender)
        }
    }

    // MARK: - Dropping

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: any UIDropSession) -> Bool { session.canLoadObjects(ofClass: UIImage.self) || session.canLoadObjects(ofClass: NSString.self) }
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: any UIDropSession) -> UIDropProposal { UIDropProposal(operation: .copy) }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: any UIDropSession) {
        let at = slidePoint(session.location(in: self)), target = item(at: at).flatMap { $0.kind == .picture ? $0.id : nil }
        if session.canLoadObjects(ofClass: UIImage.self) {
            session.loadObjects(ofClass: UIImage.self) { [weak self] objects in
                for (index, object) in objects.enumerated() { if let image = object as? UIImage { self?.model.addPicture(image, replacing: index == 0 ? target : nil) } }
            }
        } else {
            session.loadObjects(ofClass: NSString.self) { [weak self] objects in
                if let text = objects.first as? String, !text.isEmpty { self?.model.addText(text) }
            }
        }
    }
}

#if DEBUG
extension DeckCanvas {
    /// Drags from one point of the slide to another by the same way a finger does.
    func pretend(_ from: CGPoint, _ to: CGPoint) {
        layoutIfNeeded()
        pretendDrag(from, to)
    }

    func pretend(touch point: CGPoint, adds: Bool = false) { layoutIfNeeded(); pretendTouch(point, adds: adds) }
    func moves(_ point: CGPoint) -> Bool { wouldMove(point) }
    var turner: CGPoint? { handles().turner }
    var lineEnds: (CGPoint, CGPoint)? { handles().ends }
}
#endif

// MARK: - Lining up

/// A line that shows two things are level.
struct SlideGuide {
    var isUpright: Bool
    var at: CGFloat, from: CGFloat, to: CGFloat

    func isSame(_ other: SlideGuide) -> Bool { isUpright == other.isUpright && abs(at - other.at) < 0.5 }

    /// The lines worth stopping at in one direction: the slide's edges, middle and margins, and those of what's on it.
    private static func lines(_ others: [CGRect], _ shape: DeckShape, isUpright: Bool) -> [(at: CGFloat, low: CGFloat, high: CGFloat)] {
        let long = isUpright ? shape.width : shape.height, across = isUpright ? shape.height : shape.width, margin: CGFloat = isUpright ? (shape == .wide ? 60 : 44) : 44
        let stops: [CGFloat] = [0, margin, CGFloat(long) / 2, CGFloat(long) - margin, CGFloat(long)]
        var all: [(at: CGFloat, low: CGFloat, high: CGFloat)] = stops.map { ($0, 0, CGFloat(across)) }
        for rect in others {
            for at in isUpright ? [rect.minX, rect.midX, rect.maxX] : [rect.minY, rect.midY, rect.maxY] { all.append((at, isUpright ? rect.minY : rect.minX, isUpright ? rect.maxY : rect.maxX)) }
        }
        return all
    }

    static func snap(_ box: CGRect, to others: [CGRect], _ shape: DeckShape, within reach: CGFloat) -> (shift: CGSize, guides: [SlideGuide]) {
        var shift = CGSize.zero, guides: [SlideGuide] = []
        for isUpright in [true, false] {
            let mine = isUpright ? [box.midX, box.minX, box.maxX] : [box.midY, box.minY, box.maxY]
            let lines = lines(others, shape, isUpright: isUpright)
            // The middle of the slide is what's usually looked for: it wins over an edge a hair closer.
            let middle = (isUpright ? shape.width : shape.height) / 2 - mine[0]
            guard let best = abs(middle) < reach ? middle : mine.flatMap({ m in lines.map { $0.at - m } }).min(by: { abs($0) < abs($1) }), abs(best) < reach else { continue }
            if isUpright { shift.width = best } else { shift.height = best }
            for line in lines where mine.contains(where: { abs($0 + best - line.at) < 0.4 }) {
                guides.append(SlideGuide(isUpright: isUpright, at: line.at, from: min(line.low, isUpright ? box.minY : box.minX), to: max(line.high, isUpright ? box.maxY : box.maxX)))
            }
        }
        return (shift, guides)
    }

    static func snap(point: CGPoint, x: Bool, y: Bool, to others: [CGRect], _ shape: DeckShape, within reach: CGFloat) -> (point: CGPoint, guides: [SlideGuide]) {
        var point = point, guides: [SlideGuide] = []
        for isUpright in [true, false] where isUpright ? x : y {
            let mine = isUpright ? point.x : point.y
            guard let line = lines(others, shape, isUpright: isUpright).min(by: { abs($0.at - mine) < abs($1.at - mine) }), abs(line.at - mine) < reach else { continue }
            if isUpright { point.x = line.at } else { point.y = line.at }
            guides.append(SlideGuide(isUpright: isUpright, at: line.at, from: min(line.low, isUpright ? point.y : point.x), to: max(line.high, isUpright ? point.y : point.x)))
        }
        return (point, guides)
    }
}

// MARK: - What's drawn

/// The background, what the theme paints on it, the number and the footer.
private final class SlideBack: UIView {
    private var painter: SlidePainter?
    private var number = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = true
        contentMode = .redraw
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) isn't used") }

    func show(_ painter: SlidePainter, number: Int, isNew: Bool) {
        self.painter = painter
        if isNew || number != self.number { self.number = number; setNeedsDisplay() }
    }

    func sharpen(_ scale: CGFloat) {
        let scale = min(scale, 5)
        if abs(contentScaleFactor - scale) > 0.01 { contentScaleFactor = scale; setNeedsDisplay() }
    }

    override func draw(_ rect: CGRect) {
        guard let painter, let context = UIGraphicsGetCurrentContext() else { return }
        painter.paintBack(in: context)
        painter.paintFoot(number, in: context)
    }
}

/// One thing on the slide, in its place.
private final class SlidePiece: UIView {
    private var item: SlideItem?
    private var painter: SlidePainter?
    private var isTitled = false
    private var writes = true
    var onActivate: () -> Void = {}

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) isn't used") }

    override func accessibilityActivate() -> Bool { onActivate(); return true }

    /// Room around it for lines, arrowheads and letters that lean out.
    private static let bleed: CGFloat = 24

    func show(_ new: SlideItem, _ painter: SlidePainter, isTitled: Bool, writes: Bool, isNew: Bool) {
        let old = item, rect = painter.frame(new)
        self.painter = painter
        item = new
        let size = CGSize(width: rect.width + Self.bleed * 2, height: rect.height + Self.bleed * 2)
        transform = .identity
        if bounds.size != size { bounds = CGRect(origin: .zero, size: size) }
        center = CGPoint(x: rect.midX, y: rect.midY)
        transform = CGAffineTransform(rotationAngle: new.angle)
        alpha = max(0, new.opacity)
        // Only moved: it's already painted.
        var same = old
        same?.frame = new.frame
        same?.angle = new.angle
        same?.opacity = new.opacity
        if isNew || same != new || isTitled != self.isTitled || writes != self.writes { setNeedsDisplay() }
        self.isTitled = isTitled
        self.writes = writes
        accessibilityLabel = Self.name(new)
    }

    private static func name(_ item: SlideItem) -> String {
        let words = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !words.isEmpty { return words }
        return switch item.kind {
        case .text: SlidePainter.hint(item.role) ?? String(localized: "Text")
        case .shape: String(localized: "Shape")
        case .line: item.hasHead ? String(localized: "Arrow") : String(localized: "Line")
        case .picture: String(localized: "Photo")
        case .table: String(localized: "Table")
        case .chart: String(localized: "Chart")
        }
    }

    func sharpen(_ scale: CGFloat) {
        let scale = min(scale, 4200 / max(1, bounds.width, bounds.height))
        if abs(contentScaleFactor - scale) > 0.01 { contentScaleFactor = scale; setNeedsDisplay() }
    }

    override func draw(_ rect: CGRect) {
        guard let item, let painter, let context = UIGraphicsGetCurrentContext() else { return }
        painter.paint(item, on: bounds.insetBy(dx: Self.bleed, dy: Self.bleed), in: context, isTitled: isTitled, writes: writes)
    }
}

/// Over the slide: what's picked, the corners to pull, the handle to turn, guides and the frame that picks several.
private final class SlideMarks: UIView {
    private let frames = CAShapeLayer(), lines = CAShapeLayer(), picker = CAShapeLayer()
    private var dots: [CALayer] = []
    private let turner = UIImageView(image: UIImage(systemName: "arrow.trianglehead.2.clockwise.rotate.90", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)))

    override init(frame: CGRect) {
        super.init(frame: frame)
        for layer in [frames, lines, picker] {
            layer.fillColor = nil
            layer.lineWidth = 1.5
            self.layer.addSublayer(layer)
        }
        lines.lineWidth = 1
        turner.contentMode = .center
        turner.frame.size = CGSize(width: 26, height: 26)
        turner.layer.cornerRadius = 13
        turner.layer.shadowOpacity = 0.22
        turner.layer.shadowRadius = 2.5
        turner.layer.shadowOffset = CGSize(width: 0, height: 1)
        turner.isHidden = true
        addSubview(turner)
        paint()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: SlideMarks, _) in view.paint() }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) isn't used") }

    private func paint() {
        let blue = UIColor(Theme.accent).resolvedColor(with: traitCollection)
        for layer in [frames, lines, picker] { layer.strokeColor = blue.cgColor }
        picker.fillColor = blue.withAlphaComponent(0.12).cgColor
        turner.backgroundColor = .white
        turner.tintColor = blue
        for dot in dots { dot.borderColor = blue.cgColor }
    }

    private func still(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    func show(_ outlines: [CGPath], grips: [CGPoint], turner place: CGPoint?, isFaint: Bool = false) {
        still {
            frames.opacity = isFaint ? 0.35 : 1
            let path = CGMutablePath()
            for outline in outlines { path.addPath(outline) }
            frames.path = path
            while dots.count < grips.count {
                let dot = CALayer()
                dot.backgroundColor = UIColor.white.cgColor
                dot.borderColor = frames.strokeColor
                dot.borderWidth = 1.5
                dot.shadowOpacity = 0.16
                dot.shadowRadius = 1.5
                dot.shadowOffset = CGSize(width: 0, height: 1)
                layer.addSublayer(dot)
                dots.append(dot)
            }
            for (index, dot) in dots.enumerated() {
                dot.isHidden = index >= grips.count
                guard index < grips.count else { continue }
                let side: CGFloat = index < 4 ? 12 : 9
                dot.bounds = CGRect(x: 0, y: 0, width: side, height: side)
                dot.cornerRadius = side / 2
                dot.position = grips[index]
            }
            turner.isHidden = place == nil
            if let place { turner.center = place }
        }
    }

    func guides(_ all: [(CGPoint, CGPoint)]) {
        still {
            let path = CGMutablePath()
            for (a, b) in all { path.addLines(between: [a, b]) }
            lines.path = path
        }
    }

    func marquee(_ rect: CGRect?) { still { picker.path = rect.map { CGPath(roundedRect: $0, cornerWidth: 4, cornerHeight: 4, transform: nil) } } }
}

/// Feels a second finger that touches while another one holds, without taking anything from the rest.
private final class SecondFinger: UIGestureRecognizer {
    private let onTouch: (CGPoint) -> Void
    private var first: (touch: UITouch, time: TimeInterval)?
    private var second: (touch: UITouch, at: CGPoint, time: TimeInterval)?

    init(_ onTouch: @escaping (CGPoint) -> Void) {
        self.onTouch = onTouch
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesEnded = false
    }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            if let first { if touch.timestamp - first.time > 0.2 { second = (touch, touch.location(in: view), touch.timestamp) } } else { first = (touch, touch.timestamp) }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if let second, touches.contains(second.touch) {
            let at = second.touch.location(in: view)
            if hypot(at.x - second.at.x, at.y - second.at.y) < 12, second.touch.timestamp - second.time < 0.4 { onTouch(at) }
            self.second = nil
        }
        if let first, touches.contains(first.touch) { forget() }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { forget() }
    override func reset() { forget() }

    private func forget() {
        first = nil
        second = nil
        if state == .possible { state = .failed }
    }
}
#endif
