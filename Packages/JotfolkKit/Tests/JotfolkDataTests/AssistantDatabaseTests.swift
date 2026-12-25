import Foundation
import SwiftData
import JotfolkCore
import Testing
@testable import JotfolkData

@MainActor
struct AssistantDatabaseTests {
    let container: ModelContainer
    let repository: PageRepository
    let project: Page
    let session = EditSession()

    init() throws {
        container = try Persistence.makeContainer(inMemory: true)
        repository = PageRepository(context: container.mainContext)
        project = repository.createPage(title: "Congreso")
    }

    private var tools: AssistantTools {
        AssistantTools(repository: repository, openPageID: project.uuid, edits: session)
    }

    private func makeDatabase() -> Page {
        let outcome = tools.run("create_database", [
            "title": "Tareas",
            "in_page": .string(project.uuid.uuidString),
            "properties": [
                ["name": "Estado", "type": "status", "options": ["Pendiente", "En curso", "Hecho"]],
                ["name": "Fecha", "type": "date"],
                ["name": "Prioridad", "type": "select", "options": ["Alta", "Baja"]],
            ],
            "rows": [
                ["title": "Reservar sala", "values": ["Estado": "pendiente", "Fecha": "2027-03-01", "Prioridad": "Alta"]],
                ["title": "Enviar invitaciones", "values": ["Fecha": "2027-03-05/2027-03-08", "Prioridad": "Media"]],
            ],
        ])
        let id = UUID(uuidString: outcome.response["created_database_id"]?.stringValue ?? "")!
        return repository.page(with: id)!
    }

    @Test func createsADatabaseInsideThePage() throws {
        let page = makeDatabase()
        let database = try #require(page.database)
        #expect(page.title == "Tareas")
        #expect(project.orderedBlocks.last?.type == .databaseEmbed)
        #expect(database.orderedProperties.map(\.name) == ["Estado", "Fecha", "Prioridad"])
        #expect(database.orderedProperties[0].settings.options.map(\.name) == ["Pendiente", "En curso", "Hecho"])
        #expect(database.liveRows.map(\.title) == ["Reservar sala", "Enviar invitaciones"])
        // A new select option is added; the range keeps both days.
        let priority = database.orderedProperties[2]
        #expect(priority.settings.options.map(\.name) == ["Alta", "Baja", "Media"])
        let outline = tools.context()
        #expect(outline.contains("Properties: Name (title), Estado (status: Pendiente | En curso | Hecho)"))
        #expect(outline.contains("Fecha: 2027-03-05/2027-03-08"))
    }

    /// Only what was asked for: nothing of its own, and the names' column isn't made twice.
    @Test func hasExactlyTheColumnsAskedFor() throws {
        let made = tools.run("create_database", [
            "title": "Contactos",
            "properties": [["name": "Nombre", "type": "text"], ["name": "Teléfono", "type": "text"], ["name": "Deuda", "type": "number"]],
            "rows": [["title": "Ana Ruiz", "values": ["Nombre": "Ana Ruiz", "Teléfono": "786-555-0103", "Deuda": 200]], ["values": ["Nombre": "Luis Gómez", "Deuda": 300]]],
        ])
        let page = try #require(repository.page(with: UUID(uuidString: made.response["created_database_id"]?.stringValue ?? "")!))
        let database = try #require(page.database)
        #expect(database.orderedProperties.map(\.name) == ["Teléfono", "Deuda"])
        #expect(database.liveRows.map(\.title) == ["Ana Ruiz", "Luis Gómez"])
        #expect(database.orderedViews.map(\.type) == [.table])
        #expect(made.response["warnings"] == nil)
        #expect(made.response["content"]?.stringValue?.contains("Exact, over all 2 rows: Deuda sum 500, average 250") == true)
        // With nothing asked for, it starts as any new one does.
        let plain = tools.run("create_database", ["title": "Vacía"])
        let other = try #require(repository.page(with: UUID(uuidString: plain.response["created_database_id"]?.stringValue ?? "")!)?.database)
        #expect(other.orderedProperties.map(\.type) == [.status, .date])
        #expect(other.orderedViews.count == 2)
    }

    @Test func aTaskHasItsPriority() throws {
        let made = tools.run("create_task", ["text": "Cobrar a Luis", "due": "2030-01-02", "priority": "high"])
        #expect(made.response["priority"]?.stringValue == "high")
        let id = try #require(made.response["id"]?.stringValue)
        #expect(tools.run("create_task", ["text": "Otra", "priority": "azul"]).response["error"] != nil)
        let listed = tools.run("list_tasks", ["from": "2030-01-01", "to": "2030-01-03"]).response["tasks"]?.arrayValue
        #expect(listed?.first?["priority"]?.stringValue == "high")
        let changed = tools.run("update_task", ["task": .string(id), "priority": "none"])
        #expect(changed.response["priority"] == nil && changed.response["error"] == nil)
        // Undone, it has it again.
        tools.undo(try #require(changed.change))
        let after = tools.run("list_tasks", ["from": "2030-01-01", "to": "2030-01-03"]).response["tasks"]?.arrayValue
        #expect(after?.first?["priority"]?.stringValue == "high")
    }

    @Test func addsAndChangesRowsOnOneCard() throws {
        let page = makeDatabase()
        let database = try #require(page.database)
        let added = tools.run("add_rows", ["rows": [["title": "Imprimir programas", "values": ["Estado": "Bloqueado", "Ponente": "Ana"]]]])
        let warnings = added.response["warnings"]?.arrayValue?.compactMap(\.stringValue) ?? []
        #expect(warnings.contains { $0.contains("Bloqueado") })
        #expect(warnings.contains { $0.contains("Ponente") })
        let changed = tools.run("update_rows", ["rows": [["row": "Reservar sala", "values": ["Estado": "hecho", "Fecha": .null]]]])
        #expect(added.change?.id == changed.change?.id)
        #expect(changed.change?.kind == .editedDatabase)
        #expect(changed.change?.database?.addedRows.count == 1)
        #expect(changed.change?.database?.changedRows == 1)
        let row = try #require(database.liveRows.first { $0.title == "Reservar sala" })
        let status = database.orderedProperties[0]
        #expect(repository.value(of: status.uuid, in: row).display(for: .status, options: status.settings.options) == "Hecho")
        #expect(repository.value(of: database.orderedProperties[1].uuid, in: row).date == nil)

        // Undo puts it all back.
        _ = tools.undo(changed.change!)
        #expect(database.liveRows.map(\.title) == ["Reservar sala", "Enviar invitaciones"])
        #expect(repository.value(of: status.uuid, in: row).display(for: .status, options: status.settings.options) == "Pendiente")
        #expect(repository.value(of: database.orderedProperties[1].uuid, in: row).date != nil)
    }

    @Test func unknownRowsChangeNothingAndOtherDatabasesAsk() throws {
        let page = makeDatabase()
        let result = tools.run("update_rows", ["rows": [["row": "Reservar sala", "title": "X"], ["row": "zzzzz"]]]).response
        #expect(result["error"] != nil)
        #expect(page.database?.liveRows.first?.title == "Reservar sala")
        // In the open page: no question. Elsewhere: it asks.
        #expect(tools.permission(for: "add_rows", ["database": "Tareas", "rows": []]) == nil)
        let other = repository.createPage(title: "Otra")
        let elsewhere = AssistantTools(repository: repository, openPageID: other.uuid, edits: session)
        #expect(elsewhere.permission(for: "add_rows", ["database": "Tareas", "rows": []])?.action == .editPage)
    }

    @Test func trashesRowsOnlyWithAYesAndPutsThemBack() throws {
        let page = makeDatabase()
        let database = try #require(page.database)
        // Even in the open page, unless they've asked for it or said yes to all.
        let asked = tools.permission(for: "delete_rows", ["rows": ["Reservar sala"]], alwaysAllowed: ["update_rows"])
        var told = tools
        told.wantsGone = true
        #expect(told.permission(for: "delete_rows", ["rows": ["Reservar sala"]]) == nil && tools.permission(for: "delete_rows", ["rows": ["Reservar sala"]], alwaysAllowed: ["delete_rows"]) == nil)
        #expect(asked?.action == .trashRows)
        #expect(asked?.count == 1)
        #expect(asked?.canAlwaysAllow == false)
        #expect(tools.run("delete_rows", ["rows": ["Reservar sala", "zzzzz"]]).response["error"] != nil)
        #expect(database.liveRows.count == 2)
        let gone = tools.run("delete_rows", ["rows": ["Reservar sala"]])
        #expect(database.liveRows.map(\.title) == ["Enviar invitaciones"])
        _ = tools.undo(try #require(gone.change))
        #expect(Set(database.liveRows.map(\.title)) == ["Reservar sala", "Enviar invitaciones"])
    }

    @Test func renamesAPropertyAndTakesItBack() throws {
        let page = makeDatabase()
        let database = try #require(page.database)
        #expect(tools.run("rename_property", ["name": "Prioridad", "new_name": "Fecha"]).response["error"] != nil)
        let renamed = tools.run("rename_property", ["name": "Prioridad", "new_name": "Urgencia"])
        #expect(database.orderedProperties.contains { $0.name == "Urgencia" })
        _ = tools.undo(try #require(renamed.change))
        #expect(database.orderedProperties.contains { $0.name == "Prioridad" })
    }

    @Test func addsAProperty() throws {
        let page = makeDatabase()
        let outcome = tools.run("add_property", ["database": "Tareas", "name": "Responsable", "type": "text"])
        #expect(page.database?.orderedProperties.last?.name == "Responsable")
        #expect(outcome.change?.database?.addedProperties.count == 1)
        #expect(tools.run("add_property", ["database": "Tareas", "name": "responsable", "type": "text"]).response["error"] != nil)
    }

    /// Jot assigns only people the property already knows, never names it makes up.
    @Test func assignsOnlyKnownPeople() throws {
        let page = makeDatabase()
        let database = try #require(page.database)
        _ = tools.run("add_property", ["name": "Responsable", "type": "person", "options": ["Inventada"]])
        let owner = try #require(database.orderedProperties.first { $0.name == "Responsable" })
        #expect(owner.type == .person)
        #expect(owner.settings.options.isEmpty)
        repository.addPeople([("ID-ANA", "Ana"), ("id-luis", "Luis")], to: owner)
        _ = tools.run("update_rows", ["rows": [
            ["row": "Reservar sala", "values": ["Responsable": ["ana", "Pedro"]]],
            ["row": "Enviar invitaciones", "values": ["Responsable": "Pedro"]],
        ]])
        let first = try #require(database.liveRows.first { $0.title == "Reservar sala" })
        let second = try #require(database.liveRows.first { $0.title == "Enviar invitaciones" })
        #expect(repository.value(of: owner.uuid, in: first).optionIDs == ["id-ana"])
        #expect(repository.value(of: owner.uuid, in: second).optionIDs.isEmpty)
        #expect(owner.settings.options.map(\.name) == ["Ana", "Luis"])
        #expect(tools.context().contains("Responsable (person: Ana | Luis)"))
    }
}
