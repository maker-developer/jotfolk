import Foundation
import Testing
@testable import JotfolkCore

@Suite("Documents Jot reads")
struct JotDocumentTests {
    private func pdf(_ pages: [String], name: String = "Tema 5") -> JotDocument {
        JotDocument(id: UUID(uuidString: "A3F9C100-0000-4000-8000-000000000001")!, name: name, kind: .pdf, pages: pages)
    }

    @Test func readsPagesWithTheirNumbers() {
        let document = pdf(["Riñón y nefrona.", "", "Filtración glomerular."])
        let all = document.read()
        let text = all["text"]?.stringValue ?? ""
        #expect(text.contains("--- Page 1 ---\nRiñón y nefrona."))
        #expect(text.contains("--- Page 2 ---\n[no text on this page]"))
        #expect(text.contains("--- Page 3 ---"))
        #expect(all["next_from"] == nil)
        #expect(all["pages"]?.intValue == 3)
        let one = document.read(from: 3, to: 3)["text"]?.stringValue ?? ""
        #expect(one == "--- Page 3 ---\nFiltración glomerular.")
        // Out of range is clamped, not an error.
        #expect(document.read(from: 9)["text"]?.stringValue?.contains("Page 3") == true)
    }

    @Test func longDocumentsComeInParts() {
        let page = String(repeating: "palabra ", count: 500)
        let document = pdf(Array(repeating: page, count: 10))
        let first = document.read(limit: 9_000)
        let next = first["next_from"]?.intValue
        #expect(next == 3)
        #expect(first["note"]?.stringValue?.contains("from: 3") == true)
        let second = document.read(from: next, limit: 9_000)
        #expect(second["text"]?.stringValue?.hasPrefix("--- Page 3 ---") == true)
    }

    @Test func findsPagesThatMentionTheWords() {
        let document = pdf(["Introducción.", "La **tasa de filtración** glomerular (TFG) es de 125 ml/min.", "Reabsorción tubular."])
        let found = document.read(find: "Filtracion glomerular")
        #expect(found["found"]?.intValue == 1)
        #expect(found["matches"]?.arrayValue?.first?["page"]?.intValue == 2)
        #expect(found["matches"]?.arrayValue?.first?["excerpt"]?.stringValue?.contains("125 ml/min") == true)
        #expect(document.read(find: "corazón")["found"]?.intValue == 0)
    }

    @Test func emptyDocumentsSaySo() {
        #expect(pdf(["", "  "]).read()["error"] != nil)
        #expect(pdf(["", "  "]).isEmpty)
    }

    @Test func matchesByIdOrName() {
        let one = pdf(["a"], name: "Tema 5 · Riñón")
        let two = JotDocument(name: "Foto", kind: .photo, pages: ["b"])
        #expect(one.ref == "a3f9c1")
        #expect(one.line == "«Tema 5 · Riñón» (PDF, 1 page, doc a3f9c1)")
        #expect(JotDocument.match("a3f9c1", in: [one, two]) == one)
        #expect(JotDocument.match("[a3f9c1]", in: [one, two]) == one)
        #expect(JotDocument.match("tema 5 · riñon", in: [one, two]) == one)
        #expect(JotDocument.match("Riñón", in: [one, two]) == one)
        #expect(JotDocument.match("", in: [two]) == two)
        #expect(JotDocument.match("", in: [one, two]) == nil)
        #expect(JotDocument.match("otro", in: [one, two]) == nil)
    }
}
