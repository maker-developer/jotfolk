import Foundation
import Testing
@testable import JotfolkCore

@Suite("Jot's plans, reviews and memory")
struct JotWorkTests {
    @Test func planReadsObjectsAndStrings() throws {
        let plan = try #require(JotPlan(args: [
            "steps": [
                ["text": "Leer los apuntes", "status": "done"],
                "  Crear la guía  ",
                ["text": "", "status": "pending"],
                ["text": "Repasar", "status": "DOING"],
                ["text": "Quiz", "status": "nonsense"],
            ],
        ]))
        #expect(plan.steps.map(\.text) == ["Leer los apuntes", "Crear la guía", "Repasar", "Quiz"])
        #expect(plan.steps.map(\.status) == [.done, .pending, .doing, .pending])
        #expect(plan.steps.map(\.id) == [0, 1, 2, 3])
        #expect(plan.current?.text == "Repasar")
        #expect(plan.doneCount == 1)
        #expect(!plan.isFinished)
        #expect(plan.outline == "[x] Leer los apuntes\n[ ] Crear la guía\n[>] Repasar\n[ ] Quiz")
        #expect(plan.response["now"]?.stringValue == "Repasar")
        #expect(plan.response["steps_left"]?.intValue == 3)
    }

    @Test func planNeedsAStepAndCapsAtTwelve() throws {
        #expect(JotPlan(args: ["steps": []]) == nil)
        #expect(JotPlan(args: [:]) == nil)
        let many = JSONValue.array((1...20).map { .string("Paso \($0)") })
        let plan = try #require(JotPlan(args: ["steps": many]))
        #expect(plan.steps.count == JotPlan.maxSteps)
    }

    @Test func finishedPlanTellsJotToCheck() throws {
        let plan = try #require(JotPlan(args: ["steps": [
            ["text": "A", "status": "done"], ["text": "B", "status": "skipped"],
        ]]))
        #expect(plan.isFinished)
        #expect(plan.doneCount == 2)
        #expect(plan.response["now"] == nil)
        #expect(plan.response["note"]?.stringValue?.contains("Every step is done") == true)
    }

    private var review: EditReview {
        EditReview(pageID: UUID(), pageTitle: "Biología", summary: "", suggestions: [
            .init(id: 0, blockID: UUID(), before: "La celula", after: "La célula", reason: "Tilde"),
            .init(id: 1, blockID: UUID(), before: "Repetido", after: nil, reason: "Repetición"),
            .init(id: 2, blockID: UUID(), before: "Otra", after: "Otra cosa", reason: ""),
        ])
    }

    @Test func reviewResponseSaysWhatWasTaken() {
        let some = review.response(accepted: [0])
        #expect(some["accepted"]?.intValue == 1)
        #expect(some["discarded"]?.arrayValue?.compactMap(\.stringValue) == ["Repetición: Repetido", "Otra"])
        #expect(some["note"]?.stringValue?.contains("Only the accepted") == true)

        let none = review.response(accepted: [])
        #expect(none["accepted"]?.intValue == 0)
        #expect(none["note"]?.stringValue?.contains("discarded every") == true)

        let reply = review.response(accepted: [], reply: "Solo las tildes")
        #expect(reply["reply"]?.stringValue == "Solo las tildes")
        #expect(reply["note"]?.stringValue?.contains("nothing was changed") == true)
    }

    private func typed(_ text: String) -> JSONValue { ["role": "user", "parts": [["text": .string(text)]]] }
    private func answer(_ text: String) -> JSONValue { ["role": "model", "parts": [["text": .string(text)]]] }
    private var call: JSONValue { ["role": "model", "parts": [["functionCall": ["name": "read_page", "args": ["page": "x"]]]]] }
    private var result: JSONValue { ["role": "user", "parts": [["functionResponse": ["name": "read_page", "response": ["ok": true]]]]] }

    @Test func cutKeepsCallsWithTheirResults() {
        var history: [JSONValue] = []
        for n in 1...6 {
            history += [typed("Pregunta \(n)"), call, result, answer("Respuesta \(n)")]
        }
        // Six typed turns, four kept: the cut lands on the third one.
        #expect(ConversationBrief.cut(history) == 8)
        #expect(history[8]["parts"]?.arrayValue?.first?["text"]?.stringValue == "Pregunta 3")
        #expect(ConversationBrief.cut(Array(history.prefix(16))) == nil)
        #expect(ConversationBrief.cut(history, keeping: 6) == nil)
    }

    @Test func transcriptReadsTextCallsAndResults() {
        let thought: JSONValue = ["role": "model", "parts": [["text": "pensando", "thought": true], ["text": "Hecho"]]]
        let text = ConversationBrief.transcript([typed("Hola"), call, result, thought])
        #expect(text.contains("Person: Hola"))
        #expect(text.contains("Jot used read_page"))
        #expect(text.contains("Result: "))
        #expect(text.contains("Jot: Hecho"))
        #expect(!text.contains("pensando"))
        #expect(ConversationBrief.transcript([typed(String(repeating: "a", count: 500))], limit: 100).count == 100)
        #expect(ConversationBrief.size(of: [typed("Hola")]) > 0)
    }
}
