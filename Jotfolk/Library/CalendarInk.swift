import SwiftUI
import JotfolkDesign

/// Today with nothing due: a desk calendar with its day ticked off, a sun coming up and a
/// sprig by the ground, in the same ink and watercolor as the other quiet pictures (`InkScene`).
struct CalendarInk: View {
    var width: CGFloat = 240

    var body: some View {
        InkSceneView(scene: .day, width: width)
    }
}

extension InkScene {
    static let day: InkScene = {
        // The calendar, five degrees to the left about its middle.
        let tilt = inkTurn(-5, about: CGPoint(x: 160, y: 126))
        var calendar = Path()
        calendar.addRoundedRect(in: CGRect(x: 108, y: 60, width: 104, height: 136), cornerSize: CGSize(width: 9, height: 9), style: .continuous)
        // The band at the top and its two rings.
        calendar.move(to: CGPoint(x: 108, y: 90))
        calendar.addLine(to: CGPoint(x: 212, y: 90))
        for x in [134.0, 176.0] {
            calendar.move(to: CGPoint(x: x, y: 70))
            calendar.addLine(to: CGPoint(x: x, y: 52))
            calendar.addCurve(to: CGPoint(x: x + 10, y: 52), control1: CGPoint(x: x, y: 44), control2: CGPoint(x: x + 10, y: 44))
            calendar.addLine(to: CGPoint(x: x + 10, y: 70))
        }
        // The day, ticked off.
        calendar.move(to: CGPoint(x: 138, y: 142))
        calendar.addLine(to: CGPoint(x: 155, y: 159))
        calendar.addLine(to: CGPoint(x: 186, y: 121))
        var unwritten = Path()
        unwritten.move(to: CGPoint(x: 132, y: 180))
        unwritten.addLine(to: CGPoint(x: 188, y: 180))

        var path = Path()
        // The ground.
        path.move(to: CGPoint(x: 36, y: 218))
        path.addCurve(to: CGPoint(x: 290, y: 217), control1: CGPoint(x: 120, y: 216), control2: CGPoint(x: 220, y: 219))
        // The sun and its rays.
        path.addEllipse(in: CGRect(x: 243, y: 57, width: 30, height: 30))
        for step in 0..<8 {
            let angle = CGFloat(step) * .pi / 4
            path.move(to: CGPoint(x: 258 + cos(angle) * 22, y: 72 + sin(angle) * 22))
            path.addLine(to: CGPoint(x: 258 + cos(angle) * 29, y: 72 + sin(angle) * 29))
        }
        // A sprig by the ground.
        path.move(to: CGPoint(x: 72, y: 218))
        path.addCurve(to: CGPoint(x: 74, y: 172), control1: CGPoint(x: 70, y: 200), control2: CGPoint(x: 70, y: 186))
        path.move(to: CGPoint(x: 72, y: 198))
        path.addCurve(to: CGPoint(x: 52, y: 180), control1: CGPoint(x: 60, y: 197), control2: CGPoint(x: 52, y: 190))
        path.addCurve(to: CGPoint(x: 72, y: 198), control1: CGPoint(x: 64, y: 180), control2: CGPoint(x: 72, y: 188))
        path.closeSubpath()
        path.move(to: CGPoint(x: 73, y: 186))
        path.addCurve(to: CGPoint(x: 92, y: 164), control1: CGPoint(x: 86, y: 184), control2: CGPoint(x: 94, y: 174))
        path.addCurve(to: CGPoint(x: 73, y: 186), control1: CGPoint(x: 82, y: 165), control2: CGPoint(x: 73, y: 176))
        path.closeSubpath()
        // Specks.
        path.move(to: CGPoint(x: 236, y: 146))
        path.addLine(to: CGPoint(x: 236, y: 158))
        path.move(to: CGPoint(x: 230, y: 152))
        path.addLine(to: CGPoint(x: 242, y: 152))
        path.addEllipse(in: CGRect(x: 86.5, y: 88.5, width: 7, height: 7))
        path.addPath(calendar.applying(tilt))

        let wobble: [CGFloat] = [0.07, -0.05, 0.09, -0.08, 0.03, 0.1, -0.06, 0.02, -0.09, 0.05]
        let calm: [CGFloat] = [-0.04, 0.06, -0.02, 0.08, -0.07, 0.04, 0.07, -0.05, 0.03, -0.06]
        return InkScene(
            grid: CGSize(width: 320, height: 240),
            ground: 218,
            patches: [
                Patch(paint: .sage,
                      base: inkBlob(CGPoint(x: 162, y: 144), 46, 34, wobble),
                      inner: inkBlob(CGPoint(x: 158, y: 140), 26, 18, calm)),
                Patch(paint: .honey,
                      base: inkBlob(CGPoint(x: 256, y: 74), 25, 23, calm),
                      inner: inkBlob(CGPoint(x: 254, y: 72), 13, 12, wobble)),
                Patch(paint: .sky,
                      base: inkBlob(CGPoint(x: 72, y: 186), 20, 22, wobble),
                      inner: inkBlob(CGPoint(x: 72, y: 184), 10, 11, calm)),
            ],
            lines: path,
            dashed: unwritten.applying(tilt)
        )
    }()
}

/// A patch of paint for an `InkScene`: an ellipse whose edge wanders by the given amounts,
/// smoothed through the midpoints so it never shows a corner.
func inkBlob(_ center: CGPoint, _ rx: CGFloat, _ ry: CGFloat, _ wobble: [CGFloat]) -> Path {
    let count = wobble.count
    let points = (0..<count).map { index -> CGPoint in
        let angle = CGFloat(index) / CGFloat(count) * 2 * .pi
        let reach = 1 + wobble[index]
        return CGPoint(x: center.x + cos(angle) * rx * reach, y: center.y + sin(angle) * ry * reach)
    }
    func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
    var path = Path()
    path.move(to: middle(points[count - 1], points[0]))
    for index in 0..<count {
        path.addQuadCurve(to: middle(points[index], points[(index + 1) % count]), control: points[index])
    }
    path.closeSubpath()
    return path
}

/// A turn of `degrees` (to the right when positive, as on screen) about `center`.
func inkTurn(_ degrees: CGFloat, about center: CGPoint) -> CGAffineTransform {
    CGAffineTransform(translationX: center.x, y: center.y)
        .rotated(by: degrees * .pi / 180)
        .translatedBy(x: -center.x, y: -center.y)
}

extension InkScene {
    /// A free day: a cup of tea steaming on its saucer, a sprig in a little pot beside it and a
    /// cloud passing, for a day with nothing planned in the month view.
    static let freeDay: InkScene = {
        var path = Path()
        // The ground.
        path.move(to: CGPoint(x: 40, y: 218))
        path.addCurve(to: CGPoint(x: 286, y: 217), control1: CGPoint(x: 120, y: 216), control2: CGPoint(x: 214, y: 219))
        // The saucer.
        path.move(to: CGPoint(x: 112, y: 206))
        path.addCurve(to: CGPoint(x: 226, y: 206), control1: CGPoint(x: 140, y: 214), control2: CGPoint(x: 198, y: 214))
        // The cup: its rim, its sides narrowing to the foot, and the handle.
        path.addEllipse(in: CGRect(x: 124, y: 132, width: 90, height: 18))
        path.move(to: CGPoint(x: 124, y: 141))
        path.addCurve(to: CGPoint(x: 150, y: 202), control1: CGPoint(x: 125, y: 172), control2: CGPoint(x: 134, y: 196))
        path.addLine(to: CGPoint(x: 188, y: 202))
        path.addCurve(to: CGPoint(x: 214, y: 141), control1: CGPoint(x: 204, y: 196), control2: CGPoint(x: 213, y: 172))
        path.move(to: CGPoint(x: 212, y: 156))
        path.addCurve(to: CGPoint(x: 236, y: 166), control1: CGPoint(x: 230, y: 150), control2: CGPoint(x: 240, y: 156))
        path.addCurve(to: CGPoint(x: 206, y: 184), control1: CGPoint(x: 232, y: 178), control2: CGPoint(x: 220, y: 184))
        // Steam, in two loose curls.
        path.move(to: CGPoint(x: 156, y: 122))
        path.addCurve(to: CGPoint(x: 160, y: 92), control1: CGPoint(x: 146, y: 110), control2: CGPoint(x: 170, y: 104))
        path.addCurve(to: CGPoint(x: 162, y: 66), control1: CGPoint(x: 152, y: 82), control2: CGPoint(x: 168, y: 74))
        path.move(to: CGPoint(x: 182, y: 120))
        path.addCurve(to: CGPoint(x: 186, y: 96), control1: CGPoint(x: 174, y: 110), control2: CGPoint(x: 194, y: 104))
        // The pot and its sprig.
        path.move(to: CGPoint(x: 58, y: 182))
        path.addLine(to: CGPoint(x: 92, y: 182))
        path.addLine(to: CGPoint(x: 87, y: 214))
        path.addLine(to: CGPoint(x: 63, y: 214))
        path.closeSubpath()
        path.move(to: CGPoint(x: 75, y: 182))
        path.addCurve(to: CGPoint(x: 78, y: 132), control1: CGPoint(x: 73, y: 164), control2: CGPoint(x: 73, y: 146))
        path.move(to: CGPoint(x: 75, y: 164))
        path.addCurve(to: CGPoint(x: 54, y: 146), control1: CGPoint(x: 63, y: 163), control2: CGPoint(x: 54, y: 156))
        path.addCurve(to: CGPoint(x: 75, y: 164), control1: CGPoint(x: 66, y: 146), control2: CGPoint(x: 75, y: 154))
        path.closeSubpath()
        path.move(to: CGPoint(x: 76, y: 150))
        path.addCurve(to: CGPoint(x: 96, y: 128), control1: CGPoint(x: 90, y: 148), control2: CGPoint(x: 98, y: 138))
        path.addCurve(to: CGPoint(x: 76, y: 150), control1: CGPoint(x: 86, y: 129), control2: CGPoint(x: 76, y: 140))
        path.closeSubpath()
        // A cloud passing, top right.
        path.move(to: CGPoint(x: 236, y: 78))
        path.addCurve(to: CGPoint(x: 252, y: 62), control1: CGPoint(x: 234, y: 68), control2: CGPoint(x: 242, y: 60))
        path.addCurve(to: CGPoint(x: 280, y: 64), control1: CGPoint(x: 258, y: 50), control2: CGPoint(x: 276, y: 52))
        path.addCurve(to: CGPoint(x: 282, y: 80), control1: CGPoint(x: 290, y: 66), control2: CGPoint(x: 292, y: 78))
        path.addLine(to: CGPoint(x: 236, y: 80))
        // Specks.
        path.move(to: CGPoint(x: 252, y: 128))
        path.addLine(to: CGPoint(x: 252, y: 140))
        path.move(to: CGPoint(x: 246, y: 134))
        path.addLine(to: CGPoint(x: 258, y: 134))
        var dots = Path()
        dots.addEllipse(in: CGRect(x: 106, y: 86, width: 6, height: 6))

        let wobble: [CGFloat] = [0.06, -0.07, 0.1, -0.04, 0.05, 0.08, -0.06, 0.03, -0.08, 0.04]
        let calm: [CGFloat] = [-0.05, 0.05, -0.03, 0.07, -0.06, 0.03, 0.06, -0.04, 0.02, -0.05]
        return InkScene(
            grid: CGSize(width: 320, height: 240),
            ground: 218,
            patches: [
                Patch(paint: .peach,
                      base: inkBlob(CGPoint(x: 170, y: 172), 46, 30, wobble),
                      inner: inkBlob(CGPoint(x: 166, y: 168), 26, 16, calm)),
                Patch(paint: .sage,
                      base: inkBlob(CGPoint(x: 76, y: 152), 22, 26, calm),
                      inner: inkBlob(CGPoint(x: 78, y: 148), 11, 13, wobble)),
                Patch(paint: .sky,
                      base: inkBlob(CGPoint(x: 262, y: 70), 30, 15, wobble),
                      inner: inkBlob(CGPoint(x: 260, y: 68), 15, 8, calm)),
            ],
            lines: path,
            dots: dots
        )
    }()
}
