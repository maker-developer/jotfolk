import Foundation

// The map of every page: each folder a circle with its own pages around it, near the ones it has to do
// with. It's worked out the same every time, so what one knows by its place stays there.

public struct PageMap: Sendable, Equatable {
    public struct Place: Sendable, Equatable {
        public var x: Double
        public var y: Double
        public var radius: Double

        public init(x: Double, y: Double, radius: Double) {
            self.x = x
            self.y = y
            self.radius = radius
        }

        func moved(_ dx: Double, _ dy: Double) -> Place { Place(x: x + dx, y: y + dy, radius: radius) }
        public func distance(to other: Place) -> Double { hypot(x - other.x, y - other.y) }
    }

    /// A page, or a folder with what's in it.
    public struct Item: Sendable {
        public var id: UUID
        public var inside: [Item]
        /// Whether it's a page itself, in the middle of its own; not the loose ones put together.
        public var isPage: Bool

        public init(id: UUID, inside: [Item] = [], isPage: Bool = true) {
            self.id = id
            self.inside = inside
            self.isPage = isPage
        }
    }

    /// Two pages that have to do with each other, and how much.
    public struct Tie: Sendable, Hashable {
        public var a: UUID
        public var b: UUID
        public var weight: Double

        public init(_ a: UUID, _ b: UUID, weight: Double = 1) {
            self.a = a
            self.b = b
            self.weight = weight
        }
    }

    /// Every page's place, with the room it takes.
    public private(set) var pages: [UUID: Place] = [:]
    /// The circle around each folder and what's in it, by the folder.
    public private(set) var circles: [UUID: Place] = [:]
    /// How deep each circle is: 0 for the ones that are in none.
    public private(set) var depths: [UUID: Int] = [:]
    /// The outermost folder each page is in; itself when it's in none.
    public private(set) var tops: [UUID: UUID] = [:]
    public private(set) var width = 0.0
    public private(set) var height = 0.0

    /// The room a page takes, and one with others around it.
    static let page = 51.0, hub = 62.0
    private static let gap = 6.0, margin = 16.0, apart = 54.0

    public init(_ items: [Item], ties: [Tie] = []) {
        guard !items.isEmpty else { return }
        var groups = items.map { Group($0, depth: 0) }
        for group in groups { for id in group.pages.keys { tops[id] = group.id } }

        // How much each two have to do with each other, through what's in them.
        var pulls: [[Double]] = Array(repeating: Array(repeating: 0, count: groups.count), count: groups.count)
        let number = Dictionary(groups.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        var across: [Tie] = []
        for tie in ties {
            guard let a = tops[tie.a].flatMap({ number[$0] }), let b = tops[tie.b].flatMap({ number[$0] }), a != b else { continue }
            pulls[a][b] += tie.weight
            pulls[b][a] += tie.weight
            across.append(tie)
        }

        // The most tied goes in the middle; then, each time, whoever has most to do with what's placed.
        var order: [Int] = [], left = Set(groups.indices)
        while !left.isEmpty {
            let next = left.min { a, b in
                let one = order.reduce(0) { $0 + pulls[a][$1] }, other = order.reduce(0) { $0 + pulls[b][$1] }
                if one != other { return one > other }
                let all = pulls[a].reduce(0, +), rest = pulls[b].reduce(0, +)
                if all != rest { return all > rest }
                return groups[a].circle.radius != groups[b].circle.radius ? groups[a].circle.radius > groups[b].circle.radius : a < b
            }!
            order.append(next)
            left.remove(next)
        }
        let spots = Self.pack(order.map { groups[$0].circle.radius }, gap: Self.apart) { place, spots in
            var cost = 0.35 * hypot(place.x, place.y)
            for (index, spot) in spots.enumerated() { cost += min(pulls[order[spots.count]][order[index]], 6) * hypot(place.x - spot.x, place.y - spot.y) }
            return cost
        }
        for (index, spot) in zip(order, spots) { groups[index].move(by: spot.x - groups[index].circle.x, spot.y - groups[index].circle.y) }

        // Each turned so that what's tied across is as near as can be.
        for _ in 0..<2 {
            for index in groups.indices where groups[index].pages.count > 1 {
                let mine = across.compactMap { tie -> (UUID, Place)? in
                    let (a, b) = (number[tops[tie.a]!]!, number[tops[tie.b]!]!)
                    if a == index, let far = groups[b].pages[tie.b] { return (tie.a, far) }
                    if b == index, let far = groups[a].pages[tie.a] { return (tie.b, far) }
                    return nil
                }
                guard !mine.isEmpty else { continue }
                let best = (0..<24).map { Double($0) * .pi / 12 }.min { one, other in groups[index].length(of: mine, turned: one) < groups[index].length(of: mine, turned: other) } ?? 0
                if best != 0 { groups[index].turn(best) }
            }
        }

        for group in groups {
            pages.merge(group.pages) { first, _ in first }
            circles.merge(group.circles) { first, _ in first }
            depths.merge(group.depths) { first, _ in first }
        }
        // From the corner, with nothing left over.
        let all = Array(pages.values) + Array(circles.values)
        let left0 = all.map { $0.x - $0.radius }.min() ?? 0, top0 = all.map { $0.y - $0.radius }.min() ?? 0
        pages = pages.mapValues { $0.moved(-left0, -top0) }
        circles = circles.mapValues { $0.moved(-left0, -top0) }
        width = (all.map { $0.x + $0.radius }.max() ?? 0) - left0
        height = (all.map { $0.y + $0.radius }.max() ?? 0) - top0
    }

    /// The page at a point, the nearest when several could be.
    public func page(atX x: Double, y: Double, slack: Double = 0) -> UUID? {
        pages.filter { hypot($0.value.x - x, $0.value.y - y) <= $0.value.radius + slack }
            .min { hypot($0.value.x - x, $0.value.y - y) < hypot($1.value.x - x, $1.value.y - y) }?.key
    }

    // MARK: Working it out

    /// One folder and all that's in it, placed about its own middle.
    private struct Group {
        let id: UUID
        var circle: Place
        var pages: [UUID: Place] = [:]
        var circles: [UUID: Place] = [:]
        var depths: [UUID: Int] = [:]

        init(_ item: Item, depth: Int) {
            id = item.id
            guard !item.inside.isEmpty else {
                circle = Place(x: 0, y: 0, radius: PageMap.page)
                pages[item.id] = circle
                return
            }
            // Folders first, the biggest nearest the middle; then its pages, in their order.
            let groups = item.inside.map { Group($0, depth: depth + 1) }.enumerated()
                .sorted { ($0.element.circle.radius, -Double($0.offset)) > ($1.element.circle.radius, -Double($1.offset)) }.map(\.element)
            let radii = (item.isPage ? [PageMap.hub] : []) + groups.map(\.circle.radius)
            let spots = PageMap.pack(radii, gap: PageMap.gap) { place, _ in hypot(place.x, place.y) }
            var placed = zip(spots, radii).map { Place(x: $0.x, y: $0.y, radius: $1) }
            let around = PageMap.around(placed)
            placed = placed.map { $0.moved(-around.x, -around.y) }
            circle = Place(x: 0, y: 0, radius: around.radius + PageMap.margin)
            if item.isPage { pages[item.id] = placed[0] }
            for (group, spot) in zip(groups, placed.dropFirst(item.isPage ? 1 : 0)) {
                var group = group
                group.move(by: spot.x - group.circle.x, spot.y - group.circle.y)
                pages.merge(group.pages) { first, _ in first }
                circles.merge(group.circles) { first, _ in first }
                depths.merge(group.depths) { first, _ in first }
            }
            circles[item.id] = circle
            depths[item.id] = depth
        }

        mutating func move(by dx: Double, _ dy: Double) {
            circle = circle.moved(dx, dy)
            pages = pages.mapValues { $0.moved(dx, dy) }
            circles = circles.mapValues { $0.moved(dx, dy) }
        }

        private func turned(_ place: Place, _ angle: Double) -> Place {
            let x = place.x - circle.x, y = place.y - circle.y
            return Place(x: circle.x + x * cos(angle) - y * sin(angle), y: circle.y + x * sin(angle) + y * cos(angle), radius: place.radius)
        }

        func length(of ties: [(UUID, Place)], turned angle: Double) -> Double {
            ties.reduce(0) { sum, tie in sum + (pages[tie.0].map { turned($0, angle).distance(to: tie.1) } ?? 0) }
        }

        mutating func turn(_ angle: Double) {
            pages = pages.mapValues { turned($0, angle) }
            circles = circles.mapValues { turned($0, angle) }
        }
    }

    /// Circles one beside another without touching: each where it costs least of the places next to
    /// those already there.
    static func pack(_ radii: [Double], gap: Double, cost: (Place, [Place]) -> Double) -> [Place] {
        var spots: [Place] = []
        for radius in radii {
            guard !spots.isEmpty else {
                spots.append(Place(x: 0, y: 0, radius: radius))
                continue
            }
            var best: (place: Place, cost: Double)?
            func consider(_ x: Double, _ y: Double) {
                let place = Place(x: x, y: y, radius: radius)
                let price = cost(place, spots)
                // A hair better isn't better: the first stays, so it's always the same.
                guard price < (best?.cost ?? .infinity) - 1e-6 else { return }
                guard spots.allSatisfy({ hypot($0.x - x, $0.y - y) >= $0.radius + radius + gap - 1e-6 }) else { return }
                best = (place, price)
            }
            for (index, one) in spots.enumerated() {
                let reach = one.radius + radius + gap
                for step in 0..<12 {
                    let angle = Double(step) * .pi / 6 - .pi / 2
                    consider(one.x + cos(angle) * reach, one.y + sin(angle) * reach)
                }
                // Touching two of them at once.
                for other in spots[(index + 1)...] {
                    let far = other.radius + radius + gap, between = one.distance(to: other)
                    guard between > 0, between < reach + far else { continue }
                    let along = (reach * reach - far * far + between * between) / (2 * between), up = reach * reach - along * along
                    guard up >= 0 else { continue }
                    let ux = (other.x - one.x) / between, uy = (other.y - one.y) / between, side = up.squareRoot()
                    consider(one.x + ux * along - uy * side, one.y + uy * along + ux * side)
                    consider(one.x + ux * along + uy * side, one.y + uy * along - ux * side)
                }
            }
            spots.append(best?.place ?? Place(x: (spots.map { $0.x + $0.radius }.max() ?? 0) + radius + gap, y: 0, radius: radius))
        }
        return spots
    }

    /// The smallest circle, near enough, around some others.
    static func around(_ circles: [Place]) -> Place {
        guard let first = circles.first else { return Place(x: 0, y: 0, radius: 0) }
        var x = first.x, y = first.y
        func farthest() -> (circle: Place, reach: Double) {
            circles.map { ($0, hypot($0.x - x, $0.y - y) + $0.radius) }.max { $0.1 < $1.1 }!
        }
        for step in 1...200 {
            let far = farthest(), away = hypot(far.circle.x - x, far.circle.y - y)
            guard away > 0 else { break }
            let move = far.reach / Double(step + 1) * 0.5
            x += (far.circle.x - x) / away * min(move, away)
            y += (far.circle.y - y) / away * min(move, away)
        }
        return Place(x: x, y: y, radius: farthest().reach)
    }
}

/// Two pages that have to do with each other, and why.
public struct PageConnection: Sendable, Hashable {
    public enum Kind: Sendable, Hashable {
        /// One has a link to the other.
        case link
        /// A task of one is about the other.
        case task
        /// One shows the other's table.
        case table
        /// A column of a database points to the other's rows; its name.
        case relation(String)
        /// One names the other in its text.
        case mention

        /// How near it brings them.
        public var weight: Double {
            switch self {
            case .relation: 3
            case .table: 2
            case .task: 1.5
            case .link: 1
            case .mention: 0.4
            }
        }
    }

    public var from: UUID
    public var to: UUID
    public var kind: Kind

    public init(from: UUID, to: UUID, kind: Kind) {
        self.from = from
        self.to = to
        self.kind = kind
    }

    public func joins(_ id: UUID) -> Bool { from == id || to == id }
    public func other(than id: UUID) -> UUID { from == id ? to : from }
}

/// The pages that name another by its title, with no link: what they have to do with each other
/// without anybody having to say so.
public enum PageMentions {
    public struct Text: Sendable {
        public var id: UUID
        public var title: String
        public var text: String

        public init(id: UUID, title: String, text: String) {
            self.id = id
            self.title = title
            self.text = text
        }
    }

    /// As much of a page as is read.
    private static let most = 40_000

    public static func find(in pages: [Text]) -> [PageConnection] {
        // By their first word, so each text is gone through once however many pages there are.
        var titles: [String: [(id: UUID, words: [String])]] = [:], seen: [[String]: Int] = [:]
        let named = pages.map { (id: $0.id, words: words(of: $0.title)) }
        for page in named { seen[page.words, default: 0] += 1 }
        for page in named where seen[page.words] == 1 && isTelling(page.words) { titles[page.words[0], default: []].append(page) }
        guard !titles.isEmpty else { return [] }
        var found: [PageConnection] = []
        for page in pages {
            let all = words(of: String(page.text.prefix(most)))
            var named: Set<UUID> = []
            for (index, word) in all.enumerated() {
                for title in titles[word] ?? [] where title.id != page.id && !named.contains(title.id) {
                    guard index + title.words.count <= all.count, all[index..<(index + title.words.count)].elementsEqual(title.words) else { continue }
                    named.insert(title.id)
                    found.append(PageConnection(from: page.id, to: title.id, kind: .mention))
                }
            }
        }
        return found
    }

    /// Whether finding these words says it's that page: "Casa" could be anything.
    private static func isTelling(_ words: [String]) -> Bool {
        let letters = words.reduce(0) { $0 + $1.count }
        return words.count > 1 ? letters >= 7 : letters >= 8
    }

    private static func words(of text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
