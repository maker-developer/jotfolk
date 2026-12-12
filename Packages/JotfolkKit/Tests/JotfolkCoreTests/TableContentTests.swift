import Foundation
import Testing
@testable import JotfolkCore

struct TableContentTests {
    @Test func newTableIsThreeByThreeWithAHeader() {
        let table = TableContent.empty()
        #expect(table.rowCount == 3)
        #expect(table.columnCount == 3)
        #expect(table.hasHeaderRow)
        #expect(!table.hasHeaderColumn)
        #expect(table.isEmpty)
    }

    @Test func padsShortRowsSoEveryRowHasTheSameCells() {
        let table = TableContent(rows: [["a", "b", "c"], ["d"], []])
        #expect(table.rows == [["a", "b", "c"], ["d", "", ""], ["", "", ""]])
        #expect(TableContent(rows: []).rows == [[""]])
    }

    @Test func insertsAndRemovesRowsAndColumns() {
        var table = TableContent(rows: [["a", "b"], ["c", "d"]])
        table.insertRow(at: 1)
        #expect(table.rows == [["a", "b"], ["", ""], ["c", "d"]])
        table.insertColumn(at: 2)
        #expect(table.rows == [["a", "b", ""], ["", "", ""], ["c", "d", ""]])
        table.removeRow(at: 1)
        table.removeColumn(at: 0)
        #expect(table.rows == [["b", ""], ["d", ""]])
    }

    @Test func keepsTheLastRowAndColumn() {
        var table = TableContent(rows: [["only"]])
        table.removeRow(at: 0)
        table.removeColumn(at: 0)
        #expect(table.rows == [["only"]])
    }

    @Test func respectsTheLimits() {
        var table = TableContent(rows: [Array(repeating: "x", count: 30)])
        #expect(table.columnCount == TableContent.maxColumns)
        table.insertColumn(at: 0)
        #expect(table.columnCount == TableContent.maxColumns)
    }

    @Test func movesRowsAndColumns() {
        var table = TableContent(rows: [["a", "b"], ["c", "d"], ["e", "f"]])
        table.moveRow(from: 2, to: 0)
        #expect(table.rows == [["e", "f"], ["a", "b"], ["c", "d"]])
        table.moveColumn(from: 0, to: 1)
        #expect(table.rows == [["f", "e"], ["b", "a"], ["d", "c"]])
    }

    @Test func editsCellsAndIgnoresOutOfRange() {
        var table = TableContent.empty(rows: 2, columns: 2)
        table[1, 1] = "x"
        table[5, 5] = "ignored"
        #expect(table[1, 1] == "x")
        #expect(table[5, 5] == "")
        #expect(!table.isEmpty)
    }

    @Test func writesPlainTextAndMarkdown() {
        let table = TableContent(rows: [["Day", "Class"], ["Mon", "Anatomy"], ["Tue", ""]])
        #expect(table.plainText == "Day · Class\nMon · Anatomy\nTue")
        #expect(table.markdown == "| Day | Class |\n| --- | --- |\n| Mon | Anatomy |\n| Tue |  |")
    }

    @Test func readsMarkdownTables() throws {
        let table = try #require(TableContent(markdown: """
        | Day | Class |
        |:----|------:|
        | Mon | Anatomy |
        | Tue | A \\| B |
        """))
        #expect(table.hasHeaderRow)
        #expect(table.rows == [["Day", "Class"], ["Mon", "Anatomy"], ["Tue", "A | B"]])
        let plain = try #require(TableContent(markdown: "| a | b |\n| c | d |"))
        #expect(!plain.hasHeaderRow)
        #expect(TableContent(markdown: "Just a line") == nil)
        #expect(TableContent(markdown: "") == nil)
    }

    @Test func markdownRoundTrips() throws {
        let table = TableContent(rows: [["a", "b|c"], ["d", "e"]])
        #expect(try #require(TableContent(markdown: table.markdown)) == table)
    }
}
