import Foundation
import Testing
@testable import JotfolkCore

@Suite("Values Jot writes into databases")
struct JotDatabaseTests {
    @Test func readsValuesForEachType() {
        #expect(JotCell.input("Repasar", for: .text) == .text("Repasar"))
        #expect(JotCell.input(.number(3), for: .number) == .number(3))
        #expect(JotCell.input("7,5", for: .number) == .number(7.5))
        #expect(JotCell.input("abc", for: .number) == nil)
        #expect(JotCell.input(true, for: .checkbox) == .bool(true))
        #expect(JotCell.input("sí", for: .checkbox) == .bool(true))
        #expect(JotCell.input("2027-02-03", for: .date) == .date(DueDay(year: 2027, month: 2, day: 3), end: nil))
        #expect(JotCell.input("2027-02-03/2027-02-07", for: .date)
            == .date(DueDay(year: 2027, month: 2, day: 3), end: DueDay(year: 2027, month: 2, day: 7)))
        #expect(JotCell.input(["start": "2027-02-07", "end": "2027-02-03"], for: .date)
            == .date(DueDay(year: 2027, month: 2, day: 7), end: DueDay(year: 2027, month: 2, day: 7)))
        #expect(JotCell.input("el lunes", for: .date) == nil)
        #expect(JotCell.input("Alta", for: .select) == .options(["Alta"]))
        #expect(JotCell.input(["Bio", "Quím"], for: .multiSelect) == .options(["Bio", "Quím"]))
        #expect(JotCell.input("Bio, Quím", for: .multiSelect) == .options(["Bio", "Quím"]))
        #expect(JotCell.input(.null, for: .text) == .clear)
        #expect(JotCell.input("", for: .date) == .clear)
        #expect(JotCell.input("x", for: .formula) == nil)
    }

    @Test func statusWordsFindTheirGroup() {
        let options = PropertyConfig.defaultStatus(notStarted: "Sin empezar", inProgress: "En curso", done: "Hecho").options
        #expect(JotCell.option(named: "hecho", in: options, isStatus: true)?.name == "Hecho")
        #expect(JotCell.option(named: "Completado", in: options, isStatus: true)?.name == "Hecho")
        #expect(JotCell.option(named: "pendiente", in: options, isStatus: true)?.name == "Sin empezar")
        #expect(JotCell.option(named: "in progress", in: options, isStatus: true)?.name == "En curso")
        #expect(JotCell.option(named: "Bloqueado", in: options, isStatus: true) == nil)
        #expect(JotCell.option(named: "hecho", in: options, isStatus: false)?.name == "Hecho")
        #expect(JotCell.option(named: "listo", in: options, isStatus: false) == nil)
    }

    @Test func propertyTypesByName() {
        #expect(JotCell.propertyType("multi_select") == .multiSelect)
        #expect(JotCell.propertyType("Status") == .status)
        #expect(JotCell.propertyType("formula") == nil)
    }

    @Test func editCountsOnlyRowsThatWereThere() {
        var edit = DatabaseEdit()
        #expect(edit.isEmpty)
        let added = UUID()
        edit.addedRows = [added]
        edit.previous = [RowSnapshot(rowID: added, title: "", cells: [:]), RowSnapshot(rowID: UUID(), title: "Vieja", cells: [:])]
        #expect(edit.changedRows == 1)
        #expect(!edit.isEmpty)
    }
}
