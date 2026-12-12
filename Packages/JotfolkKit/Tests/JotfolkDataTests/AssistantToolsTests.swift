import Foundation
import SwiftData
import JotfolkCore
import Testing
@testable import JotfolkData

@MainActor
struct AssistantToolsTests {
    let container: ModelContainer
    let repository: PageRepository
    let calendar: Calendar
    /// Thursday 2026-12-10, 10:00 UTC.
    let now: Date

    init() throws {
        container = try Persistence.makeContainer(inMemory: true)
        repository = PageRepository(context: container.mainContext)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        self.calendar = calendar
        now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 10))!
    }

    private func tools(open: Page? = nil) -> AssistantTools {
        AssistantTools(repository: repository, openPageID: open?.uuid, now: now, calendar: calendar)
    }

    @Test func searchFindsTitlesAndTextIgnoringAccents() {
        let krebs = repository.createPage(title: "Ciclo de Krebs")
        repository.appendBlock(to: krebs, text: "Ocurre en la matriz mitocondrial")
        let other = repository.createPage(title: "Compras")
        repository.appendBlock(to: other, text: "Leche")

        let result = tools().run("search_notes", ["query": "MITOCONDRIAL"]).response
        let ids = result["results"]?.arrayValue?.compactMap { $0["id"]?.stringValue }
        #expect(ids == [krebs.uuid.uuidString])
        #expect(result["results"]?.arrayValue?.first?["snippet"]?.stringValue == "Ocurre en la matriz mitocondrial")

        let byTitle = tools().run("search_notes", ["query": "ciclo krebs"]).response
        #expect(byTitle["results"]?.arrayValue?.count == 1)
    }

    @Test func readPageShowsTasksWithTheirDates() {
        let page = repository.createPage(title: "Semana")
        let block = repository.appendBlock(to: page, type: .todo, text: "Repasar")
        repository.setDue(block, DueDay(year: 2026, month: 12, day: 11))
        let content = tools().run("read_page", ["page": "semana"]).response["content"]?.stringValue
        #expect(content == "- [ ] Repasar (due 2026-12-11)")
        #expect(tools().run("read_page", ["page": "Nope"]).response["error"] != nil)
    }

    @Test func listTasksIncludesOverdueAndSkipsDone() {
        let page = repository.createPage(title: "Semana")
        for (text, day, checked) in [("Atrasada", 5, false), ("Hoy", 10, false), ("Hecha", 10, true), ("Lejos", 30, false)] {
            let block = repository.appendBlock(to: page, type: .todo, text: text, isChecked: checked)
            repository.setDue(block, DueDay(year: 2026, month: 12, day: day))
        }
        let tasks = tools().run("list_tasks", [:]).response["tasks"]?.arrayValue?.compactMap { $0["text"]?.stringValue }
        #expect(tasks == ["Atrasada", "Hoy"])
    }

    @Test func createTaskGoesToTheOpenPageWithItsReminder() {
        let page = repository.createPage(title: "Bioquímica")
        let outcome = tools(open: page).run("create_task", [
            "text": "Repasar Krebs", "due": "2026-12-17", "reminder": "09:00", "repeat": "weekly",
        ])
        let block = page.orderedBlocks.last
        #expect(block?.plainText == "Repasar Krebs")
        #expect(block?.dueDay == DueDay(year: 2026, month: 12, day: 17))
        #expect(block?.reminderTime == ReminderTime(hour: 9))
        // Weekly keeps the due day's weekday: the 17th is a Thursday.
        #expect(block?.repeatRule == .weekly(weekday: 5))
        #expect(outcome.change?.kind == .addedTask)
        #expect(outcome.change?.createdBlockIDs == [block!.uuid])
    }

    @Test func createTaskWithoutAPageMakesATasksPageThatUndoRemoves() throws {
        let outcome = tools().run("create_task", ["text": "Llamar al dentista"])
        let change = try #require(outcome.change)
        #expect(change.pageTitle == AssistantTools.tasksPageTitle)
        #expect(change.createdPageIDs.count == 1)

        let removed = tools().undo(change)
        #expect(removed == Set(change.createdPageIDs))
        #expect(repository.page(with: change.pageID) == nil)
    }

    @Test func badDatesAreRefusedWithoutWriting() {
        let page = repository.createPage(title: "Notas")
        let outcome = tools(open: page).run("create_task", ["text": "X", "due": "next friday"])
        #expect(outcome.response["error"] != nil)
        #expect(outcome.change == nil)
        #expect(page.orderedBlocks.isEmpty)
    }

    @Test func createdPagesHoldTheirBlocksAndUndoDeletesThem() throws {
        let outcome = tools().run("create_page", [
            "title": "Preguntas de repaso",
            "blocks": [
                ["type": "heading2", "text": "Krebs"],
                ["type": "toggle", "text": "¿Dónde ocurre?", "answer": "En la matriz mitocondrial."],
                ["type": "banner", "text": "Tipo desconocido"],
            ],
        ])
        let change = try #require(outcome.change)
        let page = try #require(repository.page(with: change.pageID))
        #expect(page.orderedBlocks.map(\.type) == [.heading2, .toggle, .paragraph, .paragraph])
        #expect(page.orderedBlocks[1].isCollapsed)
        #expect(page.orderedBlocks[2].indent == 1)

        tools().undo(change)
        #expect(repository.page(with: change.pageID) == nil)
    }

    @Test func undoingAddedBlocksKeepsTheRestOfThePage() {
        let page = repository.createPage(title: "Tema 3")
        repository.appendBlock(to: page, text: "Mis apuntes")
        let outcome = tools(open: page).run("add_blocks", ["blocks": [["type": "bulleted", "text": "Resumen"]]])
        #expect(page.orderedBlocks.map(\.plainText) == ["Mis apuntes", "Resumen"])

        tools().undo(outcome.change!)
        #expect(page.orderedBlocks.map(\.plainText) == ["Mis apuntes"])
        #expect(repository.page(with: page.uuid) != nil)
    }

    @Test func jotWritesAndReadsTables() throws {
        let page = repository.createPage(title: "Horario")
        let markdown = "| Día | Clase |\n|---|---|\n| Lunes | Anatomía |"
        let outcome = tools(open: page).run("add_blocks", ["blocks": [["type": "table", "text": .string(markdown)]]])
        let block = try #require(page.orderedBlocks.first)
        #expect(block.type == .table)
        #expect(block.table.rows == [["Día", "Clase"], ["Lunes", "Anatomía"]])
        #expect(outcome.change?.createdBlockIDs == [block.uuid])

        let content = tools().run("read_page", ["page": "Horario"]).response["content"]?.stringValue
        #expect(content?.contains("| Lunes | Anatomía |") == true)
    }

    @Test func contextNamesTheOpenPage() {
        let parent = repository.createPage(title: "Medicina")
        let page = repository.createPage(title: "Fisiología", parent: parent)
        repository.appendBlock(to: page, type: .heading2, text: "Corazón")
        let context = tools(open: page).context()
        #expect(context.contains("Thursday 2026-12-10 10:00"))
        #expect(context.contains("\(page.uuid.uuidString) | Medicina › Fisiología"))
        #expect(context.hasSuffix("## Corazón"))
    }
}
