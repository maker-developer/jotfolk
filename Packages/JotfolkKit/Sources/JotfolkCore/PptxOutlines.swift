import Foundation

// Where the shapes of a PowerPoint file are, and which of ours each one is.

/// Where something is, in the file's own units: its middle and its size, how far it's turned
/// (radians, clockwise) and whether it's seen in a mirror.
struct PptxBox {
    var x = 0.0, y = 0.0, width = 0.0, height = 0.0
    var angle = 0.0
    var isFlippedH = false, isFlippedV = false

    init(x: Double, y: Double, width: Double, height: Double) { self.x = x; self.y = y; self.width = width; self.height = height }

    init?(_ node: XMLNodes.Node?) {
        guard let node, let from = node.child("off"), let size = node.child("ext"), let x = from.number("x"), let y = from.number("y"), let width = size.number("cx"), let height = size.number("cy") else { return nil }
        self.init(x: x + width / 2, y: y + height / 2, width: max(0, width), height: max(0, height))
        angle = (node.number("rot") ?? 0) / 60_000 * .pi / 180
        isFlippedH = node.flag("flipH") ?? false
        isFlippedV = node.flag("flipV") ?? false
    }

    /// Whether it lies on its side.
    var isLying: Bool { abs(sin(angle)) > 0.7072 }
}

/// A group: what's in it is measured in units of its own, and turns and shrinks with it.
struct PptxGroup {
    let box: PptxBox
    private let from: (x: Double, y: Double), scale: (x: Double, y: Double)

    init?(_ node: XMLNodes.Node?) {
        guard let node, let box = PptxBox(node) else { return nil }
        self.box = box
        let start = node.child("chOff"), size = node.child("chExt")
        from = (start?.number("x") ?? box.x - box.width / 2, start?.number("y") ?? box.y - box.height / 2)
        let wide = size?.number("cx") ?? box.width, tall = size?.number("cy") ?? box.height
        scale = (wide > 0 && box.width > 0 ? box.width / wide : 1, tall > 0 && box.height > 0 ? box.height / tall : 1)
    }

    /// Something of the group's, where the group itself is measured.
    func out(_ child: PptxBox) -> PptxBox {
        var made = child
        made.x = box.x - box.width / 2 + (child.x - from.x) * scale.x
        made.y = box.y - box.height / 2 + (child.y - from.y) * scale.y
        made.width = child.width * (child.isLying ? scale.y : scale.x)
        made.height = child.height * (child.isLying ? scale.x : scale.y)
        if box.isFlippedH { made.x = 2 * box.x - made.x; made.isFlippedH.toggle(); made.angle = -made.angle }
        if box.isFlippedV { made.y = 2 * box.y - made.y; made.isFlippedV.toggle(); made.angle = -made.angle }
        if box.angle != 0 {
            let dx = made.x - box.x, dy = made.y - box.y
            made.x = box.x + dx * cos(box.angle) - dy * sin(box.angle)
            made.y = box.y + dx * sin(box.angle) + dy * cos(box.angle)
            made.angle += box.angle
        }
        return made
    }
}

/// Which of our shapes one of PowerPoint's is, of its two hundred, or one drawn point by point.
struct PptxForm {
    var shape = BoardShape.rectangle
    /// How round its corners are, in times its short side.
    var round = 0.0
    var isLine = false
    /// Where a line starts, when it isn't at the top left: from the right, from the foot.
    var start = (isRight: false, isLow: false)
    /// Where an arrow points, in quarters clockwise from the right.
    var arrow: Int?
    /// It's one of ours upside down.
    var isDown = false
    /// A ring, and how thick it is in times its short side.
    var ring: Double?

    func corner(_ rect: BoardRect) -> Double {
        let small = min(rect.width, rect.height)
        return shape == .ellipse ? small / 2 : round == 0 ? 0 : (round * small * 100).rounded() / 100
    }

    /// `nil` for a drawing that's none of them. With no outline at all, it's a rectangle.
    init?(_ props: XMLNodes.Node?, _ box: PptxBox) {
        if let custom = props?.child("custGeom") {
            guard take(custom, box) else { return nil }
            return
        }
        guard let node = props?.child("prstGeom"), let name = node["prst"] else { return }
        func adjust(_ usual: Double) -> Double {
            (node.child("avLst")?.children.first?["fmla"]?.split(separator: " ").last.flatMap { Double($0) } ?? usual) / 100_000
        }
        switch name {
        case "line", "lineInv": isLine = true
        case _ where name.contains("Connector") && !name.hasPrefix("flowChart"): isLine = true
        case "roundRect":
            round = min(max(adjust(16_667), 0), 0.5)
            if round >= 0.49999 { shape = .pill }
        case "round1Rect", "round2SameRect", "round2DiagRect", "flowChartAlternateProcess", "wedgeRoundRectCallout", "snipRoundRect", "plaque": round = 0.1667
        case "flowChartTerminator": shape = .pill
        case "ellipse", "flowChartConnector", "flowChartOr", "flowChartSummingJunction", "wedgeEllipseCallout", "cloud", "cloudCallout", "teardrop", "pie", "chord", "smileyFace", "sun", "gear6", "gear9", "heart", "flowChartDelay": shape = .ellipse
        case "donut", "noSmoking": shape = .ellipse; ring = min(max(adjust(25_000), 0.01), 0.5)
        case "diamond", "flowChartDecision", "flowChartSort": shape = .diamond
        case "triangle", "rtTriangle", "flowChartExtract": shape = .triangle
        case "flowChartMerge": shape = .triangle; isDown = true
        case "irregularSeal1", "irregularSeal2": shape = .star
        case _ where name.hasPrefix("star"): shape = .star
        case "rightArrow", "notchedRightArrow", "stripedRightArrow", "leftRightArrow", "rightArrowCallout": arrow = 0
        case "downArrow", "downArrowCallout", "upDownArrow": arrow = 1
        case "leftArrow", "leftArrowCallout": arrow = 2
        case "upArrow", "upArrowCallout": arrow = 3
        case "arc", "bracketPair", "bracePair", "leftBrace", "rightBrace", "leftBracket", "rightBracket", "halfFrame", "corner", "diagStripe", "moon", "lightningBolt", "funnel", "frame", "blockArc", "curvedRightArrow",
             "curvedLeftArrow", "curvedUpArrow", "curvedDownArrow", "circularArrow", "leftCircularArrow", "swooshArrow", "bentArrow", "bentUpArrow", "uturnArrow", "quadArrow", "leftUpArrow": return nil
        case _ where name.hasPrefix("math"): return nil
        default: break
        }
    }

    /// One drawn point by point, as Keynote and Google write even the plainest: told by its corners and its curves.
    private mutating func take(_ node: XMLNodes.Node, _ box: PptxBox) -> Bool {
        guard let paths = node.child("pathLst")?.children, paths.count == 1, let path = paths.first else { return false }
        let wide = path.number("w").flatMap { $0 > 0 ? $0 : nil } ?? box.width, tall = path.number("h").flatMap { $0 > 0 ? $0 : nil } ?? box.height
        var corners: [(x: Double, y: Double)] = [], curves = 0, lines = 0, starts = 0, last = (x: 0.0, y: 0.0), isClosed = false
        for step in path.children {
            switch step.name {
            case "moveTo": starts += 1
            case "lnTo": lines += 1
            case "cubicBezTo", "quadBezTo", "arcTo": curves += 1
            case "close": isClosed = true; continue
            default: continue
            }
            guard step.name != "arcTo" else { continue }
            guard let end = step.children.last, let x = end.number("x"), let y = end.number("y") else { return false }
            let point = (x: wide > 0 ? x / wide : 0, y: tall > 0 ? y / tall : 0)
            last = point
            if !corners.contains(where: { abs($0.x - point.x) < 0.02 && abs($0.y - point.y) < 0.02 }) { corners.append(point) }
        }
        guard starts == 1, let first = corners.first else { return false }
        func isAt(_ value: Double, _ ends: [Double]) -> Bool { ends.contains { abs(value - $0) < 0.04 } }
        isClosed = isClosed || abs(first.x - last.x) < 0.02 && abs(first.y - last.y) < 0.02
        // A stroke with little of a curve is a line from one end to the other.
        if corners.count == 2 && curves == 0 || !isClosed && curves > 0 && curves + lines <= 3 {
            isLine = true
            start = (first.x > last.x, first.y > last.y)
            return true
        }
        guard isClosed || curves == 0 else { return false }
        if curves == 0 {
            switch corners.count {
            case 3: shape = .triangle
            case 4 where corners.allSatisfy { isAt($0.x, [0.5]) && isAt($0.y, [0, 1]) || isAt($0.y, [0.5]) && isAt($0.x, [0, 1]) }: shape = .diamond
            case 4: break
            case 10: shape = .star
            default: return false
            }
        } else if curves <= 8, lines <= 1 || corners.count <= 4 && corners.allSatisfy({ isAt($0.x, [0.5]) || isAt($0.y, [0.5]) }) {
            shape = .ellipse
        } else if (4...8).contains(curves), lines <= 5, corners.allSatisfy({ isAt($0.x, [0, 1]) || isAt($0.y, [0, 1]) }) {
            // A rectangle with round corners: how far the first straight side is from its corner.
            let short = min(wide, tall)
            func gap(_ point: (x: Double, y: Double)) -> [Double] { [point.x * wide, (1 - point.x) * wide, point.y * tall, (1 - point.y) * tall] }
            let gaps: [Double] = corners.flatMap(gap).filter { $0 > short * 0.01 }
            round = min((gaps.min() ?? 0) / max(short, 1), 0.5)
            if round > 0.48 { shape = .pill }
        } else {
            return false
        }
        return true
    }
}
