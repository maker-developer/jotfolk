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
