import Foundation
import Testing
@testable import JotfolkCore

struct PictureLinesTests {
    typealias Picture = PictureLines.Picture

    @Test func picturesComeApartFromTheWords() {
        #expect(PictureLines.pieces("Uno\n\n![Un gato](abc)\n\nDos") == [.words("Uno"), .picture(Picture(words: "Un gato", source: "abc")), .words("Dos")])
        // In a list, centered or in the middle of a line.
        #expect(PictureLines.pieces("- ![](a)\n{center} ![x](b)") == [.picture(Picture(source: "a")), .picture(Picture(words: "x", source: "b"))])
        #expect(PictureLines.pieces("Mira ![x](a) y ![z](b).") == [.words("Mira "), .picture(Picture(words: "x", source: "a")), .words(" y "), .picture(Picture(words: "z", source: "b")), .words(".")])
        #expect(PictureLines.pieces("Sin ninguna") == [.words("Sin ninguna")] && PictureLines.pieces("").isEmpty)
    }

    @Test func whatIsToBeDrawnMayHaveBrackets() {
        let picture = PictureLines.pictures(in: "![Casa](draw: a house (white, tall) by the sea)").first
        #expect(picture?.drawing == "a house (white, tall) by the sea")
        #expect(PictureLines.pictures(in: "![Una taza roja](draw:)").first?.drawing == "Una taza roja")
        #expect(Picture(source: "https://a.b/c.jpg").drawing == nil)
        // One left open ends where the line's last bracket is.
        #expect(PictureLines.pictures(in: "![x](draw: a face :( sad)").first?.drawing == "a face :( sad")
        #expect(PictureLines.pictures(in: "![x](https://a.b/c.jpg \"Su nombre\")").first?.source == "https://a.b/c.jpg")
    }

    @Test func codeAndWhatIsntAPictureStay() {
        let code = "```\n![x](a)\n```"
        #expect(PictureLines.pieces(code) == [.words(code)])
        #expect(PictureLines.pictures(in: "`![x](a)` y ![roto](").isEmpty)
        #expect(PictureLines.replacing(in: code + "\n![x](a)") { Picture(words: $0.words, source: "b") } == code + "\n![x](b)")
        #expect(PictureLines.replacing(in: "Uno ![x](a) dos") { _ in nil } == "Uno  dos")
    }
}
