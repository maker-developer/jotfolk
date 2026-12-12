import Foundation
import SwiftData
import Testing
import JotfolkCore
@testable import JotfolkData

@MainActor
struct TemplateTests {
    @Test func templatesKeepTheShapeOfAPage() throws {
        let container = try Persistence.makeContainer(inMemory: true)
        let repository = PageRepository(context: container.mainContext)
        let source = repository.createPage(title: "Biología · Tema 1", icon: "notebook-pen")
        let heading = repository.appendBlock(to: source, type: .heading2, text: "Resumen")
        let todo = repository.insertBlock(in: source, after: heading, type: .todo, text: "Repasar")
        repository.setChecked(todo, true)
        repository.insertTable(in: source, after: todo, content: TableContent(rows: [["Tema", "Estado"], ["1", ""]]))
        repository.insertBlock(in: source, after: nil, type: .canvas)

        let template = PageTemplate(from: source, name: "Apuntes")
        #expect(template.blocks.map(\.type) == [.heading2, .todo, .table])
        #expect(template.blocks[1].isChecked == false)
        let decoded = try JSONDecoder().decode(PageTemplate.self, from: JSONEncoder().encode(template))
        #expect(decoded == template)

        let page = repository.createPage()
        repository.appendBlock(to: page)
        repository.apply(PageTemplate(name: "Reunión", icon: "meeting", title: "Reunión {date}", blocks: template.blocks), to: page, date: "12 dic")
        #expect(page.title == "Reunión 12 dic")
        #expect(page.icon == "meeting")
        #expect(page.orderedBlocks.map(\.type) == [.heading2, .todo, .table])
        #expect(page.orderedBlocks[2].table.rows[0] == ["Tema", "Estado"])

        // A page with its own title and content keeps them; the template goes after.
        repository.apply(PageTemplate(name: "X", title: "Otro", blocks: [TemplateBlock(.paragraph, "Fin")]), to: page, date: "")
        #expect(page.title == "Reunión 12 dic")
        #expect(page.orderedBlocks.last?.plainText == "Fin")
    }
}
