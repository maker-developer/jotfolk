import Foundation
import Testing
@testable import JotfolkCore

struct PageMapTests {
    private func leaves(_ count: Int) -> [PageMap.Item] { (0..<count).map { _ in PageMap.Item(id: UUID()) } }

    private func check(_ map: PageMap, _ items: [PageMap.Item]) {
        let all = Array(map.pages.values)
        for (index, one) in all.enumerated() { for other in all[(index + 1)...] { #expect(one.distance(to: other) >= one.radius + other.radius - 0.01) } }
        // Each folder's circle has all of its own in it.
        func inside(_ item: PageMap.Item, _ circle: PageMap.Place) {
            if let place = map.pages[item.id] { #expect(place.distance(to: circle) + place.radius <= circle.radius + 0.5) }
            for child in item.inside { inside(child, circle) }
        }
        func walk(_ item: PageMap.Item) {
            if !item.inside.isEmpty { inside(item, map.circles[item.id]!) }
            item.inside.forEach(walk)
        }
        items.forEach(walk)
        let tops = items.compactMap { map.circles[$0.id] ?? map.pages[$0.id] }
        for (index, one) in tops.enumerated() { for other in tops[(index + 1)...] { #expect(one.distance(to: other) >= one.radius + other.radius) } }
        #expect(all.allSatisfy { $0.x - $0.radius >= -0.01 && $0.y - $0.radius >= -0.01 && $0.x + $0.radius <= map.width + 0.01 && $0.y + $0.radius <= map.height + 0.01 })
    }

    @Test func nothingLiesOnAnythingElse() {
        let nested = PageMap.Item(id: UUID(), inside: leaves(5) + [PageMap.Item(id: UUID(), inside: leaves(9))])
        let items = [PageMap.Item(id: UUID(), inside: leaves(23)), nested, PageMap.Item(id: UUID(), inside: leaves(1))] + leaves(4) + [PageMap.Item(id: UUID(), inside: leaves(12), isPage: false)]
        let map = PageMap(items)
        check(map, items)
        #expect(map.pages.count == 24 + 16 + 2 + 4 + 12 && map.pages[items.last!.id] == nil && map.depths[nested.inside[5].id] == 1)
        #expect(map.tops[nested.inside[5].inside[0].id] == nested.id)
    }

    @Test func itsTheSameEveryTime() {
        let items = [PageMap.Item(id: UUID(), inside: leaves(7)), PageMap.Item(id: UUID(), inside: leaves(3))] + leaves(3)
        let ties = [PageMap.Tie(items[0].inside[2].id, items[1].inside[0].id), PageMap.Tie(items[2].id, items[1].id)]
        #expect(PageMap(items, ties: ties) == PageMap(items, ties: ties))
        #expect(PageMap([]).pages.isEmpty)
    }

    @Test func whatHasToDoWithEachOtherIsNear() {
        let items = (0..<9).map { _ in PageMap.Item(id: UUID(), inside: leaves(6)) }
        let ties = [PageMap.Tie(items[0].inside[0].id, items[8].inside[3].id, weight: 3)]
        let map = PageMap(items, ties: ties), a = map.circles[items[0].id]!, b = map.circles[items[8].id]!
        check(map, items)
        // Side by side, with the two pages facing each other.
        #expect(a.distance(to: b) < a.radius + b.radius + 80)
        #expect(map.pages[ties[0].a]!.distance(to: map.pages[ties[0].b]!) < a.distance(to: b))
        let place = map.pages[ties[0].a]!
        #expect(map.page(atX: place.x + 5, y: place.y) == ties[0].a && map.page(atX: -500, y: -500) == nil)
    }

    @Test func manyPagesAreQuick() {
        let items = (0..<14).map { _ in PageMap.Item(id: UUID(), inside: leaves(30)) }
        let began = Date.now
        #expect(PageMap(items).pages.count == 14 * 31)
        #expect(Date.now.timeIntervalSince(began) < 6)
    }

    @Test func pagesThatNameAnotherAreFound() {
        let web = UUID(), money = UUID(), home = UUID(), twin = UUID(), other = UUID()
        let pages = [
            PageMentions.Text(id: web, title: "Lanzamiento de la web", text: "Falta el PRESUPUESTO 2027, y la casa."),
            PageMentions.Text(id: money, title: "Presupuesto 2027", text: "Presupuesto 2027. Va con el lanzamiento de la wéb; lanzamiento de la web."),
            PageMentions.Text(id: home, title: "Casa", text: "Nada"),
            PageMentions.Text(id: twin, title: "Notas de clase", text: ""),
            PageMentions.Text(id: other, title: "Notas de clase", text: "Las notas de clase"),
        ]
        // Once each way; "Casa" is too common, and a name two pages have says neither.
        #expect(Set(PageMentions.find(in: pages)) == [PageConnection(from: web, to: money, kind: .mention), PageConnection(from: money, to: web, kind: .mention)])
    }
}
