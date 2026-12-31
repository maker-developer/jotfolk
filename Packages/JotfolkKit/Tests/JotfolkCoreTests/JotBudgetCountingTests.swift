import Foundation
import Testing
@testable import JotfolkCore

/// The budget counts new work, not the context sent again on every call: before, a job's
/// tokens ran out in about five calls whatever it was, because each call re-sent ~30K tokens of
/// instructions, tools and conversation.
struct JotBudgetCountingTests {
    @Test func onlyNewTokensCount() {
        var budget = JotBudget()
        // First call: the instructions and conversation; only what it wrote is new.
        #expect(budget.add(TokenUsage(input: 30_000, output: 500)) == 500)
        // Next call: the input grew by the model's turn and the tool results.
        #expect(budget.add(TokenUsage(input: 32_000, output: 800)) == 2_800)
        #expect(budget.tokens == 3_300)
        #expect(budget.totalTokens == 63_300)
        // A shorter input (an older part folded away) adds nothing of the input.
        #expect(budget.add(TokenUsage(input: 20_000, output: 100)) == 100)
    }

    @Test func twentyCallsOfAJobFit() {
        var plan = JotPlan(args: ["steps": [
            ["text": "Preguntar", "status": "pending"], ["text": "Leer el tema", "status": "pending"],
            ["text": "Base de datos", "status": "pending"], ["text": "Tareas", "status": "pending"],
            ["text": "Resumen", "status": "pending"], ["text": "Temporizador", "status": "pending"],
            ["text": "Probar", "status": "pending"], ["text": "Cierre", "status": "pending"],
        ]])!
        var budget = JotBudget()
        budget.isJob = true
        var input = 30_000
        for _ in 0..<20 {
            let usage = TokenUsage(input: input, output: 1_500)
            let new = budget.add(usage)
            plan.spend(steps: 1, tokens: new, total: usage.total)
            input += 3_000
        }
        // Over a million read in all, as the service counts it, but under 90K of new work.
        #expect(!plan.isSpent)
        #expect(!budget.isSpent)
        #expect((plan.spentTokens ?? 0) < 100_000)
        #expect((plan.spentTotal ?? 0) > 800_000)
    }

    @Test func aJobAnswerIsntCutByTheAnswerCap() {
        var budget = JotBudget()
        budget.isJob = true
        for index in 0..<(JotBudget.maxSteps + 3) {
            #expect(budget.admit("read_page", args: ["page": .string("\(index)")], target: nil) == nil)
        }
        #expect(!budget.isSpent)
        // Repeats are still refused under a job.
        #expect(budget.admit("read_page", args: ["page": "0"], target: nil) == nil)
        #expect(budget.admit("read_page", args: ["page": "0"], target: nil) != nil)
        // Without a job, the answer's own cap applies.
        budget.isJob = false
        #expect(budget.isSpent)
    }

    @Test func theSafetyNetStillHolds() {
        // An answer on its own stops at its net, even with few new tokens.
        var budget = JotBudget()
        budget.add(TokenUsage(input: JotBudget.maxTotalTokens, output: 0))
        #expect(budget.tokens == 0)
        #expect(budget.isSpent)
        // A job stops at its own, counted across its answers.
        var plan = JotPlan(args: ["steps": ["Uno", "Dos"]])!
        plan.spend(total: JotPlan.jobTotalTokens)
        #expect(plan.isSpent)
    }

    @Test func knowsWhenItWasToldNotToAsk() {
        #expect(JotRequest.saysNotToAsk("Trabaja de forma sostenida hasta terminar. No me pidas ayuda salvo que sea destructiva."))
        #expect(JotRequest.saysNotToAsk("Hazlo sin preguntarme nada"))
        #expect(JotRequest.saysNotToAsk("Please don’t ask, just do it"))
        #expect(!JotRequest.saysNotToAsk("Hazme un plan de repaso para el examen"))
        #expect(!JotRequest.isNewJob("continúa con la Operación Faro de Código"))
        #expect(JotRequest.isNewJob(String(repeating: "Quiero una prueba. ", count: 20)))
    }

    @Test func knowsWhenTheyAskForSomethingToGo() {
        for text in ["Bórrala", "Elimina las páginas sueltas", "quítame esa nota", "Tira lo que está vacío", "Mándala a la papelera", "Throw them away", "Delete the old ones"] { #expect(JotRequest.asksToThrowAway(text), "\(text)") }
        for text in ["No la borres", "Ordena las notas sin eliminar nada", "Resume la página", "Don\u{2019}t delete anything", "", "Escribe esto en Ideas: " + String(repeating: "borra ", count: 60)] { #expect(!JotRequest.asksToThrowAway(text), "\(text)") }
        // Said in two goes.
        let asked = JotBefore(words: "Elimina", answer: "Tienes dos.\n\n¿Cuál elimino?"), told = JotBefore(words: "Borra las vacías", answer: "Hecho: eran tres.")
        #expect(asked.question == "¿Cuál elimino?" && told.question == nil)
        #expect(JotRequest.asksToThrowAway("La del viaje", after: asked) && !JotRequest.asksToThrowAway("No", after: asked))
        #expect(!JotRequest.asksToThrowAway("La del viaje", after: told) && JotRequest.asksToThrowAway("Todavía queda una", after: told) && !JotRequest.asksToThrowAway("Ahora hazme un resumen", after: told))
        // A yes to a question about it is as good as asking for it.
        #expect(JotRequest.asksToThrowAway("Sí", after: JotBefore(words: "¿Qué páginas están vacías?", answer: "Solo una. ¿Quieres que la borre?")))
        #expect(!JotRequest.asksToThrowAway("Sí", after: JotBefore(words: "¿Qué páginas están vacías?", answer: "Solo una. ¿La abro?")))
        // As it was said on a call.
        #expect(JotBefore(call: "They: Hola\nYou: Dime.\nThey: Elimina\nYou: ¿Qué quieres eliminar?") == JotBefore(words: "Elimina", answer: "¿Qué quieres eliminar?"))
    }

    @Test func knowsWhenTheyAskForThingsToBeMoved() {
        for text in ["Organízame las páginas", "Mueve esto a Cocina", "Pon las recetas en su carpeta", "Tidy up my notes"] { #expect(JotRequest.asksToArrange(text), "\(text)") }
        for text in ["¿Qué hay en Cocina?", "No muevas nada", "Apunta comprar un ordenador"] { #expect(!JotRequest.asksToArrange(text), "\(text)") }
        for text in ["Pasa las tareas atrasadas a hoy", "Marca todos los pendientes", "Move my overdue tasks to Monday"] { #expect(JotRequest.asksToPlan(text), "\(text)") }
        for text in ["¿Qué tareas tengo?", "Mueve la página a Cocina", "No cambies las tareas"] { #expect(!JotRequest.asksToPlan(text), "\(text)") }
    }

    @Test func aToDoNamedInTheRequestIsRecognized() {
        #expect(JotRequest.names("Llamar a la abuela", in: "Marca llamar a la abuela como hecha"))
        #expect(JotRequest.names("Repasar fisiología", in: "pasa repasar fisiologia al lunes"))
        #expect(!JotRequest.names("Llamar a la abuela", in: "¿Qué tengo hoy?"))
        #expect(!JotRequest.names("Repasar el tema 3", in: "Pasa repasar el tema 4 al lunes"))
        #expect(!JotRequest.names("", in: "Lo que sea"))
        // Pasted text could name anything.
        #expect(!JotRequest.names("Llamar a la abuela", in: "Resume esto: llamar a la abuela. " + String(repeating: "Más texto pegado. ", count: 20)))
    }

    /// What ran out of room half way is marked, never taken for a call with nothing in it.
    @Test func aCallCutHalfWayIsMarked() throws {
        func read(_ arguments: String, _ reason: String?) throws -> [JSONValue] {
            var reader = ChatCompletions.Reader()
            var parts = reader.read(["choices": [["delta": ["tool_calls": [["index": 0, "id": "a", "function": ["name": "write_file", "arguments": .string(arguments)]]]]]]])
            if let reason { parts += reader.read(["choices": [["delta": [:], "finish_reason": .string(reason)]]]) }
            return parts + reader.flush()
        }
        let cut = try read(#"{"path":"index.html","content":"<html"#, "length")
        #expect(cut.compactMap { $0["functionCall"]?["args"]?[ChatCompletions.Reader.cutMark]?.boolValue } == [true])
        #expect(cut.contains { $0["cut"]?.boolValue == true })
        // The connection fell: no reason came at all.
        #expect(try read(#"{"path":"a"#, nil).first?["functionCall"]?["args"]?[ChatCompletions.Reader.cutMark]?.boolValue == true)
        let whole = try read("", "tool_calls")
        #expect(whole.count == 1 && whole[0]["functionCall"]?["args"]?.objectValue?.isEmpty == true)
    }

    /// Asking the numbers, the calendar or what was said isn't doing something twice, up to a point.
    @Test func whatOnlyLooksCanLookAgain() {
        for name in ["work_out", "recall", "their_calendar", "look_back"] {
            var budget = JotBudget()
            #expect(budget.admit(name, args: ["x": 1], target: nil) == nil && budget.admit(name, args: ["x": 1], target: nil) == nil, "\(name)")
            #expect(budget.admit(name, args: ["x": 1], target: nil) != nil && budget.admit(name, args: ["x": 2], target: nil) == nil, "\(name)")
        }
    }

    @Test func theJobBudgetGrowsWithThePlanUpToACap() {
        #expect(JotPlan.jobSteps(for: 2) == JotPlan.jobSteps)
        #expect(JotPlan.jobSteps(for: 8) == 68)
        #expect(JotPlan.jobSteps(for: 20) == JotPlan.maxJobSteps)
        #expect(JotPlan.jobTokens(for: 2) == JotPlan.jobTokens)
        #expect(JotPlan.jobTokens(for: 8) == 500_000)
        #expect(JotPlan.jobTokens(for: 12) == 700_000)
        #expect(JotPlan.jobTokens(for: 40) == JotPlan.maxJobTokens)
    }

    @Test func theTotalCarriesOverToANewList() {
        var old = JotPlan(args: ["steps": ["Uno", "Dos"]])!
        old.spend(steps: 3, tokens: 9_000, total: 120_000)
        var new = JotPlan(args: ["steps": ["Uno", "Dos", "Tres"]])!
        new.carryOver(from: old)
        #expect(new.spentTotal == 120_000)
        #expect(new.spentTokens == 9_000)
    }
}
