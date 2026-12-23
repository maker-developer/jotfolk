import SwiftUI

// On a call an agent becomes a telephone: the same gummy, stretched into a handset, with its eyes on
// the grip. It isn't a drawing swapped for another. Both outlines are walked in the same number of
// steps, each step of one goes to its own on the other, and any point of the way is a body too.

enum CursorPhone {
    /// Where its eyes go, on the square of 100, how much room they have, and how much its head leans:
    /// they follow the grip.
    static let face = CGPoint(x: 40, y: 60.5)
    static let faceScale: CGFloat = 0.86
    static let lean: CGFloat = .pi * 0.2

    /// A chubby handset, its ear up and to the left like the tip of a cursor, its mouth down and to the
    /// right, and the hollow between them facing up.
    static let outline: Path = {
        func round(_ path: Path, _ width: CGFloat) -> Path { path.strokedPath(StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)) }
        func line(_ from: CGPoint, _ to: CGPoint) -> Path { Path { $0.move(to: from); $0.addLine(to: to) } }
        let grip = Path { path in
            path.move(to: CGPoint(x: 28, y: 29))
            path.addCurve(to: CGPoint(x: 71, y: 72), control1: CGPoint(x: 27, y: 53), control2: CGPoint(x: 47, y: 73))
        }
        return round(grip, 36).union(round(line(CGPoint(x: 28, y: 26), CGPoint(x: 43, y: 25)), 31)).union(round(line(CGPoint(x: 74, y: 72), CGPoint(x: 75, y: 57)), 31))
    }()

    // MARK: From one to the other

    /// Points in each outline: enough for the roundest corner to stay round.
    static let steps = 180

    /// Each cursor's outline and the phone's, step by step.
    private static let walks: [CursorShape: (own: [CGPoint], phone: [CGPoint])] = {
        let phone = walk(outline)
        return Dictionary(uniqueKeysWithValues: CursorShape.allCases.map { shape in
            let own = walk(shape.outline)
            return (shape, (own, matched(phone, to: own)))
        })
    }()

    /// The outline of a shape on its way to being a phone: 0 is itself, 1 a phone. It can go a little
    /// past either end, as a spring does.
    static func outline(of shape: CursorShape, phone: CGFloat) -> Path {
        if phone == 0 { return shape.outline }
        guard let (own, other) = walks[shape] else { return shape.outline }
        let points = zip(own, other).map { CGPoint(x: $0.x + ($1.x - $0.x) * phone, y: $0.y + ($1.y - $0.y) * phone) }
        // Through the middles, bending at each point: no corner shows.
        var path = Path()
        func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        path.move(to: middle(points[points.count - 1], points[0]))
        for index in points.indices { path.addQuadCurve(to: middle(points[index], points[(index + 1) % points.count]), control: points[index]) }
        path.closeSubpath()
        return path
    }

    /// The outer edge in equal steps, always turning the same way.
    static func walk(_ path: Path) -> [CGPoint] {
        var lines: [[CGPoint]] = [], line: [CGPoint] = []
        func last() -> CGPoint { line.last ?? .zero }
        path.forEach { element in
            switch element {
            case .move(let to):
                if line.count > 2 { lines.append(line) }
                line = [to]
            case .line(let to): line.append(to)
            case .quadCurve(let to, let control):
                let from = last()
                for step in 1...16 {
                    let t = CGFloat(step) / 16, u = 1 - t
                    line.append(CGPoint(x: u * u * from.x + 2 * u * t * control.x + t * t * to.x, y: u * u * from.y + 2 * u * t * control.y + t * t * to.y))
                }
            case .curve(let to, let one, let two):
                let from = last()
                for step in 1...20 {
                    let t = CGFloat(step) / 20, u = 1 - t
                    let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
                    line.append(CGPoint(x: a * from.x + b * one.x + c * two.x + d * to.x, y: a * from.y + b * one.y + c * two.y + d * to.y))
                }
            case .closeSubpath: break
            }
        }
        if line.count > 2 { lines.append(line) }
        // Blown up, a shape can leave crumbs of its skeleton inside: the edge is the biggest.
        guard var edge = lines.max(by: { abs(area($0)) < abs(area($1)) }) else { return Array(repeating: .zero, count: steps) }
        if area(edge) < 0 { edge.reverse() }
        edge.append(edge[0])
        var reached: [CGFloat] = [0]
        for (a, b) in zip(edge, edge.dropFirst()) { reached.append(reached[reached.count - 1] + hypot(b.x - a.x, b.y - a.y)) }
        let whole = reached[reached.count - 1]
        var at = 0
        return (0..<steps).map { step in
            let want = whole * CGFloat(step) / CGFloat(steps)
            while at < reached.count - 2, reached[at + 1] < want { at += 1 }
            let span = reached[at + 1] - reached[at], t = span > 0 ? (want - reached[at]) / span : 0
            return CGPoint(x: edge[at].x + (edge[at + 1].x - edge[at].x) * t, y: edge[at].y + (edge[at + 1].y - edge[at].y) * t)
        }
    }

    private static func area(_ points: [CGPoint]) -> CGFloat {
        zip(points, points.dropFirst() + [points[0]]).reduce(0) { $0 + ($1.0.x * $1.1.y - $1.1.x * $1.0.y) } / 2
    }

    /// The same points, starting where the least has to move.
    private static func matched(_ points: [CGPoint], to other: [CGPoint]) -> [CGPoint] {
        func cost(_ shift: Int) -> CGFloat {
            other.indices.reduce(0) { sum, index in
                let a = points[(index + shift) % points.count], b = other[index]
                return sum + (a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)
            }
        }
        let shift = points.indices.min { cost($0) < cost($1) } ?? 0
        return points.indices.map { points[($0 + shift) % points.count] }
    }
}
