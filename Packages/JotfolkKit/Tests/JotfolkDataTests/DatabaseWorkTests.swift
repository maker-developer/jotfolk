import Foundation
import SwiftData
import Testing
import JotfolkCore
@testable import JotfolkData

@MainActor
struct DatabaseWorkTests {
    let container: ModelContainer
    let repository: PageRepository

    init() throws {
        container = try Persistence.makeContainer(inMemory: true)
        repository = PageRepository(context: container.mainContext)
    }

    private func clients() throws -> Database {
        let plan = try #require(TablePlan(rows: [
            ["Cliente", "Estado", "Paga"], ["Ana", "Hecho", "120 €"], ["Luis", "Pendiente", "90 €"], ["Marta", "Hecho", "30 €"],
        ]))
        return try #require(repository.createDatabase(from: plan, title: "Clientes").database)
    }

    @Test func aTableFillsANewDatabase() throws {
        let database = try clients()
        #expect(database.orderedProperties.map(\.name) == ["Estado", "Paga"])
        #expect(database.orderedProperties.map(\.type) == [.status, .number])
        #expect(database.liveRows.map(\.title) == ["Ana", "Luis", "Marta"])
        let status = database.orderedProperties[0]
        #expect(status.settings.options.first { $0.name == "Hecho" }?.group == .done)
        // The board that comes with a database groups by the new status.
        #expect(database.orderedViews.first { $0.type == .board }?.settings.groupBy == status.uuid)
        // More rows go to the same columns, and to the same choices.
        let more = try #require(TablePlan(rows: [["Cliente", "paga", "Estado"], ["Pau", "10", "hecho"], ["Eva", "15", "Pendiente"]]))
        repository.add(more, to: database)
        #expect(database.orderedProperties.count == 2)
        #expect(status.settings.options.count == 2)
        let pau = try #require(database.liveRows.first { $0.title == "Pau" })
        #expect(repository.value(of: database.orderedProperties[1], in: pau).number == 10)
    }

    @Test func rowsGoBackToHowTheyWere() throws {
        let database = try clients()
        let price = database.orderedProperties[1]
        let rows = database.liveRows
        let before = rows.map(repository.state(of:))
        repository.setValue(CellValue(number: 1), for: price, in: rows[0])
        repository.rename(rows[1], to: "Otro")
        repository.deleteRow(rows[2])
        repository.moveRow(rows[0], before: nil)
        let after = rows.map(repository.state(of:))
        repository.restore(before, in: database)
        #expect(database.liveRows.map(repository.state(of:)) == before)
        repository.restore(after, in: database)
        #expect(database.liveRows.map(\.title) == ["Otro", "Ana"])
        #expect(repository.value(of: price, in: rows[0]).number == 1)
    }

    @Test func propertiesChangeKind() throws {
        let database = try clients()
        let price = database.orderedProperties[1], status = database.orderedProperties[0]
        repository.convert(price, to: .text)
        repository.convert(price, to: .number)
        #expect(database.liveRows.map { repository.value(of: price, in: $0).number } == [120, 90, 30])
        repository.convert(status, to: .text)
        #expect(database.liveRows.map { repository.value(of: status, in: $0).text } == ["Hecho", "Pendiente", "Hecho"])
        repository.convert(status, to: .select)
        #expect(status.settings.options.map(\.name) == ["Hecho", "Pendiente"])
        repository.convert(status, to: .status)
        #expect(status.settings.options.allSatisfy { $0.group != nil })
        #expect(repository.value(of: status, in: database.liveRows[0]).optionIDs.count == 1)
    }

    @Test func propertiesAndRowsMove() throws {
        let database = try clients()
        repository.moveProperty(database.orderedProperties[1], before: database.orderedProperties[0])
        #expect(database.orderedProperties.map(\.name) == ["Paga", "Estado"])
        repository.duplicateRow(database.liveRows[0])
        #expect(database.liveRows.map(\.title) == ["Ana", "Ana", "Luis", "Marta"])
    }

    @Test func aDatabaseGoesToASheetAndBack() throws {
        let database = try clients()
        let book = repository.workbook(of: database, titleColumn: "Cliente")
        let plan = try #require(TablePlan(book))
        #expect(plan.titleName == "Cliente")
        #expect(plan.columns.map(\.type) == [.status, .number])
        #expect(plan.rows.count == 3)
        let table = try #require(repository.sheetTable(named: "clientes"))
        #expect(table.columns == ["Name", "Estado", "Paga"])
        #expect(table.rows[0] == [.text("Ana"), .text("Hecho"), .number(120)])
        #expect(repository.sheetTable(named: "Nada") == nil)
    }

    @Test func aDatabaseLeftUntouchedIsBlank() {
        let page = repository.createDatabase(parent: nil)
        #expect(repository.isBlank(page))
        repository.addRow(to: page.database!)
        #expect(!repository.isBlank(page))
        let changed = repository.createDatabase(parent: nil)
        repository.addProperty("Precio", type: .number, to: changed.database!)
        #expect(!repository.isBlank(changed))
        #expect(!repository.isBlank(repository.createDatabase(parent: page)))
    }

    /// Two thousand rows added, sorted, filtered and searched without a wait.
    @Test func manyRowsStayQuick() throws {
        let page = repository.createDatabase(title: "Muchas", parent: nil)
        let database = page.database!
        let price = repository.addProperty("Precio", type: .number, to: database)
        let clock = ContinuousClock()
        let adding = clock.measure {
            repository.addRows((0..<2000).map { ("Fila \($0)", [price.uuid: CellValue(number: Double(($0 * 7919) % 2000))]) }, to: database)
        }
        let view = database.orderedViews[0]
        var config = view.settings
        config.sorts = [ViewSort(property: price.uuid)]
        config.filters = [{ var filter = ViewFilter(property: price.uuid, op: .greaterThan); filter.number = 99; return filter }()]
        view.settings = config
        var rows: [Page] = []
        let sorting = clock.measure { rows = repository.rows(of: database, in: view) }
        #expect(rows.count == 1900)
        #expect(repository.value(of: price, in: rows[0]).number == 100)
        print("2000 rows: added in \(adding), sorted in \(sorting)")
        #expect(sorting < .seconds(2))
    }
}
