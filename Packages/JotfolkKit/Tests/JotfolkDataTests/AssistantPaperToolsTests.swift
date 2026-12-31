import Foundation
import SwiftData
import Testing
@testable import JotfolkCore
@testable import JotfolkData

@MainActor
struct AssistantPaperToolsTests {
    let repository: PageRepository
    let tools: AssistantTools

    init() throws {
        let container = try ModelContainer(for: Schema(versionedSchema: SchemaV1.self), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        repository = PageRepository(context: ModelContext(container))
        tools = AssistantTools(repository: repository)
    }

    private func page(_ outcome: AssistantTools.Outcome) throws -> Page {
        let id = try #require(outcome.response["created_page_id"]?.stringValue.flatMap(UUID.init(uuidString:)), "\(outcome.response)")
        return try #require(repository.page(with: id))
    }

    @Test func aDocumentIsWrittenWhole() throws {
        let made = tools.run("make_document", [
            "title": "Informe anual", "heading": "Informe anual", "subtitle": "2026", "look": "classic", "size": "letter", "header": "Jotfolk", "cover": true, "accent": "#123456",
            "content": "[toc]\n\n[page]\n# Resumen\nUn año **muy bueno**.\n\n- Uno\n  - Dentro\n\n| A | B |\n|---|---|\n| 1 | 2 |\n\n---\n{right} Madrid, 3 de mayo\n{center} ## Anexo",
        ])
        let page = try page(made)
        let setup = try #require(page.paperBlock?.paperSetup)
        #expect(setup.look == .classic && setup.size == .letter && setup.header == "Jotfolk" && setup.skipsFirst && setup.accent == 0x123456 && setup.number == .footerCenter)
        let blocks = page.orderedBlocks.dropFirst()
        #expect(blocks.map(\.type) == [.paragraph, .paragraph, .tableOfContents, .heading1, .paragraph, .bulleted, .bulleted, .table, .divider, .paragraph, .heading2])
        #expect(blocks.map(\.paragraphLook.role).prefix(2) == [.title, .subtitle])
        let all = Array(blocks)
        #expect(all[3].paragraphLook.breaksPage == true && all[4].rich.marks(at: 8).contains(.bold) && all[6].indent == 1)
        #expect(all[9].plainText == "Madrid, 3 de mayo" && all[9].paragraphLook.align == .right)
        #expect(all[10].plainText == "Anexo" && all[10].paragraphLook.align == .center)
        #expect(made.change?.kind == .createdPage)
    }

    @Test func aDocumentIsEditedAsAnyPageAndKeepsItsPaper() throws {
        let page = try page(tools.run("make_document", ["title": "Carta", "content": "Hola"]))
        let id = JSONValue.string(page.uuid.uuidString)
        _ = tools.run("add_blocks", ["page": id, "blocks": [["type": "paragraph", "text": "# Grande\n{center} En medio"]]])
        #expect(page.orderedBlocks.map(\.type) == [.paper, .paragraph, .heading1, .paragraph])
        #expect(page.orderedBlocks.last?.paragraphLook.align == .center)
        let written = tools.run("write_page", ["page": id, "blocks": [["type": "paragraph", "text": "De nuevo"]]])
        #expect(page.paperBlock != nil && page.orderedBlocks.count == 2)
        let read = tools.run("read_page", ["page": id]).response["content"]?.stringValue ?? ""
        #expect(read.contains("a document on paper") && read.contains("De nuevo"))
        let edit = try #require(written.change?.edit)
        repository.revert(edit, in: page)
        #expect(page.orderedBlocks.map(\.type) == [.paper, .paragraph, .heading1, .paragraph])
        #expect(page.orderedBlocks.last?.paragraphLook.align == .center)
    }

    @Test func anOrdinaryPageIsLaidOnPaperAndTakenBack() throws {
        let page = repository.createPage(title: "Notas", icon: "file-text")
        repository.appendBlock(to: page, type: .paragraph, text: "Algo")
        let laid = tools.run("set_paper", ["page": .string(page.uuid.uuidString), "look": "academic", "line_spacing": .number(1.5)])
        #expect(page.paperBlock?.paperSetup.look == .academic && page.paperBlock?.paperSetup.line == 1.5)
        repository.revert(try #require(laid.change?.edit), in: page)
        #expect(page.paperBlock == nil && page.orderedBlocks.map(\.plainText) == ["Algo"])
        #expect(tools.run("set_paper", ["page": .string(page.uuid.uuidString), "look": "gothic"]).response["error"] != nil)
    }

    private func deck() throws -> Page {
        try page(tools.run("make_presentation", ["title": "El corazón", "theme": "night", "slides": [
            ["layout": "title", "title": "El corazón", "subtitle": "Cómo late"],
            ["layout": "content", "title": "Late solo", "text": "- Nodo **sinusal**\n  - Marca el paso\n- Haz de His", "notes": "Despacio", "one_by_one": true],
            ["layout": "number", "number": "100 000", "caption": "latidos al día"],
            ["layout": "chart", "title": "Sube con el esfuerzo", "chart": ["kind": "line", "labels": ["Reposo", "Carrera"], "series": [["name": "Pulso", "values": [60, "150,5"]]]]],
            ["layout": "table", "title": "Presiones", "table": "| Cavidad | mmHg |\n|---|---|\n| Izquierda | 120 |"],
        ]]))
    }

    @Test func aPresentationIsMadeFromItsSlides() throws {
        let page = try deck()
        let slides = page.slideBlocks.map(\.slide)
        #expect(page.deckBlock?.deckSetup.theme == .night && slides.map(\.layout) == [.title, .content, .number, .chart, .table])
        let body = try #require(slides[1][.body])
        #expect(body.paragraphs.map(\.marker) == [.bullet, .bullet, .bullet] && body.paragraphs.map(\.level) == [0, 1, 0])
        #expect(body.paragraphs[0].rich.marks(at: 6).contains(.bold) && body.stepsLines && slides[1].steps == 3 && slides[1].notes == "Despacio")
        #expect(slides[3][.chart]?.chart?.series.first?.values == [60, 150.5])
        #expect(slides[4][.table]?.table?.rowCount == 2)
        #expect(page.plainTextCache.contains("sinusal"))
    }

    @Test func slidesChangeOnlyInWhatIsSaidAndComeBack() throws {
        let page = try deck(), id = JSONValue.string(page.uuid.uuidString)
        let before = page.slideBlocks.map(\.slide)
        let changed = tools.run("edit_slides", ["page": id, "theme": "clay", "slides": [
            ["slide": 2, "title": "Late por sí mismo"],
            ["after": 1, "layout": "section", "title": "Uno"], ["after": 1, "layout": "section", "title": "Dos"],
            ["layout": "closing", "title": "Gracias"],
        ], "remove": [3], "order": [2, 1]])
        #expect(changed.response["error"] == nil, "\(changed.response)")
        let slides = page.slideBlocks.map(\.slide)
        #expect(slides.map(\.name) == ["Late por sí mismo", "El corazón", "Uno", "Dos", "Sube con el esfuerzo", "Presiones", "Gracias"])
        #expect(slides[0][.body] == before[1][.body] && slides[0].notes == "Despacio" && page.deckBlock?.deckSetup.theme == .clay)
        repository.revert(try #require(changed.change?.edit), in: page)
        #expect(page.slideBlocks.map(\.slide) == before && page.deckBlock?.deckSetup.theme == .night)
    }

    @Test func aMistakeInOneSlideLeavesTheRestAsItWas() throws {
        let page = try deck(), id = JSONValue.string(page.uuid.uuidString), before = page.slideBlocks.map(\.slide)
        for bad: JSONValue in [
            ["slides": [["slide": 1, "title": "Otro"], ["slide": 9, "title": "No existe"]]],
            ["slides": [["slide": 1, "title": "Otro"], ["layout": "chart", "chart": ["kind": "line", "labels": ["a", "b"], "series": [["name": "x", "values": [1]]]]]]],
            ["slides": [["slide": 1, "title": "Otro"], ["layout": "quote", "left": "Fuera de sitio"]]],
            ["remove": [1, 2, 3, 4, 5]], ["theme": "neon"], [:],
        ] {
            guard case .object(var args) = bad else { continue }
            args["page"] = id
            #expect(tools.run("edit_slides", .object(args)).response["error"] != nil, "\(bad)")
        }
        #expect(page.slideBlocks.map(\.slide) == before)
        // And what edits a page's words doesn't write among its slides.
        for (name, args) in [("add_blocks", ["blocks": [["type": "paragraph", "text": "x"]]]), ("write_page", ["blocks": [["type": "paragraph", "text": "x"]]]), ("replace_text", ["find": "corazón", "replace": "x"])] as [(String, JSONValue)] {
            guard case .object(var object) = args else { continue }
            object["page"] = id
            #expect(tools.run(name, .object(object)).response["error"] != nil, "\(name)")
        }
        #expect(page.orderedBlocks.count == 6)
    }

    @Test func itSaysWhatAGoodPresenterWouldMend() throws {
        let long = (1...9).map { "- Línea \($0) con bastantes palabras que nadie va a leer desde el fondo" }.joined(separator: "\n")
        let made = tools.run("make_presentation", ["title": "Mucho", "slides": [["layout": "content", "title": "Todo", "text": .string(long)], ["layout": "pictureRight", "title": "Foto", "text": "- Una"]]])
        let mend = (made.response["to_mend"]?.arrayValue ?? []).compactMap(\.stringValue)
        #expect(mend.contains { $0.hasPrefix("Slide 1 has too much") } && mend.contains { $0.contains("waits for a picture") })
    }

    @Test func thePersonIsAskedOnlyForWhatIsTheirs() throws {
        let page = try deck(), id = JSONValue.string(page.uuid.uuidString)
        #expect(tools.permission(for: "make_presentation", ["title": "x"]) == nil)
        #expect(tools.permission(for: "edit_slides", ["page": id, "remove": [1]]) != nil)
        var tools = tools
        tools.ownPages = [page.uuid]
        #expect(tools.permission(for: "edit_slides", ["page": id, "remove": [1]]) == nil)
    }
}
