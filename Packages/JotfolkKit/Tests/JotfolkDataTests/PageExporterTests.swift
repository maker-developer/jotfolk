import Foundation
import SwiftData
import JotfolkCore
import Testing
@testable import JotfolkData

@MainActor
struct PageExporterTests {
    let container: ModelContainer
    let repository: PageRepository

    init() throws {
        container = try Persistence.makeContainer(inMemory: true)
        repository = PageRepository(context: container.mainContext)
    }

    @Test func writesMarkdownWithListsMarksAndTables() {
        let page = repository.createPage(title: "Tema 3")
        repository.appendBlock(to: page, type: .heading1, text: "Ciclo de Krebs")
        let p = repository.appendBlock(to: page, text: "Ocurre en la mitocondria")
        repository.setText(p, "Ocurre en la mitocondria", rich: RichText(runs: [.init(location: 13, length: 11, marks: .bold)]))
        repository.appendBlock(to: page, type: .bulleted, text: "Acetil-CoA")
        repository.appendBlock(to: page, type: .bulleted, text: "Citrato", indent: 1)
        repository.appendBlock(to: page, type: .numbered, text: "Uno")
        repository.appendBlock(to: page, type: .numbered, text: "Dos")
        repository.appendBlock(to: page, type: .todo, text: "Repasar", isChecked: true)
        repository.insertTable(in: page, after: page.orderedBlocks.last, content: TableContent(rows: [["A", "B"], ["1", "2"]]))

        let markdown = PageExporter(page: page).markdown
        #expect(markdown == """
        # Tema 3

        ## Ciclo de Krebs

        Ocurre en la **mitocondria**

        - Acetil-CoA
          - Citrato
        1. Uno
        2. Dos
        - [x] Repasar

        | A | B |
        | --- | --- |
        | 1 | 2 |

        """)
    }

    @Test func marksWrapWordsNotSpaces() {
        let rich = RichText(runs: [.init(location: 0, length: 5, marks: [.bold, .italic])])
        #expect(PageExporter.markdownInline("Hola mundo", rich: rich) == "***Hola*** mundo")
        #expect(PageExporter.htmlInline("a<b", rich: .empty) == "a&lt;b")
    }

    @Test func writesHTMLWithEscapedTextAndPictures() {
        let page = repository.createPage(title: "Fotos & notas")
        repository.insertImage(in: page, after: nil, data: Data([0xFF]))
        let html = PageExporter(page: page, image: { _ in (Data([1, 2]), "image/png") }).html
        #expect(html.contains("<h1 class=\"title\">Fotos &amp; notas</h1>"))
        #expect(html.contains("data:image/png;base64,AQI="))
    }

    @Test func bodyIsTheDocumentsInside() {
        let page = repository.createPage(title: "Web")
        let exporter = PageExporter(page: page)
        #expect(exporter.bodyHTML.hasPrefix("<h1 class=\"title\">Web</h1>"))
        #expect(!exporter.bodyHTML.contains("<html>"))
        #expect(exporter.html.contains(exporter.bodyHTML))
    }

    @Test func onlyWebLinksBecomeLinks() {
        #expect(PageExporter.isWebLink("https://example.com"))
        #expect(PageExporter.isWebLink("HTTP://example.com"))
        #expect(!PageExporter.isWebLink("javascript:alert(1)"))
        #expect(!PageExporter.isWebLink("data:text/html,hi"))
        #expect(!PageExporter.isWebLink(nil))
    }

    @Test func makesSafeFilenames() {
        let page = repository.createPage(title: "Física: tema 1/2")
        #expect(PageExporter(page: page).filename == "Física- tema 1-2")
    }
}
