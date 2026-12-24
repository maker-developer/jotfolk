import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI
import UIKit

// What the map draws, worked out once from the pages and what ties them.

struct MapScene {
    struct Node {
        let id: UUID
        let title: String
        /// Its name in one or two lines, as it's written under it.
        let lines: [String]
        /// How wide that is, in letters of 11 points.
        let wide: CGFloat
        /// Which of the faces it wears.
        let look: Int
        let place: PageMap.Place
        /// In the middle of its own, and how deep: 0 for the ones that are in none.
        let depth: Int?
        /// Where the outermost circle it's in has its middle.
        let home: CGPoint

        var face: CGFloat { depth == nil ? 44 : 56 }
        var point: CGPoint { CGPoint(x: place.x, y: place.y) }
        var isMain: Bool { depth == 0 }
    }

    struct Ring {
        let id: UUID
        let place: PageMap.Place
        let depth: Int
        let paint: Color
        /// Said when nobody in it has its name: the loose pages.
        let title: String?
    }

    struct Tie: Identifiable {
        let a: UUID
        let b: UUID
        let kinds: [PageConnection.Kind]

        var id: String { a.uuidString + b.uuidString }
        /// Only named, not tied by hand.
        var isFaint: Bool { kinds.allSatisfy { $0 == .mention } }
        func other(than id: UUID) -> UUID { a == id ? b : a }
    }

    private struct Look: Hashable {
        let icon: String?
        let kind: PageKind
        let paint: Gouache
        let file: String?
        let isFolder: Bool
        let isProject: Bool
    }

    private(set) var nodes: [UUID: Node] = [:]
    /// In the order they're read and drawn.
    private(set) var order: [Node] = []
    private(set) var rings: [Ring] = []
    private(set) var ties: [Tie] = []
    private(set) var around: [UUID: [Tie]] = [:]
    /// One page for each different face.
    private(set) var looks: [Page] = []
    private(set) var map = PageMap([])

    static let empty = MapScene()

    var size: CGSize { CGSize(width: map.width, height: map.height) }

    // MARK: Made

    /// What it's made of, read where the pages can be.
    struct Draft: Sendable {
        var items: [PageMap.Item] = []
        var connections: [PageConnection] = []
        var ids: Set<UUID> = []
        /// What's read to find who names whom. Files of code name each other all the time.
        var texts: [PageMentions.Text] = []
        /// Who's right inside whom: that's already said by where they are.
        var parents: [UUID: UUID] = [:]
    }

    /// The loose pages have a circle of their own, always the same one.
    private static let loose = UUID(uuidString: "00000000-0000-4000-8000-00000000100E")!

    @MainActor
    static func draft(roots: [Page], index: LibraryIndex, repository: PageRepository) -> Draft {
        var draft = Draft()
        func item(_ page: Page, _ depth: Int) -> PageMap.Item {
            draft.ids.insert(page.uuid)
            if page.fileType == nil { draft.texts.append(PageMentions.Text(id: page.uuid, title: page.title, text: page.plainTextCache)) }
            let inside = depth < 40 ? index[page].inside : []
            for child in inside { draft.parents[child.uuid] = page.uuid }
            return PageMap.Item(id: page.uuid, inside: inside.map { item($0, depth + 1) })
        }
        draft.items = roots.map { item($0, 0) }
        draft.connections = repository.connections()
        return draft
    }

    /// Where everything goes. Away from the main thread: it reads every page.
    static func place(_ draft: Draft) -> (map: PageMap, ties: [Tie], hasLoose: Bool) {
        let known = draft.ids
        /// Whether one is inside the other, however deep.
        func holds(_ folder: UUID, _ page: UUID) -> Bool {
            var next = draft.parents[page], steps = 0
            while let current = next, steps < 60 {
                if current == folder { return true }
                next = draft.parents[current]
                steps += 1
            }
            return false
        }
        var kinds: [Set<UUID>: [PageConnection.Kind]] = [:], order: [Set<UUID>] = []
        for one in draft.connections + PageMentions.find(in: draft.texts) where known.contains(one.from) && known.contains(one.to) {
            guard draft.parents[one.from] != one.to, draft.parents[one.to] != one.from else { continue }
            let pair: Set<UUID> = [one.from, one.to]
            guard pair.count == 2 else { continue }
            // Named besides being tied says nothing more, nor does a page naming the folder it's in.
            if one.kind == .mention, kinds[pair] != nil || holds(one.from, one.to) || holds(one.to, one.from) { continue }
            if kinds[pair] == nil { order.append(pair) }
            if kinds[pair]?.contains(one.kind) != true { kinds[pair, default: []].append(one.kind) }
        }
        let ties = order.map { pair in
            let ends = pair.sorted { $0.uuidString < $1.uuidString }
            return Tie(a: ends[0], b: ends[1], kinds: kinds[pair] ?? [])
        }
        // The pages in no folder and with nothing to do with any other go together, out of the way.
        let tied = Set(ties.flatMap { [$0.a, $0.b] })
        let alone = draft.items.filter { $0.inside.isEmpty && !tied.contains($0.id) }
        var items = draft.items
        let hasLoose = alone.count > 2
        if hasLoose {
            let ids = Set(alone.map(\.id))
            items = items.filter { !ids.contains($0.id) } + [PageMap.Item(id: loose, inside: alone, isPage: false)]
        }
        return (PageMap(items, ties: ties.map { PageMap.Tie($0.a, $0.b, weight: $0.kinds.reduce(0) { $0 + $1.weight }) }), ties, hasLoose)
    }

    @MainActor
    static func make(_ placed: (map: PageMap, ties: [Tie], hasLoose: Bool), index: LibraryIndex) -> MapScene {
        var scene = MapScene(), looks: [Look: Int] = [:]
        scene.map = placed.map
        scene.ties = placed.ties
        for tie in placed.ties {
            scene.around[tie.a, default: []].append(tie)
            scene.around[tie.b, default: []].append(tie)
        }
        let font = UIFont.systemFont(ofSize: 11, weight: .medium)
        for (id, place) in placed.map.pages {
            guard let fact = index.facts[id] else { continue }
            let page = fact.page
            let look = Look(icon: page.icon, kind: page.kind, paint: page.gouache, file: page.fileType.map { "\($0)" }, isFolder: fact.isFolder, isProject: fact.isProject)
            let number = looks[look] ?? scene.looks.count
            if looks[look] == nil {
                looks[look] = number
                scene.looks.append(page)
            }
            let title = page.displayTitle, depth = placed.map.depths[id]
            let home = placed.map.tops[id].flatMap { placed.map.circles[$0] } ?? place
            let lines = broken(title, font: font, width: depth == nil ? 84 : 112)
            scene.nodes[id] = Node(id: id, title: title, lines: lines, wide: lines.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0, look: number, place: place, depth: depth, home: CGPoint(x: home.x, y: home.y))
        }
        // The big ones last, so they're over the rest from far away.
        scene.order = scene.nodes.values.sorted {
            ($0.depth.map { -$0 } ?? -99, $0.place.y, $0.place.x) < ($1.depth.map { -$0 } ?? -99, $1.place.y, $1.place.x)
        }
        scene.rings = placed.map.circles.map { id, place in
            Ring(id: id, place: place, depth: placed.map.depths[id] ?? 0, paint: id == loose ? Theme.graphite : index.facts[id]?.page.gouache.paint ?? Theme.graphite,
                 title: id == loose ? String(localized: "Loose Pages") : nil)
        }.sorted { ($0.depth, $0.id.uuidString) < ($1.depth, $1.id.uuidString) }
        return scene
    }

    /// A name in two lines at most, as wide as there's room for.
    private static func broken(_ title: String, font: UIFont, width: CGFloat) -> [String] {
        func wide(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: [.font: font]).width }
        func cut(_ text: String) -> String {
            guard wide(text) > width else { return text }
            var short = text
            while !short.isEmpty, wide(short + "…") > width { short.removeLast() }
            return short.trimmingCharacters(in: .whitespaces) + "…"
        }
        // Nothing longer than this could be seen anyway.
        let words = title.prefix(80).split(whereSeparator: \.isWhitespace).map(String.init)
        guard let first = words.first else { return [] }
        var line = first, index = 1
        while index < words.count, wide(line + " " + words[index]) <= width {
            line += " " + words[index]
            index += 1
        }
        let rest = words[index...].joined(separator: " ")
        return rest.isEmpty ? [cut(line)] : [cut(line), cut(rest)]
    }
}
