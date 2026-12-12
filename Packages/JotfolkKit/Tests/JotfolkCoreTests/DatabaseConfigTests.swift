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
