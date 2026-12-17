import Foundation
import SwiftData
import JotfolkCore
import Testing
@testable import JotfolkData

/// What the study-week test showed missing: a real sense of today, honest counts, search that
/// finds what exists (and says when it's empty), and code that goes in its own folder.
@MainActor
struct AssistantJudgmentTests {
    let container: ModelContainer
    let repository: PageRepository
    let calendar: Calendar
    let now: Date

    init() throws {
        container = try Persistence.makeContainer(inMemory: true)
        repository = PageRepository(context: container.mainContext)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        self.calendar = calendar
        now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 21, minute: 30))!
    }

    private func tools(project: Page? = nil) -> AssistantTools {
        AssistantTools(repository: repository, now: now, calendar: calendar, project: project?.uuid)
    }

    // MARK: - Dates

    @Test func aToDoOnAPastDayIsRefused() {
        let page = repository.createPage(title: "Semana")
        let refused = tools().run("create_task", ["text": "Preparar la mochila", "page": .string(page.uuid.uuidString), "due": "2026-12-15"])
        let error = refused.response["error"]?.stringValue ?? ""
        #expect(error.contains("2026-12-15 (Tuesday)"))
        #expect(error.contains("2026-12-16 (Wednesday)"))
        #expect(refused.change == nil)
        #expect(page.orderedBlocks.isEmpty)
        // When the person means it, it goes in.
        let meant = tools().run("create_task", ["text": "Anotar lo de ayer", "page": .string(page.uuid.uuidString), "due": "2026-12-15", "past": true])
        #expect(meant.response["error"] == nil)
        #expect(meant.response["due"]?.stringValue == "2026-12-15")
        #expect(meant.response["due_day"]?.stringValue == "2026-12-15 (Tuesday)")
        // Today is fine.
        let today = tools().run("create_task", ["text": "Examen", "page": .string(page.uuid.uuidString), "due": "2026-12-16"])
        #expect(today.response["error"] == nil)
    }

    @Test func aReminderBehindTheClockIsFlagged() {
        let page = repository.createPage(title: "Semana")
        let passed = tools().run("create_task", ["text": "Repaso", "page": .string(page.uuid.uuidString), "due": "2026-12-16", "reminder": "21:00"])
        #expect(passed.response["warning"]?.stringValue?.contains("21:30") == true)
        let later = tools().run("create_task", ["text": "Dormir", "page": .string(page.uuid.uuidString), "due": "2026-12-16", "reminder": "23:00"])
        #expect(later.response["warning"] == nil)
    }

    @Test func movingAToDoToAPastDayIsRefused() {
        let page = repository.createPage(title: "Semana")
        let block = repository.appendBlock(to: page, type: .todo, text: "Repasar el tema 3")
        repository.setDue(block, DueDay(year: 2026, month: 12, day: 17))
        let outcome = tools().run("update_task", ["task": "Repasar el tema 3", "due": "2026-12-14"])
        #expect(outcome.response["error"]?.stringValue?.contains("already passed") == true)
        #expect(block.dueDay == DueDay(year: 2026, month: 12, day: 17))
    }

    @Test func pastDatesInRowsAreSetWithAWarning() throws {
        let page = repository.createDatabase(parent: nil, names: .english)
        repository.rename(page, to: "Plan de repaso")
        let date = try #require(page.database?.orderedProperties.first { $0.type == .date }?.name)
        let outcome = tools().run("add_rows", [
            "database": .string(page.uuid.uuidString),
            "rows": [
                ["title": "Tema 1", "values": [date: "2026-12-10"]],
                ["title": "Tema 2", "values": [date: "2026-12-17"]],
            ],
        ])
        #expect(outcome.response["rows_now"]?.intValue == 2)
        let warnings = outcome.response["warnings"]?.arrayValue ?? []
        #expect(warnings.count == 1)
        #expect(warnings.first?.stringValue?.contains("Tema 1") == true)
        #expect(page.database?.liveRows.count == 2)
    }

    @Test func aNewDatabaseSaysHowManyRowsItHas() {
        let outcome = tools().run("create_database", ["title": "Plan de repaso", "properties": [["name": "Fecha", "type": "date"]]])
        #expect(outcome.response["rows_now"]?.intValue == 0)
        #expect(outcome.response["note"]?.stringValue?.contains("add_rows") == true)
    }

    // MARK: - Search

    @Test func searchFindsAnEmptyDatabaseRowAndSaysSo() throws {
        let host = repository.createPage(title: "Fisiología")
        let made = repository.insertDatabase(in: host, after: nil, names: .english)
        repository.rename(made.database, to: "Temario")
        let database = try #require(made.database.database)
        let row = repository.addRow(to: database, title: "Tema 3 · Ciclo cardíaco")
        let result = tools().run("search_notes", ["query": "tema 3"])
        let hit = try #require(result.response["results"]?.arrayValue?.first)
        #expect(hit["id"]?.stringValue == row.uuid.uuidString)
        #expect(hit["kind"]?.stringValue == "database row")
        #expect(hit["database"]?.stringValue == "Temario")
        #expect(hit["empty"]?.boolValue == true)
        let read = tools().run("read_page", ["page": .string(row.uuid.uuidString)])
        #expect(read.response["empty"]?.boolValue == true)
        #expect(read.response["database"]?.stringValue == "Temario")
    }

    @Test func aPageWithWordsIsNotEmpty() throws {
        let page = repository.createPage(title: "Tema 1")
        repository.appendBlock(to: page, type: .paragraph, text: "La sístole ventricular")
        let result = tools().run("search_notes", ["query": "sístole"])
        let hit = try #require(result.response["results"]?.arrayValue?.first)
        #expect(hit["empty"] == nil)
        #expect(tools().run("read_page", ["page": .string(page.uuid.uuidString)]).response["empty"] == nil)
    }

    @Test func nothingFoundSaysToTryOtherWords() {
        let result = tools().run("search_notes", ["query": "electroencefalograma"])
        #expect(result.response["results"]?.arrayValue?.isEmpty == true)
        #expect(result.response["note"] != nil)
    }

    // MARK: - Files go in their folder

    @Test func filesDontGoLooseInABiggerJobsPage() throws {
        let job = repository.createPage(title: "Semana de examen")
        _ = repository.createDatabase(parent: job, names: .english)
        let folder = repository.createPage(title: "Temporizador de estudio", parent: job)
        var tools = self.tools(project: job)
        tools.ownPages = [folder.uuid]
        let refused = tools.run("write_file", ["path": "index.html", "content": "<!doctype html>\n<html><body>Hola</body></html>"])
        let error = try #require(refused.response["error"]?.stringValue)
        #expect(error.contains("Temporizador de estudio/index.html"))
        #expect(refused.change == nil)
        // The path inside the folder is the way.
        let written = tools.run("write_file", ["path": "Temporizador de estudio/index.html", "content": "<!doctype html>\n<html><body>Hola</body></html>"])
        #expect(written.response["error"] == nil)
        #expect(repository.page(atPath: "index.html", in: folder) != nil)
        // And so is naming the folder as the project.
        let styles = tools.run("write_file", ["project": .string(folder.uuid.uuidString), "path": "styles.css", "content": "body { margin: 0; }"])
        #expect(styles.response["error"] == nil)
        #expect(repository.page(atPath: "styles.css", in: folder) != nil)
    }

    @Test func aPlainCodeProjectStillTakesFilesAtItsTop() {
        let project = repository.createPage(title: "Calculadora")
        repository.appendBlock(to: project, type: .paragraph, text: "Una calculadora en SwiftUI.")
        let outcome = tools(project: project).run("write_file", [
            "path": "ContentView.swift",
            "content": "import SwiftUI\n\nstruct ContentView: View {\n    var body: some View { Text(\"0\") }\n}",
        ])
        #expect(outcome.response["error"] == nil)
    }

    @Test func anEmptySubpageSaysHowFilesGoInIt() {
        let job = repository.createPage(title: "Semana de examen")
        let outcome = tools().run("create_page", ["title": "Temporizador", "parent": .string(job.uuid.uuidString), "blocks": []])
        #expect(outcome.response["note"]?.stringValue?.contains("Temporizador/index.html") == true)
    }

    // MARK: - The app's record

    @Test func theRecordCountsWhatIsReallyThere() throws {
        let tools = self.tools()
        let database = tools.run("create_database", ["title": "Plan de repaso", "properties": [["name": "Fecha", "type": "date"]]])
        let task = tools.run("create_task", ["text": "Repaso rápido", "due": "2026-12-16", "repeat": "weekdays"])
        let page = tools.run("create_page", ["title": "Resumen", "blocks": [["type": "paragraph", "text": "Sístole y diástole"]]])
        let record = tools.record(of: [database.change, task.change, page.change].compactMap { $0 })
        #expect(record.databases.count == 1)
        #expect(record.databases.first?.rows == 0)
        #expect(record.databases.first?.isNew == true)
        #expect(record.newTasks == 1)
        #expect(record.tasks.first?.repeatRule != nil)
        #expect(record.tasks.first?.due == DueDay(year: 2026, month: 12, day: 16))
        #expect(record.newPages == 1)
        #expect(record.lines.first == "Database “Plan de repaso” (created): 0 rows now.")
        // Rows added later count where the database is, still as one database.
        let rows = tools.run("add_rows", ["database": "Plan de repaso", "rows": [["title": "Tema 1"], ["title": "Tema 2"]]])
        let after = tools.record(of: [database.change, rows.change].compactMap { $0 })
        #expect(after.databases.count == 1)
        #expect(after.databases.first?.rows == 2)
        #expect(after.databases.first?.isNew == true)
    }

    @Test func theRecordShowsWhereAFileWent() throws {
        let job = repository.createPage(title: "Semana de examen")
        let folder = repository.createPage(title: "Temporizador", parent: job)
        let written = tools(project: folder).run("write_file", ["path": "index.html", "content": "<!doctype html>\n<html></html>"])
        let record = tools().record(of: [written.change].compactMap { $0 })
        let file = try #require(record.documents.first)
        #expect(file.isFile)
        #expect(file.place == "Semana de examen › Temporizador")
        #expect(record.newFiles == 1)
        #expect(record.newPages == 0)
    }
}
