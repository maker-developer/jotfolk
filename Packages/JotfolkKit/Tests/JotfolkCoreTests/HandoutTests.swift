import Foundation
import Testing
@testable import JotfolkCore

@Suite struct HandoutTests {
    @Test func messagesOpenWritten() throws {
        let mail = try #require(Handout.message(.mail, to: ["ana@ejemplo.com"], subject: "La cena", text: "Hola:\n¿A las 9 & media?"))
        #expect(mail.address?.absoluteString == "mailto:ana@ejemplo.com?subject=La%20cena&body=Hola%3A%0D%0A%C2%BFA%20las%209%20%26%20media%3F")
        #expect(Handout.message(.message, to: ["+34 600 11 22 33"], subject: nil, text: "Voy")?.address?.absoluteString == "sms:+34600112233&body=Voy")
        #expect(Handout.message(.whatsapp, to: ["+34 600 11 22 33"], subject: nil, text: "Voy")?.address?.absoluteString == "https://wa.me/34600112233?text=Voy")
        #expect(Handout.message(.call, to: ["(305) 555-0101"], subject: nil, text: nil)?.address?.absoluteString == "tel:3055550101")
    }

    @Test func whoHasOnlyANameIsChosenThere() throws {
        let one = try #require(Handout.message(.whatsapp, to: ["Luis"], subject: nil, text: "¿Vienes?"))
        #expect(one.title == "Luis" && one.to == nil && one.address?.absoluteString == "https://wa.me/?text=%C2%BFVienes%3F")
        // A number without its country isn't one there.
        #expect(Handout.message(.whatsapp, to: ["600112233"], subject: nil, text: "x")?.address?.absoluteString == "https://wa.me/?text=x")
        #expect(Handout.message(.call, to: ["Luis"], subject: nil, text: nil) == nil)
        #expect(Handout.message(.mail, to: [], subject: "x", text: " ") == nil)
        #expect(Handout.message(.file, to: ["a@b.com"], subject: nil, text: "x") == nil)
        // Nothing gets into the address through a name.
        #expect(Handout.message(.mail, to: ["a@b.com?bcc=otro@c.com"], subject: nil, text: "x")?.address?.absoluteString.contains("?bcc") != true)
    }

    @Test func travelsInAnAnswerAndIsntToldBack() throws {
        let one = Handout(kind: .event, title: "Dentista", event: "abc", at: Date(timeIntervalSince1970: 1_800_000_000), until: Date(timeIntervalSince1970: 1_800_003_600)), two = Handout(kind: .file, title: "Informe.pdf", file: "ff", pages: 3)
        let answer = Handout.put([one, two], in: ["ok": true])
        #expect(Handout.read(try JSONValue(data: answer.data())) == [one, two])
        #expect(Handout.without(answer) == ["ok": true] && Handout.put([], in: ["ok": true]) == ["ok": true])
        #expect(Handout.read(["given": "x"]).isEmpty)
    }

    @Test func whatAnAgentLeavesIsAStepOfItsWork() throws {
        let one = Handout(kind: .picture, title: "Ventas", file: "ff", aspect: 1.6, subject: "chart")
        let answer = AgentApp.answer(Handout.put([one], in: ["image_id": "x"]))
        let step = try #require(AgentStep(row: ["id": 7, "kind": "answer", "detail": .string(answer)]))
        #expect(step.given == [one] && step.kind == .found)
    }

    @Test func findsTheTimeLeftInADay() {
        #expect(FreeTime.gaps(busy: []) == [480..<1260])
        #expect(FreeTime.gaps(busy: [600..<660, 630..<720, 0..<500, 1200..<1400]) == [500..<600, 720..<1200])
        #expect(FreeTime.gaps(busy: [500..<1250]) == [])
        #expect(FreeTime.gaps(busy: [600..<660], from: 610) == [660..<1260])
        #expect(FreeTime.clock(545) == "09:05" && FreeTime.clock(1440) == "23:59")
    }

    @Test func aRunIsToldInLines() throws {
        let table = CodeOutput(kind: .table, columns: ["mes", "total"], rows: (1...80).map { [.text("m\($0)"), .number(Double($0) + 0.1 + 0.2)] }, more: 5)
        let told = CodeResult(outputs: [table, CodeOutput(kind: .text, text: "listo")]).told(rows: 2)
        #expect(told["result"]?.arrayValue?.first?.stringValue == "mes | total\nm1 | 1.3\nm2 | 2.3\n… 83 more rows")
        #expect(CodeResult(outputs: [CodeOutput(kind: .text, text: "a"), CodeOutput(kind: .error, text: "no such table", line: 2)]).told()["error"]?.stringValue == "no such table (line 2)")
        #expect(CodeResult(outputs: []).told()["note"] != nil)
    }
}
