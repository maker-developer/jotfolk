import Foundation
import Testing
@testable import JotfolkCore

struct DatabaseConfigTests {
    @Test func filtersMatchByType() {
        var text = ViewFilter(property: DatabaseField.title, op: .contains)
        text.text = "tema"
        #expect(text.matches(CellValue(text: "Leer Tema 3"), type: nil))
        #expect(!text.matches(CellValue(text: "Repasar"), type: nil))
        var option = ViewFilter(property: UUID(), op: .notEquals)
        option.optionID = "a"
        #expect(!option.matches(CellValue(optionIDs: ["a"]), type: .status))
        #expect(option.matches(CellValue(optionIDs: ["b"]), type: .status))
        #expect(ViewFilter(property: UUID(), op: .isEmpty).matches(CellValue(), type: .date))
        #expect(ViewFilter(property: UUID(), op: .checked).matches(CellValue(bool: true), type: .checkbox))
        // Without a value yet, a filter hides nothing.
        #expect(ViewFilter(property: UUID(), op: .greaterThan).matches(CellValue(), type: .number))
    }

    @Test func configsRoundTripAndForgetProperties() {
        let id = UUID()
        var config = ViewConfig()
        config.filters = [ViewFilter(property: id, op: .isEmpty)]
        config.sorts = [ViewSort(property: id)]
        config.groupBy = id
        let decoded = ViewConfig.decode(config.encoded())
        #expect(decoded == config)
        config.forget(id)
        #expect(config.filters.isEmpty && config.sorts.isEmpty && config.groupBy == nil)
        #expect(PropertyConfig.decode(Data()) == PropertyConfig())
    }

    @Test func optionsSortInTheirOrder() {
        let options = [PropertyOption(id: "1", name: "B", color: .red), PropertyOption(id: "2", name: "A", color: .blue)]
        #expect(CellValue.compare(CellValue(optionIDs: ["1"]), CellValue(optionIDs: ["2"]), type: .select, options: options) == .orderedAscending)
    }
}

struct RichTextReplaceTests {
    @Test func replacingMarksOnlyTheNewText() {
        // "Exam @ x": replace the "@" (at 5) with "Tomorrow" marked as a date.
        let rich = RichText().replacing(5..<6, textLength: 8, with: 8, marks: .date)
        let segments = rich.segments(of: "Exam Tomorrow x")
        #expect(segments.map(\.text) == ["Exam ", "Tomorrow", " x"])
        #expect(segments.map(\.marks) == [[], .date, []])
    }
}

struct TextColorTests {
    @Test func colorsLiveBesideTheStyles() {
        let marks = TextMarks.bold.with(.blue, background: false).with(.yellow, background: true)
        #expect(marks.contains(.bold))
        #expect(marks.color == .blue)
        #expect(marks.background == .yellow)
        #expect(marks.styles == .bold)
        #expect(marks.with(nil, background: false).color == nil)
        #expect(marks.with(nil, background: false).background == .yellow)
    }

    @Test func coloringARangeKeepsOtherMarks() {
        let rich = RichText().toggling(.bold, in: 0..<4, textLength: 8)
            .coloring(.red, background: false, in: 2..<6, textLength: 8)
        let pieces = rich.segments(of: "abcdefgh")
        #expect(pieces.map(\.text) == ["ab", "cd", "ef", "gh"])
        #expect(pieces[1].marks.contains(.bold) && pieces[1].marks.color == .red)
        #expect(pieces[2].marks.styles.isEmpty && pieces[2].marks.color == .red)
    }
}

struct DatabaseFormTests {
    @Test func asksWhatAPersonCanAnswer() {
        #expect(DatabaseForm.asks(.text))
        #expect(DatabaseForm.asks(.multiSelect))
        #expect(DatabaseForm.asks(.checkbox))
        #expect(!DatabaseForm.asks(.formula))
        #expect(!DatabaseForm.asks(.relation))
        #expect(!DatabaseForm.asks(.person))
        #expect(!DatabaseForm.asks(.createdTime))
        #expect(DatabaseForm.hiddenByDefault(.status))
    }

    @Test func findsUnansweredRequiredQuestions() {
        let date = UUID(), agree = UUID(), kind = UUID(), sum = UUID()
        let types: [UUID: PropertyType] = [date: .date, agree: .checkbox, kind: .select, sum: .formula]
        let required = [DatabaseField.title, date, agree, kind, sum]
        // Nothing answered: everything a person could answer is missing, never the formula.
        #expect(DatabaseForm.missing(required: required, title: "  ", values: [:], types: types) == [DatabaseField.title, date, agree, kind])
        let answered: [UUID: CellValue] = [date: CellValue(date: .now), agree: CellValue(bool: true), kind: CellValue(optionIDs: ["a"])]
        #expect(DatabaseForm.missing(required: required, title: "Ana", values: answered, types: types).isEmpty)
        // An unticked box doesn't count as agreeing.
        var unticked = answered
        unticked[agree] = CellValue(bool: false)
        #expect(DatabaseForm.missing(required: required, title: "Ana", values: unticked, types: types) == [agree])
    }

    @Test func readsNumbersAsTyped() {
        #expect(DatabaseForm.number("1.5") == 1.5)
        #expect(DatabaseForm.number("1,5") == 1.5)
        #expect(DatabaseForm.number("1 200") == 1200)
        #expect(DatabaseForm.number("") == nil)
        #expect(DatabaseForm.number("doce") == nil)
        #expect(DatabaseForm.number("1,2,3") == nil)
    }

    @Test func checksLinks() {
        #expect(DatabaseForm.isLink("jotfolk.app"))
        #expect(DatabaseForm.isLink("https://example.com/x"))
        #expect(!DatabaseForm.isLink("hola"))
        #expect(!DatabaseForm.isLink("no es un enlace.com"))
    }
}
