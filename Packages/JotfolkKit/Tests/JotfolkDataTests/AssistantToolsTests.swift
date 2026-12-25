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
        let ref = BlockRefs.refs(for: [block.uuid])[block.uuid]!
        #expect(content == "[\(ref)] - [ ] Repasar (due 2026-12-11)")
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

    @Test func createTaskGoesToThePageNamedWithItsReminder() {
        let page = repository.createPage(title: "Bioquímica")
        let outcome = tools(open: page).run("create_task", [
            "page": .string(page.uuid.uuidString),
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

    /// Loose to-dos go to their list, never to whatever page is open.
    @Test func aLooseTaskIgnoresTheOpenPage() throws {
        let notes = repository.createPage(title: "Apuntes de Fisiología")
        let outcome = tools(open: notes).run("create_task", ["text": "Comprar pan"])
        #expect(notes.orderedBlocks.isEmpty)
        #expect(outcome.change?.pageTitle == "Tareas")
        let again = tools(open: notes).run("create_task", ["text": "Llamar al banco"])
        #expect(again.change?.pageID == outcome.change?.pageID)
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

    // MARK: - Changes that ask first

    @Test func onlyChangesAndOtherPagesAskForPermission() {
        let open = repository.createPage(title: "Abierta")
        let other = repository.createPage(title: "Otra")
        let task = repository.appendBlock(to: other, type: .todo, text: "Repasar Krebs")
        let jot = tools(open: open)
        let blocks: JSONValue = [["type": "paragraph", "text": "Hola"]]

        #expect(jot.permission(for: "create_page", ["title": "Nueva", "blocks": blocks]) == nil)
        #expect(jot.permission(for: "add_blocks", ["blocks": blocks]) == nil)
        let add = jot.permission(for: "add_blocks", ["page": .string(other.uuid.uuidString), "blocks": blocks])
        #expect(add?.action == .addToPage)
        #expect(add?.target == "Otra")
        #expect(add?.count == 1)

        let update = jot.permission(for: "update_task", ["task": "repasar krebs", "done": true])
        #expect(update?.action == .updateTask)
        #expect(update?.changes == ["done": "true"])
        #expect(update?.place == "Otra")
        // Nothing would change, or the to-do doesn't exist: no question, the call explains.
        #expect(jot.permission(for: "update_task", ["task": "Repasar Krebs", "done": false]) == nil)
        #expect(jot.permission(for: "update_task", ["task": "Nada", "done": true]) == nil)
        #expect(jot.permission(for: "update_task", ["task": "Repasar Krebs", "done": true], alwaysAllowed: ["update_task"]) == nil)

        let trash = jot.permission(for: "trash_page", ["page": .string(other.uuid.uuidString)], alwaysAllowed: ["update_task"])
        #expect(trash?.action == .trashPage)
        #expect(task.isChecked == false)
    }

    @Test func updatesATaskAndUndoPutsItBack() throws {
        let page = repository.createPage(title: "Semana")
        let task = repository.appendBlock(to: page, type: .todo, text: "Repasar Krebs")
        repository.setDue(task, DueDay(year: 2026, month: 12, day: 11))
        repository.setReminder(task, ReminderTime(hour: 9), now: now, calendar: calendar)

        let outcome = tools().run("update_task", ["task": .string(task.uuid.uuidString), "done": true, "text": "Repasar Krebs y Calvin", "reminder": ""])
        #expect(task.isChecked)
        #expect(task.plainText == "Repasar Krebs y Calvin")
        #expect(task.reminderTime == nil)
        #expect(task.dueDay == DueDay(year: 2026, month: 12, day: 11))
        let change = try #require(outcome.change)
        #expect(change.kind == .updatedTask)

        tools().undo(change)
        #expect(!task.isChecked)
        #expect(task.plainText == "Repasar Krebs")
        #expect(task.reminderTime == ReminderTime(hour: 9))
        #expect(task.dueDay == DueDay(year: 2026, month: 12, day: 11))
    }

    @Test func checkingOffARepeatingTaskMovesItOn() {
        let page = repository.createPage(title: "Semana")
        let task = repository.appendBlock(to: page, type: .todo, text: "Tomar vitamina")
        repository.setDue(task, DueDay(year: 2026, month: 12, day: 10))
        repository.setRepeat(task, .daily, today: DueDay(year: 2026, month: 12, day: 10), calendar: calendar)
        _ = tools().run("update_task", ["task": "Tomar vitamina", "done": true])
        #expect(!task.isChecked)
        #expect(task.dueDay == DueDay(year: 2026, month: 12, day: 11))
    }

    @Test func tasksWithTheSameTextNeedAnID() {
        let first = repository.createPage(title: "Uno")
        let second = repository.createPage(title: "Dos")
        repository.appendBlock(to: first, type: .todo, text: "Repasar")
        let other = repository.appendBlock(to: second, type: .todo, text: "Repasar")
        let response = tools().run("update_task", ["task": "Repasar", "done": true]).response
        #expect(response["candidates"]?.arrayValue?.count == 2)
        // The open page settles it.
        _ = tools(open: second).run("update_task", ["task": "Repasar", "done": true])
        #expect(other.isChecked)
    }

    @Test func trashesAPageAndUndoRestoresIt() throws {
        let page = repository.createPage(title: "Borrador")
        let child = repository.createPage(title: "Notas", parent: page)
        let outcome = tools().run("trash_page", ["page": .string(page.uuid.uuidString)])
        #expect(page.isTrashed && child.isTrashed)
        let change = try #require(outcome.change)
        #expect(tools().undo(change).isEmpty)
        #expect(!page.isTrashed && !child.isTrashed)
    }

    @Test func listTasksGivesIDs() {
        let page = repository.createPage(title: "Semana")
        let task = repository.appendBlock(to: page, type: .todo, text: "Repasar")
        repository.setDue(task, DueDay(year: 2026, month: 12, day: 11))
        let tasks = tools().run("list_tasks", [:]).response["tasks"]?.arrayValue
        #expect(tasks?.first?["id"]?.stringValue == task.uuid.uuidString)
    }

    @Test func aShortTotalIsToldToTheModel() throws {
        let made = tools().run("make_spreadsheet", ["title": "Gastos", "rows": [["Luz", "40"], ["Agua", "25"], ["Internet", "30"], ["Total", "=SUM(B1:B2)"]]])
        let warning = try #require(made.response["check_totals"]?.arrayValue?.first?.stringValue)
        #expect(warning.contains("B3") && warning.contains("Internet"))
        let page = try #require(made.response["created_page_id"])
        #expect(tools().run("read_sheet", ["page": page]).response["check_totals"] != nil)
        let fixed = tools().run("write_cells", ["page": page, "cells": [["cell": "B4", "value": "=SUM(B1:B3)"]]])
        #expect(fixed.change != nil && fixed.response["check_totals"] == nil)
    }

    @Test func itsOwnToDosAndTheOnesNamedDontAsk() {
        let page = repository.createPage(title: "Pagos")
        let task = repository.appendBlock(to: page, type: .todo, text: "Cobrar a Luis")
        let change: JSONValue = ["task": .string(task.uuid.uuidString), "text": "Cobrar a Luis: 12"]
        var jot = tools()
        #expect(jot.permission(for: "update_task", change) != nil)
        jot.request = "Actualiza lo que haga falta"
        #expect(jot.permission(for: "update_task", change) != nil)
        jot.request = "Cambia cobrar a Luis, que ahora debe 12"
        #expect(jot.permission(for: "update_task", change) == nil)
        jot.request = ""
        jot.ownTasks = [task.uuid]
        #expect(jot.permission(for: "update_task", change) == nil)
        jot.ownTasks = []
        jot.ownPages = [page.uuid]
        #expect(jot.permission(for: "update_task", change) == nil)
    }

    /// “Bórralas todas”: they go in one call, without asking, and come back in one Undo.
    @Test func whatTheyAskToThrowAwayGoesAtOnce() throws {
        let folder = repository.createPage(title: "Viejo"), inside = repository.createPage(title: "Dentro", parent: folder), loose = repository.createPage(title: ""), kept = repository.createPage(title: "Ideas")
        let args: JSONValue = ["pages": .array([folder, inside, loose].map { .string($0.uuid.uuidString) })]
        var jot = tools()
        // Its own idea is asked once, for all of them.
        let asked = try #require(jot.permission(for: "trash_page", args))
        #expect(asked.list == ["Viejo", ""] && asked.count == 1)
        #expect(jot.permission(for: "trash_page", args, alwaysAllowed: ["trash_page"]) == nil)
        jot.wantsGone = true
        #expect(jot.permission(for: "trash_page", args) == nil)
        // What others see is theirs too.
        jot.isShared = { $0.uuid == loose.uuid }
        #expect(jot.permission(for: "trash_page", args) != nil)
        jot.isShared = { _ in false }
        jot.wantsGone = false
        jot.newPages = [folder.uuid, loose.uuid]
        #expect(jot.permission(for: "trash_page", args) == nil)
        #expect(jot.permission(for: "trash_page", ["page": .string(kept.uuid.uuidString)]) != nil)

        let outcome = jot.run("trash_page", args), change = try #require(outcome.change)
        #expect(folder.isTrashed && inside.isTrashed && loose.isTrashed && !kept.isTrashed)
        #expect(outcome.response["trashed"]?.arrayValue?.count == 2)
        #expect(change.pageID == folder.uuid && change.otherPageIDs == [loose.uuid] && change.detail == "Viejo")
        _ = jot.undo(change)
        #expect(!folder.isTrashed && !inside.isTrashed && !loose.isTrashed)
        #expect(jot.run("trash_page", ["pages": ["nada"]]).change == nil)
    }

    /// Naming the page, or asking for the kind of change, is already the yes.
    @Test func whatTheyAskForIsntAskedAgain() {
        let notes = repository.createPage(title: "Recetas"), folder = repository.createPage(title: "Cocina"), shared = repository.createPage(title: "Equipo")
        let task = repository.appendBlock(to: notes, type: .todo, text: "Comprar sal")
        let id: JSONValue = .string(notes.uuid.uuidString), add: JSONValue = ["page": id, "blocks": [["type": "paragraph", "text": "Flan"]]]
        let move: JSONValue = ["page": id, "parent": .string(folder.uuid.uuidString)], out: JSONValue = ["page": id, "parent": .string(shared.uuid.uuidString)], done: JSONValue = ["task": .string(task.uuid.uuidString), "done": true]
        var jot = tools()
        jot.isShared = { $0.uuid == shared.uuid }
        for (name, args) in [("add_blocks", add), ("move_page", move), ("update_task", done)] { #expect(jot.permission(for: name, args) != nil, "\(name)") }
        jot.request = "Añade un flan a mis recetas"
        #expect(jot.permission(for: "add_blocks", add) == nil)
        jot.request = "Organízame las páginas"
        #expect(jot.permission(for: "move_page", move) == nil)
        #expect(jot.permission(for: "move_page", out) != nil)
        jot.request = "Mueve las recetas a Equipo"
        #expect(jot.permission(for: "move_page", out) == nil)
        jot.request = "Marca todas las tareas como hechas"
        #expect(jot.permission(for: "update_task", done) == nil)
        jot.request = "No cambies ninguna tarea"
        #expect(jot.permission(for: "update_task", done) != nil)
    }

    @Test func putsItsPictureInAPageAndTakesItBack() throws {
        let id = UUID()
        try GeneratedImageStore.save(Data([1, 2, 3]), id: id)
        defer { try? FileManager.default.removeItem(at: GeneratedImageStore.fileURL(id)) }
        let page = repository.createPage(title: "Resumen")
        repository.appendBlock(to: page, text: "Uno")
        repository.appendBlock(to: page, text: "Dos")
        let target: JSONValue = .string(page.uuid.uuidString), image: JSONValue = .string(id.uuidString)
        var jot = tools()
        #expect(jot.permission(for: "place_image", ["image": image, "page": target]) != nil)
        jot.request = "Ponlo en la página Resumen"
        #expect(jot.permission(for: "place_image", ["image": image, "page": target]) == nil)

        let end = jot.run("place_image", ["image": image, "page": target])
        #expect(page.orderedBlocks.map(\.type) == [.paragraph, .paragraph, .image])
        #expect(page.orderedBlocks.last?.asset?.data == Data([1, 2, 3]))
        _ = jot.undo(try #require(end.change))
        #expect(page.orderedBlocks.map(\.plainText) == ["Uno", "Dos"])

        _ = jot.run("place_image", ["image": image, "page": target, "after": "top"])
        #expect(page.orderedBlocks.first?.type == .image)

        let cover = jot.run("place_image", ["image": image, "page": target, "as": "cover"])
        #expect(repository.cover(of: page)?.data == Data([1, 2, 3]))
        // A cover that is already there isn't lost.
        #expect(jot.run("place_image", ["image": image, "page": target, "as": "cover"]).response["error"] != nil)
        _ = jot.undo(try #require(cover.change))
        #expect(page.coverAssetUUID == nil)

        #expect(jot.run("place_image", ["image": .string(UUID().uuidString), "page": target]).response["error"] != nil)
        jot.canEdit = { _ in false }
        #expect(jot.run("place_image", ["image": image, "page": target]).change == nil)
    }

    @Test func declarationsIncludeTheQuestions() {
        let names = AssistantTools.declarations.arrayValue?.compactMap { $0["name"]?.stringValue } ?? []
        #expect(names.contains("ask_choice") && names.contains("ask_form") && names.contains("update_task") && names.contains("trash_page"))
        #expect(names.contains("start_quiz"))
    }

    @Test func savesMissedQuestionsAsReviewCards() throws {
        let topic = repository.createPage(title: "Ciclo cardíaco")
        let questions = [
            StudyQuiz.Question(id: 1, kind: .multipleChoice, prompt: "¿Qué produce R1?", options: ["Cierre mitral y tricúspide", "Cierre aórtico"], answer: "Cierre mitral y tricúspide", explanation: "Al inicio de la sístole.", sourcePageID: topic.uuid),
            StudyQuiz.Question(id: 2, kind: .trueFalse, prompt: "La diástole es la contracción.", answer: "false"),
        ]
        let change = try #require(tools().saveReviewCards(questions, title: "Repaso · Ciclo cardíaco", intro: "Preguntas que fallaste."))
        #expect(change.kind == .createdPage)
        let page = try #require(repository.page(with: change.pageID))
        #expect(page.parent?.uuid == topic.uuid)
        #expect(page.orderedBlocks.map(\.plainText) == [
            "Preguntas que fallaste.",
            "¿Qué produce R1?", "Cierre mitral y tricúspide", "Al inicio de la sístole.",
            "La diástole es la contracción.", "Falso.",
        ])
        #expect(page.orderedBlocks[1].type == .toggle)
        #expect(tools().saveReviewCards([], title: "Nada", intro: "") == nil)
    }
}
