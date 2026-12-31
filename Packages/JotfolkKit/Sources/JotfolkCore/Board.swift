import Foundation

// A drawing's board: what lies on it besides the ink (sticky notes, words, shapes, arrows,
// photos, cards of other pages and sections). The ink itself is a PencilKit drawing kept apart.
// Points are the drawing's own: x to the right, y down, with no edges in any direction.

public struct BoardPoint: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }

    public func distance(to other: BoardPoint) -> Double { hypot(x - other.x, y - other.y) }
    public static func + (a: BoardPoint, b: BoardPoint) -> BoardPoint { BoardPoint(a.x + b.x, a.y + b.y) }
    public static func - (a: BoardPoint, b: BoardPoint) -> BoardPoint { BoardPoint(a.x - b.x, a.y - b.y) }
    public static func * (a: BoardPoint, k: Double) -> BoardPoint { BoardPoint(a.x * k, a.y * k) }

    public func rotated(by angle: Double, around center: BoardPoint) -> BoardPoint {
        let d = self - center
        return BoardPoint(center.x + d.x * cos(angle) - d.y * sin(angle), center.y + d.x * sin(angle) + d.y * cos(angle))
    }
}

public struct BoardRect: Codable, Hashable, Sendable {
    public var x, y, width, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    public var center: BoardPoint { BoardPoint(x + width / 2, y + height / 2) }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }

    public func contains(_ p: BoardPoint) -> Bool { p.x >= x && p.x <= maxX && p.y >= y && p.y <= maxY }
    public func contains(_ r: BoardRect) -> Bool { r.x >= x && r.maxX <= maxX && r.y >= y && r.maxY <= maxY }
    public func intersects(_ r: BoardRect) -> Bool { r.x < maxX && r.maxX > x && r.y < maxY && r.maxY > y }
    public func union(_ r: BoardRect) -> BoardRect {
        let left = min(x, r.x), top = min(y, r.y)
        return BoardRect(x: left, y: top, width: max(maxX, r.maxX) - left, height: max(maxY, r.maxY) - top)
    }
    public func grown(by d: Double) -> BoardRect { BoardRect(x: x - d, y: y - d, width: width + d * 2, height: height + d * 2) }
}

public enum BoardKind: String, Codable, CaseIterable, Sendable {
    case section, note, text, shape, arrow, picture, card
}

public enum BoardShape: String, Codable, CaseIterable, Sendable {
    case rectangle, pill, ellipse, diamond, triangle, star
}

/// The board's paints, named so they follow light and dark.
public enum BoardPaint: String, Codable, CaseIterable, Sendable {
    case ink, honey, coral, rose, violet, sky, teal, sage, paper
}

/// The paper's own color. `auto` follows the device; the rest stay as they are.
public enum BoardTone: String, Codable, CaseIterable, Sendable {
    case auto, white, cream, kraft, night
}

public struct BoardItem: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var kindRaw: String
    public var frame: BoardRect
    /// Radians, clockwise, around its center.
    public var angle: Double
    public var text: String
    public var paint: BoardPaint
    public var shape: BoardShape
    /// Points of type; a note picks its own when this is 0.
    public var fontSize: Double
    /// An arrow's ends: the items it holds on to, and where it goes when it holds none.
    public var from: UUID?
    public var to: UUID?
    public var start: BoardPoint
    public var end: BoardPoint
    public var isDashed: Bool
    public var hasHead: Bool
    /// The page a card shows, and the key of a photo in the drawing's pictures.
    public var page: UUID?
    public var picture: String?

    public var kind: BoardKind { BoardKind(rawValue: kindRaw) ?? .text }

    public init(id: UUID = UUID(), _ kind: BoardKind, frame: BoardRect = BoardRect(x: 0, y: 0, width: 0, height: 0),
                text: String = "", paint: BoardPaint = .honey, shape: BoardShape = .rectangle, fontSize: Double = 0) {
        self.id = id
        kindRaw = kind.rawValue
        self.frame = frame
        self.text = text
        self.paint = paint
        self.shape = shape
        self.fontSize = fontSize
        angle = 0
        start = BoardPoint(0, 0)
        end = BoardPoint(0, 0)
        isDashed = false
        hasHead = true
    }

    public static func arrow(from: BoardPoint, to: BoardPoint, paint: BoardPaint = .ink) -> BoardItem {
        var item = BoardItem(.arrow, paint: paint)
        item.start = from
        item.end = to
        return item
    }

    public static func arrow(joining a: UUID, _ b: UUID, paint: BoardPaint = .ink) -> BoardItem {
        var item = BoardItem(.arrow, paint: paint)
        item.from = a
        item.to = b
        return item
    }

    // Only what isn't usual is written, and anything missing reads as usual.
    private enum CodingKeys: String, CodingKey {
        case id, kindRaw = "k", frame = "f", angle = "a", text = "t", paint = "p", shape = "s", fontSize = "z"
        case from, to, start = "b", end = "e", isDashed = "d", hasHead = "h", page, picture = "img"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id), .text)
        kindRaw = try c.decode(String.self, forKey: .kindRaw)
        frame = try c.decodeIfPresent(BoardRect.self, forKey: .frame) ?? frame
        angle = try c.decodeIfPresent(Double.self, forKey: .angle) ?? 0
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        paint = (try? c.decodeIfPresent(BoardPaint.self, forKey: .paint)) ?? .honey
        shape = (try? c.decodeIfPresent(BoardShape.self, forKey: .shape)) ?? .rectangle
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? 0
        from = try c.decodeIfPresent(UUID.self, forKey: .from)
        to = try c.decodeIfPresent(UUID.self, forKey: .to)
        start = try c.decodeIfPresent(BoardPoint.self, forKey: .start) ?? start
        end = try c.decodeIfPresent(BoardPoint.self, forKey: .end) ?? end
        isDashed = try c.decodeIfPresent(Bool.self, forKey: .isDashed) ?? false
        hasHead = try c.decodeIfPresent(Bool.self, forKey: .hasHead) ?? true
        page = try c.decodeIfPresent(UUID.self, forKey: .page)
        picture = try c.decodeIfPresent(String.self, forKey: .picture)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kindRaw, forKey: .kindRaw)
        if kind == .arrow {
            try c.encode(start, forKey: .start)
            try c.encode(end, forKey: .end)
            try c.encodeIfPresent(from, forKey: .from)
            try c.encodeIfPresent(to, forKey: .to)
            if isDashed { try c.encode(true, forKey: .isDashed) }
            if !hasHead { try c.encode(false, forKey: .hasHead) }
        } else {
            try c.encode(frame, forKey: .frame)
        }
        if angle != 0 { try c.encode(angle, forKey: .angle) }
        if !text.isEmpty { try c.encode(text, forKey: .text) }
        try c.encode(paint, forKey: .paint)
        if kind == .shape { try c.encode(shape, forKey: .shape) }
        if fontSize != 0 { try c.encode(fontSize, forKey: .fontSize) }
        try c.encodeIfPresent(page, forKey: .page)
        try c.encodeIfPresent(picture, forKey: .picture)
    }

    /// The upright rectangle it takes, turned or not.
    public var bounds: BoardRect {
        guard angle != 0 else { return frame }
        let corners = [BoardPoint(frame.x, frame.y), BoardPoint(frame.maxX, frame.y), BoardPoint(frame.maxX, frame.maxY), BoardPoint(frame.x, frame.maxY)]
            .map { $0.rotated(by: angle, around: frame.center) }
        let xs = corners.map(\.x), ys = corners.map(\.y)
        return BoardRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }
}

/// An arrow as drawn: a soft curve between two points.
public struct BoardCurve: Hashable, Sendable {
    public var start, control1, control2, end: BoardPoint

    public func point(at t: Double) -> BoardPoint {
        let u = 1 - t
        return start * (u * u * u) + control1 * (3 * u * u * t) + control2 * (3 * u * t * t) + end * (t * t * t)
    }

    /// The way it's going as it arrives, in radians.
    public var arrival: Double {
        let before = point(at: 0.93)
        return atan2(end.y - before.y, end.x - before.x)
    }

    public var bounds: BoardRect {
        let points = (0...16).map { point(at: Double($0) / 16) }
        let xs = points.map(\.x), ys = points.map(\.y)
        return BoardRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }

    public func distance(to p: BoardPoint) -> Double { (0...24).map { point(at: Double($0) / 24).distance(to: p) }.min()! }
}

public struct Board: Codable, Hashable, Sendable {
    /// Back to front.
    public var items: [BoardItem]
    public var tone: BoardTone

    public init(items: [BoardItem] = [], tone: BoardTone = .auto) {
        self.items = items
        self.tone = tone
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = try c.decodeIfPresent([BoardItem].self, forKey: .items) ?? []
        tone = (try? c.decodeIfPresent(BoardTone.self, forKey: .tone)) ?? .auto
    }

    public var isEmpty: Bool { items.isEmpty && tone == .auto }

    public subscript(id: UUID) -> BoardItem? {
        get { items.first { $0.id == id } }
        set {
            guard let index = items.firstIndex(where: { $0.id == id }) else { return }
            if let newValue { items[index] = newValue } else { items.remove(at: index) }
        }
    }

    /// Everything written on it, for search and previews.
    public var plainText: String {
        items.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// Sections lie under everything, whatever their place in the list.
    public var layered: [BoardItem] { items.filter { $0.kind == .section } + items.filter { $0.kind != .section } }

    // MARK: Arrows

    /// Where an arrow goes now: from the side of one thing to the side of the other.
    public func curve(of arrow: BoardItem) -> BoardCurve {
        let a = arrow.from.flatMap { self[$0] }, b = arrow.to.flatMap { self[$0] }
        let far = b?.bounds.center ?? arrow.end
        let near = a?.bounds.center ?? arrow.start
        let start = a.map { Self.anchor(on: $0, toward: far) } ?? (arrow.start, nil)
        let end = b.map { Self.anchor(on: $0, toward: near) } ?? (arrow.end, nil)
        let reach = max(18, start.0.distance(to: end.0) * 0.42)
        let straight = (end.0 - start.0) * (1 / max(1, start.0.distance(to: end.0)))
        let out = start.1 ?? straight, into = end.1 ?? (straight * -1)
        return BoardCurve(start: start.0, control1: start.0 + out * reach, control2: end.0 + into * reach, end: end.0)
    }

    /// The middle of the side that faces `point`, a hair outside it, and the way out.
    static func anchor(on item: BoardItem, toward point: BoardPoint) -> (BoardPoint, BoardPoint?) {
        let r = item.bounds, c = r.center, gap = 7.0
        let dx = (point.x - c.x) / max(1, r.width / 2), dy = (point.y - c.y) / max(1, r.height / 2)
        if abs(dx) >= abs(dy) {
            return dx >= 0 ? (BoardPoint(r.maxX + gap, c.y), BoardPoint(1, 0)) : (BoardPoint(r.x - gap, c.y), BoardPoint(-1, 0))
        }
        return dy >= 0 ? (BoardPoint(c.x, r.maxY + gap), BoardPoint(0, 1)) : (BoardPoint(c.x, r.y - gap), BoardPoint(0, -1))
    }

    public func bounds(of item: BoardItem) -> BoardRect {
        item.kind == .arrow ? curve(of: item).bounds : item.bounds
    }

    public var bounds: BoardRect? {
        items.map { bounds(of: $0) }.reduce(nil) { $0?.union($1) ?? $1 }
    }

    // MARK: Finding

    /// The topmost thing under a point. A section answers only by its edge and title, so what's
    /// inside can be reached and its middle can be drawn on.
    public func item(at point: BoardPoint, slop: Double = 0) -> BoardItem? {
        layered.reversed().first { item in
            switch item.kind {
            case .arrow: return curve(of: item).distance(to: point) <= max(12, slop)
            case .section:
                let outer = BoardRect(x: item.frame.x, y: item.frame.y - 34, width: item.frame.width, height: item.frame.height + 34).grown(by: slop)
                return outer.contains(point) && !item.frame.grown(by: -max(14, slop)).contains(point)
            default:
                let local = item.angle == 0 ? point : point.rotated(by: -item.angle, around: item.frame.center)
                return item.frame.grown(by: slop).contains(local)
            }
        }
    }

    // MARK: Changing

    /// The items that go along when `ids` are moved: what lies inside a moved section.
    public func carried(by ids: Set<UUID>) -> Set<UUID> {
        var all = ids
        for section in items where section.kind == .section && ids.contains(section.id) {
            for item in items where item.id != section.id && item.kind != .arrow && section.frame.contains(item.bounds) { all.insert(item.id) }
        }
        return all
    }

    /// Moves things; a loose arrow moves whole, a held one follows on its own.
    public mutating func move(_ ids: Set<UUID>, by delta: BoardPoint) {
        for index in items.indices where ids.contains(items[index].id) {
            items[index].frame.x += delta.x
            items[index].frame.y += delta.y
            items[index].start = items[index].start + delta
            items[index].end = items[index].end + delta
        }
    }

    /// Removes things and the arrows left holding on to nothing.
    public mutating func remove(_ ids: Set<UUID>) {
        items.removeAll { item in
            ids.contains(item.id) || (item.kind == .arrow && (item.from.map(ids.contains) == true || item.to.map(ids.contains) == true))
        }
    }

    /// Copies things a little further on, with the arrows between them; answers the copies.
    public mutating func duplicate(_ ids: Set<UUID>, by delta: BoardPoint = BoardPoint(24, 24)) -> Set<UUID> {
        let originals = items.filter { ids.contains($0.id) || ($0.kind == .arrow && $0.from.map(ids.contains) == true && $0.to.map(ids.contains) == true) }
        let names = Dictionary(uniqueKeysWithValues: originals.map { ($0.id, UUID()) })
        var made: Set<UUID> = []
        for original in originals {
            var copy = original
            copy.id = names[original.id]!
            copy.from = original.from.map { names[$0] ?? $0 }
            copy.to = original.to.map { names[$0] ?? $0 }
            items.append(copy)
            made.insert(copy.id)
        }
        move(made, by: delta)
        return made
    }

    public mutating func raise(_ ids: Set<UUID>, toFront: Bool) {
        let picked = items.filter { ids.contains($0.id) }, rest = items.filter { !ids.contains($0.id) }
        items = toFront ? rest + picked : picked + rest
    }

    /// A new idea joined to `id` on one side of it, clear of what's already there.
    public mutating func grow(from id: UUID, toward side: BoardPoint) -> UUID? {
        guard let source = self[id], source.kind != .arrow else { return nil }
        var item = source.kind == .note || source.kind == .shape ? source : BoardItem(.note)
        if item.kind == .note, source.kind != .note { item.frame = BoardRect(x: 0, y: 0, width: 160, height: 160) }
        item.id = UUID()
        item.text = ""
        item.angle = 0
        let from = source.bounds
        let gap = 84.0
        item.frame.x = from.center.x - item.frame.width / 2 + side.x * (from.width / 2 + gap + item.frame.width / 2)
        item.frame.y = from.center.y - item.frame.height / 2 + side.y * (from.height / 2 + gap + item.frame.height / 2)
        // Taken: try beside it, further and further, one way and the other.
        let across = BoardPoint(abs(side.y), abs(side.x))
        let step = side.x != 0 ? item.frame.height + 28 : item.frame.width + 28
        let home = item.frame
        for turn in 0..<40 {
            let away = Double((turn + 1) / 2) * (turn.isMultiple(of: 2) ? -1 : 1) * step
            item.frame.x = home.x + across.x * away
            item.frame.y = home.y + across.y * away
            if !items.contains(where: { $0.kind != .arrow && $0.kind != .section && $0.bounds.intersects(item.frame.grown(by: 8)) }) { break }
        }
        items.append(item)
        items.append(.arrow(joining: id, item.id))
        return item.id
    }

    // MARK: Lining up

    public struct Guide: Hashable, Sendable {
        public var isVertical: Bool
        public var at, from, to: Double
    }

    /// Nudges a moving rectangle onto the edges and middles of what's around it.
    public func snap(_ rect: BoardRect, ignoring ids: Set<UUID>, within reach: Double) -> (delta: BoardPoint, guides: [Guide]) {
        let others = items.filter { !ids.contains($0.id) && $0.kind != .arrow }.map(\.bounds)
            .filter { $0.grown(by: 700).intersects(rect) }
        var best: (x: Double, y: Double) = (.infinity, .infinity)
        for other in others {
            for a in [rect.x, rect.center.x, rect.maxX] { for b in [other.x, other.center.x, other.maxX] where abs(b - a) < abs(best.x) { best.x = b - a } }
            for a in [rect.y, rect.center.y, rect.maxY] { for b in [other.y, other.center.y, other.maxY] where abs(b - a) < abs(best.y) { best.y = b - a } }
        }
        let delta = BoardPoint(abs(best.x) <= reach ? best.x : 0, abs(best.y) <= reach ? best.y : 0)
        var moved = rect
        moved.x += delta.x
        moved.y += delta.y
        var guides: [Guide] = []
        func add(_ guide: Guide) {
            if let index = guides.firstIndex(where: { $0.isVertical == guide.isVertical && abs($0.at - guide.at) < 0.5 }) {
                guides[index].from = min(guides[index].from, guide.from)
                guides[index].to = max(guides[index].to, guide.to)
            } else { guides.append(guide) }
        }
        for other in others {
            if abs(best.x) <= reach {
                for a in [moved.x, moved.center.x, moved.maxX] { for b in [other.x, other.center.x, other.maxX] where abs(a - b) < 0.01 {
                    add(Guide(isVertical: true, at: b, from: min(moved.y, other.y), to: max(moved.maxY, other.maxY)))
                } }
            }
            if abs(best.y) <= reach {
                for a in [moved.y, moved.center.y, moved.maxY] { for b in [other.y, other.center.y, other.maxY] where abs(a - b) < 0.01 {
                    add(Guide(isVertical: false, at: b, from: min(moved.x, other.x), to: max(moved.maxX, other.maxX)))
                } }
            }
        }
        return (delta, guides)
    }
}

// MARK: - Shapes drawn by hand

/// What a hand-drawn line was meant to be, cleaned up.
public enum SketchedShape: Hashable, Sendable {
    case line(BoardPoint, BoardPoint)
    case arrow(BoardPoint, BoardPoint)
    case ellipse(center: BoardPoint, width: Double, height: Double, angle: Double)
    case polygon([BoardPoint])

    /// Reads a stroke; `nil` when it's just a stroke.
    public init?(_ raw: [BoardPoint]) {
        var points: [BoardPoint] = []
        for p in raw where points.last.map({ $0.distance(to: p) > 0.5 }) ?? true { points.append(p) }
        guard points.count >= 3 else { return nil }
        func measure() -> Double { zip(points, points.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) } }
        guard measure() > 36 else { return nil }
        points = Self.steadied(Self.resampled(points, count: 96, length: measure()))
        let length = measure()
        let first = points[0], last = points[points.count - 1]
        let xs = points.map(\.x), ys = points.map(\.y)
        let size = hypot(xs.max()! - xs.min()!, ys.max()! - ys.min()!)

        // Open: a line, or a line that comes back on itself at the end as an arrow's head.
        if first.distance(to: last) > size * 0.24 || length < size * 1.7 {
            let span = first.distance(to: last)
            if span > length * 0.9, Self.deviation(points, first, last) < span * 0.07 {
                self = .line(first, Self.leveled(last, from: first))
                return
            }
            let tip = points.max { $0.distance(to: first) < $1.distance(to: first) }!
            let index = points.firstIndex(of: tip)!
            let shaft = Array(points[0...index])
            let reach = tip.distance(to: first)
            let head = points[index...]
            if index > 40, index < 92, reach > 40, Self.deviation(shaft, first, tip) < reach * 0.08,
               head.allSatisfy({ $0.distance(to: tip) < reach * 0.5 }), last.distance(to: tip) > reach * 0.06 {
                self = .arrow(first, Self.leveled(tip, from: first))
                return
            }
            return nil
        }

        // Closed: whichever clean shape runs closest to what was drawn.
        func miss(_ shape: SketchedShape) -> Double {
            let line = shape.outline(spacing: size / 60)
            return points.reduce(0) { sum, p in sum + line.reduce(Double.infinity) { min($0, $1.distance(to: p)) } } / Double(points.count) / size
        }
        var candidates: [SketchedShape] = []
        for tolerance in [0.045, 0.062, 0.085, 0.11] {
            let corners = Self.corners(points, tolerance: size * tolerance)
            guard corners.count == 3 || corners.count == 4, abs(Self.area(corners)) > size * size * 0.06 else { continue }
            candidates.append(.polygon(corners.count == 4 ? Self.squared(corners) : corners))
        }
        if let round = Self.round(points, size: size) { candidates.append(round) }
        guard let best = candidates.map({ ($0, miss($0)) }).min(by: { $0.1 < $1.1 }), best.1 < 0.045 else { return nil }
        self = best.0
    }

    private static func round(_ points: [BoardPoint], size: Double) -> SketchedShape? {
        let xs = points.map(\.x), ys = points.map(\.y)
        let center = BoardPoint((xs.min()! + xs.max()!) / 2, (ys.min()! + ys.max()!) / 2)
        // Its long axis, from how the points spread.
        var xx = 0.0, yy = 0.0, xy = 0.0
        for p in points { let d = p - center; xx += d.x * d.x; yy += d.y * d.y; xy += d.x * d.y }
        var angle = 0.5 * atan2(2 * xy, xx - yy)
        let quarter = (angle / (.pi / 2)).rounded() * .pi / 2
        if abs(angle - quarter) < 0.2 { angle = quarter }
        let turned = points.map { $0.rotated(by: -angle, around: center) }
        var width = turned.map(\.x).max()! - turned.map(\.x).min()!, height = turned.map(\.y).max()! - turned.map(\.y).min()!
        guard min(width, height) > size * 0.12 else { return nil }
        if abs(width - height) < max(width, height) * 0.16 {
            width = (width + height) / 2
            height = width
            angle = 0
        }
        return .ellipse(center: center, width: width, height: height, angle: angle)
    }

    /// The clean outline, as points close enough together to draw over.
    public func outline(spacing: Double = 4) -> [BoardPoint] {
        func along(_ corners: [BoardPoint]) -> [BoardPoint] {
            var points: [BoardPoint] = [corners[0]]
            for (a, b) in zip(corners, corners.dropFirst()) {
                let steps = max(1, Int(a.distance(to: b) / spacing))
                for step in 1...steps { points.append(a + (b - a) * (Double(step) / Double(steps))) }
            }
            return points
        }
        switch self {
        case .line(let a, let b): return along([a, b])
        case .arrow(let a, let b):
            let back = atan2(a.y - b.y, a.x - b.x), size = min(30, max(12, a.distance(to: b) * 0.18))
            let one = b + BoardPoint(cos(back + 0.5), sin(back + 0.5)) * size, two = b + BoardPoint(cos(back - 0.5), sin(back - 0.5)) * size
            return along([a, b, one, b, two])
        case .polygon(let corners): return along(corners + [corners[0]])
        case .ellipse(let center, let width, let height, let angle):
            let steps = max(24, Int(.pi * (width + height) / 2 / spacing))
            return (0...steps).map { step in
                let t = Double(step) / Double(steps) * 2 * .pi - .pi / 2
                return BoardPoint(center.x + cos(t) * width / 2, center.y + sin(t) * height / 2).rotated(by: angle, around: center)
            }
        }
    }

    // MARK: Reading

    private static func resampled(_ points: [BoardPoint], count: Int, length: Double) -> [BoardPoint] {
        let step = length / Double(count - 1)
        var result = [points[0]], left = step, previous = points[0]
        for point in points.dropFirst() {
            var gap = previous.distance(to: point)
            while gap >= left, gap > 0, result.count < count - 1 {
                previous = previous + (point - previous) * (left / gap)
                result.append(previous)
                gap = previous.distance(to: point)
                left = step
            }
            left -= gap
            previous = point
        }
        result.append(points[points.count - 1])
        return result
    }

    /// The hand's shake taken out: each point is the middle of those around it.
    private static func steadied(_ points: [BoardPoint]) -> [BoardPoint] {
        points.indices.map { index in
            let reach = min(2, index, points.count - 1 - index)
            let around = points[(index - reach)...(index + reach)]
            return around.reduce(BoardPoint(0, 0), +) * (1 / Double(around.count))
        }
    }

    private static func offset(_ p: BoardPoint, _ a: BoardPoint, _ b: BoardPoint) -> Double {
        let length = a.distance(to: b)
        guard length > 0.001 else { return p.distance(to: a) }
        return abs((b.x - a.x) * (a.y - p.y) - (a.x - p.x) * (b.y - a.y)) / length
    }

    private static func deviation(_ points: [BoardPoint], _ a: BoardPoint, _ b: BoardPoint) -> Double {
        points.map { offset($0, a, b) }.max() ?? 0
    }

    /// Nearly level or upright lines become so.
    private static func leveled(_ end: BoardPoint, from start: BoardPoint) -> BoardPoint {
        let dx = abs(end.x - start.x), dy = abs(end.y - start.y)
        if dy < dx * 0.09 { return BoardPoint(end.x, start.y) }
        if dx < dy * 0.09 { return BoardPoint(start.x, end.y) }
        return end
    }

    private static func area(_ points: [BoardPoint]) -> Double {
        zip(points, points.dropFirst() + [points[0]]).reduce(0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y } / 2
    }

    private static func corners(_ points: [BoardPoint], tolerance: Double) -> [BoardPoint] {
        // Start at the point furthest from the middle: a corner, if there are any.
        let center = points.reduce(BoardPoint(0, 0), +) * (1 / Double(points.count))
        let start = points.indices.max { points[$0].distance(to: center) < points[$1].distance(to: center) }!
        let loop = Array(points[start...] + points[..<start]) + [points[start]]
        func simplify(_ part: ArraySlice<BoardPoint>) -> [BoardPoint] {
            guard part.count > 2, let a = part.first, let b = part.last else { return Array(part) }
            let far = part.indices.max { offset(part[$0], a, b) < offset(part[$1], a, b) }!
            guard offset(part[far], a, b) > tolerance else { return [a, b] }
            return simplify(part[part.startIndex...far]).dropLast() + simplify(part[far...])
        }
        let middle = loop.indices.max { loop[$0].distance(to: loop[0]) < loop[$1].distance(to: loop[0]) }!
        var found = Array(simplify(loop[0...middle]).dropLast() + simplify(loop[middle...]).dropLast())
        // Corners cut in two by a rounded turn are one.
        let near = tolerance * 2.6
        var index = 0
        while found.count > 3, index < found.count {
            let next = (index + 1) % found.count
            if found[index].distance(to: found[next]) < near {
                found[index] = (found[index] + found[next]) * 0.5
                found.remove(at: next)
            } else { index += 1 }
        }
        return found
    }

    /// Four corners close to square become a true rectangle, straight when nearly straight.
    private static func squared(_ c: [BoardPoint]) -> [BoardPoint] {
        for i in 0..<4 {
            let a = c[(i + 3) % 4] - c[i], b = c[(i + 1) % 4] - c[i]
            let cosine = (a.x * b.x + a.y * b.y) / max(0.001, hypot(a.x, a.y) * hypot(b.x, b.y))
            guard abs(cosine) < 0.3 else { return c }
        }
        let center = c.reduce(BoardPoint(0, 0), +) * 0.25
        let one = (c[1] - c[0]) + (c[2] - c[3]), width = hypot(one.x, one.y) / 2
        let two = (c[3] - c[0]) + (c[2] - c[1]), height = hypot(two.x, two.y) / 2
        var angle = atan2(one.y, one.x)
        let quarter = (angle / (.pi / 2)).rounded() * .pi / 2
        if abs(angle - quarter) < 0.16 { angle = quarter }
        let even = abs(width - height) < max(width, height) * 0.1 ? (width + height) / 2 : nil
        let w = (even ?? width) / 2, h = (even ?? height) / 2
        return [BoardPoint(-w, -h), BoardPoint(w, -h), BoardPoint(w, h), BoardPoint(-w, h)].map { (center + $0).rotated(by: angle, around: center) }
    }
}

extension Board {
    /// What's on it, for an AI to read: a line for each thing, by its short id, with what it leads to.
    public func outline(limit: Int = 120) -> String {
        let refs = BlockRefs.refs(for: items.map(\.id)), things = items.filter { $0.kind != .arrow }
        let arrows = Dictionary(grouping: items.filter { $0.kind == .arrow && $0.from != nil && $0.to != nil }, by: { $0.from! })
        var lines = things.prefix(limit).map { item in
            let words = item.text.components(separatedBy: .newlines).filter { !$0.isEmpty }.joined(separator: " / ")
            let to = (arrows[item.id] ?? []).compactMap { $0.to.flatMap { refs[$0] } }
            return "[\(refs[item.id] ?? "")] \(item.kind == .shape ? "" : "\(item.kind.rawValue): ")\(words)\(to.isEmpty ? "" : " → \(to.joined(separator: ", "))")"
        }
        if things.count > limit { lines.append("… and \(things.count - limit) more") }
        return lines.joined(separator: "\n")
    }
}

extension BoardItem {
    /// The white around a photo, and what's left under it for its name.
    public static let photoEdge = 7.0, photoName = 28.0

    /// How tall a photo's print is under its picture.
    public var photoFoot: Double { text.isEmpty ? Self.photoEdge : Self.photoName }

    /// The print as tall as its picture asks for, as wide as it is and about the same middle.
    public mutating func fitPhoto(aspect: Double) {
        let middle = frame.center
        frame.height = ((frame.width - Self.photoEdge * 2) / max(aspect, 0.1) + Self.photoEdge + photoFoot).rounded()
        frame.y = (middle.y - frame.height / 2).rounded()
    }
}
