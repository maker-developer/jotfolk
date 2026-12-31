import Foundation
import Testing
@testable import JotfolkCore

struct ChecklistTests {
    private func item(_ text: String, _ indent: Int = 0, done: Bool = false, _ type: BlockType = .todo, due: DueDay? = nil, _ priority: TaskPriority? = nil) -> Checklist.Item {
        Checklist.Item(type: type, indent: indent, isDone: done, text: text, due: due, priority: priority)
    }

    /// The list after dragging the row `from` to `to`, as words with their indent.
    private func dragged(_ items: [Checklist.Item], _ from: Int, _ to: Int) -> [String]? {
        let open = Checklist.rows(items).open
        guard let move = Checklist.move(items, open: open, from: from, to: to) else { return nil }
        var items = items
        for index in move.source { items[index].indent += move.shift }
        let moving = move.source.map { items[$0] }
        let at = move.destination - move.source.filter { $0 < move.destination }.count
        for index in move.source.sorted(by: >) { items.remove(at: index) }
        items.insert(contentsOf: moving, at: at)
        return items.map { "\($0.indent)\($0.text)" }
    }

    @Test func onlyThingsToDoMakeAList() {
        #expect(Checklist.isList([]) && !Checklist.readsAsList([]))
        #expect(Checklist.readsAsList([item("Fruta", .heading3), item("Peras"), item("  ", .paragraph)]))
        #expect(!Checklist.isList([item("Peras"), item("Una nota", .paragraph)]))
        #expect(!Checklist.readsAsList([item("Título", .heading1), item("")]))
    }

    private func item(_ text: String, _ type: BlockType) -> Checklist.Item { item(text, 0, type) }

    @Test func whatsDoneGoesApartAndEmptyLinesDontShow() {
        let items = [item("A"), item("B", done: true), item("B1", 1), item(""), item("C")]
        let rows = Checklist.rows(items)
        #expect(rows.open.map(\.id) == [items[0].id, items[2].id, items[4].id])
        #expect(rows.done.map(\.id) == [items[1].id])
        #expect(Checklist.rows(items, staying: [items[1].id]).open.count == 4)
        #expect(Checklist.rows(items, writing: items[3].id).open.count == 4)
        // What it hung from is gone from there: it doesn't hang from nothing.
        #expect(Checklist.rows([item("B", done: true), item("B1", 1), item("B2", 2)]).open.map(\.indent) == [0, 1])
    }

    @Test func itsCountedForWhatItIs() {
        let today = DueDay(string: "2026-12-22")!
        let tally = Checklist.tally([item("Sección", .heading3), item("A", due: today.adding(days: -1)), item("B", due: today), item("C", done: true, due: today.adding(days: -3)), item("")], today: today)
        #expect(tally == Checklist.Tally(total: 3, done: 1, late: 1, today: 1))
        #expect(tally.left == 2 && !tally.isFinished)
        #expect(Checklist.tally([]).share == 0 && !Checklist.tally([]).isFinished)
    }

    @Test func draggingTakesAlongWhatHangsFromIt() {
        let items = [item("A"), item("A1", 1), item("B"), item("C")]
        #expect(dragged(items, 0, 3) == ["0B", "0A", "1A1", "0C"])
        #expect(dragged(items, 0, 4) == ["0B", "0C", "0A", "1A1"])
        #expect(dragged(items, 3, 0) == ["0C", "0A", "1A1", "0B"])
        // Dropped where it was, or inside itself, nothing happens.
        #expect(dragged(items, 0, 0) == nil && dragged(items, 0, 1) == nil && dragged(items, 0, 2) == nil)
    }

    @Test func aFamilyIsAThingAndWhatHangsFromIt() {
        let items = [item("A"), item("A1", 1), item("A1a", 2), item("B"), item("Otra", .heading3), item("C", 1)]
        #expect(Checklist.family(items, at: 0) == 0..<3 && Checklist.family(items, at: 1) == 1..<3)
        #expect(Checklist.family(items, at: 3) == 3..<4 && Checklist.family(items, at: 4) == 4..<5 && Checklist.family(items, at: 5) == 5..<6)
    }

    @Test func whereItLandsSaysWhatItHangsFrom() {
        let items = [item("A"), item("A1", 1), item("A2", 1), item("B")]
        #expect(dragged(items, 3, 1) == ["0A", "1B", "1A1", "1A2"])
        #expect(dragged(items, 1, 0) == ["0A1", "0A", "1A2", "0B"])
        #expect(dragged(items, 1, 3) == ["0A", "1A2", "1A1", "0B"])
    }

    @Test func draggingAcrossSectionsAndPastWhatsDone() {
        let items = [item("Fruta", .heading3), item("Peras"), item("Uvas", done: true), item("Pan", .heading3), item("Barra")]
        // Shown: Fruta, Peras, Pan, Barra.
        #expect(dragged(items, 3, 1) == ["0Fruta", "0Barra", "0Peras", "0Uvas", "0Pan"])
        #expect(dragged(items, 1, 4) == ["0Fruta", "0Uvas", "0Pan", "0Barra", "0Peras"])
        #expect(dragged(items, 2, 1) == ["0Fruta", "0Pan", "0Peras", "0Uvas", "0Barra"])
    }

    @Test func sortingKeepsSectionsFamiliesAndTies() {
        let day = DueDay(string: "2026-12-22")!
        let items = [item("b"), item("b1", 1), item("a", due: day.adding(days: 2), .low), item("c", due: day, .high),
                     item("Otra", .heading3), item("z"), item("10"), item("9")]
        func words(_ order: Checklist.Order) -> [String] { Checklist.sorted(items, by: order).map { id in items.first { $0.id == id }!.text } }
        #expect(words(.date) == ["c", "a", "b", "b1", "Otra", "z", "10", "9"])
        #expect(words(.priority) == ["c", "a", "b", "b1", "Otra", "z", "10", "9"])
        #expect(words(.name) == ["a", "b", "b1", "c", "Otra", "9", "10", "z"])
    }

    @Test func whatsPastedComesClean() {
        let pasted = "# Fruta\n- [ ] Peras\n- [x] Uvas\n\n• Kiwis\n☑ Moras\n   * Higos  "
        #expect(Checklist.lines(pasted) == [.init(text: "Fruta", isSection: true), .init(text: "Peras"), .init(text: "Uvas", isDone: true),
                                            .init(text: "Kiwis"), .init(text: "Moras", isDone: true), .init(text: "Higos")])
        #expect(Checklist.lines("1. Uno\n2) Dos").map(\.text) == ["Uno", "Dos"])
        #expect(Checklist.lines("3. planta").map(\.text) == ["3. planta"])
        #expect(Checklist.lines("-5 grados").map(\.text) == ["-5 grados"])
        #expect(Checklist.lines(" \n - \n").map(\.text) == ["-"])
    }
}
