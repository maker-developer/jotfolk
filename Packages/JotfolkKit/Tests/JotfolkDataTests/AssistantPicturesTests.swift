import CoreGraphics
import Foundation
import ImageIO
import SwiftData
import Testing
@testable import JotfolkCore
@testable import JotfolkData

/// Pictures in whatever the assistant makes, and the boards it draws.
@MainActor
final class AssistantPicturesTests {
    let repository: PageRepository
    let tools: AssistantTools
    private var kept: [UUID] = []

    init() throws {
        let container = try ModelContainer(for: Schema(versionedSchema: SchemaV1.self), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        repository = PageRepository(context: ModelContext(container))
        tools = AssistantTools(repository: repository)
    }

    deinit {
        for id in kept { try? FileManager.default.removeItem(at: GeneratedImageStore.fileURL(id)) }
    }

    /// A picture there is, of a size, as the app leaves it before a call runs.
    private func picture(_ width: Int = 30, _ height: Int = 20) throws -> JSONValue {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let data = NSMutableData(), image = try #require(context.makeImage())
        let destination = try #require(CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        let id = UUID()
        try GeneratedImageStore.save(data as Data, id: id)
        kept.append(id)
        return .string(id.uuidString)
    }

    private func made(_ outcome: AssistantTools.Outcome) throws -> Page {
        let id = try #require(outcome.response["created_page_id"]?.stringValue.flatMap(UUID.init(uuidString:)), "\(outcome.response)")
        return try #require(repository.page(with: id))
    }

    private func id(_ page: Page) -> JSONValue { .string(page.uuid.uuidString) }

    // MARK: What a call speaks of

    @Test func everyToolSaysItsPictures() {
        func wish(_ prompt: String, _ shape: String) -> AssistantTools.PictureSaid { .drawing(PictureWish(prompt: prompt, shape: shape)) }
        #expect(AssistantTools.pictures(of: "make_presentation", ["slides": [
            ["layout": "title", "title": "A", "draw": "a sea"], ["layout": "pictureRight", "title": "B", "text": "- x", "draw": "a boat"],
            ["layout": "content", "title": "C", "text": "- Uno\n![Un faro](draw: a lighthouse)"], ["layout": "table", "table": "| a |\n|---|", "image": "abc"], ["layout": "title", "draw": "a sea"],
        ]]) == [wish("a sea", "landscape"), wish("a boat", "portrait"), wish("a lighthouse", "portrait"), .named("abc")])
        #expect(AssistantTools.pictures(of: "make_document", ["content": "# Uno\n![x](draw: a tree (old))\n![y](https://a.b/c.jpg)"]) == [wish("a tree (old)", "landscape"), .named("https://a.b/c.jpg")])
        #expect(AssistantTools.pictures(of: "create_page", ["blocks": [["type": "image", "draw": "a cat"], ["type": "code", "text": "![x](a)"], ["type": "toggle", "text": "¿Qué?", "answer": "![x](b)"]]]) == [wish("a cat", "landscape"), .named("b")])
        #expect(AssistantTools.pictures(of: "make_board", ["items": [["text": "Uno", "draw": "a rose"]]]) == [wish("a rose", "square")])
        #expect(AssistantTools.pictures(of: "write_file", ["path": "img/a.jpg", "draw": "a sky"]) == [wish("a sky", "landscape")])
        #expect(AssistantTools.pictures(of: "add_rows", ["rows": [["title": "Uno", "image": "abc"]]]) == [.named("abc")])
        #expect(AssistantTools.pictures(of: "rename_page", ["title": "![x](a)"]).isEmpty)
    }

    @Test func theOnesThatCouldntBeHadAreLeftOut() {
        let id = UUID()
        let call = AssistantTools.settingPictures("make_presentation", ["slides": [["title": "A", "draw": "a sea"], ["title": "B", "text": "- Uno\n![x](lost)"]]]) { $0 == .named("lost") ? nil : id }
        #expect(call == ["slides": [["title": "A", "image": .string(id.uuidString)], ["title": "B", "text": "- Uno"]]])
        #expect(AssistantTools.settingPictures("make_document", ["content": "Uno\n![x](lost)\nDos"]) { _ in nil } == ["content": "Uno\n\nDos"])
    }

    // MARK: Pages and documents

    @Test func aPageHasItsPictures() throws {
        let one = try picture(), two = try picture()
        let words = "Antes\n\n![Un gato](\(two.stringValue!))\n\nDespués"
        let page = try made(tools.run("create_page", ["title": "Álbum", "blocks": [
            ["type": "heading2", "text": "Fotos"], ["type": "image", "image": one, "text": "Un perro"], ["type": "paragraph", "text": .string(words)],
            ["type": "toggle", "text": "¿Cuál?", "answer": .string("Esta:\n![x](\(one.stringValue!))")], ["type": "image", "text": "Sin foto"],
        ]]))
        #expect(page.orderedBlocks.map(\.type) == [.heading2, .image, .paragraph, .image, .paragraph, .toggle, .paragraph, .image])
        #expect(page.orderedBlocks[1].plainText == "Un perro" && page.orderedBlocks[3].asset?.data.isEmpty == false && page.orderedBlocks[7].indent == 1)
        #expect(tools.run("read_page", ["page": id(page)]).response["content"]?.stringValue?.contains("[image: Un gato · doc ") == true)
        // Among what's there, too, and it's taken back with the rest.
        let put = tools.run("insert_blocks", ["page": id(page), "after": "top", "blocks": [["type": "image", "image": two]]])
        #expect(page.orderedBlocks.first?.type == .image)
        repository.revert(try #require(put.change?.edit), in: page)
        #expect(page.orderedBlocks.first?.type == .heading2 && page.orderedBlocks.count == 8)
    }

    @Test func aDocumentHasItsPictures() throws {
        let wide = try picture(60, 30), tall = try picture(20, 40)
        let page = try made(tools.run("make_document", ["title": "Informe", "content": .string("# Uno\nTexto\n\n![Un mapa](\(wide.stringValue!))\n\nMás\n\n{center} ![](\(tall.stringValue!))")]))
        let blocks = page.orderedBlocks
        #expect(blocks.map(\.type) == [.paper, .heading1, .paragraph, .image, .paragraph, .image])
        #expect(blocks[3].plainText == "Un mapa" && blocks[3].asset?.data.isEmpty == false)
        _ = tools.run("place_image", ["page": id(page), "image": wide, "words": "Otro"])
        #expect(page.orderedBlocks.last?.type == .image && page.orderedBlocks.last?.plainText == "Otro")
    }

    // MARK: Slides

    @Test func everySlideGetsItsPicture() throws {
        let image = try picture()
        let outcome = tools.run("make_presentation", ["title": "El mar", "slides": [
            ["layout": "title", "title": "El mar", "subtitle": "Para la clase", "image": image], ["layout": "content", "title": "Olas", "text": "- Una\n- Dos", "image": image],
            ["layout": "pictureLeft", "title": "Barcos", "text": "- Tres", "image": image], ["layout": "titleOnly", "title": "Fin", "image": image],
            ["layout": "table", "title": "Mareas", "table": "| a | b |\n|---|---|\n| 1 | 2 |", "image": image], ["title": "Suelta", "image": image],
        ]])
        let page = try made(outcome), slides = page.slideBlocks.map(\.slide)
        #expect(slides.map(\.layout) == [.pictureRight, .pictureRight, .pictureLeft, .pictureFull, .table, .pictureFull, .pictureFull])
        #expect(slides[0][.body]?.text == "Para la clase" && slides[1][.body]?.text == "Una\nDos" && slides[4][.table]?.table?.rowCount == 2)
        for (index, block) in page.slideBlocks.enumerated() where index != 4 {
            let key = try #require(block.slide[.picture]?.picture, "\(index)")
            #expect(block.canvas?.pictures[key]?.isEmpty == false)
        }
        #expect(outcome.response["fitted"]?.arrayValue?.count == 4 && outcome.response["to_mend"] == nil, "\(outcome.response)")
    }

    @Test func aSlideThatWasThereGetsOne() throws {
        let image = try picture()
        let page = try made(tools.run("make_presentation", ["title": "El mar", "slides": [["layout": "content", "title": "Olas", "text": "- Una"], ["layout": "quote", "quote": "Azul"], ["layout": "pictureRight", "title": "Barcos", "text": "- Dos"]]]))
        let before = page.slideBlocks.map(\.slide)
        let changed = tools.run("edit_slides", ["page": id(page), "slides": [["slide": 1, "image": image], ["slide": 2, "image": image]]])
        #expect(page.slideBlocks.map(\.slide.layout) == [.pictureRight, .quote, .pictureFull, .pictureRight], "\(changed.response)")
        #expect(page.slideBlocks[0].slide[.body]?.text == "Una" && page.slideBlocks[2].slide[.picture]?.picture != nil)
        repository.revert(try #require(changed.change?.edit), in: page)
        #expect(page.slideBlocks.map(\.slide) == before)
        // Put as in a page: on the slide it says, else on the one that waits for it.
        #expect(tools.run("place_image", ["page": id(page), "image": image, "after": "1"]).response["error"] == nil)
        #expect(page.slideBlocks[0].slide[.picture]?.picture != nil && page.slideBlocks[2].slide[.picture]?.isEmpty == true)
        _ = tools.run("place_image", ["page": id(page), "image": image])
        #expect(page.slideBlocks[2].slide[.picture]?.isEmpty == false && page.slideBlocks.count == 3)
        _ = tools.run("place_image", ["page": id(page), "image": image])
        #expect(page.slideBlocks.count == 4 && page.slideBlocks[3].slide.layout == .pictureFull)
    }

    // MARK: Covers, files and rows

    @Test func aCoverIsChangedAndTheOldOneComesBack() throws {
        let page = repository.createPage(title: "Viaje"), one = try picture(), two = try picture(40, 20)
        let first = tools.run("place_image", ["page": id(page), "image": one, "as": "cover"])
        let old = try #require(repository.cover(of: page)?.data)
        let second = tools.run("place_image", ["page": id(page), "image": two, "as": "cover"])
        #expect(repository.cover(of: page)?.data != old)
        if let mine = second.change?.memory?.pages.first?.oldCover.flatMap(UUID.init(uuidString:)) { kept.append(mine) }
        _ = tools.undo(try #require(second.change))
        #expect(repository.cover(of: page)?.data == old)
        _ = tools.undo(try #require(first.change))
        #expect(repository.cover(of: page) == nil)
    }

    @Test func aWebProjectGetsItsPictureFiles() throws {
        let root = repository.createPage(title: "web"), project = id(root)
        _ = tools.run("write_file", ["project": project, "path": "index.html", "content": "<img src=\"img/hero.jpg\">"])
        let image = try picture(), outcome = tools.run("write_file", ["project": project, "path": "img/hero.jpg", "image": image])
        let file = try #require(repository.page(atPath: "img/hero.jpg", in: root), "\(outcome.response)")
        #expect(file.orderedBlocks.map(\.type) == [.image] && outcome.response["size"]?.stringValue == "30×20")
        let old = file.orderedBlocks.first?.asset?.data, bigger = try picture(40, 40)
        let changed = tools.run("write_file", ["project": project, "path": "img/hero.jpg", "image": bigger])
        #expect(file.orderedBlocks.count == 1 && file.orderedBlocks.first?.asset?.data != old)
        repository.revert(try #require(changed.change?.edit), in: file)
        #expect(file.orderedBlocks.first?.asset?.data == old)
        #expect(tools.run("write_file", ["project": project, "path": "img/hero.html", "image": image]).response["error"] != nil)
        _ = tools.undo(try #require(outcome.change))
        #expect(repository.page(atPath: "img/hero.jpg", in: root) == nil)
    }

    @Test func aRowHasItsCover() throws {
        let image = try picture()
        let outcome = tools.run("create_database", ["title": "Plantas", "properties": [["name": "Riego", "type": "text"]], "rows": [["title": "Rosa", "image": image], ["title": "Cactus"]]])
        let database = try #require(outcome.response["created_database_id"]?.stringValue.flatMap(UUID.init(uuidString:)).flatMap { repository.page(with: $0) }, "\(outcome.response)")
        let rows = try #require(database.database?.liveRows)
        #expect(rows.map { repository.cover(of: $0) != nil } == [true, false])
    }

    // MARK: Boards

    private func board(_ page: Page) throws -> Board { try #require(page.orderedBlocks.first { $0.type == .canvas }).board }

    @Test func aBoardIsDrawnFromWhatItSays() throws {
        let image = try picture(20, 30), linked = repository.createPage(title: "Rosales")
        let page = try made(tools.run("make_board", ["title": "Jardín", "style": "mind_map", "items": [
            ["id": "1", "text": "Jardín"], ["id": "2", "text": "Rosas", "under": "1", "image": image], ["id": "3", "text": "Riego", "under": "Jardín", "color": "azul"],
            ["id": "4", "page": id(linked), "under": "2"], ["text": "Compra", "under": "1", "to": ["3: el sábado"]],
        ]]))
        let items = try board(page).items
        func thing(_ text: String) throws -> BoardItem { try #require(items.first { $0.text == text }, "\(text)") }
        let photo = try thing("Rosas")
        #expect(try photo.kind == .picture && thing("Rosales").kind == .card && thing("Jardín").kind == .shape && items.count { $0.kind != .arrow } == 6)
        #expect(photo.frame.height > photo.frame.width && page.orderedBlocks.first?.canvas?.pictures[photo.picture ?? ""] != nil && page.icon == "pen-nib")
        let from = try thing("Compra").id, to = try thing("Riego").id
        #expect(items.contains { $0.kind == .arrow && $0.from == from && $0.to == to } && items.contains { $0.kind == .text && $0.text == "el sábado" })
        let read = try #require(tools.run("read_page", ["page": id(page)]).response["content"]?.stringValue)
        #expect(read.contains("make_board") && read.contains("] Compra → "), "\(read)")
        #expect(repository.page(with: page.uuid)?.plainTextCache.contains("Riego") == true)
    }

    @Test func aBoardGrowsAndChangesAndComesBack() throws {
        let page = try made(tools.run("make_board", ["title": "Plan", "style": "flow", "items": [["id": "a", "text": "Empieza", "to": ["b"]], ["id": "b", "text": "¿Listo?"]]]))
        let before = try board(page), refs = BlockRefs.refs(for: before.items.map(\.id))
        let first = try #require(refs[before.items.first { $0.text == "Empieza" }!.id])
        let changed = tools.run("make_board", ["page": id(page), "style": "flow", "items": [
            ["id": .string(first), "text": "Arranca", "color": "green"], ["id": "c", "text": "Entrega", "under": "¿Listo?"], ["id": "d", "text": "Repasa", "to": [.string("\(first): otra vez")]],
        ]])
        let after = try board(page)
        #expect(after.items.contains { $0.text == "Arranca" && $0.paint == .sage && $0.id == before.items.first { $0.text == "Empieza" }?.id }, "\(changed.response)")
        #expect(after.items.contains { $0.text == "Entrega" } && after.items.count { $0.kind == .arrow } == 3)
        let gone = tools.run("make_board", ["page": id(page), "remove": ["Entrega"]])
        #expect(try !board(page).items.contains { $0.text == "Entrega" } && board(page).items.count { $0.kind == .arrow } == 2)
        #expect(tools.run("make_board", ["page": id(page), "remove": ["Nada"]]).response["error"] != nil)
        repository.revert(try #require(gone.change?.edit), in: page)
        #expect(try board(page).items.count >= before.items.count)
    }

    @Test func aBoardAsksOnlyWhenItsTheirs() throws {
        let theirs = repository.createPage(title: "Suya")
        #expect(tools.permission(for: "make_board", ["title": "Mapa", "items": [["text": "x"]]]) == nil)
        #expect(tools.permission(for: "make_board", ["page": id(theirs), "items": [["text": "x"]]]) != nil)
        #expect(tools.run("make_board", ["title": "", "items": [["text": "x"]]]).response["error"] != nil)
        #expect(tools.run("make_board", ["title": "Mapa", "items": []]).response["error"] != nil && repository.livePages().count == 1)
        // A picture put in a page that's only a board goes on it.
        let page = try made(tools.run("make_board", ["title": "Mapa", "items": [["text": "Uno"]]])), image = try picture()
        _ = tools.run("place_image", ["page": id(page), "image": image])
        #expect(try board(page).items.map(\.kind).contains(.picture) && page.orderedBlocks.allSatisfy { $0.type != .image })
    }
}
