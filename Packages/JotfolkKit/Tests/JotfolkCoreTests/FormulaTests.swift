import Foundation
import Testing
@testable import JotfolkCore

struct FormulaTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }
    private let english = Locale(identifier: "en_US")
    /// Monday 15 June 2026, 10:00 UTC.
    private let now = Date(timeIntervalSince1970: 1_781_517_600)

    private func run(_ source: String, _ values: [String: FormulaValue] = [:]) -> FormulaValue {
        let context = FormulaContext(now: now, calendar: calendar, locale: english) { values[$0] }
        return Formula.evaluate(source, in: context)
    }

    private func day(_ text: String) -> Date {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.date(from: text)!
    }

    @Test func doesArithmeticInOrder() {
        #expect(run("1 + 2 * 3") == .number(7))
        #expect(run("(1 + 2) * 3") == .number(9))
        #expect(run("2 ^ 3 ^ 2") == .number(512))
        #expect(run("-2 + 10 % 4") == .number(0))
        #expect(run("7 / 2") == .number(3.5))
        #expect(run("1 / 0") == .error(.divisionByZero))
    }

    @Test func readsPropertiesAndDecides() {
        let grade: [String: FormulaValue] = ["Nota": .number(6.5), "Nombre": .text("Fisiología")]
        #expect(run("if(prop(\"Nota\") >= 5, \"Aprobado\", \"Suspenso\")", grade) == .text("Aprobado"))
        #expect(run("prop(“Nota”) < 5 ? \"Suspenso\" : \"Aprobado\"", grade) == .text("Aprobado"))
        #expect(run("prop(\"Nombre\") + \": \" + prop(\"Nota\")", grade) == .text("Fisiología: 6.5"))
        #expect(run("prop(\"Falta\")", grade) == .error(.unknownProperty("Falta")))
        #expect(run("ifs(prop(\"Nota\") >= 9, \"SB\", prop(\"Nota\") >= 7, \"NT\", prop(\"Nota\") >= 5, \"AP\", \"SS\")", grade) == .text("AP"))
        #expect(run("prop(\"Nota\") >= 5 and not empty(prop(\"Nombre\"))", grade) == .bool(true))
        #expect(run("prop(\"Nota\") = 6.5", grade) == .bool(true))
    }

    @Test func treatsBlanksGently() {
        let values: [String: FormulaValue] = ["A": .empty, "B": .number(3)]
        #expect(run("prop(\"A\") + prop(\"B\")", values) == .number(3))
        #expect(run("empty(prop(\"A\"))", values) == .bool(true))
        #expect(run("if(prop(\"A\"), 1, 2)", values) == .number(2))
    }

    @Test func worksWithText() {
        #expect(run("upper(\"abc\")") == .text("ABC"))
        #expect(run("length(\"corazón\")") == .number(7))
        #expect(run("contains(\"Cardiología\", \"cardio\")") == .bool(true))
        #expect(run("replaceAll(\"a-b-c\", \"-\", \"/\")") == .text("a/b/c"))
        #expect(run("slice(\"Semana 12\", 7)") == .text("12"))
        #expect(run("round(2.456, 2)") == .number(2.46))
        #expect(run("toNumber(\"4,5\")") == .number(4.5))
        #expect(run("max(3, 9, 4)") == .number(9))
        #expect(run("average(2, 4; 6)") == .number(4))
    }

    @Test func worksWithDates() {
        let exam: [String: FormulaValue] = ["Examen": .date(day("2026-06-20 00:00"))]
        #expect(run("dateBetween(prop(\"Examen\"), today(), \"days\")", exam) == .number(5))
        #expect(run("dateBetween(prop(\"Examen\"), now(), \"días\")", exam) == .number(5))
        #expect(run("dateAdd(prop(\"Examen\"), 1, \"weeks\")", exam) == .date(day("2026-06-27 00:00")))
        #expect(run("day(prop(\"Examen\"))", exam) == .number(20))
        #expect(run("weekday(today())") == .number(1))
        #expect(run("formatDate(prop(\"Examen\"), \"yyyy/MM/dd\")", exam) == .text("2026/06/20"))
        #expect(run("dateAdd(today(), 1, \"fortnights\")") == .error(.unknownUnit("fortnights")))
        #expect(run("prop(\"Examen\") > today()", exam) == .bool(true))
    }

    @Test func reportsMistakes() {
        #expect(Formula.parse("") == .failure(.empty))
        #expect(Formula.parse("1 +") == .failure(.unexpectedEnd))
        #expect(Formula.parse("(1 + 2") == .failure(.unexpectedEnd))
        #expect(Formula.parse("\"abc") == .failure(.unclosedText))
        #expect(Formula.parse("1 2") == .failure(.unexpected("2")))
        #expect(run("nope(1)") == .error(.unknownFunction("nope")))
        #expect(run("round()") == .error(.wrongArguments("round")))
    }

    @Test func knowsWhatItReadsAndFollowsRenames() throws {
        let node = try Formula.parse("prop(\"A\") + max(prop(\"B\"), 2)").get()
        #expect(node.properties == ["A", "B"])
        #expect(Formula.renaming("prop(\"Nota\") * 2 + prop(“Nota”)", property: "Nota", to: "Grade") == "prop(\"Grade\") * 2 + prop(“Grade”)")
    }

    @Test func displaysResults() {
        #expect(FormulaValue.number(2.5).display(locale: english) == "2.5")
        #expect(FormulaValue.number(1234).display(locale: english) == "1,234")
        #expect(FormulaValue.list([.text("a"), .empty, .number(2)]).display(locale: english) == "a, 2")
        #expect(FormulaValue.bool(true).display() == "✓")
    }
}

struct RollupTests {
    @Test func summarisesRelatedRows() {
        let numbers = [CellValue(number: 4), CellValue(number: 8), CellValue()]
        #expect(Rollup.compute(.count, values: numbers, type: .number) == .number(3))
        #expect(Rollup.compute(.countValues, values: numbers, type: .number) == .number(2))
        #expect(Rollup.compute(.sum, values: numbers, type: .number) == .number(12))
        #expect(Rollup.compute(.average, values: numbers, type: .number) == .number(6))
        #expect(Rollup.compute(.range, values: numbers, type: .number) == .number(4))
        #expect(Rollup.compute(.percentEmpty, values: numbers, type: .number) == .number(33))

        let checks = [CellValue(bool: true), CellValue(bool: false), CellValue(bool: true), CellValue(bool: true)]
        #expect(Rollup.compute(.percentChecked, values: checks, type: .checkbox) == .number(75))

        let done = PropertyOption(id: "d", name: "Hecho", color: .green, group: .done)
        let todo = PropertyOption(id: "t", name: "Pendiente", color: .gray, group: .toDo)
        let statuses = [CellValue(optionIDs: ["d"]), CellValue(optionIDs: ["t"])]
        #expect(Rollup.compute(.percentDone, values: statuses, type: .status, options: [done, todo]) == .number(50))
        #expect(Rollup.compute(.showOriginal, values: statuses, type: .status, options: [done, todo]) == .list([.text("Hecho"), .text("Pendiente")]))
        #expect(Rollup.compute(.percentDone, values: [], type: .status, options: [done]) == .empty)
    }

    @Test func computedValuesFilterAndSort() {
        let pass = CellValue.computed(.number(7), locale: Locale(identifier: "en_US"))
        let fail = CellValue.computed(.number(3), locale: Locale(identifier: "en_US"))
        var filter = ViewFilter(property: UUID(), op: .greaterThan)
        filter.number = 5
        #expect(filter.matches(pass, type: .formula))
        #expect(!filter.matches(fail, type: .formula))
        #expect(CellValue.compare(fail, pass, type: .formula) == .orderedAscending)
        let text = CellValue.computed(.text("Aprobado"))
        var contains = ViewFilter(property: UUID(), op: .contains)
        contains.text = "aprob"
        #expect(contains.matches(text, type: .formula))
        #expect(CellValue.computed(.bool(true)).bool)
        #expect(CellValue.computed(.empty).isEmpty(for: .formula))
    }
}
