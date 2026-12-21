import SwiftUI
import JotfolkDesign

// More pictures for the quiet moments, in the same ink and watercolor as `InkScenes`: an empty
// bin, two speech bubbles, an hourglass, an open folder, a sleeping robot, a desk with its lamp
// on, a letter on its way and an unplugged cable. Each one draws itself in like ink from a pen,
// and some carry a small living touch (`InkAccent`): a leaf falling into place, a robot's Zzz, a
// lamp's glow, two sparks. With Reduce Motion they are simply there, at rest.

private func q(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

private let wobble: [CGFloat] = [0.06, -0.07, 0.1, -0.04, 0.05, 0.08, -0.06, 0.03, -0.08, 0.04]
private let calm: [CGFloat] = [-0.05, 0.05, -0.03, 0.07, -0.06, 0.03, 0.06, -0.04, 0.02, -0.05]

/// A leaf: a pointed oval along `degrees` (0 points right) with its middle vein.
func inkLeaf(_ center: CGPoint, length: CGFloat, degrees: CGFloat) -> Path {
    let half = length / 2
    var path = Path()
    path.move(to: q(-half, 0))
    path.addQuadCurve(to: q(half, 0), control: q(0, -length * 0.42))
    path.addQuadCurve(to: q(-half, 0), control: q(0, length * 0.36))
    path.closeSubpath()
    path.move(to: q(-half * 0.7, 0))
    path.addLine(to: q(half * 0.55, -length * 0.04))
    let place = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: degrees * .pi / 180)
    return path.applying(place)
}

private func groundLine(_ y: CGFloat, from x0: CGFloat = 40, to x1: CGFloat = 284) -> Path {
    var path = Path()
    path.move(to: q(x0, y))
    path.addCurve(to: q(x1, y - 1), control1: q(x0 + 80, y - 2), control2: q(x1 - 80, y + 1))
    return path
}

private func patch(_ paint: InkPaint, _ center: CGPoint, _ rx: CGFloat, _ ry: CGFloat, flip: Bool = false) -> InkScene.Patch {
    InkScene.Patch(
        paint: paint,
        base: inkBlob(center, rx, ry, flip ? calm : wobble),
        inner: inkBlob(CGPoint(x: center.x - rx * 0.08, y: center.y - ry * 0.1), rx * 0.55, ry * 0.55, flip ? wobble : calm)
    )
}

private func plus(_ path: inout Path, at c: CGPoint) {
    path.move(to: q(c.x, c.y - 6))
    path.addLine(to: q(c.x, c.y + 6))
    path.move(to: q(c.x - 6, c.y))
    path.addLine(to: q(c.x + 6, c.y))
}

extension InkScene {
    /// The trash, empty: a bin with its lid ajar, a leaf resting by it. A second leaf
    /// (`InkAccent.fallingLeaf`) drifts down beside it.
    static let emptyTrash: InkScene = {
        var path = groundLine(214)
        // The bin, narrowing to its foot, with three ribs.
        path.move(to: q(124, 112))
        path.addLine(to: q(134, 212))
        path.addLine(to: q(186, 212))
        path.addLine(to: q(196, 112))
        path.move(to: q(146, 128)); path.addLine(to: q(149, 198))
        path.move(to: q(160, 128)); path.addLine(to: q(160, 198))
        path.move(to: q(174, 128)); path.addLine(to: q(171, 198))
        // The lid, tipped open, with its handle.
        var lid = Path()
        lid.move(to: q(116, 104))
        lid.addLine(to: q(204, 104))
        lid.move(to: q(148, 104))
        lid.addCurve(to: q(172, 104), control1: q(149, 92), control2: q(171, 92))
        path.addPath(lid.applying(inkTurn(-12, about: q(204, 108))))
        // A leaf already on the ground, and a speck in the air.
        path.addPath(inkLeaf(q(88, 204), length: 30, degrees: -14))
        plus(&path, at: q(250, 70))
        var dots = Path()
        dots.addEllipse(in: CGRect(x: 78, y: 92, width: 6, height: 6))
        return InkScene(
            grid: CGSize(width: 320, height: 240), ground: 214,
            patches: [patch(.sky, q(160, 166), 36, 44), patch(.sage, q(90, 202), 20, 11, flip: true)],
            lines: path,
            dots: dots
        )
    }()

    /// No comments yet: two speech bubbles, one with words only begun, one with an answer coming.
    static let noComments: InkScene = {
        var path = Path()
        path.addRoundedRect(in: CGRect(x: 56, y: 62, width: 128, height: 74), cornerSize: CGSize(width: 22, height: 22))
        // Its tail, down to the left (drawn over the bubble's edge).
        path.move(to: q(88, 135))
        path.addQuadCurve(to: q(76, 162), control: q(86, 152))
        path.addQuadCurve(to: q(112, 135), control: q(98, 150))
        path.addRoundedRect(in: CGRect(x: 178, y: 120, width: 94, height: 58), cornerSize: CGSize(width: 20, height: 20))
        path.move(to: q(236, 177))
        path.addQuadCurve(to: q(254, 198), control: q(246, 190))
        path.addQuadCurve(to: q(254, 177), control: q(252, 186))
        var written = Path()
        written.move(to: q(80, 90)); written.addLine(to: q(160, 90))
        written.move(to: q(80, 108)); written.addLine(to: q(136, 108))
        var dots = Path()
        for x in [205.0, 225, 245] { dots.addEllipse(in: CGRect(x: x - 4, y: 145, width: 8, height: 8)) }
        dots.addEllipse(in: CGRect(x: 268, y: 74, width: 6, height: 6))
        plus(&path, at: q(42, 190))
        return InkScene(
            grid: CGSize(width: 320, height: 240), ground: 200,
            patches: [patch(.sky, q(120, 100), 60, 34), patch(.peach, q(226, 150), 44, 26, flip: true)],
            lines: path,
            dashed: written,
            dots: dots
        )
    }()

    /// No earlier versions: an hourglass with its sand still mostly on top, a trail of moments.
    static let noHistory: InkScene = {
        var path = groundLine(206, from: 60, to: 262)
        // Its two caps and posts.
        path.move(to: q(110, 58)); path.addLine(to: q(210, 58))
        path.move(to: q(110, 200)); path.addLine(to: q(210, 200))
        path.move(to: q(118, 58)); path.addLine(to: q(118, 200))
        path.move(to: q(202, 58)); path.addLine(to: q(202, 200))
        // The glass, pinched at its waist.
        path.move(to: q(130, 62))
        path.addCurve(to: q(155, 129), control1: q(130, 100), control2: q(150, 116))
        path.addCurve(to: q(130, 196), control1: q(150, 142), control2: q(130, 158))
        path.move(to: q(190, 62))
        path.addCurve(to: q(165, 129), control1: q(190, 100), control2: q(170, 116))
        path.addCurve(to: q(190, 196), control1: q(170, 142), control2: q(190, 158))
        // The sand above, and the little heap below.
        path.move(to: q(138, 88))
        path.addQuadCurve(to: q(182, 88), control: q(160, 96))
        path.move(to: q(138, 194))
        path.addQuadCurve(to: q(182, 194), control: q(160, 170))
        var falling = Path()
        falling.move(to: q(160, 132)); falling.addLine(to: q(160, 176))
        var dots = Path()
        for (x, y, r) in [(232.0, 92.0, 3.5), (246, 80, 3.0), (258, 72, 2.5)] {
            dots.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        }
        plus(&path, at: q(76, 84))
        return InkScene(
            grid: CGSize(width: 320, height: 240), ground: 206,
            patches: [patch(.sky, q(160, 92), 30, 24), patch(.honey, q(160, 184), 28, 14, flip: true)],
            lines: path,
            dashed: falling,
            dots: dots
        )
    }()

    /// A project with no files yet: an open folder with two sheets peeking out, one on the floor.
    static let emptyFolder: InkScene = {
        var path = groundLine(214)
        // The folder's back, with its tab.
        path.move(to: q(92, 212))
        path.addLine(to: q(92, 112))
        path.addLine(to: q(140, 112))
        path.addLine(to: q(150, 124))
        path.addLine(to: q(228, 124))
        path.addLine(to: q(228, 146))
        // Two sheets peeking out, a little crooked.
        path.move(to: q(112, 146)); path.addLine(to: q(106, 90)); path.addLine(to: q(164, 84)); path.addLine(to: q(170, 146))
        path.move(to: q(156, 146)); path.addLine(to: q(166, 100)); path.addLine(to: q(214, 110)); path.addLine(to: q(206, 146))
        // The front, open toward us.
        path.move(to: q(82, 148))
        path.addLine(to: q(240, 148))
        path.addLine(to: q(230, 212))
        path.addLine(to: q(92, 212))
        path.closeSubpath()
        // A sheet that slid out onto the floor.
        path.move(to: q(246, 210)); path.addLine(to: q(256, 190)); path.addLine(to: q(290, 196)); path.addLine(to: q(282, 212))
        var lines = Path()
        lines.move(to: q(120, 104)); lines.addLine(to: q(152, 101))
        lines.move(to: q(122, 118)); lines.addLine(to: q(146, 116))
        lines.move(to: q(172, 116)); lines.addLine(to: q(202, 122))
        plus(&path, at: q(60, 76))
        var dots = Path()
        dots.addEllipse(in: CGRect(x: 248, y: 82, width: 6, height: 6))
        return InkScene(
            grid: CGSize(width: 320, height: 240), ground: 214,
            patches: [patch(.honey, q(162, 182), 70, 28), patch(.peach, q(268, 202), 18, 9, flip: true)],
            lines: path,
            dashed: lines,
            dots: dots
        )
    }()

    /// An agent that hasn't started yet: a small robot dozing, its Zzz (`InkAccent.zzz`) rising.
    static let sleepingBot: InkScene = {
        var path = groundLine(214, from: 70, to: 254)
        path.addRoundedRect(in: CGRect(x: 120, y: 108, width: 80, height: 70), cornerSize: CGSize(width: 18, height: 18))
        // Antenna, ears, closed eyes and a small mouth.
        path.move(to: q(160, 108)); path.addCurve(to: q(162, 88), control1: q(158, 100), control2: q(164, 94))
        path.addEllipse(in: CGRect(x: 156, y: 76, width: 12, height: 12))
        path.addRoundedRect(in: CGRect(x: 110, y: 130, width: 10, height: 26), cornerSize: CGSize(width: 4, height: 4))
        path.addRoundedRect(in: CGRect(x: 200, y: 130, width: 10, height: 26), cornerSize: CGSize(width: 4, height: 4))
        path.move(to: q(136, 138)); path.addQuadCurve(to: q(152, 138), control: q(144, 146))
        path.move(to: q(168, 138)); path.addQuadCurve(to: q(184, 138), control: q(176, 146))
        path.move(to: q(154, 160)); path.addQuadCurve(to: q(166, 160), control: q(160, 163))
        // Its body, under a blanket's fold.
        path.addRoundedRect(in: CGRect(x: 128, y: 180, width: 64, height: 32), cornerSize: CGSize(width: 10, height: 10))
        path.move(to: q(118, 196)); path.addQuadCurve(to: q(202, 194), control: q(160, 206))
        return InkScene(
            grid: CGSize(width: 320, height: 240), ground: 214,
            patches: [patch(.honey, q(160, 144), 46, 40), patch(.sage, q(160, 200), 44, 14, flip: true), patch(.peach, q(162, 82), 10, 10)],
            lines: path
        )
    }()

    /// Welcome: a desk with an open notebook and its lamp on (`InkAccent.glow`).
    static let welcome: InkScene = {
        var path = groundLine(214)
        // The desk and its legs.
        path.move(to: q(60, 170)); path.addLine(to: q(262, 170))
        path.move(to: q(78, 170)); path.addLine(to: q(82, 212))
        path.move(to: q(244, 170)); path.addLine(to: q(240, 212))
        // The notebook, open.
        path.move(to: q(92, 166)); path.addLine(to: q(96, 146)); path.addCurve(to: q(130, 152), control1: q(108, 144), control2: q(122, 146))
        path.addCurve(to: q(162, 144), control1: q(138, 146), control2: q(152, 143))
        path.addLine(to: q(166, 164))
        path.move(to: q(130, 152)); path.addLine(to: q(130, 168))
        path.move(to: q(92, 166)); path.addQuadCurve(to: q(166, 164), control: q(130, 174))
        // The lamp: its foot, its arm, its shade.
        path.addEllipse(in: CGRect(x: 196, y: 162, width: 40, height: 8))
        path.move(to: q(216, 164)); path.addLine(to: q(228, 118)); path.addLine(to: q(208, 88))
        // The shade: a cone tipped toward the notebook, its narrow back up at the arm.
        path.move(to: q(200, 76))
        path.addLine(to: q(216, 90))
        path.addLine(to: q(204, 122))
        path.addQuadCurve(to: q(164, 98), control: q(176, 120))
        path.closeSubpath()
        var writing = Path()
        writing.move(to: q(102, 156)); writing.addLine(to: q(124, 158))
        writing.move(to: q(138, 154)); writing.addLine(to: q(156, 152))
        plus(&path, at: q(84, 86))
        var dots = Path()
        dots.addEllipse(in: CGRect(x: 268, y: 98, width: 6, height: 6))
        return InkScene(
            grid: CGSize(width: 320, height: 240), ground: 214,
            patches: [patch(.sky, q(130, 158), 38, 13), patch(.peach, q(194, 102), 22, 15, flip: true)],
            lines: path,
            dashed: writing,
            dots: dots
        )
    }()

    /// A letter on its way, with lines of speed behind it.
    static let letter: InkScene = {
        let tilt = inkTurn(-10, about: q(176, 132))
        var envelope = Path()
        envelope.addRoundedRect(in: CGRect(x: 124, y: 98, width: 104, height: 68), cornerSize: CGSize(width: 6, height: 6))
        envelope.move(to: q(126, 102)); envelope.addLine(to: q(176, 138)); envelope.addLine(to: q(226, 102))
        var path = envelope.applying(tilt)
        plus(&path, at: q(262, 70))
        var speed = Path()
        speed.move(to: q(56, 112)); speed.addLine(to: q(104, 118))
        speed.move(to: q(42, 136)); speed.addLine(to: q(100, 138))
        speed.move(to: q(62, 160)); speed.addLine(to: q(106, 156))
        var dots = Path()
        dots.addEllipse(in: CGRect(x: 172, y: 134, width: 8, height: 8))
        return InkScene(
            grid: CGSize(width: 320, height: 240), ground: 0,
            patches: [patch(.peach, q(178, 134), 54, 36)],
            lines: path,
            dashed: speed,
            dots: dots.applying(tilt)
        )
    }()

    /// No connection: a plug lying apart from its socket, two sparks between (`InkAccent.sparks`).
    static let unplugged: InkScene = {
        var path = groundLine(214)
        // The cable, along the floor and up to the plug.
        path.move(to: q(36, 212))
        path.addCurve(to: q(104, 206), control1: q(62, 210), control2: q(88, 212))
        path.addCurve(to: q(126, 156), control1: q(122, 200), control2: q(112, 170))
        // The plug and its prongs.
        path.addRoundedRect(in: CGRect(x: 122, y: 134, width: 34, height: 28), cornerSize: CGSize(width: 7, height: 7))
        path.move(to: q(156, 142)); path.addLine(to: q(172, 142))
        path.move(to: q(156, 154)); path.addLine(to: q(172, 154))
        // The socket on the wall, and its two holes.
        path.addRoundedRect(in: CGRect(x: 216, y: 108, width: 50, height: 76), cornerSize: CGSize(width: 12, height: 12))
        path.addRoundedRect(in: CGRect(x: 228, y: 130, width: 26, height: 32), cornerSize: CGSize(width: 10, height: 10))
        var dots = Path()
        dots.addEllipse(in: CGRect(x: 234, y: 142, width: 5, height: 5))
        dots.addEllipse(in: CGRect(x: 243, y: 142, width: 5, height: 5))
        dots.addEllipse(in: CGRect(x: 70, y: 84, width: 6, height: 6))
        return InkScene(
            grid: CGSize(width: 320, height: 240), ground: 214,
            patches: [patch(.peach, q(139, 148), 22, 18), patch(.sky, q(241, 146), 30, 42, flip: true)],
            lines: path,
            dots: dots
        )
    }()
}

// MARK: - Drawing in

/// A scene that draws itself in: the ink runs along its lines as from a pen, then the paint
/// soaks in under it, then the dots land. With Reduce Motion it is there at once.
struct InkSceneDrawIn: View {
    let scene: InkScene
    let width: CGFloat
    var accent: InkAccent?
    var delay: Double = 0.05

    @State private var progress: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        InkSceneDrawing(scene: scene, progress: progress)
            .frame(width: width, height: width * scene.grid.height / scene.grid.width)
            .overlay {
                if let accent {
                    InkAccentLayer(accent: accent, grid: scene.grid, isReady: progress >= 1 || reduceMotion)
                }
            }
            .accessibilityHidden(true)
            .onAppear {
                guard progress < 1 else { return }
                if reduceMotion {
                    progress = 1
                } else {
                    withAnimation(.easeInOut(duration: 1.3).delay(delay)) { progress = 1 }
                }
            }
    }
}

private struct InkSceneDrawing: View, Animatable {
    let scene: InkScene
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let ink = min(1, progress / 0.8)
        let paint = max(0, min(1, (progress - 0.35) / 0.6))
        let dots = max(0, min(1, (progress - 0.85) / 0.15))
        Canvas { context, size in
            let unit = size.width / scene.grid.width
            context.scaleBy(x: unit, y: unit)
            if paint > 0 {
                context.drawLayer { layer in
                    layer.addFilter(.blur(radius: 0.9 + (1 - paint) * 3))
                    layer.opacity = paint
                    for patch in scene.patches {
                        layer.fill(patch.base, with: .color(patch.paint.fill.opacity(0.55)))
                        layer.fill(patch.inner, with: .color(patch.paint.fill.opacity(0.35)))
                        layer.stroke(patch.base, with: .color(patch.paint.rim.opacity(0.45)), lineWidth: 1.6)
                    }
                }
            }
            let shading = GraphicsContext.Shading.color(Theme.ink)
            let line = StrokeStyle(lineWidth: InkScene.weight, lineCap: .round, lineJoin: .round)
            context.stroke(ink >= 1 ? scene.lines : scene.lines.trimmedPath(from: 0, to: ink), with: shading, style: line)
            var dashed = line
            dashed.dash = [2, 8]
            context.stroke(ink >= 1 ? scene.dashed : scene.dashed.trimmedPath(from: 0, to: ink), with: shading, style: dashed)
            if dots > 0 {
                context.opacity = dots
                context.fill(scene.dots, with: shading)
            }
        }
    }
}

// MARK: - The living touches

/// A small thing that keeps moving once a picture is drawn.
enum InkAccent {
    /// A leaf drifting down beside the bin, once, and resting there.
    case fallingLeaf
    /// The sleeping robot's Zzz, rising and fading, again and again.
    case zzz
    /// The lamp's warm glow, breathing.
    case glow
    /// Two sparks between the plug and the socket, now and then.
    case sparks
}

private struct InkAccentLayer: View {
    let accent: InkAccent
    let grid: CGSize
    let isReady: Bool

    @State private var start = Date()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion || !isReady)) { timeline in
            let t = (reduceMotion || !isReady) ? (reduceMotion ? 100 : 0) : timeline.date.timeIntervalSince(start)
            Canvas { context, size in
                let unit = size.width / grid.width
                context.scaleBy(x: unit, y: unit)
                draw(&context, t: t)
            }
        }
        .onChange(of: isReady) { _, ready in if ready { start = Date() } }
        .allowsHitTesting(false)
    }

    private func draw(_ context: inout GraphicsContext, t: Double) {
        let ink = GraphicsContext.Shading.color(Theme.ink)
        let line = StrokeStyle(lineWidth: InkScene.weight, lineCap: .round, lineJoin: .round)
        switch accent {
        case .fallingLeaf:
            guard isReady || reduceMotion else { return }
            // 2.6 seconds from above the bin to the floor, swaying, then still.
            let f = min(1, t / 2.6)
            let eased = 1 - pow(1 - f, 2)
            let x = 236 + sin(f * .pi * 3) * 18 * (1 - f)
            let y = 40 + (203 - 40) * eased
            let turn = sin(f * .pi * 3) * 40 * (1 - f) - 8
            let leaf = inkLeaf(CGPoint(x: x, y: y), length: 30, degrees: turn)
            context.fill(inkBlob(CGPoint(x: x, y: y), 17, 10, wobble), with: .color(InkPaint.honey.fill.opacity(0.5)))
            context.stroke(leaf, with: ink, style: line)
        case .zzz:
            guard isReady || reduceMotion else { return }
            for index in 0..<3 {
                let phase = reduceMotion ? Double(index) / 3 : ((t / 3.2) + Double(index) / 3).truncatingRemainder(dividingBy: 1)
                let size = 8 + phase * 10
                let x = 204 + phase * 34 + sin(phase * .pi * 2) * 4
                let y = 100 - phase * 70
                var z = Path()
                z.move(to: CGPoint(x: x, y: y))
                z.addLine(to: CGPoint(x: x + size, y: y))
                z.addLine(to: CGPoint(x: x, y: y + size))
                z.addLine(to: CGPoint(x: x + size, y: y + size))
                var faded = context
                faded.opacity = reduceMotion ? 1 : sin(phase * .pi)
                faded.stroke(z, with: ink, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
        case .glow:
            let breath = reduceMotion ? 0.5 : (sin(t * 1.8) + 1) / 2
            let reveal = isReady || reduceMotion ? min(1, t / 0.8) : 0
            var light = context
            light.addFilter(.blur(radius: 6))
            light.opacity = reveal * (0.35 + breath * 0.3)
            var beam = Path()
            beam.move(to: CGPoint(x: 166, y: 102))
            beam.addLine(to: CGPoint(x: 202, y: 122))
            beam.addLine(to: CGPoint(x: 186, y: 166))
            beam.addLine(to: CGPoint(x: 96, y: 166))
            beam.closeSubpath()
            light.fill(beam, with: .color(InkPaint.honey.fill))
        case .sparks:
            guard isReady || reduceMotion else { return }
            // A short flicker every two seconds.
            let cycle = t.truncatingRemainder(dividingBy: 2.2)
            let on = reduceMotion ? 1 : max(0, 1 - abs(cycle - 0.25) / 0.25)
            guard on > 0 else { return }
            var spark = Path()
            spark.move(to: CGPoint(x: 186, y: 134)); spark.addLine(to: CGPoint(x: 194, y: 124))
            spark.move(to: CGPoint(x: 190, y: 148)); spark.addLine(to: CGPoint(x: 202, y: 148))
            spark.move(to: CGPoint(x: 186, y: 162)); spark.addLine(to: CGPoint(x: 194, y: 172))
            var lit = context
            lit.opacity = on
            lit.stroke(spark, with: .color(InkPaint.honey.rim), style: line)
        }
    }
}

// MARK: - A quiet empty state for sheets and panels

/// The empty state of a sheet or a panel: the picture drawing itself in, a heading and a line
/// under it, centered in the space there is. `EmptyScreen` is the tabs' own, lined up by ground.
struct InkVignette<Action: View>: View {
    let scene: InkScene
    var width: CGFloat = 200
    var accent: InkAccent?
    let title: Text
    var detail: Text?
    /// A puff of watercolor that blooms out once, as when something has just been cleared.
    var puff = false
    @ViewBuilder var action: () -> Action

    var body: some View {
        VStack(spacing: Theme.Space.s) {
            InkSceneDrawIn(scene: scene, width: width, accent: accent)
                .overlay { if puff { InkPuff() } }
                .padding(.bottom, Theme.Space.s)
            title
                .font(.jfHeading3)
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
            if let detail {
                detail
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
            }
            action()
                .padding(.top, Theme.Space.s)
        }
        .padding(Theme.Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .jfArrival(0, rise: 8)
    }
}

extension InkVignette where Action == EmptyView {
    init(scene: InkScene, width: CGFloat = 200, accent: InkAccent? = nil, title: Text, detail: Text? = nil, puff: Bool = false) {
        self.init(scene: scene, width: width, accent: accent, title: title, detail: detail, puff: puff) { EmptyView() }
    }
}

/// Watercolor blooming out from the middle and drying away: a little "puff" when something
/// is cleared. Plays once when it appears.
struct InkPuff: View {
    @State private var spread: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let blobs: [(InkPaint, CGFloat, CGFloat, CGFloat, Int)] = [
        (.sky, -0.22, -0.1, 0.5, 0), (.peach, 0.2, -0.16, 0.4, 1), (.sage, 0.08, 0.18, 0.45, 2),
        (.honey, -0.18, 0.16, 0.35, 3), (.sky, 0.26, 0.08, 0.3, 1),
    ]

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                ForEach(Array(blobs.enumerated()), id: \.offset) { _, blob in
                    InkBlob(variant: blob.4)
                        .fill(blob.0.fill.opacity(0.6))
                        .frame(width: side * blob.3, height: side * blob.3 * 0.8)
                        .offset(x: proxy.size.width * blob.1 * spread * 1.4, y: proxy.size.height * blob.2 * spread * 1.4)
                        .scaleEffect(0.3 + spread * 0.9)
                }
            }
            .blur(radius: 2 + spread * 6)
            .opacity(Double(1 - spread))
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { spread = 1; return }
            withAnimation(.easeOut(duration: 1.1)) { spread = 1 }
        }
    }
}

// MARK: - A scribble, for work going on

/// A line of ink that writes and rewrites itself, for an agent at work.
struct InkScribble: View {
    var width: CGFloat = 26
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let t = reduceMotion ? 0.6 : timeline.date.timeIntervalSinceReferenceDate
            let phase = CGFloat((t / 1.6).truncatingRemainder(dividingBy: 1))
            Canvas { context, size in
                var path = Path()
                let h = size.height
                path.move(to: CGPoint(x: 1, y: h * 0.6))
                let loops = 4
                for index in 0..<loops {
                    let x0 = 1 + CGFloat(index) * (size.width - 2) / CGFloat(loops)
                    let step = (size.width - 2) / CGFloat(loops)
                    path.addCurve(
                        to: CGPoint(x: x0 + step, y: h * 0.6),
                        control1: CGPoint(x: x0 + step * 0.9, y: h * 0.05),
                        control2: CGPoint(x: x0 - step * 0.1, y: h * 0.95)
                    )
                }
                // The pen writes it in, then lifts it away from the start.
                let head = min(1, phase * 1.6)
                let tail = max(0, phase * 1.6 - 0.6)
                context.stroke(
                    path.trimmedPath(from: reduceMotion ? 0 : tail, to: reduceMotion ? 1 : head),
                    with: .foreground,
                    style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)
                )
            }
        }
        .frame(width: width, height: width * 0.45)
        .accessibilityHidden(true)
    }
}
