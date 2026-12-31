import Foundation

/// A board said in words: what's on it and what joins what. Where each thing goes and how big it is
/// is worked out here, so it's always in order: nothing over anything else, whoever asks for it.
public struct BoardPlan: Sendable {
    public enum Style: String, CaseIterable, Sendable {
        /// The first in the middle and the rest around it, each branch with its own paint.
        case mindMap = "mind_map"
        /// One thing after another, from the top down.
        case flow
        /// Notes under headings.
        case columns
        /// Notes side by side.
        case free
    }

    public struct Link: Hashable, Sendable {
        public var to: String
        public var label: String
        public init(_ to: String, label: String = "") { self.to = to; self.label = label }
    }

    public struct Node: Sendable {
        /// How the others name it.
        public var key: String
        /// What it's called on the board.
        public var id: UUID
        public var text: String
        /// `nil`, whatever suits the style.
        public var kind: BoardKind?
        public var shape: BoardShape?
        public var paint: BoardPaint?
        /// What it hangs from, or the column it's in.
        public var under: String?
        public var links: [Link]
        /// A picture's key among the drawing's, and its width over its height.
        public var picture: String?
        public var aspect: Double
        public var page: UUID?

        public init(key: String, id: UUID = UUID(), text: String = "", kind: BoardKind? = nil, shape: BoardShape? = nil, paint: BoardPaint? = nil, under: String? = nil, links: [Link] = [], picture: String? = nil, aspect: Double = 1, page: UUID? = nil) {
            self.key = key
            self.id = id
            self.text = text
            self.kind = kind
            self.shape = shape
            self.paint = paint
            self.under = under
            self.links = links
            self.picture = picture
            self.aspect = min(max(aspect, 0.3), 4)
            self.page = page
        }
    }

    private static let branches: [BoardPaint] = [.sky, .coral, .sage, .honey, .violet, .teal, .rose]
    private static let gap = 34.0

    /// The board it makes, from the origin on.
    public static func lay(_ nodes: [Node], style: Style, title: String = "") -> [BoardItem] {
        var seen: Set<String> = []
        let nodes = nodes.filter { seen.insert($0.key).inserted }
        guard !nodes.isEmpty else { return [] }
        var items: [BoardItem]
        switch style {
        case .mindMap: items = mindMap(nodes)
        case .flow: items = flow(nodes)
        case .columns: items = columns(nodes)
        case .free: items = grid(nodes)
        }
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty, let around = Board(items: items).bounds {
            let size = 34.0, width = max(around.width, 420)
            let height = lines(title, size: size, width: width) * size * 1.25 + 8
            items.insert(BoardItem(.text, frame: BoardRect(x: around.x, y: around.y - height - 44, width: width, height: height), text: title, paint: .ink, fontSize: size), at: 0)
        }
        return items
    }

    /// What's added to a board that's there: each new thing beside the one it hangs from, wherever there's
    /// room; what hangs from nothing, under all the rest. `known` are the things there, by their names.
    public static func add(_ nodes: [Node], to board: Board, style: Style, known: [String: UUID]) -> [BoardItem] {
        var seen = Set(known.keys)
        let nodes = nodes.filter { seen.insert($0.key).inserted }
        var made = known.compactMapValues { board[$0] }, new: [BoardItem] = []
        let middle = board.bounds?.center ?? BoardPoint(0, 0)
        func taken() -> [BoardRect] { (board.items + new).filter { $0.kind != .arrow && $0.kind != .section }.map(\.bounds) }
        // In turns, since one may hang from another that comes later.
        var waiting = nodes.filter { $0.under != nil && $0.under != $0.key }, moved = true
        while moved, !waiting.isEmpty {
            moved = false
            for node in waiting {
                guard let above = node.under.flatMap({ made[$0] }) else { continue }
                let isInside = above.kind == .section
                var shape = item(node, isInside ? .columns : style, isHead: false)
                if node.paint == nil, isInside || style == .mindMap { shape.paint = above.paint }
                if isInside { shape.frame = room(for: shape.frame, inside: above.frame, among: taken()) } else {
                    shape.frame = room(for: shape.frame, beside: above.bounds, awayFrom: middle, among: taken())
                }
                new.append(shape)
                made[node.key] = shape
                if !isInside {
                    var line = BoardItem.arrow(joining: above.id, shape.id, paint: style == .mindMap ? shape.paint == .paper ? .ink : shape.paint : .ink)
                    line.hasHead = style != .mindMap
                    new.append(line)
                }
                waiting.removeAll { $0.key == node.key }
                moved = true
            }
        }
        let loose = nodes.filter { made[$0.key] == nil }
        if !loose.isEmpty {
            var group = lay(loose, style: style)
            if let own = Board(items: group).bounds, let all = Board(items: board.items + new).bounds {
                let dx = all.x - own.x, dy = all.maxY + 80 - own.y
                for index in group.indices where group[index].kind != .arrow || group[index].from == nil { group[index].frame.x += dx; group[index].frame.y += dy }
            }
            new += group
            for node in loose { made[node.key] = group.first { $0.id == node.id } }
        }
        // The arrows that end or begin in what was there; those among the new are drawn already.
        let own = Set(loose.map(\.key))
        return new + arrows(nodes.map { node in
            var node = node
            if own.contains(node.key) { node.links.removeAll { own.contains($0.to) } }
            return node
        }, made)
    }

    /// The nearest place with room beside something, away from the middle first.
    private static func room(for frame: BoardRect, beside near: BoardRect, awayFrom middle: BoardPoint, among taken: [BoardRect]) -> BoardRect {
        let out = near.center - middle, start = out.x == 0 && out.y == 0 ? 0 : atan2(out.y, out.x)
        let turns = [0.0, 0.4, -0.4, 0.8, -0.8, 1.2, -1.2, 1.6, -1.6, 2.2, -2.2, .pi]
        for far in stride(from: 64.0, through: 1600, by: 64) {
            for turn in turns {
                let angle = start + turn, dx = cos(angle), dy = sin(angle)
                let center = BoardPoint(near.center.x + dx * (near.width / 2 + frame.width / 2 + far), near.center.y + dy * (near.height / 2 + frame.height / 2 + far))
                let place = BoardRect(x: (center.x - frame.width / 2).rounded(), y: (center.y - frame.height / 2).rounded(), width: frame.width, height: frame.height)
                if !taken.contains(where: { $0.intersects(place.grown(by: 14)) }) { return place }
            }
        }
        return BoardRect(x: near.maxX + 64, y: near.y, width: frame.width, height: frame.height)
    }

    /// The first place with room in a column, from its top; under what it has when there's none.
    private static func room(for frame: BoardRect, inside column: BoardRect, among taken: [BoardRect]) -> BoardRect {
        let width = min(frame.width, column.width - 48), x = (column.x + (column.width - width) / 2).rounded()
        var y = column.y + 24
        while let over = taken.filter({ $0.intersects(BoardRect(x: x, y: y, width: width, height: frame.height).grown(by: 8)) }).map(\.maxY).max() { y = over + 16 }
        return BoardRect(x: x, y: y, width: width, height: frame.height)
    }

    // MARK: One thing's size

    /// How many lines some words take, a little over rather than under.
    static func lines(_ text: String, size: Double, width: Double) -> Double {
        let most = max(1, Int(width / (size * 0.56)))
        return Double(text.components(separatedBy: .newlines).reduce(0) { sum, line in
            var rows = 1, used = 0
            for word in line.split(separator: " ") {
                let length = min(word.count, most)
                if used > 0, used + 1 + length > most { rows += 1; used = length } else { used += (used > 0 ? 1 : 0) + length }
            }
            return sum + rows
        })
    }

    private static func item(_ node: Node, _ style: Style, isHead: Bool) -> BoardItem {
        if node.picture != nil {
            // On a map or a flow they stand among words: only the first one is large.
            let most = isHead || style == .free || style == .columns ? 260.0 : 170
            let width = node.aspect >= 1 ? most : most * max(node.aspect, 0.5)
            var item = BoardItem(id: node.id, .picture, frame: BoardRect(x: 0, y: 0, width: (width + BoardItem.photoEdge * 2).rounded(), height: 0), text: node.text, paint: node.paint ?? .honey)
            item.picture = node.picture
            item.fitPhoto(aspect: node.aspect)
            return item
        }
        if let page = node.page {
            var item = BoardItem(id: node.id, .card, frame: BoardRect(x: 0, y: 0, width: 240, height: 96), text: node.text, paint: node.paint ?? .paper)
            item.page = page
            return item
        }
        let kind = node.kind ?? (style == .columns || style == .free ? .note : .shape)
        switch kind {
        case .note:
            let side = min(230, max(150, (Double(node.text.count) * 170).squareRoot()))
            return BoardItem(id: node.id, .note, frame: BoardRect(x: 0, y: 0, width: side, height: side), text: node.text, paint: node.paint ?? .honey)
        case .text:
            let size = isHead ? 26.0 : 18, width = min(360, max(120, Double(node.text.count) * size * 0.58 + 12))
            return BoardItem(id: node.id, .text, frame: BoardRect(x: 0, y: 0, width: width, height: lines(node.text, size: size, width: width) * size * 1.3 + 6), text: node.text, paint: node.paint ?? .ink, fontSize: size)
        default:
            let shape = node.shape ?? (style == .mindMap ? .pill : .rectangle)
            let size = isHead ? 23.0 : 17
            // A diamond and a circle have room only in their middle.
            let inner = shape == .diamond || shape == .star || shape == .triangle ? 0.5 : shape == .ellipse ? 0.7 : shape == .pill ? 0.82 : 0.88
            let longest = Double(node.text.split(whereSeparator: \.isWhitespace).map(\.count).max() ?? 1) * size * 0.6
            let words = max(min(Double(node.text.count) * size * 0.58 + 10, 210), longest)
            let height = lines(node.text, size: size, width: words) * size * 1.3 + 8
            return BoardItem(id: node.id, .shape, frame: BoardRect(x: 0, y: 0, width: (words / inner + 24).rounded(), height: max(58, height / (inner < 0.6 ? 0.5 : inner) + 20).rounded()), text: node.text, paint: node.paint ?? .paper, shape: shape, fontSize: size)
        }
    }

    private static func placed(_ item: BoardItem, _ cx: Double, _ cy: Double) -> BoardItem {
        var item = item
        item.frame.x = (cx - item.frame.width / 2).rounded()
        item.frame.y = (cy - item.frame.height / 2).rounded()
        return item
    }

    /// The arrows between them, with their words in the middle of the way.
    private static func arrows(_ nodes: [Node], _ made: [String: BoardItem], skipping joined: Set<String> = []) -> [BoardItem] {
        var items: [BoardItem] = []
        for node in nodes {
            guard let from = made[node.key] else { continue }
            for link in node.links {
                guard let to = made[link.to], link.to != node.key, !joined.contains(node.key + "\u{1}" + link.to) else { continue }
                let arrow = BoardItem.arrow(joining: from.id, to.id)
                items.append(arrow)
                let label = link.label.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !label.isEmpty else { continue }
                let middle = Board(items: [from, to, arrow]).curve(of: arrow).point(at: 0.42), size = 15.0
                let width = min(180, Double(label.count) * size * 0.6 + 14)
                items.append(BoardItem(.text, frame: BoardRect(x: (middle.x + 8).rounded(), y: (middle.y - 11).rounded(), width: width, height: lines(label, size: size, width: width) * 20 + 2), text: label, paint: .ink, fontSize: size))
            }
        }
        return items
    }

    /// What hangs from what, with nothing hanging from itself.
    private static func tree(_ nodes: [Node]) -> (roots: [Node], children: [String: [Node]]) {
        let known = Dictionary(uniqueKeysWithValues: nodes.map { ($0.key, $0) })
        func hangs(_ node: Node) -> String? {
            guard let above = node.under, known[above] != nil, above != node.key else { return nil }
            var step: String? = above, visited: Set<String> = [node.key]
            while let now = step {
                guard visited.insert(now).inserted else { return nil }
                step = known[now]?.under.flatMap { known[$0] == nil ? nil : $0 }
            }
            return above
        }
        var roots: [Node] = [], children: [String: [Node]] = [:]
        for node in nodes { if let above = hangs(node) { children[above, default: []].append(node) } else { roots.append(node) } }
        return (roots, children)
    }

    // MARK: Each style

    private static func mindMap(_ nodes: [Node]) -> [BoardItem] {
        var (roots, children) = tree(nodes)
        let core = roots.removeFirst()
        // What hangs from nothing hangs from the middle.
        children[core.key, default: []] += roots
        var made: [String: BoardItem] = [:], order: [BoardItem] = [], lines: [BoardItem] = [], joined: Set<String> = []
        func height(_ node: Node) -> Double {
            let own = item(node, .mindMap, isHead: false).frame.height, below = (children[node.key] ?? []).map(height)
            return max(own, below.reduce(0, +) + gap * 0.6 * Double(max(0, below.count - 1)))
        }
        func put(_ node: Node, x: Double, y: Double, side: Double, paint: BoardPaint, depth: Int) {
            var node = node
            if node.paint == nil { node.paint = depth == 1 ? paint : .paper }
            let new = item(node, .mindMap, isHead: false)
            let place = placed(new, x + side * new.frame.width / 2, y)
            made[node.key] = place
            order.append(place)
            let below = children[node.key] ?? []
            var top = y - (below.map(height).reduce(0, +) + gap * 0.6 * Double(max(0, below.count - 1))) / 2
            for child in below {
                let tall = height(child)
                put(child, x: x + side * (new.frame.width + 88), y: top + tall / 2, side: side, paint: paint, depth: depth + 1)
                top += tall + gap * 0.6
                if let end = made[child.key] { line(place, end, paint) }
                joined.insert(node.key + "\u{1}" + child.key)
            }
        }
        func line(_ a: BoardItem, _ b: BoardItem, _ paint: BoardPaint) {
            var line = BoardItem.arrow(joining: a.id, b.id, paint: paint)
            line.hasHead = false
            lines.append(line)
        }
        var head = core
        if head.paint == nil { head.paint = .violet }
        let middle = placed(item(head, .mindMap, isHead: true), 0, 0)
        made[core.key] = middle
        order.append(middle)
        // To each side, as even as they can be, going around from the top right.
        let all = children[core.key] ?? [], whole = all.map(height).reduce(0, +)
        var right: [Node] = [], left: [Node] = [], used = 0.0
        for node in all { if right.isEmpty || used + height(node) / 2 <= whole / 2 { right.append(node); used += height(node) } else { left.append(node) } }
        for (group, side) in [(right, 1.0), (Array(left.reversed()), -1.0)] {
            var top = -(group.map(height).reduce(0, +) + gap * Double(max(0, group.count - 1))) / 2
            for node in group {
                let tall = height(node), paint = node.paint ?? branches[(all.firstIndex { $0.key == node.key } ?? 0) % branches.count]
                put(node, x: side * (middle.frame.width / 2 + 110), y: top + tall / 2, side: side, paint: paint, depth: 1)
                top += tall + gap
                if let end = made[node.key] { line(middle, end, paint) }
                joined.insert(core.key + "\u{1}" + node.key)
            }
        }
        return lines + order + arrows(nodes, made, skipping: joined)
    }

    private static func flow(_ given: [Node]) -> [BoardItem] {
        // What hangs from another comes after it; and with nothing said, one follows the other.
        var nodes = given
        let known = Set(nodes.map(\.key))
        for index in nodes.indices {
            guard let above = nodes[index].under, let from = nodes.firstIndex(where: { $0.key == above }), from != index, !nodes[from].links.contains(where: { $0.to == nodes[index].key }) else { continue }
            nodes[from].links.append(Link(nodes[index].key))
        }
        for index in nodes.indices {
            let own = nodes[index].key
            nodes[index].links.removeAll { !known.contains($0.to) || $0.to == own }
        }
        if nodes.allSatisfy(\.links.isEmpty) { for index in nodes.indices.dropLast() { nodes[index].links = [Link(nodes[index + 1].key)] } }

        // How far down each one is: after all that lead to it. What goes back up doesn't count.
        let place = Dictionary(uniqueKeysWithValues: nodes.enumerated().map { ($1.key, $0) })
        var back: Set<String> = [], state: [Int: Int] = [:]
        func visit(_ index: Int) {
            state[index] = 1
            for link in nodes[index].links {
                guard let next = place[link.to] else { continue }
                if state[next] == 1 { back.insert("\(index)>\(next)") } else if state[next] == nil { visit(next) }
            }
            state[index] = 2
        }
        for index in nodes.indices where state[index] == nil { visit(index) }
        var level = [Int](repeating: 0, count: nodes.count)
        for _ in nodes.indices {
            var moved = false
            for index in nodes.indices { for link in nodes[index].links {
                guard let next = place[link.to], !back.contains("\(index)>\(next)"), level[next] < level[index] + 1 else { continue }
                level[next] = level[index] + 1
                moved = true
            } }
            if !moved { break }
        }
        var rows = [[Int]](repeating: [], count: (level.max() ?? 0) + 1)
        for index in nodes.indices { rows[level[index]].append(index) }

        var made: [String: BoardItem] = [:], order: [BoardItem] = [], y = 0.0, middles = [Double](repeating: 0, count: nodes.count)
        for (depth, row) in rows.enumerated() {
            let shapes = Dictionary(uniqueKeysWithValues: row.map { index -> (Int, BoardItem) in
                var node = nodes[index]
                let isEnd = node.links.isEmpty || depth == 0
                if node.kind == nil, node.shape == nil { node.shape = node.links.count > 1 ? .diamond : isEnd ? .pill : .rectangle }
                if node.paint == nil { node.paint = node.shape == .diamond ? .honey : isEnd ? .sage : .sky }
                return (index, item(node, .flow, isHead: false))
            })
            // Under what leads to it, in the order those are.
            func wish(_ index: Int) -> Double {
                let above = nodes.indices.filter { level[$0] < depth && nodes[$0].links.contains { place[$0.to] == index } }
                return above.isEmpty ? 0 : above.map { source in
                    let same = nodes[source].links.compactMap { place[$0.to] }.filter { level[$0] == depth }
                    return middles[source] + Double(same.firstIndex(of: index) ?? 0) - Double(max(0, same.count - 1)) / 2
                }.reduce(0, +) / Double(above.count)
            }
            let sorted = row.enumerated().sorted { (wish($0.element), $0.offset) < (wish($1.element), $1.offset) }.map(\.element)
            let wide = sorted.compactMap { shapes[$0]?.frame.width }.reduce(0, +) + 70 * Double(max(0, sorted.count - 1))
            let tall = sorted.compactMap { shapes[$0]?.frame.height }.max() ?? 0
            let center = depth == 0 ? 0 : sorted.map(wish).reduce(0, +) / Double(sorted.count)
            var x = center - wide / 2
            for index in sorted {
                guard let shape = shapes[index] else { continue }
                let at = placed(shape, x + shape.frame.width / 2, y + tall / 2)
                made[nodes[index].key] = at
                middles[index] = at.frame.center.x
                order.append(at)
                x += shape.frame.width + 70
            }
            y += tall + 84
        }
        return order + arrows(nodes, made)
    }

    private static func columns(_ nodes: [Node]) -> [BoardItem] {
        let (roots, children) = tree(nodes)
        // Without headings, they're only notes.
        guard roots.contains(where: { children[$0.key] != nil || $0.kind == .section }) else { return grid(nodes) }
        var made: [String: BoardItem] = [:], order: [BoardItem] = [], x = 0.0
        let loose = roots.filter { children[$0.key] == nil && $0.kind != .section }
        for (index, head) in roots.filter({ children[$0.key] != nil || $0.kind == .section }).enumerated() {
            let paint = head.paint ?? branches[index % branches.count], width = 300.0
            var y = 24.0, notes: [BoardItem] = []
            func hang(_ node: Node) {
                var node = node
                if node.paint == nil { node.paint = paint }
                var note = item(node, .columns, isHead: false)
                if note.kind == .note { note.frame.width = width - 48; note.frame.height = max(74, lines(node.text, size: 17, width: width - 76) * 24 + 34) } else if note.frame.width > width - 48 {
                    note.frame.height *= (width - 48) / note.frame.width
                    note.frame.width = width - 48
                }
                note.frame.x = (x + (width - note.frame.width) / 2).rounded()
                note.frame.y = y
                y += note.frame.height + 16
                made[node.key] = note
                notes.append(note)
                (children[node.key] ?? []).forEach(hang)
            }
            (children[head.key] ?? []).forEach(hang)
            let section = BoardItem(id: head.id, .section, frame: BoardRect(x: x, y: 0, width: width, height: max(220, y + 8)), text: head.text, paint: paint)
            made[head.key] = section
            order.append(section)
            order += notes
            x += width + 28
        }
        if !loose.isEmpty, let below = Board(items: order).bounds {
            order += grid(loose).map { item in
                var item = item
                item.frame.y += below.maxY + 40
                if let node = loose.first(where: { $0.id == item.id }) { made[node.key] = item }
                return item
            }
        }
        return order + arrows(nodes, made)
    }

    private static func grid(_ nodes: [Node]) -> [BoardItem] {
        var made: [String: BoardItem] = [:], order: [BoardItem] = [], x = 0.0, y = 0.0, tall = 0.0
        let across = nodes.count <= 4 ? nodes.count : max(3, Int(Double(nodes.count).squareRoot().rounded(.up)))
        for (index, given) in nodes.enumerated() {
            if index > 0, index % across == 0 { x = 0; y += tall + gap; tall = 0 }
            var node = given
            if node.paint == nil { node.paint = branches[index % branches.count] }
            var new = item(node, .free, isHead: false)
            new.frame.x = x
            new.frame.y = y
            x += new.frame.width + gap
            tall = max(tall, new.frame.height)
            made[node.key] = new
            order.append(new)
        }
        return order + arrows(nodes, made)
    }
}
