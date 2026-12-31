#if os(iOS)
import JotfolkCore
import JotfolkDesign
import PencilKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// The board on screen: its paper, what lies on it and, over that, the ink. The ink's canvas is
// what scrolls and zooms; everything else follows it, point for point.

/// The board has no edges anyone reaches: the ink's canvas is this far across, with the board's
/// origin in its middle.
private let reach: CGFloat = 8192

final class BoardView: UIView {
    let model: BoardModel
    let ink = InkCanvas()
    private let paper = BoardPaperView()
    private let table = UIView()
    private let marks = BoardMarks()
    private var pieces: [UUID: BoardPiece] = [:]
    private var arrows: [UUID: BoardArrow] = [:]

    private var field: BoardField?
    private var shownInk = PKDrawing()
    private var beforeStroke: PKDrawing?
    private var hasCamera = false
    private var flight: Flight?
    private var keyboard: CGFloat = 0
    /// Where this board was last left, for as long as the app is open.
    private static var cameras: [UUID: (center: CGPoint, zoom: CGFloat)] = [:]

    private lazy var drag = DragWatcher(may: { [weak self] in self?.mayDrag ?? false }) { [weak self] phase, at in self?.moved(phase, at) }
    private lazy var tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
    private lazy var doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTapped))
    private lazy var press = UILongPressGestureRecognizer(target: self, action: #selector(pressed))
    private lazy var holding = HoldWatcher { [weak self] points in self?.held(points) }
    private var touchDown = CGPoint.zero
    private var touchIsPencil = false
    private var move: Move?

    override init(frame: CGRect) { fatalError("init(frame:) is not used") }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    init(model: BoardModel) {
        self.model = model
        super.init(frame: .zero)
        clipsToBounds = true
        table.isUserInteractionEnabled = false
        table.layer.anchorPoint = .zero
        marks.isUserInteractionEnabled = false
        marks.backgroundColor = .clear
        for view in [paper, table, ink, marks] as [UIView] { addSubview(view) }

        ink.backgroundColor = .clear
        ink.isOpaque = false
        ink.delegate = self
        ink.minimumZoomScale = 0.12
        ink.maximumZoomScale = 6
        ink.bouncesZoom = false
        ink.bounces = false
        ink.showsHorizontalScrollIndicator = false
        ink.showsVerticalScrollIndicator = false
        ink.contentInsetAdjustmentBehavior = .never
        ink.scrollsToTop = false
        ink.contentSize = CGSize(width: reach * 2, height: reach * 2)
        ink.topEdgeEffect.isHidden = true
        ink.bottomEdgeEffect.isHidden = true
        ink.accessibilityLabel = String(localized: "Drawing")

        for gesture in [drag, tap, doubleTap, press, holding] as [UIGestureRecognizer] {
            gesture.delegate = self
            (gesture === holding ? ink : self).addGestureRecognizer(gesture)
        }
        doubleTap.numberOfTapsRequired = 2
        press.minimumPressDuration = 0.35
        holding.lifted = { [weak self] in if self?.model.isDown == true { self?.model.isDown = false } }
        ink.yields = { [weak self] in self?.mayDrag ?? false }

        let pencil = UIPencilInteraction()
        pencil.delegate = self
        addInteraction(pencil)
        addInteraction(UIDropInteraction(delegate: self))

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: BoardView, _: UITraitCollection) in view.repaint() }
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardMoved), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)

        paperChanged()
        show(model.drawing)
        boardChanged()
        toolChanged()
    }

    // MARK: - Life

    override var canBecomeFirstResponder: Bool { true }
    override var undoManager: UndoManager? { model.undoManager }

    private weak var navigation: UINavigationController?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else {
            navigation?.interactiveContentPopGestureRecognizer?.isEnabled = true
            flight?.stop()
            return
        }
        // A stroke to the right is a stroke, not the way back.
        var next: UIResponder? = self
        while let current = next, !(current is UINavigationController) { next = current.next }
        navigation = next as? UINavigationController ?? navigation
        navigation?.interactiveContentPopGestureRecognizer?.isEnabled = false
        becomeFirstResponder()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }
        // Where it was looking before: the view already has its new size.
        let middle = hasCamera && ink.bounds.size != bounds.size ? Self.cameras[model.block.uuid]?.center : nil
        ink.frame = bounds
        marks.frame = bounds
        if !hasCamera {
            hasCamera = true
            if let last = Self.cameras[model.block.uuid] {
                look(at: last.center, zoom: last.zoom)
            } else if BoardPicture.bounds(model.board, model.drawing) != nil {
                fit(animated: false, atMost: 1)
            } else {
                look(at: .zero, zoom: 1)
            }
        } else if let middle {
            // Turned, or shared with another app: the same spot stays in the middle.
            if isFitted { fit(animated: false, atMost: 1) } else { look(at: middle, zoom: ink.zoomScale) }
        }
        follow()
    }

    // MARK: - The camera

    var zoom: CGFloat { max(0.01, ink.zoomScale) }

    /// The part of the screen the panels leave free.
    private var clear: CGRect {
        let compact = traitCollection.horizontalSizeClass == .compact
        return bounds.inset(by: UIEdgeInsets(top: safeAreaInsets.top + 12, left: 16 + safeAreaInsets.left, bottom: max(keyboard + 12, safeAreaInsets.bottom + (compact ? 128 : 112)), right: 16 + safeAreaInsets.right))
    }

    var middle: BoardPoint { BoardPoint(board(CGPoint(x: clear.midX, y: clear.midY))) }

    private func board(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x + ink.contentOffset.x) / zoom - reach, y: (point.y + ink.contentOffset.y) / zoom - reach)
    }

    private func screen(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x + reach) * zoom - ink.contentOffset.x, y: (point.y + reach) * zoom - ink.contentOffset.y)
    }

    private func screen(_ rect: CGRect) -> CGRect {
        CGRect(origin: screen(rect.origin), size: CGSize(width: rect.width * zoom, height: rect.height * zoom))
    }

    /// Puts a point of the board in the middle of the free part of the screen.
    private func look(at point: CGPoint, zoom: CGFloat) {
        let zoom = min(ink.maximumZoomScale, max(ink.minimumZoomScale, zoom))
        if abs(ink.zoomScale - zoom) > 0.0001 { ink.zoomScale = zoom }
        let size = CGSize(width: reach * 2 * zoom, height: reach * 2 * zoom)
        if abs(ink.contentSize.width - size.width) > 1 { ink.contentSize = size }
        ink.contentOffset = CGPoint(
            x: min(max(0, (point.x + reach) * zoom - clear.midX), size.width - bounds.width),
            y: min(max(0, (point.y + reach) * zoom - clear.midY), size.height - bounds.height)
        )
        follow()
    }

    private func fly(to point: CGPoint, zoom: CGFloat, animated: Bool = true) {
        flight?.stop()
        isFitted = false
        guard animated, !UIAccessibility.isReduceMotionEnabled, window != nil else { look(at: point, zoom: zoom); settle(); return }
        let from = middle.cg, start = self.zoom
        flight = Flight(duration: 0.42) { [weak self] t in
            // Zoom by ratio, so it feels even all the way.
            self?.look(at: CGPoint(x: from.x + (point.x - from.x) * t, y: from.y + (point.y - from.y) * t), zoom: start * pow(zoom / start, t))
        } done: { [weak self] in self?.settle() }
    }

    func fit(animated: Bool, atMost: CGFloat = 1.6) {
        guard let rect = BoardPicture.bounds(model.board, model.drawing) else { fly(to: .zero, zoom: 1, animated: animated); return }
        let zoom = min(atMost, clear.width / max(40, rect.width + 24), clear.height / max(40, rect.height + 24))
        fly(to: CGPoint(x: rect.midX, y: rect.midY), zoom: zoom, animated: animated)
        isFitted = true
    }

    /// Everything is in sight, and nobody has moved the board since.
    private var isFitted = false

    #if DEBUG
    func show(at point: CGPoint) { fly(to: point, zoom: zoom) }
    #endif

    func zoomTo(_ value: CGFloat) { fly(to: middle.cg, zoom: value) }

    /// Everything goes where the ink goes.
    private func follow() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let zoom = zoom, offset = ink.contentOffset
        table.transform = CGAffineTransform(a: zoom, b: 0, c: 0, d: zoom, tx: 0, ty: 0)
        table.layer.position = CGPoint(x: reach * zoom - offset.x, y: reach * zoom - offset.y)
        paper.follow(origin: table.layer.position, zoom: zoom, in: bounds)
        CATransaction.commit()
        placeField()
        mark()
        if hasCamera { Self.cameras[model.block.uuid] = (middle.cg, zoom) }
        if abs(model.zoom - zoom) > 0.004 { model.zoom = zoom }
    }

    /// Once the camera rests, everything is painted at the size it's seen.
    private func settle() {
        for piece in pieces.values { piece.sharpen(zoom) }
        for arrow in arrows.values { arrow.sharpen(zoom) }
        paper.settle(zoom)
        follow()
    }

    // MARK: - What the model asks

    func paperChanged() {
        let tone = model.board.tone
        if overrideUserInterfaceStyle != tone.style { overrideUserInterfaceStyle = tone.style }
        paper.set(model.canvas.paper, tone: tone)
    }

    private func repaint() {
        for piece in pieces.values { piece.setNeedsDisplay() }
        for arrow in arrows.values { arrow.repaint() }
        paper.repaint()
        mark()
    }

    func show(_ drawing: PKDrawing) {
        shownInk = drawing.transformed(using: CGAffineTransform(translationX: reach, y: reach))
        ink.drawing = shownInk
    }

    func toolChanged() {
        let kit = model.kit
        switch model.tool {
        case .select: break
        case .instrument(let instrument):
            let load = kit[instrument]
            ink.tool = PKInkingTool(instrument.type, color: load.ui.withAlphaComponent(load.strength), width: instrument.widths[min(4, load.size)])
        case .eraser:
            ink.tool = kit.erasesWhole ? PKEraserTool(.vector) : PKEraserTool(.fixedWidthBitmap, width: [10, 20, 36, 60, 96][min(4, kit.eraserSize)])
        case .lasso:
            ink.tool = PKLassoTool()
        }
        let isPicking = model.tool == .select || !model.canEdit
        ink.isRulerActive = model.isRulerOn && !isPicking
        ink.drawingPolicy = kit.drawsWithFinger ? .anyInput : .pencilOnly
        ink.drawingGestureRecognizer.isEnabled = !isPicking
        // With something to draw with in a finger, two of them move the board.
        ink.panGestureRecognizer.minimumNumberOfTouches = !isPicking && kit.drawsWithFinger ? 2 : 1
        ink.panGestureRecognizer.allowedTouchTypes = [UITouch.TouchType.direct, .indirect, .indirectPointer].map { NSNumber(value: $0.rawValue) }
    }

    func selectionChanged() { mark() }

    /// Brings the pieces on the table in line with the board.
    func boardChanged() {
        let board = model.board
        var kept: Set<UUID> = []
        for (index, item) in board.layered.enumerated() {
            kept.insert(item.id)
            if item.kind == .arrow {
                let arrow = arrows[item.id] ?? {
                    let new = BoardArrow()
                    arrows[item.id] = new
                    table.addSubview(new)
                    new.sharpen(zoom)
                    return new
                }()
                arrow.show(item, curve: board.curve(of: item), hidesWords: model.editing == item.id)
                arrow.layer.zPosition = CGFloat(index)
            } else {
                let isNew = pieces[item.id] == nil
                let piece = pieces[item.id] ?? {
                    let new = BoardPiece(sources: model.sources)
                    pieces[item.id] = new
                    table.addSubview(new)
                    new.sharpen(zoom)
                    return new
                }()
                piece.show(item, hidesWords: model.editing == item.id)
                piece.layer.zPosition = CGFloat(index)
                if isNew, hasCamera, window != nil, !UIAccessibility.isReduceMotionEnabled { piece.arrive() }
            }
        }
        for (id, piece) in pieces where !kept.contains(id) { pieces[id] = nil; piece.leave() }
        for (id, arrow) in arrows where !kept.contains(id) { arrows[id] = nil; arrow.removeFromSuperview() }
        placeField()
        mark()
    }

    // MARK: - Marks on what's picked

    private func mark() {
        let picked = model.picked, board = model.board
        guard !picked.isEmpty else {
            marks.show(nil)
            if model.selectionFrame != nil { model.selectionFrame = nil }
            return
        }
        var outlines: [CGPath] = []
        for item in picked {
            if item.kind == .arrow {
                var transform = CGAffineTransform(a: zoom, b: 0, c: 0, d: zoom, tx: table.layer.position.x, ty: table.layer.position.y)
                if let path = BoardPainter.shaft(board.curve(of: item)).copy(using: &transform) { outlines.append(path) }
            } else {
                let corners = Self.corners(item).map { screen($0) }
                let path = CGMutablePath()
                path.addLines(between: corners)
                path.closeSubpath()
                outlines.append(path)
            }
        }
        var handles: [CGPoint] = [], turner: CGPoint?, buds: [CGPoint] = []
        if picked.count == 1, let item = picked.first, model.editing == nil {
            if item.kind == .arrow {
                let curve = board.curve(of: item)
                handles = [screen(curve.start.cg), screen(curve.end.cg)]
            } else {
                handles = Self.corners(item).map { screen($0) }
                turner = move == nil ? turnPoint(item) : nil
                if move == nil { buds = self.buds(item).map(\.0) }
            }
        }
        let frame = picked.map { screen(board.bounds(of: $0).cg) }.reduce(CGRect.null) { $0.union($1) }
        marks.show(.init(outlines: outlines, handles: handles, turner: turner, buds: buds, guides: move?.guides.map { guide in
            guide.isVertical
                ? (screen(CGPoint(x: guide.at, y: guide.from)), screen(CGPoint(x: guide.at, y: guide.to)))
                : (screen(CGPoint(x: guide.from, y: guide.at)), screen(CGPoint(x: guide.to, y: guide.at)))
        } ?? [], marquee: nil, isArrow: picked.count == 1 && picked[0].kind == .arrow))
        let shown = move == nil && model.editing == nil ? frame : nil
        if model.selectionFrame != shown { model.selectionFrame = shown }
    }

    private static func corners(_ item: BoardItem) -> [CGPoint] {
        let f = item.frame
        return [BoardPoint(f.x, f.y), BoardPoint(f.maxX, f.y), BoardPoint(f.maxX, f.maxY), BoardPoint(f.x, f.maxY)].map { $0.rotated(by: item.angle, around: f.center).cg }
    }

    /// The little ring under an item that turns it.
    private func turnPoint(_ item: BoardItem) -> CGPoint? {
        guard item.kind != .section else { return nil }
        let middle = BoardPoint(item.frame.center.x, item.frame.maxY).rotated(by: item.angle, around: item.frame.center).cg
        let at = screen(middle), angle = item.angle + .pi / 2
        let far: CGFloat = item.kind == .note || item.kind == .shape ? 60 : 34
        return CGPoint(x: at.x + cos(angle) * far, y: at.y + sin(angle) * far)
    }

    /// The + on each side of an idea, where another grows from it.
    private func buds(_ item: BoardItem) -> [(CGPoint, BoardPoint)] {
        guard item.kind == .note || item.kind == .shape || item.kind == .card, zoom * max(item.frame.width, item.frame.height) > 84 else { return [] }
        let rect = screen(item.bounds.cg), gap: CGFloat = 26
        return [
            (CGPoint(x: rect.maxX + gap, y: rect.midY), BoardPoint(1, 0)), (CGPoint(x: rect.minX - gap, y: rect.midY), BoardPoint(-1, 0)),
            (CGPoint(x: rect.midX, y: rect.maxY + gap), BoardPoint(0, 1)), (CGPoint(x: rect.midX, y: rect.minY - gap), BoardPoint(0, -1)),
        ]
    }

    // MARK: - Fingers

    /// What a finger on something is doing.
    private struct Move {
        enum Kind { case items, corner(Int), end(Int), turn, bud(UUID), marquee }
        var kind: Kind
        var start: Board
        var from: BoardPoint
        var ids: Set<UUID> = []
        var guides: [Board.Guide] = []
        /// Ink that lies on what's moving, and goes with it.
        var strokes: UIImageView?
        var taken: [PKStroke] = []
        var still: [PKStroke] = []
        var hasMoved = false
        var target: UUID?
    }

    /// What's under a finger, handles first.
    private func grip(at point: CGPoint) -> Move.Kind? {
        func near(_ other: CGPoint, _ reach: CGFloat = 24) -> Bool { hypot(point.x - other.x, point.y - other.y) < reach }
        if model.picked.count == 1, let item = model.picked.first {
            if item.kind == .arrow {
                let curve = model.board.curve(of: item)
                if near(screen(curve.end.cg)) { return .end(1) }
                if near(screen(curve.start.cg)) { return .end(0) }
            } else {
                if let turner = turnPoint(item), near(turner) { return .turn }
                if buds(item).contains(where: { near($0.0, 20) }) { return .bud(item.id) }
                if let corner = Self.corners(item).map({ screen($0) }).firstIndex(where: { near($0, 20) }) { return .corner(corner) }
            }
        }
        return model.board.item(at: BoardPoint(board(point)), slop: Double(8 / zoom)) == nil ? nil : .items
    }

    private var mayDrag: Bool { picks && (grip(at: touchDown) != nil || touchIsPencil) }

    private func moved(_ phase: UIGestureRecognizer.State, _ point: CGPoint) {
        let at = BoardPoint(board(point))
        switch phase {
        case .began:
            model.stopWriting()
            becomeFirstResponder()
            let from = BoardPoint(board(touchDown))
            var move = Move(kind: grip(at: touchDown) ?? .marquee, start: model.board, from: from)
            if case .items = move.kind, let hit = model.board.item(at: from, slop: Double(8 / zoom)) {
                if !model.selection.contains(hit.id) { model.selection = [hit.id] }
                move.ids = model.board.carried(by: model.selection)
                lift(&move)
            }
            if case .marquee = move.kind { model.selection = [] }
            model.isBusy = true
            self.move = move
        case .changed:
            guard move != nil else { return }
            drag(to: at)
        case .ended, .cancelled, .failed:
            guard let move else { return }
            finish(move, at: at)
            self.move = nil
            model.isBusy = false
            marks.marquee(nil)
            mark()
        default: break
        }
    }

    /// Picks up the ink on what's about to move.
    private func lift(_ move: inout Move) {
        let frames = model.board.items.filter { move.ids.contains($0.id) && $0.kind != .arrow && $0.kind != .text }.map { $0.bounds.grown(by: 6).cg }
        guard !frames.isEmpty else { return }
        let strokes = model.drawing.strokes
        let taken = strokes.indices.filter { index in frames.contains { $0.contains(strokes[index].renderBounds) } }
        guard !taken.isEmpty else { return }
        move.taken = taken.map { strokes[$0] }
        let lifted = PKDrawing(strokes: move.taken), rect = lifted.bounds.insetBy(dx: -4, dy: -4)
        var image = UIImage()
        traitCollection.performAsCurrent { image = lifted.image(from: rect, scale: min(4, traitCollection.displayScale * zoom)) }
        let view = UIImageView(image: image)
        view.frame = rect
        view.layer.zPosition = 100_000
        table.addSubview(view)
        move.strokes = view
        let gone = Set(taken)
        move.still = strokes.indices.filter { !gone.contains($0) }.map { strokes[$0] }
        show(PKDrawing(strokes: move.still))
    }

    private func drag(to at: BoardPoint) {
        guard var move else { return }
        if !move.hasMoved {
            move.hasMoved = true
            if case .marquee = move.kind {} else if case .bud = move.kind {} else { model.remember() }
        }
        var new = move.start
        let delta = at - move.from
        switch move.kind {
        case .items:
            var delta = delta
            let frame = new.items.filter { move.ids.contains($0.id) && $0.kind != .arrow }.map(\.bounds).reduce(BoardRect?.none) { $0?.union($1) ?? $1 }
            let had = move.guides
            if var frame {
                frame.x += delta.x
                frame.y += delta.y
                let snap = new.snap(frame, ignoring: move.ids, within: Double(7 / zoom))
                delta = delta + snap.delta
                move.guides = snap.guides
            }
            if move.guides.count > had.count, Haptics.isEnabled { UISelectionFeedbackGenerator().selectionChanged() }
            new.move(move.ids, by: delta)
            move.strokes?.transform = CGAffineTransform(translationX: delta.x, y: delta.y)
            self.move = move
            model.put(new, saves: false)
        case .corner(let corner):
            guard let id = model.selection.first, let item = move.start[id] else { return }
            new[id] = Self.resized(item, corner: corner, to: at)
            self.move = move
            model.put(new, saves: false)
        case .turn:
            guard let id = model.selection.first, var item = move.start[id] else { return }
            let center = item.frame.center
            var angle = atan2(at.y - center.y, at.x - center.x) - .pi / 2
            let straight = (angle / (.pi / 4)).rounded() * .pi / 4
            if abs(angle - straight) < 0.07 { angle = straight }
            item.angle = abs(angle.remainder(dividingBy: 2 * .pi)) < 0.001 ? 0 : angle.remainder(dividingBy: 2 * .pi)
            new[id] = item
            self.move = move
            model.put(new, saves: false)
        case .end(let end):
            guard let id = model.selection.first, var item = move.start[id] else { return }
            // Let go over something, it holds on to it.
            let curve = move.start.curve(of: item)
            let target = holdable(at: at, except: end == 0 ? item.to : item.from)
            item.start = curve.start
            item.end = curve.end
            if end == 0 { item.from = target; item.start = at } else { item.to = target; item.end = at }
            new[id] = item
            if target != move.target, target != nil, Haptics.isEnabled { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
            move.target = target
            self.move = move
            model.put(new, saves: false)
        case .bud(let id):
            // An arrow pulled out of the +.
            let target = holdable(at: at, except: id)
            if target != move.target, target != nil, Haptics.isEnabled { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
            move.target = target
            self.move = move
            var arrow = BoardItem.arrow(from: at, to: at)
            arrow.from = id
            arrow.to = target
            let transform = CGAffineTransform(a: zoom, b: 0, c: 0, d: zoom, tx: table.layer.position.x, ty: table.layer.position.y)
            let path = CGMutablePath()
            path.addPath(BoardPainter.shaft(model.board.curve(of: arrow)), transform: transform)
            path.addPath(BoardPainter.head(model.board.curve(of: arrow)), transform: transform)
            marks.pull(path)
        case .marquee:
            let a = screen(move.from.cg), b = screen(at.cg)
            marks.marquee(CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)))
            self.move = move
        }
    }

    private func holdable(at point: BoardPoint, except: UUID?) -> UUID? {
        model.board.layered.reversed().first { $0.kind != .arrow && $0.kind != .section && $0.id != except && $0.bounds.grown(by: Double(10 / zoom)).contains(point) }?.id
    }

    private func finish(_ move: Move, at: BoardPoint) {
        marks.pull(nil)
        switch move.kind {
        case .bud(let id):
            guard move.hasMoved else { return }
            if let target = move.target {
                model.change { $0.items.append(.arrow(joining: id, target)) }
            } else {
                // Let go in the open, a new idea is there.
                var made: UUID?
                model.change { board in
                    guard let new = board.grow(from: id, toward: BoardPoint(1, 0)), let frame = board[new]?.frame else { return }
                    board.move([new], by: at - frame.center)
                    made = new
                }
                if let made { model.selection = [made]; self.move = nil; model.write(in: made) }
            }
        case .marquee:
            let rect = BoardRect(x: min(at.x, move.from.x), y: min(at.y, move.from.y), width: abs(at.x - move.from.x), height: abs(at.y - move.from.y))
            model.selection = Set(model.board.items.filter { $0.kind == .section ? rect.contains($0.frame) : model.board.bounds(of: $0).intersects(rect) }.map(\.id))
        default:
            if !move.taken.isEmpty, let view = move.strokes {
                let shift = view.transform
                model.setInk(PKDrawing(strokes: move.still + move.taken.map { stroke in
                    var stroke = stroke
                    stroke.transform = stroke.transform.concatenating(shift)
                    return stroke
                }))
                // The picture stays until the ink itself is back under it.
                UIView.animate(withDuration: 0.12, delay: 0.12) { view.alpha = 0 } completion: { _ in view.removeFromSuperview() }
            }
            if move.hasMoved { model.put(model.board) }
            for id in model.selection { pieces[id]?.sharpen(zoom) }
        }
    }

    /// An item pulled by a corner, the opposite one staying where it is.
    private static func resized(_ item: BoardItem, corner: Int, to point: BoardPoint) -> BoardItem {
        var item = item
        let fixed = BoardPoint(corners(item)[(corner + 2) % 4])
        let local = point.rotated(by: -item.angle, around: fixed)
        let sx: Double = corner == 0 || corner == 3 ? -1 : 1, sy: Double = corner < 2 ? -1 : 1
        var width = max(40, (local.x - fixed.x) * sx), height = max(36, (local.y - fixed.y) * sy)
        switch item.kind {
        case .picture, .note:
            // These keep their shape.
            let scale = max(width / item.frame.width, height / item.frame.height)
            width = max(70, item.frame.width * scale)
            height = width * item.frame.height / item.frame.width
        case .text:
            // Its corner sets how wide the lines are; how far down, the size of the words.
            let scale = max(0.3, height / item.frame.height)
            item.fontSize = min(160, max(12, (item.fontSize == 0 ? 22 : item.fontSize) * scale))
            width = max(60, width)
        case .card:
            width = max(170, width)
            height = item.frame.height
        case .section:
            width = max(120, width)
            height = max(90, height)
        default: break
        }
        item.frame.width = width
        item.frame.height = height
        if item.kind == .text { item.frame.height = BoardPainter.height(ofText: item) }
        let center = BoardPoint(fixed.x + sx * item.frame.width / 2, fixed.y + sy * item.frame.height / 2).rotated(by: item.angle, around: fixed)
        item.frame.x = center.x - item.frame.width / 2
        item.frame.y = center.y - item.frame.height / 2
        return item
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        let at = gesture.location(in: self)
        becomeFirstResponder()
        if model.editing != nil, let field, !field.frame.contains(at) { model.stopWriting() }
        if model.tool == .select, model.picked.count == 1, let item = model.picked.first, let bud = buds(item).first(where: { hypot($0.0.x - at.x, $0.0.y - at.y) < 22 }) {
            model.grow(from: item.id, toward: bud.1)
            return
        }
        guard let hit = model.board.item(at: BoardPoint(board(at)), slop: Double(8 / zoom)) else {
            if !model.selection.isEmpty { model.selection = [] }
            return
        }
        if model.tool != .select { model.tool = .select }
        if model.selection == [hit.id] { model.write(in: hit.id) } else {
            model.selection = [hit.id]
            if Haptics.isEnabled { UISelectionFeedbackGenerator().selectionChanged() }
        }
    }

    @objc private func doubleTapped(_ gesture: UITapGestureRecognizer) {
        let at = BoardPoint(board(gesture.location(in: self)))
        guard model.board.item(at: at, slop: Double(8 / zoom)) == nil, model.editing == nil else { return }
        model.addNote(at: at)
    }

    /// Held on the open board, then dragged: a net around several things.
    @objc private func pressed(_ gesture: UILongPressGestureRecognizer) {
        let at = BoardPoint(board(gesture.location(in: self)))
        switch gesture.state {
        case .began:
            model.stopWriting()
            if Haptics.isEnabled { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
            model.selection = []
            model.isBusy = true
            move = Move(kind: .marquee, start: model.board, from: at)
        case .changed: drag(to: at)
        case .ended, .cancelled:
            guard let move else { return }
            finish(move, at: at)
            self.move = nil
            model.isBusy = false
            marks.marquee(nil)
            mark()
        default: break
        }
    }

    // MARK: - A shape held still

    /// The hand stopped at the end of a stroke: what it meant takes the stroke's place.
    private func held(_ touches: [CGPoint]) {
        guard case .instrument(let instrument) = model.tool,
              let shape = SketchedShape(touches.map { BoardPoint(board($0)) }) else { return }
        // Lets go of the stroke under way.
        ink.drawingGestureRecognizer.isEnabled = false
        ink.drawingGestureRecognizer.isEnabled = true
        beforeStroke = nil
        model.isBusy = false
        if Haptics.isEnabled { UIImpactFeedbackGenerator(style: .rigid).impactOccurred() }
        // Between two things, an arrow that holds on to both.
        if case .arrow(let a, let b) = shape, let from = holdable(at: a, except: nil), let to = holdable(at: b, except: from) {
            model.change { $0.items.append(.arrow(joining: from, to)) }
            return
        }
        let load = model.kit[instrument]
        model.remember()
        model.setInk(PKDrawing(strokes: model.drawing.strokes + [Self.stroke(shape, instrument, load)]))
    }

    static func stroke(_ shape: SketchedShape, _ instrument: BoardInstrument, _ load: BoardInk) -> PKStroke {
        let width = instrument.widths[min(4, load.size)]
        let outline = shape.outline(spacing: 5).map(\.cg)
        var path: [CGPoint] = []
        for (index, point) in outline.enumerated() {
            path.append(point)
            guard index > 0, index < outline.count - 1 else { continue }
            let a = atan2(point.y - outline[index - 1].y, point.x - outline[index - 1].x), b = atan2(outline[index + 1].y - point.y, outline[index + 1].x - point.x)
            // A corner stays a corner.
            if abs((b - a).remainder(dividingBy: 2 * .pi)) > 0.4 { path += [point, point] }
        }
        let points = path.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.01, size: CGSize(width: width, height: width), opacity: load.strength, force: 1, azimuth: 0.6, altitude: .pi / 3)
        }
        return PKStroke(ink: PKInk(instrument.type, color: load.ui.withAlphaComponent(load.strength)), path: PKStrokePath(controlPoints: points, creationDate: .now))
    }

    // MARK: - Writing

    func beginWriting(_ item: BoardItem) {
        field?.removeFromSuperview()
        let field = BoardField()
        field.text = item.text
        field.delegate = self
        field.accessoryDone = { [weak self] in self?.model.stopWriting() }
        self.field = field
        addSubview(field)
        boardChanged()
        // Close enough to read, and clear of the keyboard to come.
        keyboard = max(keyboard, bounds.height * (traitCollection.horizontalSizeClass == .compact ? 0.42 : 0.4))
        let bounds = model.board.bounds(of: item).cg
        let seen = BoardPainter.font(item, text: item.text.isEmpty ? "Aa" : item.text).pointSize * zoom
        let closer = seen < 15 ? min(2, zoom * 17 / seen) : zoom
        if closer != zoom || !clear.contains(screen(bounds)) { fly(to: CGPoint(x: bounds.midX, y: item.kind == .section ? bounds.minY : bounds.midY), zoom: closer) }
        field.becomeFirstResponder()
        if item.kind == .section { field.selectAll(nil) }
    }

    /// What the field says now, however the words got there.
    var words: String? { field?.text }

    func endWriting() {
        guard let field else { return }
        self.field = nil
        keyboard = 0
        field.delegate = nil
        field.resignFirstResponder()
        field.removeFromSuperview()
        becomeFirstResponder()
    }

    private func placeField() {
        guard let field, let id = model.editing, let item = model.board[id] else { return }
        let room: CGRect, font: UIFont
        if item.kind == .arrow {
            let label = BoardPainter.labelFrame(item, model.board.curve(of: item))
            font = BoardPainter.labelFont
            room = CGRect(x: label.midX - max(60, label.width / 2 + 10), y: label.minY + 3, width: max(120, label.width + 20), height: 22)
            field.backgroundColor = BoardPaint.paper.coat
            field.layer.cornerRadius = 8
        } else {
            let inner = BoardPainter.room(item), center = item.frame.center
            font = BoardPainter.font(item, text: item.text.isEmpty ? "Aa" : item.text)
            let middle = BoardPoint(item.frame.x + inner.midX, item.frame.y + inner.midY).rotated(by: item.angle, around: center)
            room = CGRect(x: middle.x - inner.width / 2, y: middle.y - inner.height / 2, width: inner.width, height: inner.height)
        }
        let rect = screen(room)
        field.transform = .identity
        field.frame = rect
        field.transform = CGAffineTransform(rotationAngle: item.kind == .arrow ? 0 : item.angle)
        let style = NSMutableParagraphStyle()
        style.alignment = BoardPainter.isCentered(item) || item.kind == .arrow ? .center : .natural
        let color = item.kind == .arrow ? BoardPaint.paper.words : BoardPainter.color(item)
        let size = font.pointSize * zoom
        if field.font?.pointSize != size || field.textColor != color {
            field.font = font.withSize(size)
            field.textColor = color
            field.tintColor = color
            field.textAlignment = style.alignment
        }
        field.centers(BoardPainter.isCentered(item))
    }

    @objc private func keyboardMoved(_ note: Notification) {
        guard field != nil, let window, let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let mine = convert(bounds, to: window)
        let height = max(0, mine.maxY - frame.minY)
        guard height > 0, abs(height - keyboard) > 1 else { return }
        keyboard = height
        guard let id = model.editing, let item = model.board[id] else { return }
        let bounds = screen(model.board.bounds(of: item).cg)
        if !clear.contains(bounds), bounds.height < clear.height { fly(to: model.board.bounds(of: item).cg.middle, zoom: zoom) }
    }

    // MARK: - Keys

    override var keyCommands: [UIKeyCommand]? {
        guard field == nil else { return nil }
        let commands = [
            UIKeyCommand(input: UIKeyCommand.inputDelete, modifierFlags: [], action: #selector(removeKey)),
            UIKeyCommand(title: String(localized: "Duplicate"), action: #selector(duplicateKey), input: "d", modifierFlags: .command),
            UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(escapeKey)),
            UIKeyCommand(title: String(localized: "Show Everything"), action: #selector(fitKey), input: "0", modifierFlags: .command),
        ]
        return commands
    }

    @objc private func removeKey() { model.deleteSelection() }
    @objc private func duplicateKey() { model.duplicateSelection() }
    @objc private func escapeKey() { model.selection = [] }
    @objc private func fitKey() { fit(animated: true) }
    override func selectAll(_ sender: Any?) { model.selectAll() }
    override func copy(_ sender: Any?) { model.copy() }
    override func cut(_ sender: Any?) { model.copy(); model.deleteSelection() }
    override func paste(_ sender: Any?) { model.paste() }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        switch action {
        case #selector(copy(_:)), #selector(cut(_:)): !model.selection.isEmpty
        case #selector(paste(_:)), #selector(selectAll(_:)): true
        default: super.canPerformAction(action, withSender: sender)
        }
    }
}

// MARK: - The ink

extension BoardView: PKCanvasViewDelegate {
    func scrollViewDidScroll(_ scrollView: UIScrollView) { if flight?.isOver ?? true { follow() } }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { if flight?.isOver ?? true { follow() } }
    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) { flight?.stop(); isFitted = false }
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { flight?.stop(); isFitted = false }
    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) { settle() }

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        beforeStroke = model.drawing
        model.isBusy = true
        model.stopWriting()
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) { model.isBusy = false }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        let new = canvasView.drawing
        guard new != shownInk else { return }
        shownInk = new
        // One step to undo for each stroke, however many changes it made.
        if let beforeStroke {
            model.remember(ink: beforeStroke)
            self.beforeStroke = nil
        } else if !model.isBusy {
            model.remember()
        }
        model.inked(new.transformed(using: CGAffineTransform(translationX: -reach, y: -reach)))
    }
}

/// The ink's canvas. It keeps its own list of changes to itself: the board's undo covers the ink
/// and everything else in one line.
final class InkCanvas: PKCanvasView {
    private let ignored = UndoManager()
    override var undoManager: UndoManager? { ignored }

    /// Whether a finger is on something that moves on its own.
    var yields: () -> Bool = { false }

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        if gesture === panGestureRecognizer, gesture.numberOfTouches < 2, yields() { return false }
        return super.gestureRecognizerShouldBegin(gesture)
    }
}

extension BoardView: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        touchDown = touch.location(in: self)
        touchIsPencil = touch.type == .pencil
        // The first time a Pencil touches it, fingers stop drawing and start moving the board.
        if touchIsPencil, UIDevice.current.userInterfaceIdiom == .pad, !UserDefaults.standard.bool(forKey: "board.metPencil") {
            UserDefaults.standard.set(true, forKey: "board.metPencil")
            model.kit.drawsWithFinger = false
        }
        return true
    }

    private var picks: Bool { model.canEdit && model.tool == .select }

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        switch gesture {
        // With a Pencil doing the drawing, a finger can still pick things up.
        case tap: !drag.isDragging && (picks || (model.canEdit && !touchIsPencil && !model.kit.drawsWithFinger))
        case doubleTap: picks
        case press: picks && grip(at: touchDown) == nil
        default: true
        }
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        gesture === holding || other === holding || gesture === drag || other === drag || (gesture === tap && other === doubleTap) || (gesture === doubleTap && other === tap)
    }
}

extension BoardView: UIPencilInteractionDelegate {
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        switch UIPencilInteraction.preferredTapAction {
        case .ignore: break
        case .showInkAttributes, .showColorPalette, .showContextualPalette: model.showsInk.toggle()
        default: model.swapEraser()
        }
    }

    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        guard squeeze.phase == .ended else { return }
        switch UIPencilInteraction.preferredSqueezeAction {
        case .ignore: break
        case .switchEraser, .switchPrevious: model.swapEraser()
        default: model.showsInk.toggle()
        }
    }
}

extension BoardView: UIDropInteractionDelegate {
    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: any UIDropSession) -> Bool {
        session.canLoadObjects(ofClass: UIImage.self) || session.canLoadObjects(ofClass: NSString.self)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: any UIDropSession) -> UIDropProposal { UIDropProposal(operation: .copy) }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: any UIDropSession) {
        let at = BoardPoint(board(session.location(in: self)))
        if session.canLoadObjects(ofClass: UIImage.self) {
            _ = session.loadObjects(ofClass: UIImage.self) { [weak self] images in
                for (index, image) in images.compactMap({ $0 as? UIImage }).enumerated() {
                    self?.model.addPicture(image, at: at + BoardPoint(Double(index) * 40, Double(index) * 40))
                }
            }
        } else {
            _ = session.loadObjects(ofClass: NSString.self) { [weak self] texts in
                for text in texts.compactMap({ $0 as? String }) { self?.model.addNote(at: at, text: String(text.prefix(2000))) }
            }
        }
    }
}

extension BoardView: UITextViewDelegate {
    func textViewDidChange(_ textView: UITextView) { model.wrote(textView.text) }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        // Titles and labels are one line; on a note, return makes another.
        guard text == "\n", let id = model.editing, let kind = model.board[id]?.kind, kind == .section || kind == .arrow else { return true }
        model.stopWriting()
        return false
    }

    func textViewDidEndEditing(_ textView: UITextView) { if textView === field { model.stopWriting() } }
}

private extension CGRect { var middle: CGPoint { CGPoint(x: midX, y: midY) } }

// MARK: - The writing field

/// The field that lies exactly over an item's words while they're written.
private final class BoardField: UITextView {
    var accessoryDone: (() -> Void)?
    private var isCentered = false

    init() {
        super.init(frame: .zero, textContainer: nil)
        backgroundColor = .clear
        textContainerInset = .zero
        textContainer.lineFragmentPadding = 0
        isScrollEnabled = true
        showsVerticalScrollIndicator = false
        clipsToBounds = false
        contentInsetAdjustmentBehavior = .never
        inputAssistantItem.leadingBarButtonGroups = []
        inputAssistantItem.trailingBarButtonGroups = []
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var keyCommands: [UIKeyCommand]? { [UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(done))] }
    @objc private func done() { accessoryDone?() }

    func centers(_ yes: Bool) { isCentered = yes; setNeedsLayout() }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard isCentered else { return }
        let height = sizeThatFits(CGSize(width: bounds.width, height: .greatestFiniteMagnitude)).height
        let top = max(0, (bounds.height - height) / 2)
        if abs(contentInset.top - top) > 0.5 { contentInset.top = top; contentOffset.y = -top }
    }
}

// MARK: - Pieces

/// One thing on the table, painted once and moved whole.
private final class BoardPiece: UIView {
    private let sources: BoardSources
    private var item: BoardItem?
    private var hidesWords = false

    init(sources: BoardSources) {
        self.sources = sources
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ new: BoardItem, hidesWords: Bool) {
        let old = item
        item = new
        let bleed = BoardPainter.bleed(new.kind)
        let size = CGSize(width: new.frame.width + bleed.left + bleed.right, height: new.frame.height + bleed.top + bleed.bottom)
        if bounds.size != size { bounds = CGRect(origin: .zero, size: size) }
        // Turned around the middle of its frame, not of what it paints.
        let off = CGPoint(x: (bleed.right - bleed.left) / 2, y: (bleed.bottom - bleed.top) / 2)
        let c = cos(new.angle), s = sin(new.angle), middle = new.frame.center
        center = CGPoint(x: middle.x + off.x * c - off.y * s, y: middle.y + off.x * s + off.y * c)
        transform = CGAffineTransform(rotationAngle: new.angle)
        var a = old, b = Optional(new)
        a?.frame.x = 0; a?.frame.y = 0; a?.angle = 0
        b?.frame.x = 0; b?.frame.y = 0; b?.angle = 0
        if a != b || hidesWords != self.hidesWords { setNeedsDisplay() }
        self.hidesWords = hidesWords
        if new.kind == .note || new.kind == .picture || new.kind == .card {
            layer.shadowColor = UIColor.black.cgColor
            layer.shadowOpacity = new.kind == .card ? 0.08 : 0.16
            layer.shadowRadius = 7
            layer.shadowOffset = CGSize(width: 0, height: 5)
            layer.shadowPath = CGPath(roundedRect: CGRect(x: bleed.left + 3, y: bleed.top + 4, width: new.frame.width - 6, height: new.frame.height - 6), cornerWidth: 8, cornerHeight: 8, transform: nil)
        } else { layer.shadowOpacity = 0 }
        isAccessibilityElement = true
        accessibilityLabel = new.text.isEmpty ? BoardPiece.name(new.kind) : new.text
    }

    static func name(_ kind: BoardKind) -> String {
        switch kind {
        case .note: String(localized: "Sticky note")
        case .text: String(localized: "Text")
        case .shape: String(localized: "Shape")
        case .section: String(localized: "Section")
        case .picture: String(localized: "Photo")
        case .card: String(localized: "Page")
        case .arrow: String(localized: "Arrow")
        }
    }

    /// Painted for the size it's seen at, within what's reasonable to keep in memory.
    func sharpen(_ zoom: CGFloat) {
        let screen = traitCollection.displayScale > 0 ? traitCollection.displayScale : 3
        let wanted = screen * min(4, max(0.4, zoom)), most = 2600 / max(1, bounds.width, bounds.height)
        let scale = max(0.5, min(wanted, most))
        guard abs(contentScaleFactor - scale) / scale > 0.12 else { return }
        contentScaleFactor = scale
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let item, let context = UIGraphicsGetCurrentContext() else { return }
        let bleed = BoardPainter.bleed(item.kind)
        context.translateBy(x: bleed.left, y: bleed.top)
        BoardPainter.paint(item, in: context, sources: sources, writes: !hidesWords)
    }

    func arrive() {
        let turned = transform
        transform = turned.scaledBy(x: 0.7, y: 0.7)
        alpha = 0
        UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.68, initialSpringVelocity: 0.4, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.transform = turned
            self.alpha = 1
        }
    }

    func leave() {
        UIView.animate(withDuration: 0.16) {
            self.alpha = 0
            self.transform = self.transform.scaledBy(x: 0.86, y: 0.86)
        } completion: { _ in self.removeFromSuperview() }
    }
}

/// An arrow: lines the screen draws sharp at any size.
private final class BoardArrow: UIView {
    private let shaft = CAShapeLayer(), head = CAShapeLayer()
    private let words = ArrowWords()
    private var item: BoardItem?

    override init(frame: CGRect) {
        super.init(frame: frame)
        for line in [shaft, head] {
            line.fillColor = nil
            line.lineWidth = BoardPainter.arrowWidth
            line.lineCap = .round
            line.lineJoin = .round
            layer.addSublayer(line)
        }
        addSubview(words)
        isAccessibilityElement = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ new: BoardItem, curve: BoardCurve, hidesWords: Bool) {
        item = new
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shaft.path = BoardPainter.shaft(curve)
        shaft.lineDashPattern = new.isDashed ? [1, 9] : nil
        head.path = new.hasHead ? BoardPainter.head(curve) : nil
        words.isHidden = new.text.isEmpty || hidesWords
        if !words.isHidden {
            words.item = new
            words.frame = BoardPainter.labelFrame(new, curve)
            words.setNeedsDisplay()
        }
        CATransaction.commit()
        repaint()
        accessibilityLabel = new.text.isEmpty ? BoardPiece.name(.arrow) : new.text
        accessibilityFrame = .zero
    }

    func repaint() {
        guard let item else { return }
        let color = item.paint.strong.resolvedColor(with: traitCollection).cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shaft.strokeColor = color
        head.strokeColor = color
        CATransaction.commit()
        words.setNeedsDisplay()
    }

    func sharpen(_ zoom: CGFloat) {
        let screen = traitCollection.displayScale > 0 ? traitCollection.displayScale : 3
        words.contentScaleFactor = screen * min(4, max(0.5, zoom))
        words.setNeedsDisplay()
        // Lines are drawn at the layer's own scale before the table's zoom.
        shaft.contentsScale = words.contentScaleFactor
        head.contentsScale = words.contentScaleFactor
    }
}

private final class ArrowWords: UIView {
    var item: BoardItem?
    override init(frame: CGRect) { super.init(frame: frame); isOpaque = false; backgroundColor = .clear; contentMode = .redraw }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    override func draw(_ rect: CGRect) {
        guard let item, let context = UIGraphicsGetCurrentContext() else { return }
        BoardPainter.paintLabel(item, in: bounds, context: context)
    }
}

// MARK: - Paper

/// The paper with its dots or lines, going on for ever.
private final class BoardPaperView: UIView {
    private let pattern = UIView()
    private var paper = PaperStyle.dots
    private var tone = BoardTone.auto
    private var drawnZoom: CGFloat = 1
    private var step: CGFloat = 28

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        pattern.layer.anchorPoint = .zero
        addSubview(pattern)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func set(_ paper: PaperStyle, tone: BoardTone) {
        guard paper != self.paper || tone != self.tone || backgroundColor == nil else { return }
        self.paper = paper
        self.tone = tone
        backgroundColor = tone.paper
        repaint()
    }

    func settle(_ zoom: CGFloat) {
        guard abs(zoom - drawnZoom) > 0.0001 else { return }
        drawnZoom = zoom
        repaint()
    }

    func repaint() {
        guard paper != .blank else { pattern.isHidden = true; return }
        pattern.isHidden = false
        // Far away, every other dot, and so on: never a gray fog.
        step = CGFloat(CanvasMetrics.paperSpacing)
        while step * drawnZoom < 18 { step *= 2 }
        let side = step * drawnZoom, scale = max(2, traitCollection.displayScale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        var tile = UIImage()
        traitCollection.performAsCurrent {
            tile = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { renderer in
                let context = renderer.cgContext
                context.setFillColor(tone.rule.cgColor)
                if paper == .dots {
                    let dot = min(4, max(1.6, 2.1 * sqrt(drawnZoom)))
                    context.fillEllipse(in: CGRect(x: 0, y: 0, width: dot, height: dot))
                } else {
                    let line = max(0.7, min(1.4, drawnZoom))
                    context.fill(CGRect(x: 0, y: 0, width: side, height: line))
                    if paper == .grid { context.fill(CGRect(x: 0, y: 0, width: line, height: side)) }
                }
            }
        }
        // The tile's own size, whatever it was rounded to, keeps it in step with the board.
        tileSide = tile.size.width
        pattern.backgroundColor = UIColor(patternImage: tile)
    }

    private var tileSide: CGFloat = 28

    func follow(origin: CGPoint, zoom: CGFloat, in bounds: CGRect) {
        if frame != bounds { frame = bounds }
        guard paper != .blank, tileSide > 0 else { return }
        // Drawn for one zoom and stretched to this one until it settles.
        let side = step * zoom, stretch = side / tileSide
        guard side > 3 else { return }
        pattern.bounds = CGRect(x: 0, y: 0, width: ceil((bounds.width / side) + 2) * tileSide, height: ceil((bounds.height / side) + 2) * tileSide)
        pattern.transform = CGAffineTransform(scaleX: stretch, y: stretch)
        let x = origin.x.truncatingRemainder(dividingBy: side), y = origin.y.truncatingRemainder(dividingBy: side)
        pattern.layer.position = CGPoint(x: x > 0 ? x - side : x, y: y > 0 ? y - side : y)
    }
}

// MARK: - Marks

/// The lines and handles over what's picked, always the same size on screen.
private final class BoardMarks: UIView {
    struct Content {
        var outlines: [CGPath]
        var handles: [CGPoint]
        var turner: CGPoint?
        var buds: [CGPoint]
        var guides: [(CGPoint, CGPoint)]
        var marquee: CGRect?
        var isArrow: Bool
    }

    private let outline = CAShapeLayer(), halo = CAShapeLayer(), guides = CAShapeLayer(), net = CAShapeLayer(), rope = CAShapeLayer()
    private var dots: [UIView] = []
    private let turner = UIImageView()
    private var buds: [UIImageView] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        for line in [halo, outline, guides, net, rope] {
            line.fillColor = nil
            line.lineJoin = .round
            line.lineCap = .round
            layer.addSublayer(line)
        }
        halo.lineWidth = 4
        outline.lineWidth = 1.8
        guides.lineWidth = 1.2
        net.lineWidth = 1.4
        net.lineDashPattern = [6, 5]
        rope.lineWidth = 3
        for _ in 0..<4 {
            let dot = UIView(frame: CGRect(x: 0, y: 0, width: 13, height: 13))
            dot.backgroundColor = .white
            dot.layer.cornerRadius = 6.5
            dot.layer.borderWidth = 2
            dot.layer.shadowOpacity = 0.18
            dot.layer.shadowRadius = 2
            dot.layer.shadowOffset = CGSize(width: 0, height: 1)
            addSubview(dot)
            dots.append(dot)
            let bud = UIImageView(image: Self.badge("plus"))
            addSubview(bud)
            buds.append(bud)
        }
        turner.image = Self.badge("arrow.trianglehead.2.clockwise.rotate.90")
        turner.sizeToFit()
        addSubview(turner)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private static let violet = BoardPaint.pair(0x7C64CC, 0xA493EA)

    /// A round of violet paint with a sign in cream.
    private static func badge(_ symbol: String) -> UIImage {
        let side: CGFloat = 26
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { renderer in
            let rect = CGRect(x: 1.5, y: 1.5, width: side - 3, height: side - 3)
            BoardPaint.hex(0x5B46A5).setFill()
            renderer.cgContext.fillEllipse(in: rect)
            renderer.cgContext.saveGState()
            renderer.cgContext.addEllipse(in: rect)
            renderer.cgContext.clip()
            BoardPaint.hex(0x7C64CC).setFill()
            renderer.cgContext.fillEllipse(in: rect.offsetBy(dx: -0.4, dy: -1.6))
            renderer.cgContext.restoreGState()
            let sign = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: symbol == "plus" ? 12 : 10.5, weight: .bold))?.withTintColor(BoardPaint.hex(0xFFFAEF), renderingMode: .alwaysOriginal)
            if let sign { sign.draw(at: CGPoint(x: (side - sign.size.width) / 2, y: (side - sign.size.height) / 2)) }
        }
    }

    func show(_ content: Content?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let paint = Self.violet.resolvedColor(with: traitCollection).cgColor
        let all = CGMutablePath()
        for path in content?.outlines ?? [] { all.addPath(path) }
        outline.path = all
        halo.path = content?.isArrow == true ? nil : all
        outline.strokeColor = content?.isArrow == true ? paint.copy(alpha: 0.45) : paint
        outline.lineWidth = content?.isArrow == true ? 9 : 1.8
        halo.strokeColor = UIColor.white.withAlphaComponent(traitCollection.userInterfaceStyle == .dark ? 0.12 : 0.7).cgColor
        let lines = CGMutablePath()
        for (a, b) in content?.guides ?? [] { lines.move(to: a); lines.addLine(to: b) }
        guides.path = lines
        guides.strokeColor = BoardPaint.rose.strong.resolvedColor(with: traitCollection).cgColor
        for (index, dot) in dots.enumerated() {
            let at = content?.handles.indices.contains(index) == true ? content?.handles[index] : nil
            dot.isHidden = at == nil
            if let at { dot.center = at }
            dot.layer.borderColor = paint
        }
        for (index, bud) in buds.enumerated() {
            let at = content?.buds.indices.contains(index) == true ? content?.buds[index] : nil
            bud.isHidden = at == nil
            if let at { bud.center = at }
        }
        turner.isHidden = content?.turner == nil
        if let at = content?.turner { turner.center = at }
    }

    func marquee(_ rect: CGRect?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        net.path = rect.map { CGPath(roundedRect: $0, cornerWidth: min(10, $0.width / 2), cornerHeight: min(10, $0.height / 2), transform: nil) }
        net.strokeColor = Self.violet.resolvedColor(with: traitCollection).cgColor
        net.fillColor = Self.violet.resolvedColor(with: traitCollection).withAlphaComponent(0.09).cgColor
        CATransaction.commit()
    }

    /// The arrow being pulled out of an idea.
    func pull(_ path: CGPath?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rope.path = path
        rope.strokeColor = Self.violet.resolvedColor(with: traitCollection).cgColor
        CATransaction.commit()
    }
}

// MARK: - Helpers

/// A camera move, frame by frame: the ink's canvas only follows when told each step.
private final class Flight {
    private var link: CADisplayLink?
    private let start = CACurrentMediaTime()
    private let duration: Double
    private let step: (CGFloat) -> Void
    private let done: () -> Void
    private(set) var isOver = false

    init(duration: Double, step: @escaping (CGFloat) -> Void, done: @escaping () -> Void) {
        self.duration = duration
        self.step = step
        self.done = done
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick() {
        let t = min(1, (CACurrentMediaTime() - start) / duration)
        // Leaves at once and comes to rest softly.
        step(CGFloat(1 - pow(1 - t, 3.4)))
        if t >= 1 { stop() }
    }

    func stop() {
        guard !isOver else { return }
        isOver = true
        link?.invalidate()
        link = nil
        done()
    }
}

/// Follows one finger on something that moves. A pan of UIKit's own only starts once every other
/// gesture on the ink's canvas has given up, which is when the finger lifts.
private final class DragWatcher: UIGestureRecognizer {
    private let may: () -> Bool
    private let moved: (UIGestureRecognizer.State, CGPoint) -> Void
    private var touch: UITouch?
    private var start = CGPoint.zero
    private(set) var isDragging = false

    init(may: @escaping () -> Bool, moved: @escaping (UIGestureRecognizer.State, CGPoint) -> Void) {
        self.may = may
        self.moved = moved
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesEnded = false
    }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        // A second finger is there to move the board.
        guard touch == nil, touches.count == 1, let first = touches.first, may() else { stop(.cancelled); return }
        touch = first
        start = first.location(in: view)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch, touches.contains(touch) else { return }
        let now = touch.location(in: view)
        if !isDragging {
            guard hypot(now.x - start.x, now.y - start.y) > 7 else { return }
            isDragging = true
            moved(.began, now)
        }
        moved(.changed, now)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { stop(.ended) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { stop(.cancelled) }
    override func reset() { stop(.cancelled) }

    private func stop(_ phase: UIGestureRecognizer.State) {
        let at = touch?.location(in: view) ?? start, was = isDragging
        touch = nil
        isDragging = false
        if was { moved(phase, at) }
        if state == .possible { state = .failed }
    }
}

/// Watches a stroke go by without touching it, and tells when it stops and holds.
private final class HoldWatcher: UIGestureRecognizer {
    private let held: ([CGPoint]) -> Void
    var lifted: () -> Void = {}
    private var points: [CGPoint] = []
    private var touch: UITouch?
    private var timer: Timer?
    private var rest = CGPoint.zero

    init(held: @escaping ([CGPoint]) -> Void) {
        self.held = held
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesEnded = false
    }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard touch == nil, touches.count == 1, let first = touches.first else { forget(); return }
        touch = first
        rest = first.location(in: view?.superview)
        points = [rest]
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch, touches.contains(touch) else { return }
        for one in event.coalescedTouches(for: touch) ?? [touch] { points.append(one.location(in: view?.superview)) }
        let now = points[points.count - 1]
        guard hypot(now.x - rest.x, now.y - rest.y) > 5 else { return }
        rest = now
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.points.count > 6 else { return }
                let points = self.points
                self.points = []
                self.held(points)
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { forget(); lifted() }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { forget() }
    override func reset() { forget() }

    private func forget() {
        timer?.invalidate()
        timer = nil
        points = []
        touch = nil
        if state == .possible { state = .failed }
    }
}
#endif
