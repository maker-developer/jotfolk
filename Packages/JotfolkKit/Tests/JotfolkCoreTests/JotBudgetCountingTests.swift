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

    @Test func theJobBudgetGrowsWithThePlanUpToACap() {
        #expect(JotPlan.jobSteps(for: 2) == JotPlan.jobSteps)
        #expect(JotPlan.jobSteps(for: 8) == 32)
        #expect(JotPlan.jobSteps(for: 12) == JotPlan.maxJobSteps)
        #expect(JotPlan.jobTokens(for: 2) == JotPlan.jobTokens)
        #expect(JotPlan.jobTokens(for: 8) == 160_000)
        #expect(JotPlan.jobTokens(for: 12) == 220_000)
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
