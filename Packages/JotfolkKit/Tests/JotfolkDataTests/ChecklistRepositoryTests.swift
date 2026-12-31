import Foundation
import SwiftData
import JotfolkCore
import Testing
@testable import JotfolkData

@MainActor
struct ChecklistRepositoryTests {
    let container: ModelContainer
    let repository: PageRepository
    let page: Page

    init() throws {
        container = try Persistence.makeContainer(inMemory: true)
        repository = PageRepository(context: container.mainContext)
        page = repository.createPage(title: "Compra", icon: "list-todo")
        repository.appendBlock(to: page, type: .todo)
    }

    private var words: [String] { page.orderedBlocks.map(\.plainText) }

    @Test func addingFillsTheEmptyLineThenGoesOn() {
        repository.add(Checklist.lines("Pan\nLeche"), to: page)
        #expect(words == ["Pan", "Leche"])
        repository.add(Checklist.lines("# Fruta\nPeras"), to: page)
        repository.add(Checklist.lines("# Limpieza\nJabón"), to: page)
        repository.add(Checklist.lines("Uvas"), to: page, under: page.orderedBlocks[2])
        #expect(words == ["Pan", "Leche", "Fruta", "Peras", "Uvas", "Limpieza", "Jabón"])
        #expect(page.orderedBlocks[2].type == .heading3)
        #expect(page.plainTextCache.contains("Uvas"))
    }

    @Test func deletedOnesComeBackWhereAndAsTheyWere() throws {
        let made = repository.add(Checklist.lines("A\nB\nC"), to: page)
        repository.setDue(made[1], DueDay(string: "2030-05-01"))
        repository.setPriority(made[1], .high)
        repository.setChecked([made[1]], true, in: page)
        let memory = repository.remember(blocks: [made[1]])
        repository.delete([made[1]], from: page)
        #expect(words == ["A", "C"])
        repository.bringBack(memory, to: page)
        #expect(words == ["A", "B", "C"])
        let back = page.orderedBlocks[1]
        #expect(back.isChecked && back.priority == .high && back.dueDay?.string == "2030-05-01" && back.type == .todo)
    }

    @Test func movingAndSortingReachThePage() throws {
        repository.add(Checklist.lines("Zumo\nArroz\nMiel"), to: page)
        repository.setIndent(page.orderedBlocks[1], 1)
        var items = page.orderedBlocks.map(\.checklistItem)
        let move = try #require(Checklist.move(items, open: Checklist.rows(items).open, from: 0, to: 3))
        repository.move(move, in: page)
        #expect(words == ["Miel", "Zumo", "Arroz"])
        #expect(page.orderedBlocks.map(\.indent) == [0, 0, 1])
        let before = repository.blockKeys(of: page)
        items = page.orderedBlocks.map(\.checklistItem)
        repository.arrange(page, as: Checklist.sorted(items, by: .name).reversed())
        #expect(words != ["Miel", "Zumo", "Arroz"])
        repository.putBack(blockKeys: before, in: page)
        #expect(words == ["Miel", "Zumo", "Arroz"])
    }

    @Test func aNewListLeftEmptyIsBlank() {
        page.title = ""
        #expect(repository.isBlank(page))
        repository.add(Checklist.lines("Pan"), to: page)
        #expect(!repository.isBlank(page))
    }
}
