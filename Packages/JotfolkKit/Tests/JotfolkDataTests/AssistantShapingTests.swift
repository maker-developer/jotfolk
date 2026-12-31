import Foundation
import SwiftData
import Testing
@testable import JotfolkCore
@testable import JotfolkData

/// Several pages at once: joined, split, a word changed in all of them, and all of it taken back.
@MainActor
struct AssistantShapingTests {
    let repository: PageRepository
    var tools: AssistantTools

    init() throws {
        let container = try ModelContainer(for: Schema(versionedSchema: SchemaV1.self), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        repository = PageRepository(context: ModelContext(container))
        tools = AssistantTools(repository: repository)
    }

    private func page(_ title: String, _ lines: [(BlockType, String)], in parent: Page? = nil) -> Page {
        let page = repository.createPage(title: title, parent: parent)
        var last: Block?
        for (type, text) in lines {
            let block = repository.insertBlock(in: page, after: last, type: type)
            repository.setText(block, text)
            last = block
        }
        repository.refreshPlainText(of: page)
        return page
    }

    private func words(_ page: Page) -> [String] { page.orderedBlocks.map(\.plainText) }
    private func id(_ page: Page) -> JSONValue { .string(page.uuid.uuidString) }

    // MARK: Joining

    @Test func joinsPagesIntoTheFirstAndTakesItBack() throws {
        let a = page("Lunes", [(.paragraph, "uno")]), b = page("Martes", [(.paragraph, "dos"), (.todo, "llamar")]), c = page("Miércoles", [(.heading1, "Miércoles"), (.paragraph, "tres")])
        let child = page("Dentro", [(.paragraph, "x")], in: b)
        let outcome = tools.run("merge_pages", ["pages": [id(a), id(b), id(c)], "title": "La semana"])
        #expect(outcome.response["joined"]?.intValue == 3, "\(outcome.response)")
        #expect(a.title == "La semana")
        // Each under its name; one that opens with it isn't told twice.
        #expect(words(a) == ["uno", "Martes", "dos", "llamar", "Miércoles", "tres"])
        #expect(b.isTrashed && c.isTrashed && !child.isTrashed && child.parent?.uuid == a.uuid)
        let change = try #require(outcome.change)
        #expect(change.kind == .arrangedPages && change.memory?.action == .merged && change.detail == "3")
        #expect(tools.undo(change).isEmpty)
        #expect(a.title == "Lunes" && words(a) == ["uno"])
        #expect(!b.isTrashed && !c.isTrashed && child.parent?.uuid == b.uuid && words(b) == ["dos", "llamar"])
    }

    @Test func refusesToJoinWhatCantBe() throws {
        let a = page("Uno", [(.paragraph, "uno")]), inner = page("Dos", [], in: a)
        #expect(tools.run("merge_pages", ["pages": [id(a)]]).response["error"] != nil)
        #expect(tools.run("merge_pages", ["pages": [id(inner), id(a)]]).response["error"]?.stringValue?.contains("inside") == true)
        #expect(!a.isTrashed)
        // The other way round it can.
        #expect(tools.run("merge_pages", ["pages": [id(a), id(inner)]]).response["error"] == nil)
    }

    @Test func presentationsJoinWithTheirSlides() throws {
        func deck(_ title: String, _ slides: [String]) throws -> Page {
            let made = tools.run("make_presentation", ["title": .string(title), "slides": .array(slides.map { ["layout": "title", "title": .string($0)] })])
            return try #require(made.response["created_page_id"]?.stringValue.flatMap(UUID.init(uuidString:)).flatMap(repository.page(with:)), "\(made.response)")
        }
        let a = try deck("A", ["1", "2"]), b = try deck("B", ["3"]), text = page("T", [(.paragraph, "x")])
        #expect(tools.run("merge_pages", ["pages": [id(a), id(text)]]).response["error"] != nil)
        #expect(tools.run("merge_pages", ["pages": [id(a), id(b)]]).response["error"] == nil)
        #expect(a.slideBlocks.count == 3 && b.isTrashed)
    }

    // MARK: Splitting

    @Test func splitsAPageByItsHeadingsAndTakesItBack() throws {
        let book = page("Libro", [(.paragraph, "intro"), (.heading2, "Uno"), (.paragraph, "a"), (.heading3, "Uno y medio"), (.paragraph, "b"), (.heading2, "Dos"), (.paragraph, "c")])
        let outcome = tools.run("split_page", ["page": id(book)])
        let made = try #require(outcome.response["pages"]?.arrayValue, "\(outcome.response)").compactMap { $0["id"]?.stringValue.flatMap(UUID.init(uuidString:)).flatMap(repository.page(with:)) }
        #expect(made.map(\.title) == ["Uno", "Dos"])
        #expect(words(made[0]) == ["a", "Uno y medio", "b"] && words(made[1]) == ["c"])
        #expect(made.allSatisfy { $0.parent?.uuid == book.uuid })
        #expect(book.orderedBlocks.map(\.type) == [.paragraph, .pageLink, .pageLink] && book.orderedBlocks.compactMap(\.linkedPageID) == made.map(\.uuid))
        let gone = tools.undo(try #require(outcome.change))
        #expect(gone == Set(made.map(\.uuid)))
        #expect(words(book) == ["intro", "Uno", "a", "Uno y medio", "b", "Dos", "c"] && book.visibleChildren.isEmpty)
    }

    @Test func doesntSplitWhatHasNoParts() {
        let plain = page("Nota", [(.paragraph, "a")]), one = page("Una", [(.heading1, "Una"), (.paragraph, "b")])
        #expect(tools.run("split_page", ["page": id(plain)]).response["error"] != nil)
        #expect(tools.run("split_page", ["page": id(one)]).response["error"] != nil)
        #expect(words(one) == ["Una", "b"])
    }

    // MARK: A word everywhere

    @Test func changesAWordInEveryPageAndTakesItBack() throws {
        let a = page("Cena con Ana", [(.paragraph, "Ana llega mañana. ANA trae vino.")]), b = page("Compra", [(.todo, "Pan para ana"), (.paragraph, "banana")]), c = page("Otra", [(.paragraph, "nada")])
        let outcome = tools.run("replace_everywhere", ["find": "Ana", "replace": "Eva"])
        #expect(outcome.response["replaced"]?.intValue == 4 && outcome.response["in_all"]?.intValue == 2, "\(outcome.response)")
        #expect(a.title == "Cena con Eva" && words(a) == ["Eva llega mañana. Eva trae vino."])
        #expect(words(b) == ["Pan para Eva", "banana"] && words(c) == ["nada"])
        tools.undo(try #require(outcome.change))
        #expect(a.title == "Cena con Ana" && words(a) == ["Ana llega mañana. ANA trae vino."] && words(b) == ["Pan para ana", "banana"])
    }

    @Test func changesItOnlyInsideAFolderAndNeverWhereTheyMayNotWrite() {
        let folder = page("Viaje", []), inside = page("Hotel", [(.paragraph, "Reserva en Roma")], in: folder), outside = page("Ideas", [(.paragraph, "Roma")])
        #expect(tools.run("replace_everywhere", ["find": "Roma", "replace": "París", "inside": id(folder)]).response["in_all"]?.intValue == 1)
        #expect(words(inside) == ["Reserva en París"] && words(outside) == ["Roma"])
        var careful = tools
        careful.canEdit = { $0.uuid != outside.uuid }
        #expect(careful.run("replace_everywhere", ["find": "Roma", "replace": "París"]).response["error"] != nil)
        #expect(tools.run("replace_everywhere", ["find": " ", "replace": "x"]).response["error"] != nil)
    }

    // MARK: Asking first

    @Test func asksOnlyWhenItIsntWhatTheyAskedFor() {
        let a = page("Uno", [(.paragraph, "Ana")]), b = page("Dos", [(.paragraph, "Ana")])
        let join: JSONValue = ["pages": [id(a), id(b)]], change: JSONValue = ["find": "Ana", "replace": "Eva"]
        var one = tools
        one.request = "¿Qué tengo para hoy?"
        #expect(one.permission(for: "merge_pages", join)?.action == .trashPage)
        #expect(one.permission(for: "replace_everywhere", change)?.count == 2)
        one.request = "Junta esas dos páginas"
        #expect(one.permission(for: "merge_pages", join) == nil)
        one.request = "Cambia Ana por Eva en todas partes"
        #expect(one.permission(for: "replace_everywhere", change) == nil)
        // What others see is always asked.
        one.isShared = { $0.uuid == b.uuid }
        #expect(one.permission(for: "replace_everywhere", change) != nil)
    }

    @Test func aJobStaysInItsProject() {
        let project = page("Proyecto", []), inside = page("Dentro", [(.paragraph, "Ana")], in: project), outside = page("Fuera", [(.paragraph, "Ana")])
        var working = tools
        working.project = project.uuid
        #expect(working.run("merge_pages", ["pages": [id(inside), id(outside)]]).response["error"] != nil && !outside.isTrashed)
        #expect(working.run("replace_everywhere", ["find": "Ana", "replace": "Eva"]).response["in_all"]?.intValue == 1)
        #expect(words(outside) == ["Ana"])
    }

    // MARK: Earlier, and in some days

    @Test func bringsAnEarlierVersionBackAndTakesThatBack() throws {
        let note = page("Plan", [(.paragraph, "viejo")]), old = repository.snapshot(of: note)
        repository.setText(note.orderedBlocks[0], "nuevo")
        repository.rename(note, to: "Plan B")
        let outcome = tools.bringBack(old, to: note)
        #expect(note.title == "Plan" && words(note) == ["viejo"] && outcome.response["content"]?.stringValue?.contains("viejo") == true)
        tools.undo(try #require(outcome.change))
        #expect(note.title == "Plan B" && words(note) == ["nuevo"])
    }

    /// What was undone last brings blocks back as new ones: what came before has to find them.
    @Test func severalThingsAreUndoneOneAfterAnother() throws {
        let note = page("Ideas", [(.paragraph, "uno"), (.todo, "dos"), (.paragraph, "tres")]), first = repository.snapshot(of: note)
        let written = try #require(tools.run("write_page", ["page": id(note), "blocks": [["type": "paragraph", "text": "nuevo"]]]).change)
        let back = try #require(tools.bringBack(first, to: note).change)
        #expect(words(note) == ["uno", "dos", "tres"])
        let more = try #require(tools.run("add_blocks", ["page": id(note), "blocks": [["type": "paragraph", "text": "cuatro"]]]).change)
        for change in [more, back, written] { tools.undo(change) }
        #expect(words(note) == ["uno", "dos", "tres"] && note.orderedBlocks[1].type == .todo, "\(words(note))")
    }

    @Test func tellsWhatWasDoneInSomeDays() throws {
        let work = page("Trabajo", [(.todo, "Enviar informe"), (.todo, "Llamar"), (.todo, "Antigua")])
        let blocks = work.orderedBlocks, today = tools.today
        repository.setChecked(blocks[0], true)
        blocks[1].dueDay = today.adding(days: -1)
        repository.setChecked(blocks[2], true)
        blocks[2].updatedAt = .now.addingTimeInterval(-30 * 86_400)
        let week = tools.run("look_back", [:]).response
        #expect(week["done"]?.arrayValue?.count == 1 && week["done"]?.arrayValue?.first?.stringValue?.contains("Enviar informe") == true, "\(week)")
        #expect(week["left_undone"]?.arrayValue?.count == 1 && week["pages_made"]?.arrayValue?.count == 1)
        let before = tools.run("look_back", ["from": .string(today.adding(days: -40).string), "to": .string(today.adding(days: -20).string)]).response
        #expect(before["done"]?.arrayValue?.first?.stringValue?.contains("Antigua") == true && before["pages_made"]?.arrayValue?.isEmpty == true)
    }

    @Test func readsOnlyWhatsAroundSomeWords() {
        let long = page("Larga", (0..<30).map { (.paragraph, $0 == 20 ? "El precio son noventa euros" : "Línea \($0)") })
        let found = tools.run("read_page", ["page": id(long), "find": "precio"]).response
        #expect(found["found"]?.intValue == 1 && found["content"]?.stringValue?.contains("Línea 19") == true && found["content"]?.stringValue?.contains("Línea 2 ") == false)
        #expect(tools.run("read_page", ["page": id(long), "find": "gato"]).response["note"] != nil)
    }
}
