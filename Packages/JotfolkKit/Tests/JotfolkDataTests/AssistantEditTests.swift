import Foundation
import SwiftData
import JotfolkCore
import Testing
@testable import JotfolkData

@MainActor
struct AssistantEditTests {
    let container: ModelContainer
    let repository: PageRepository
    let page: Page
    let session = EditSession()

    init() throws {
        container = try Persistence.makeContainer(inMemory: true)
        repository = PageRepository(context: container.mainContext)
        page = repository.createPage(title: "Fisiología")
        repository.appendBlock(to: page, type: .heading2, text: "Corazón")
        repository.appendBlock(to: page, text: "El corazón tiene cuatro cámaras y late 70 veces por minuto.")
        repository.appendBlock(to: page, type: .bulleted, text: "Aurículas")
        repository.appendBlock(to: page, type: .bulleted, text: "Ventrículos")
        repository.appendBlock(to: page, text: "Nota vieja que sobra.")
    }

    private var tools: AssistantTools {
        AssistantTools(repository: repository, openPageID: page.uuid, edits: session)
    }

    private func ref(_ text: String) -> String {
        let block = page.orderedBlocks.first { $0.plainText == text }!
        return BlockRefs.refs(for: page.orderedBlocks.map(\.uuid))[block.uuid]!
    }

    private var texts: [String] { page.orderedBlocks.map(\.plainText) }

    @Test func theOpenPageShowsBlockIDs() {
        let context = tools.context()
        #expect(context.contains("[\(ref("Corazón"))] ## Corazón"))
        let read = tools.run("read_page", ["page": .string(page.uuid.uuidString)]).response
        #expect(read["content"]?.stringValue?.contains("[\(ref("Aurículas"))] - Aurículas") == true)
    }

    @Test func editsOneBlockAndTellsWhatChanged() {
        let outcome = tools.run("edit_block", ["block": .string(ref("El corazón tiene cuatro cámaras y late 70 veces por minuto.")), "text": "El corazón tiene **cuatro** cámaras."])
        #expect(texts[1] == "El corazón tiene cuatro cámaras.")
        #expect(!page.orderedBlocks[1].rich.isEmpty)
        #expect(outcome.response["result"]?.stringValue?.hasPrefix("~ [") == true)
        #expect(outcome.change?.kind == .editedPage)
        #expect(outcome.change?.edit?.count(.changed) == 1)
    }

    @Test func changesTypeAndSplitsLines() {
        _ = tools.run("edit_block", ["block": .string(ref("Ventrículos")), "type": "todo"])
        #expect(page.orderedBlocks[3].type == .todo)
        _ = tools.run("edit_block", ["block": .string(ref("Aurículas")), "text": "Aurículas\n- Derecha\n- Izquierda"])
        #expect(texts[2...4] == ["Aurículas", "Derecha", "Izquierda"])
    }

    @Test func deletesInsertsMovesAndReplaces() {
        _ = tools.run("delete_blocks", ["blocks": [.string(ref("Nota vieja que sobra."))]])
        #expect(!texts.contains("Nota vieja que sobra."))
        _ = tools.run("insert_blocks", ["after": .string(ref("Corazón")), "blocks": [["type": "paragraph", "text": "Órgano muscular."]]])
        #expect(texts[1] == "Órgano muscular.")
        _ = tools.run("insert_blocks", ["after": "top", "blocks": [["type": "callout", "text": "Repasar el lunes"]]])
        #expect(texts[0] == "Repasar el lunes")
        _ = tools.run("move_blocks", ["blocks": [.string(ref("Ventrículos"))], "after": .string(ref("Corazón"))])
        #expect(texts[2] == "Ventrículos")
        let replaced = tools.run("replace_text", ["find": "corazon", "replace": "miocardio"]).response
        #expect(replaced["replaced"]?.intValue == 2)
        #expect(texts.contains("Miocardio") || texts.contains("miocardio"))
    }

    @Test func unknownBlocksChangeNothing() {
        let before = texts
        let result = tools.run("delete_blocks", ["blocks": [.string(ref("Aurículas")), "zzzzz"]]).response
        #expect(result["error"] != nil)
        #expect(texts == before)
        #expect(tools.run("replace_text", ["find": "pulmón", "replace": "x"]).response["error"] != nil)
    }

    @Test func oneCardPerPageAndUndoPutsItBack() {
        let before = texts
        let first = tools.run("delete_blocks", ["blocks": [.string(ref("Nota vieja que sobra."))]]).change
        let second = tools.run("edit_block", ["block": .string(ref("Aurículas")), "text": "Atrios"]).change
        let third = tools.run("move_blocks", ["blocks": [.string(ref("Ventrículos"))], "after": "top"]).change
        #expect(first?.id == second?.id && second?.id == third?.id)
        let edit = third?.edit
        #expect(edit?.count(.removed) == 1)
        #expect(edit?.count(.changed) == 1)
        // Something the person writes meanwhile stays.
        repository.appendBlock(to: page, text: "Mío")
        tools.undo(third!)
        #expect(texts == before + ["Mío"])
        // After Undo, the next edit is a new card.
        let next = tools.run("edit_block", ["block": .string(ref("Mío")), "text": "Mío, editado"]).change
        #expect(next?.id != third?.id)
    }

    @Test func otherPagesAskFirst() {
        let other = repository.createPage(title: "Otra")
        repository.appendBlock(to: other, text: "Hola")
        let ask = tools.permission(for: "delete_blocks", ["page": .string(other.uuid.uuidString), "blocks": ["x"]])
        #expect(ask?.action == .editPage)
        #expect(tools.permission(for: "delete_blocks", ["blocks": ["x"]]) == nil)
    }
}
