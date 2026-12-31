import Foundation
import SwiftData
import JotfolkCore
import Testing
@testable import JotfolkData

/// Level 1 of the assistant's workshop: code it can write and fix in place, no duplicate
/// pages, a project its writes can't leave, and the brakes on an answer.
@MainActor
struct AssistantWorkshopTests {
    let container: ModelContainer
    let repository: PageRepository

    init() throws {
        container = try Persistence.makeContainer(inMemory: true)
        repository = PageRepository(context: container.mainContext)
    }

    private func tools(open: Page? = nil, project: Page? = nil) -> AssistantTools {
        AssistantTools(repository: repository, openPageID: open?.uuid, project: project?.uuid)
    }

    // MARK: - Code

    @Test func codeIsWrittenWholeInOneBlock() throws {
        let outcome = tools().run("create_page", [
            "title": "ViewModel.swift",
            "blocks": [["type": "code", "language": "swift", "text": "```swift\nfinal class ViewModel {\n    // - not a list\n    var display = \"0\"\n}\n```"]],
        ])
        let page = try #require(outcome.change.flatMap { repository.page(with: $0.pageID) })
        #expect(page.orderedBlocks.count == 1)
        let block = page.orderedBlocks[0]
        #expect(block.type == .code)
        #expect(block.codeLanguage == .swift)
        #expect(block.plainText == "final class ViewModel {\n    // - not a list\n    var display = \"0\"\n}")
    }

    @Test func aCodeBlockIsEditedInPlace() throws {
        let page = repository.createPage(title: "Model.swift")
        let block = repository.appendBlock(to: page, type: .code, text: "struct Model {}")
        let ref = try #require(BlockRefs.refs(for: [block.uuid])[block.uuid])
        let outcome = tools().run("edit_block", ["page": .string(page.uuid.uuidString), "block": .string(ref), "text": "struct Model {\n    var value = 0\n}"])
        #expect(outcome.response["error"] == nil)
        #expect(page.orderedBlocks.count == 1)
        #expect(page.orderedBlocks[0].plainText == "struct Model {\n    var value = 0\n}")
    }

    @Test func writePageReplacesTheWholePage() throws {
        let page = repository.createPage(title: "README")
        repository.appendBlock(to: page, type: .paragraph, text: "Old")
        repository.appendBlock(to: page, type: .paragraph, text: "Older")
        let outcome = tools().run("write_page", ["page": .string(page.uuid.uuidString), "blocks": [["type": "heading2", "text": "Calculadora"], ["type": "paragraph", "text": "Nuevo"]]])
        #expect(outcome.change?.kind == .editedPage)
        #expect(page.orderedBlocks.map(\.plainText) == ["Calculadora", "Nuevo"])
        // Undo puts the old content back.
        tools().undo(try #require(outcome.change))
        #expect(page.orderedBlocks.map(\.plainText) == ["Old", "Older"])
    }

    @Test func writesComeBackWithTheAppsCheck() {
        let page = repository.createPage(title: "ContentView.swift")
        let cut = tools().run("write_page", ["page": .string(page.uuid.uuidString), "blocks": [
            ["type": "code", "language": "swift", "text": "struct ContentView: View {\n    var body: some View {\n        Text(\"Hi\")"],
        ]])
        #expect(cut.response["check"]?["complete"]?.boolValue == false)
        #expect(cut.response["check"]?["lines"]?.intValue == 3)
        let whole = tools().run("write_page", ["page": .string(page.uuid.uuidString), "blocks": [
            ["type": "code", "language": "swift", "text": "struct ContentView: View {\n    var body: some View {\n        Text(\"Hi\")\n    }\n}"],
        ]])
        #expect(whole.response["check"]?["complete"]?.boolValue == true)
        // A page of words checks complete when it has something on it.
        let readme = tools().run("create_page", ["title": "README", "blocks": [["type": "paragraph", "text": "A calculator."]]])
        #expect(readme.response["check"]?["complete"]?.boolValue == true)
    }

    // MARK: - No duplicates

    @Test func aSecondPageWithTheSameNameInTheSamePlaceIsRefused() throws {
        let project = repository.createPage(title: "Calculadora")
        let first = tools().run("create_page", ["title": "Model.swift", "parent": .string(project.uuid.uuidString), "blocks": [["type": "paragraph", "text": "a"]]])
        let id = try #require(first.change?.pageID)
        let second = tools().run("create_page", ["title": "model.swift", "parent": .string(project.uuid.uuidString), "blocks": [["type": "paragraph", "text": "b"]]])
        #expect(second.change == nil)
        #expect(second.response["existing_page_id"]?.stringValue == id.uuidString)
        #expect(project.visibleChildren.count == 1)
        // The same name elsewhere is fine.
        let elsewhere = tools().run("create_page", ["title": "Model.swift", "blocks": [["type": "paragraph", "text": "c"]]])
        #expect(elsewhere.change != nil)
    }

    // MARK: - Project

    @Test func writesOutsideTheProjectAreRefused() throws {
        let old = repository.createPage(title: "Calculadora v1")
        let oldModel = repository.createPage(title: "ViewModel.swift", parent: old)
        let project = repository.createPage(title: "Calculadora v2")
        let inside = tools(project: project)

        let refused = inside.run("add_blocks", ["page": .string(oldModel.uuid.uuidString), "blocks": [["type": "paragraph", "text": "x"]]])
        #expect(refused.change == nil)
        #expect(refused.response["error"]?.stringValue?.contains("outside") == true)
        #expect(oldModel.orderedBlocks.isEmpty)

        // A title means the project's page, never the old one.
        #expect(inside.findPage("ViewModel.swift") == nil)

        // New pages go into the project by default.
        let created = inside.run("create_page", ["title": "ViewModel.swift", "blocks": [["type": "code", "language": "swift", "text": "final class ViewModel {}"]]])
        let page = try #require(created.change.flatMap { repository.page(with: $0.pageID) })
        #expect(page.parent?.uuid == project.uuid)
        #expect(inside.findPage("ViewModel.swift")?.uuid == page.uuid)

        // Moving a project page out of it is refused.
        let moved = inside.run("move_page", ["page": .string(page.uuid.uuidString), "parent": .string(old.uuid.uuidString)])
        #expect(moved.change == nil)
        #expect(page.parent?.uuid == project.uuid)
    }

    @Test func thePlanKeepsItsProject() throws {
        let id = UUID()
        let plan = try #require(JotPlan(args: ["steps": ["Model", "ViewModel"], "project": .string(id.uuidString)]))
        #expect(plan.project == id)
        #expect(plan.pendingList == "Model; ViewModel")
        let data = try JSONEncoder().encode(plan)
        #expect(try JSONDecoder().decode(JotPlan.self, from: data).project == id)
    }
}

/// The brakes, counted by the app.
struct JotBudgetTests {
    @Test func theSameCallTwiceIsRefused() {
        var budget = JotBudget()
        let args: JSONValue = ["page": "a", "blocks": [["type": "paragraph", "text": "x"]]]
        #expect(budget.admit("edit_block", args: args, target: "a") == nil)
        #expect(budget.admit("edit_block", args: args, target: "a") != nil)
        #expect(budget.steps == 1)
    }

    /// Checking is looking again: it's never refused after a change, only when it goes round in circles.
    @Test func whatChangedCanBeLookedAtAgain() {
        var budget = JotBudget()
        let page: JSONValue = ["page": "a"]
        #expect(budget.admit("read_page", args: page, target: nil) == nil)
        #expect(budget.admit("read_page", args: page, target: nil) == nil)
        #expect(budget.admit("read_page", args: page, target: nil) != nil)
        #expect(budget.admit("edit_block", args: ["block": "1", "text": "x"], target: "a") == nil)
        #expect(budget.admit("read_page", args: page, target: nil) == nil)
        #expect(budget.admit("read_page", args: page, target: nil) == nil)
        budget.lookAgain()
        #expect(budget.admit("read_page", args: page, target: nil) == nil)
        // The same button twice, and back to the same place.
        for _ in 0..<3 {
            #expect(budget.admit("press_button", args: ["button": "Next"], target: nil) == nil)
            #expect(budget.admit("open_place", args: ["place": "home"], target: nil) == nil)
        }
        // More can be added to a page once it was read again.
        #expect(budget.admit("add_blocks", args: ["blocks": ["1"]], target: "a") == nil)
        #expect(budget.admit("add_blocks", args: ["blocks": ["2"]], target: "a") != nil)
        #expect(budget.admit("read_page", args: page, target: nil) == nil)
        #expect(budget.admit("add_blocks", args: ["blocks": ["2"]], target: "a") == nil)
    }

    @Test func addingToTheSamePageTwiceIsRefused() {
        var budget = JotBudget()
        #expect(budget.admit("add_blocks", args: ["blocks": ["one"]], target: "p") == nil)
        #expect(budget.admit("add_blocks", args: ["blocks": ["two"]], target: "p")?.contains("write_page") == true)
        #expect(budget.admit("add_blocks", args: ["blocks": ["two"]], target: "q") == nil)
    }

    @Test func theBudgetEndsTheWork() {
        var budget = JotBudget()
        for index in 0..<JotBudget.maxSteps {
            #expect(budget.admit("read_page", args: ["page": .string("\(index)")], target: nil) == nil)
        }
        #expect(budget.isSpent)
        #expect(budget.admit("read_page", args: ["page": "late"], target: nil) != nil)
        // Plan bookkeeping is never refused.
        #expect(budget.admit("update_plan", args: [:], target: nil) == nil)

        var tokens = JotBudget()
        tokens.add(tokens: JotBudget.maxTokens)
        #expect(tokens.isSpent)
    }
}
