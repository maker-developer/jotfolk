import JotfolkCore
import JotfolkDesign
import SwiftUI

/// Something carried from one page to another, to tie them.
struct MapThread: Equatable {
    let from: UUID
    var to: CGPoint
    var target: UUID?
}

/// The map itself: each folder a wash of its color with its pages around it, and a thread between
/// those that have to do with each other. From far away what's left is the folders and their names.
struct MapCanvas: View, @MainActor Animatable {
    let scene: MapScene
    let camera: MapCamera
    /// The page chosen: what has to do with it stays lit.
    let lit: UUID?
    let thread: MapThread?
    /// How lit it is, and how far everything has come out of its folder.
    var light: Double
    var arrival: Double

    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .caption) private var letter: CGFloat = 11

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(light, arrival) }
        set { (light, arrival) = (newValue.first, newValue.second) }
    }

    var body: some View {
        // Read here, so it's drawn again whenever the hand moves it.
        let scale = camera.scale, offset = camera.offset
        Canvas { context, size in
            Painter(scene: scene, scale: scale, offset: offset, seen: CGRect(origin: .zero, size: size), lit: lit, thread: thread, light: light, arrival: arrival,
                    isDark: scheme == .dark, letter: min(letter, 16)).draw(&context)
        } symbols: {
            ForEach(Array(scene.looks.enumerated()), id: \.offset) { index, page in PageGlyph(page: page, size: 72).tag(index) }
        }
    }

    @MainActor
    private struct Painter {
        let scene: MapScene
        let scale: CGFloat
        let offset: CGPoint
        let seen: CGRect
        let lit: UUID?
        let thread: MapThread?
        let light: Double
        let arrival: Double
        let isDark: Bool
        let letter: CGFloat

        private func screen(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * scale - offset.x, y: point.y * scale - offset.y) }

        /// Where a page is, on its way out of the middle of its folder.
        private func spot(_ node: MapScene.Node) -> CGPoint {
            screen(CGPoint(x: node.home.x + (node.point.x - node.home.x) * arrival, y: node.home.y + (node.point.y - node.home.y) * arrival))
        }

        /// The outermost folders never get too small to be told apart.
        private func side(_ node: MapScene.Node) -> CGFloat { node.isMain ? max(node.face * scale, 28) : node.face * scale }

        /// 0 from far away, 1 once there's room for every name.
        private var bare: CGFloat { min(max((scale - 0.5) / 0.2, 0), 1) }

        /// What a folder and its name take on the screen.
        private func covers(_ node: MapScene.Node) -> [CGRect] {
            let at = spot(node), side = side(node), wide = node.wide * (letter + 2) / 11 + 10
            return [CGRect(x: at.x - side / 2, y: at.y - side / 2, width: side, height: side),
                    CGRect(x: at.x - wide / 2, y: at.y + side / 2 + 2, width: wide, height: CGFloat(node.lines.count) * (letter + 5))]
        }

        func draw(_ context: inout GraphicsContext) {
            let near = Set(lit.map { id in [id] + (scene.around[id] ?? []).map { $0.other(than: id) } } ?? [])
            rings(&context)
            threads(&context)
            // From far away the folders' names are over some of their pages, which step aside.
            let bare = bare, over = bare < 1 ? scene.order.filter(\.isMain).flatMap { covers($0) } : []
            for node in scene.order {
                let at = spot(node), side = side(node)
                guard seen.insetBy(dx: -side - 60, dy: -side - 60).contains(at) else { continue }
                let isNear = near.contains(node.id), box = CGRect(x: at.x - side / 2, y: at.y - side / 2, width: side, height: side)
                var layer = context
                layer.opacity = (lit == nil || isNear ? 1 : 1 - 0.8 * light) * min(arrival * 2, 1)
                if !node.isMain, node.id != lit, over.contains(where: { $0.intersects(box.insetBy(dx: side * 0.2, dy: side * 0.2)) }) { layer.opacity *= bare }
                if node.id == lit || node.id == thread?.target || node.id == thread?.from {
                    let halo = box.insetBy(dx: -side * 0.2, dy: -side * 0.2)
                    layer.fill(Path(ellipseIn: halo), with: .color(Theme.accent.opacity((isDark ? 0.42 : 0.24) * (node.id == lit ? light : 1))))
                }
                if let face = context.resolveSymbol(id: node.look) { layer.draw(face, in: box) }
                name(node, under: CGPoint(x: at.x, y: box.maxY + 3), isNear: isNear, in: &layer)
            }
            if let thread, let from = scene.nodes[thread.from] {
                var path = Path()
                path.move(to: spot(from))
                path.addLine(to: thread.target.flatMap { scene.nodes[$0] }.map(spot) ?? thread.to)
                context.stroke(path, with: .color(Theme.accent), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                if thread.target == nil { context.fill(Path(ellipseIn: CGRect(x: thread.to.x - 6, y: thread.to.y - 6, width: 12, height: 12)), with: .color(Theme.accent)) }
            }
        }

        private func rings(_ context: inout GraphicsContext) {
            for ring in scene.rings {
                let radius = ring.place.radius * scale * (0.6 + 0.4 * arrival), at = screen(CGPoint(x: ring.place.x, y: ring.place.y))
                let box = CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2)
                guard box.intersects(seen) else { continue }
                context.fill(Path(ellipseIn: box), with: .color(ring.paint.opacity((isDark ? 0.2 : 0.12) * arrival * (1 - 0.45 * light))))
                if let title = ring.title {
                    let text = context.resolve(Text(verbatim: title).font(.system(size: letter + 2, weight: .semibold)).foregroundStyle(Theme.graphite))
                    var layer = context
                    layer.opacity = arrival * (1 - 0.8 * light)
                    layer.draw(text, at: CGPoint(x: at.x, y: box.minY - 5), anchor: .bottom)
                }
            }
        }

        private func threads(_ context: inout GraphicsContext) {
            let come = max(0, (arrival - 0.7) / 0.3)
            guard come > 0 else { return }
            for tie in scene.ties {
                guard let one = scene.nodes[tie.a], let other = scene.nodes[tie.b] else { continue }
                let a = spot(one), b = spot(other), x = b.x - a.x, y = b.y - a.y
                // A little bent, so two that go the same way don't lie on each other.
                let bend = CGPoint(x: (a.x + b.x) / 2 - y * 0.13, y: (a.y + b.y) / 2 + x * 0.13)
                guard CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(x), height: abs(y)).insetBy(dx: -40, dy: -40).intersects(seen) else { continue }
                var path = Path()
                path.move(to: a)
                path.addQuadCurve(to: b, control: bend)
                let isLit = lit != nil && (tie.a == lit || tie.b == lit), dash: [CGFloat] = tie.isFaint ? [2, 5] : []
                let still = (tie.isFaint ? 0.12 + 0.16 * bare : 0.38) * come * (lit == nil ? 1 : isLit ? 1 - light : 1 - 0.8 * light)
                context.stroke(path, with: .color(Theme.ink.opacity(still)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: dash))
                if isLit { context.stroke(path, with: .color(Theme.accent.opacity(light * come)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: dash)) }
            }
        }

        private func name(_ node: MapScene.Node, under at: CGPoint, isNear: Bool, in context: inout GraphicsContext) {
            // Pages say their name from near; folders, from anywhere.
            let from = node.depth == nil ? 0.6 : 0.42, close = min(max((scale - from) / 0.12, 0), 1)
            let shows = node.isMain ? 1 : isNear ? max(close, light) : close
            guard shows > 0.02 else { return }
            let size = node.isMain ? (letter + 2) * min(max(scale, 1), 1.35) : letter * min(max(scale, isNear ? 1 : 0.84), 1.35)
            // From far away the names lie on other things.
            let bare = bare, needsGround = (node.isMain || isNear) && bare < 1
            let texts = node.lines.map { context.resolve(Text(verbatim: $0).font(.system(size: size, weight: node.depth == nil ? .medium : .semibold)).foregroundStyle(Theme.ink)) }
            let sizes = texts.map { $0.measure(in: CGSize(width: 400, height: 100)) }
            var layer = context
            layer.opacity *= shows
            if needsGround, let wide = sizes.map(\.width).max() {
                let tall = sizes.reduce(0) { $0 + $1.height }
                layer.fill(Path(roundedRect: CGRect(x: at.x - wide / 2 - 6, y: at.y - 1, width: wide + 12, height: tall + 3), cornerRadius: 8, style: .continuous), with: .color(Theme.page.opacity(0.82 * (1 - bare))))
            }
            var y = at.y
            for (text, size) in zip(texts, sizes) {
                layer.draw(text, at: CGPoint(x: at.x, y: y), anchor: .top)
                y += size.height
            }
        }
    }
}
