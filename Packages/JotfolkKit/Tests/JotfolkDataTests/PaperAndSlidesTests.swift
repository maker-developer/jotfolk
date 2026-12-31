import Foundation
import SwiftData
import Testing
@testable import JotfolkCore
@testable import JotfolkData

@MainActor
struct PaperAndSlidesTests {
    let repository: PageRepository

    init() throws {
        let container = try ModelContainer(for: Schema(versionedSchema: SchemaV1.self), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        repository = PageRepository(context: ModelContext(container))
    }

    @Test func aDocumentGoesInAndOutOfItsBlocksWhole() {
        var setup = PaperSetup(size: .letter, look: .classic, header: "Informe", number: .footerCenter)
        setup.accent = 0x123456
        let rich = RichText(runs: [.init(location: 0, length: 4, marks: TextMarks.underline.with(size: 14.5).with(face: .georgia))])
        let parts: [PaperPart] = [
            .paragraph(PaperParagraph(.paragraph, "El corazón", look: ParagraphLook(role: .title))),
            .paragraph(PaperParagraph(.heading1, "Uno", look: ParagraphLook(breaksPage: true))),
            .paragraph(PaperParagraph(.paragraph, "Late cien mil veces", rich: rich, look: ParagraphLook(align: .justify, line: 1.5))),
            .paragraph(PaperParagraph(.todo, "Repasar", indent: 1, isChecked: true)),
            .table(TableContent(rows: [["a", "b"], ["1", "2"]])), .rule, .contents,
        ]
        let page = repository.makePaper(title: "Corazón", setup: setup, parts: parts)
        #expect(page.paperBlock?.paperSetup == setup)
        #expect(page.orderedBlocks.first?.type == .paper)
        let out = repository.paperDocument(of: page) { _ in nil }
        #expect(out.setup == setup)
        #expect(out.parts == parts)
        #expect(page.plainTextCache.contains("Late cien mil veces"))
        repository.takeOffPaper(page)
        #expect(page.paperBlock == nil && page.icon == nil && page.orderedBlocks.count == parts.count)
    }

    @Test func slidesMoveCopyAndKeepTheirPhotos() throws {
        var cover = Slide(layout: .title)
        cover.items[0].paragraphs = [SlideParagraph("Portada")]
        let page = repository.makeDeck(title: "Clase", setup: DeckSetup(theme: .night), slides: [cover, Slide(layout: .content), Slide(layout: .pictureRight)])
        var slides = page.slideBlocks
        #expect(slides.map(\.slide.layout) == [.title, .content, .pictureRight])
        let key = repository.addSlidePicture(Data([1, 2, 3]), to: slides[2])
        var slide = slides[2].slide
        slide.items[2].picture = key
        repository.setSlide(slides[2], slide)
        let copy = try #require(repository.duplicateSlide(slides[2]))
        #expect(copy.canvas?.pictures[key] == Data([1, 2, 3]) && copy.slide.items.map(\.id) == slide.items.map(\.id))
        repository.moveSlide(copy, to: 0)
        slides = page.slideBlocks
        #expect(slides[0].uuid == copy.uuid && slides.count == 4 && page.orderedBlocks.first?.type == .deck)
        #expect(repository.presentation(of: page) { _ in nil }.pages[0].pictures.count == 1)
    }

    @Test func aNewOneLeftBlankGoesAway() {
        #expect(repository.isBlank(repository.makePaper()))
        #expect(repository.isBlank(repository.makeDeck()))
        #expect(!repository.isBlank(repository.makePaper(parts: [.paragraph(PaperParagraph(.paragraph, "Hola"))])))
    }

    @Test func aNewLayoutKeepsWhatWasWritten() {
        var slide = Slide(layout: .content)
        slide.items[0].paragraphs = [SlideParagraph("Título")]
        slide.items[1].paragraphs = [SlideParagraph("Uno", marker: .bullet)]
        slide.relayout(.pictureRight, .wide)
        #expect(slide[.title]?.text == "Título" && slide[.body]?.text == "Uno" && slide[.picture] != nil)
        slide.relayout(.twoColumns, .wide)
        #expect(slide[.left]?.text == "Uno" && slide[.right]?.isEmpty == true && slide[.picture] == nil)
        slide.relayout(.blank, .wide)
        #expect(slide.items.count == 2 && slide.items.allSatisfy { $0.role == nil && $0.frame != nil })
    }

    @Test func everyPlaceOfEveryLayoutHasRoomOnTheSlide() {
        for shape in DeckShape.allCases {
            for layout in SlideLayout.allCases {
                for role in layout.roles {
                    let frame = layout.frame(role, shape)
                    #expect(frame != nil && frame!.x >= 0 && frame!.y >= 0 && frame!.maxX <= shape.width && frame!.maxY <= shape.height && frame!.width > 40, "\(layout) \(role)")
                }
            }
        }
    }

    @Test func aSlideWrittenByANewerVersionStillOpens() throws {
        let json = #"{"layout":"hologram","items":[{"id":"11111111-1111-1111-1111-111111111111","k":"text","p":[{"t":"Hola"}],"ink":"neon"}]}"#
        let slide = try JSONDecoder().decode(Slide.self, from: Data(json.utf8))
        #expect(slide.layout == .content && slide.items.first?.text == "Hola")
    }
}
