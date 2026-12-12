import Foundation
import SwiftData
import JotfolkCore
import Testing
@testable import JotfolkData

@MainActor
struct BlockRepositoryTests {
    let container: ModelContainer
    let repository: PageRepository
    let page: Page

    init() throws {
        container = try Persistence.makeContainer(inMemory: true)
        repository = PageRepository(context: container.mainContext)
        page = repository.createPage(title: "Notes")
    }

    @Test func insertsBlocksWhereAsked() {
        let a = repository.insertBlock(in: page, after: nil, text: "A")
        let c = repository.insertBlock(in: page, after: a, text: "C")
        repository.insertBlock(in: page, after: a, text: "B")
        repository.insertBlock(in: page, after: nil, text: "Top")
        repository.insertBlock(in: page, after: c, text: "End")
        #expect(page.orderedBlocks.map(\.plainText) == ["Top", "A", "B", "C", "End"])
    }

    @Test func editingKeepsTheSearchTextCurrent() {
        let block = repository.insertBlock(in: page, after: nil, text: "Mitochondria")
        repository.setText(block, "Mitochondria make ATP")
        #expect(page.plainTextCache == "Mitochondria make ATP")
        repository.deleteBlock(block)
        #expect(page.plainTextCache.isEmpty)
        #expect(page.orderedBlocks.isEmpty)
    }

    @Test func changingTypeClearsStateThatNoLongerApplies() {
        let block = repository.insertBlock(in: page, after: nil, type: .todo, text: "Read")
        repository.setChecked(block, true)
        repository.setType(block, .paragraph)
        #expect(block.isChecked == false)
    }

    @Test func movesBlocksUpAndDown() {
        let a = repository.insertBlock(in: page, after: nil, text: "A")
        let b = repository.insertBlock(in: page, after: a, text: "B")
        let c = repository.insertBlock(in: page, after: b, text: "C")
        repository.moveBlock(c, by: -1)
        #expect(page.orderedBlocks.map(\.plainText) == ["A", "C", "B"])
        repository.moveBlock(a, by: 1)
        #expect(page.orderedBlocks.map(\.plainText) == ["C", "A", "B"])
        repository.moveBlock(c, by: -1)
        #expect(page.orderedBlocks.map(\.plainText) == ["C", "A", "B"])
    }

    @Test func clampsIndentation() {
        let block = repository.insertBlock(in: page, after: nil, indent: 3)
        #expect(block.indent == 3)
        repository.setIndent(block, -1)
        #expect(block.indent == 0)
        repository.setIndent(block, 99)
        #expect(block.indent == 6)
    }

    @Test func keepsFormattingAlignedWithTheText() {
        let block = repository.insertBlock(in: page, after: nil, text: "Hello world")
        repository.setText(block, "Hello world", rich: RichText.empty.toggling(.bold, in: 6..<11, textLength: 11))
        #expect(block.rich.runs == [.init(location: 6, length: 5, marks: .bold)])
        repository.setText(block, "Hello wo")
        #expect(block.rich.runs == [.init(location: 6, length: 2, marks: .bold)])
    }

    @Test func reordersBlocksLikeAList() {
        let a = repository.insertBlock(in: page, after: nil, text: "A")
        let b = repository.insertBlock(in: page, after: a, text: "B")
        repository.insertBlock(in: page, after: b, text: "C")
        repository.reorderBlocks(in: page, fromOffsets: IndexSet(integer: 0), toOffset: 3)
        #expect(page.orderedBlocks.map(\.plainText) == ["B", "C", "A"])
        repository.reorderBlocks(in: page, fromOffsets: IndexSet(integer: 2), toOffset: 1)
        #expect(page.orderedBlocks.map(\.plainText) == ["B", "A", "C"])
    }

    @Test func linksToOtherPages() {
        let target = repository.createPage(title: "Tema 4")
        let first = repository.insertBlock(in: page, after: nil)
        repository.makePageLink(first, to: target)
        let second = repository.insertPageLink(in: page, after: first, to: target)
        #expect(first.type == .pageLink && first.linkedPageID == target.uuid)
        #expect(second.linkedPageID == target.uuid)
    }

    @Test func dueDatesLiveBesideOtherPayloadKeys() {
        let target = repository.createPage(title: "Exam")
        let block = repository.insertBlock(in: page, after: nil, type: .todo, text: "Revise")
        let day = DueDay(year: 2026, month: 12, day: 15)
        repository.setDue(block, day)
        #expect(block.dueDay == day)

        // Setting one payload key keeps the other.
        block.linkedPageID = target.uuid
        #expect(block.dueDay == day)
        repository.setDue(block, nil)
        #expect(block.dueDay == nil)
        #expect(block.linkedPageID == target.uuid)
    }
}
