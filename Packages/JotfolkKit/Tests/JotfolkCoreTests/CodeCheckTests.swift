import Foundation
import Testing
@testable import JotfolkCore

/// The app's own check of code the assistant wrote, which replaces its "still incomplete" by eye.
struct CodeCheckTests {
    @Test func completeSwiftPasses() {
        let code = """
        import SwiftUI

        /// A calculator's state. Braces in comments { and strings "}" don't count.
        @Observable final class CalculatorViewModel {
            var display = "0"
            private var pending: Double?

            func tap(_ key: String) {
                switch key {
                case "C": display = "0"
                default: display = display == "0" ? key : display + key
                }
                let label = "Value: \\(display)"
                print(label, [1, 2, 3].map { $0 * 2 })
            }
        }
        """
        let check = CodeCheck.check(code, language: .swift)
        #expect(check.isComplete, "\(check.problems)")
        #expect(check.lines == 16)
        #expect(check.response["complete"]?.boolValue == true)
    }

    @Test func cutOffCodeFails() {
        let code = """
        struct ContentView: View {
            var body: some View {
                VStack {
                    Text("Hi")
        """
        let check = CodeCheck.check(code, language: .swift)
        #expect(!check.isComplete)
        #expect(check.problems.contains { $0.contains("line 1") })
        #expect(check.response["complete"]?.boolValue == false)
    }

    @Test func mismatchedBracketIsReportedWithItsLine() {
        let check = CodeCheck.check("func f() {\n    let a = [1, 2)\n}", language: .swift)
        #expect(!check.isComplete)
        #expect(check.problems.first?.contains("Line 2") == true)
    }

    @Test func placeholdersFail() {
        let code = """
        final class Model {
            // ... rest of the code
        }
        """
        let check = CodeCheck.check(code, language: .swift)
        #expect(!check.isComplete)
        #expect(check.problems.contains { $0.contains("placeholder") })
    }

    @Test func pythonCommentsAndStrings() {
        let code = """
        def f(x):  # a comment with ( in it
            s = 'it has ) inside'
            doc = \"\"\"multi
            line { \"\"\"
            return [x, s, doc]
        """
        #expect(CodeCheck.check(code, language: .python).isComplete)
    }

    @Test func emptyAndUnclosedComment() {
        #expect(!CodeCheck.check("   ", language: .swift).isComplete)
        #expect(!CodeCheck.check("let a = 1 /* never closed", language: .swift).isComplete)
    }

    @Test func severalBlocksAreNumbered() {
        let check = CodeCheck.check(blocks: [("let a = 1", .swift), ("func g() {", .swift)])
        #expect(check.lines == 2)
        #expect(check.problems.count == 1)
        #expect(check.problems[0].hasPrefix("Code block 2"))
    }
}

/// One budget for a whole job, and pieces the app marked finished.
struct JotPlanJobTests {
    func plan() -> JotPlan {
        JotPlan(args: ["steps": [
            ["text": "Write CalculatorApp.swift", "status": "pending"],
            ["text": "Write ContentView", "status": "pending"],
            ["text": "Write the README", "status": "pending"],
        ]])!
    }

    @Test func budgetCountsAcrossAnswersAndExtendsOnce() {
        var plan = plan()
        #expect(!plan.isSpent)
        plan.spend(steps: JotPlan.jobSteps)
        #expect(plan.isSpent)
        let extended = plan.grantExtension()
        #expect(extended)
        #expect(!plan.isSpent)
        plan.spend(steps: JotPlan.extensionSteps)
        #expect(plan.isSpent)
        let extendedAgain = plan.grantExtension()
        #expect(!extendedAgain)
        var tokens = self.plan()
        tokens.spend(tokens: JotPlan.jobTokens)
        #expect(tokens.isSpent)
    }

    @Test func verifiedPageMarksItsStepByTitle() {
        var plan = plan()
        let page = UUID()
        let step = plan.markVerified(page: page, title: "ContentView")
        #expect(step?.text == "Write ContentView")
        #expect(plan.steps[1].status == .done)
        #expect(plan.steps[1].page == page)
        #expect(plan.isVerified(page))
        // Checked again: nothing more to mark, still verified.
        let again = plan.markVerified(page: page, title: "ContentView")
        #expect(again == nil)
        #expect(plan.current?.text == "Write CalculatorApp.swift")
    }

    @Test func linkedStepWinsOverTitle() {
        let page = UUID()
        var plan = JotPlan(args: ["steps": [
            ["text": "Model", "status": "pending"],
            ["text": "Data layer", "status": "pending", "page": .string(page.uuidString)],
        ]])!
        plan.markVerified(page: page, title: "Model")
        #expect(plan.steps[1].status == .done)
        #expect(plan.steps[0].status == .pending)
    }

    @Test func newListCarriesTheJobOver() {
        var old = plan()
        let page = UUID()
        old.project = UUID()
        old.spend(steps: 7, tokens: 50_000)
        old.markVerified(page: page, title: "ContentView")
        // The model sends the list again with that piece pending: it stays done.
        var new = plan()
        new.carryOver(from: old)
        #expect(new.spentSteps == 7)
        #expect(new.spentTokens == 50_000)
        #expect(new.project == old.project)
        #expect(new.steps[1].status == .done)
        #expect(new.steps[1].page == page)
    }

    @Test func oldSavedPlansStillDecode() throws {
        let json = #"{"steps":[{"id":0,"text":"A","status":"pending"}]}"#
        let plan = try JSONDecoder().decode(JotPlan.self, from: Data(json.utf8))
        #expect(plan.spentSteps == nil)
        #expect(!plan.isSpent)
        #expect(plan.steps[0].page == nil)
    }
}
