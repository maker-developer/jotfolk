import Testing
@testable import JotfolkCore

@Suite("Transcript documents")
struct TranscriptDocumentTests {
    @Test func shortTranscriptIsOnePart() {
        let document = JotDocument.transcript("Hola. Hoy vemos el ciclo cardíaco.", name: "Clase", seconds: 42)
        #expect(document.kind == .audio)
        #expect(document.pages == ["Hola. Hoy vemos el ciclo cardíaco."])
        #expect(document.seconds == 42)
        #expect(document.line.contains("audio transcript, 1 min, 1 part"))
    }

    @Test func longTranscriptSplitsBetweenSentencesAndKeepsEveryWord() {
        let sentence = "La sístole ventricular empieza con el cierre de las válvulas auriculoventriculares. "
        let text = String(repeating: sentence, count: 120)
        let document = JotDocument.transcript(text, name: "Clase larga", seconds: 3_600)
        #expect(document.pages.count > 1)
        #expect(document.pages.allSatisfy { $0.count <= 3_100 })
        #expect(document.pages.allSatisfy { $0.hasSuffix(".") })
        let joined = document.pages.joined(separator: " ")
        #expect(joined.components(separatedBy: "sístole").count - 1 == 120)
        #expect(document.line.contains("60 min"))
    }

    @Test func readingNamesTheParts() {
        let text = String(repeating: "Una frase de la clase. ", count: 400)
        let document = JotDocument.transcript(text, name: "Clase", seconds: 900)
        let read = document.read(from: 1, to: 1)
        #expect(read["text"]?.stringValue?.hasPrefix("--- Part 1 ---") == true)
    }
}
