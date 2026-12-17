import Foundation
import SwiftData
import JotfolkCore
import Testing
@testable import JotfolkData

@MainActor
struct MarkdownRepairTests {
    let container: ModelContainer
    let repository: PageRepository

    init() throws {
        container = try Persistence.makeContainer(inMemory: true)
        repository = PageRepository(context: container.mainContext)
    }

    @Test func aPageWrittenAsMarkdownBecomesBlocks() {
        let page = repository.createPage(title: "Plexo braquial")
        repository.appendBlock(to: page, text: "## Raíces\n\n- **Raíces (C5–T1)**: uniones medulares.\n- **Troncos**: superior, medio, inferior.")
        repository.appendBlock(to: page, text: "Una nota normal.")
        #expect(repository.hasMarkdown(in: page))

        #expect(repository.convertMarkdown(in: page) == 1)
        let blocks = page.orderedBlocks
        #expect(blocks.map(\.type) == [.heading2, .bulleted, .bulleted, .paragraph])
        #expect(blocks.map(\.plainText) == ["Raíces", "Raíces (C5–T1): uniones medulares.", "Troncos: superior, medio, inferior.", "Una nota normal."])
        #expect(blocks[1].rich.allHave(.bold, in: 0..<14))
        #expect(!repository.hasMarkdown(in: page))
    }

    @Test func jotsBlocksComeOutClean() {
        let page = repository.createPage(title: "Repaso")
        let tools = AssistantTools(repository: repository, openPageID: page.uuid)
        _ = tools.run("add_blocks", ["blocks": [
            ["type": "paragraph", "text": "## Fascículos\n- **Lateral**: musculocutáneo\n- **Medial**: cubital"],
            ["type": "bulleted", "text": "- **Posterior**: radial y axilar"],
        ]])
        let blocks = page.orderedBlocks
        #expect(blocks.map(\.type) == [.heading2, .bulleted, .bulleted, .bulleted])
        #expect(blocks.map(\.plainText) == ["Fascículos", "Lateral: musculocutáneo", "Medial: cubital", "Posterior: radial y axilar"])
        #expect(blocks[3].rich.allHave(.bold, in: 0..<9))
    }
}
