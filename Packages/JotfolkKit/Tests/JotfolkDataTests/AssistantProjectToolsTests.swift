import Foundation
import SwiftData
import JotfolkCore
import Testing
@testable import JotfolkData

/// The assistant works on code projects by path: it reads the map, reads one file, and writes
/// files whole, in place, inside the job's project.
@MainActor
struct AssistantProjectToolsTests {
    let container: ModelContainer
    let repository: PageRepository

    init() throws {
        container = try Persistence.makeContainer(inMemory: true)
        repository = PageRepository(context: container.mainContext)
    }

    private func tools(open: Page? = nil, project: Page? = nil) -> AssistantTools {
        AssistantTools(repository: repository, openPageID: open?.uuid, project: project?.uuid)
    }

    /// The person asked from inside a project: whatever the model understood, it lands there.
    @Test func nothingIsMadeOutsideTheProjectItWasAskedFrom() throws {
        let mine = repository.createProject(from: .web, named: "Mi web"), course = repository.createPage(title: "Curso de fotografía")
        let other = repository.createProject(from: .web, named: "Otra")
        var tools = tools(open: mine, project: mine)
        tools.isInRoom = true
        let pages = repository.livePages().count
        for (name, args) in [("create_page", ["title": "Web del curso", "parent": .string(course.uuid.uuidString)]), ("make_folder", ["title": "Web"]), ("create_database", ["title": "Lecciones"]), ("make_spreadsheet", ["title": "Plan"])] as [(String, JSONValue)] {
            #expect(tools.run(name, args).response["error"]?.stringValue?.contains("Mi web") == true, "\(name)")
        }
        #expect(tools.run("write_file", ["project": .string(other.uuid.uuidString), "path": "index.html", "content": "<p>x</p>"]).response["error"] != nil)
        #expect(tools.run("write_page", ["page": .string(course.uuid.uuidString), "blocks": [["type": "paragraph", "text": "x"]]]).response["error"] != nil)
        #expect(repository.livePages().count == pages)
        // Without saying which project, and its own files, it's this one.
        #expect(tools.run("write_file", ["path": "index.html", "content": "<h1>Nueva</h1>"]).response["error"] == nil)
        #expect(tools.run("write_file", ["path": "js/app.js", "content": "let a = 1"]).response["created_page_id"] != nil)
        let index = try #require(repository.page(atPath: "index.html", in: mine))
        #expect(repository.text(ofFile: index).contains("Nueva"))
        // A to-do asked for from there is still a to-do, not a line in the project.
        #expect(tools.run("create_task", ["text": "Enseñarla a Lucía"]).response["error"] == nil)
        #expect(mine.orderedBlocks.isEmpty)
    }

    /// Asked from the project itself, its files don't ask one by one; from anywhere else they do.
    @Test func aProjectOnScreenIsOpenWithItsFiles() throws {
        let root = repository.createProject(from: .swiftUIApp, named: "Reloj"), other = repository.createPage(title: "Otra")
        let file = try #require(repository.page(atPath: "Views/ContentView.swift", in: root)), sibling = try #require(repository.page(atPath: "README.md", in: root))
        let args: JSONValue = ["project": .string(root.uuid.uuidString), "path": "Views/ContentView.swift", "content": "struct A {}"]
        #expect(tools(open: root).permission(for: "write_file", args) == nil)
        #expect(tools(open: file.parent).permission(for: "write_file", args) == nil)
        #expect(tools(open: file).permission(for: "write_file", args) == nil)
        #expect(tools(open: sibling).permission(for: "write_file", args) != nil)
        #expect(tools(open: other).permission(for: "write_file", args) != nil)
        #expect(tools().permission(for: "write_file", args) != nil)
        #expect(tools(open: root).permission(for: "trash_page", ["page": .string(file.uuid.uuidString)]) != nil)
    }

    @Test func writesANewProjectFileByFile() throws {
        let root = repository.createPage(title: "Calculadora v3")
        let tools = tools(project: root)
        let model = tools.run("write_file", ["path": "Model/Calculator.swift", "content": "```swift\nstruct Calculator {\n    func add(_ a: Int, _ b: Int) -> Int { a + b }\n}\n```"])
        #expect(model.response["check"]?["complete"]?.boolValue == true)
        #expect(model.response["created_page_id"] != nil)
        #expect(model.change?.kind == .createdPage)
        #expect(model.change?.createdPageIDs.count == 2) // the folder and the file

        let view = tools.run("write_file", ["path": "ContentView.swift", "content": "struct ContentView {\n    let calculator = Calculator()\n}\n"])
        #expect(view.response["check"]?["complete"]?.boolValue == true)

        let tree = tools.run("project_tree", [:])
        #expect(tree.response["project_id"]?.stringValue == root.uuid.uuidString)
        let map = tree.response["map"]?.stringValue ?? ""
        #expect(map.contains("Model/Calculator.swift — 3 lines: struct Calculator (L1), func add (L2)"))
        #expect(map.contains("ContentView.swift — 3 lines: struct ContentView (L1) · uses Model/Calculator.swift"))
        #expect(tree.response["files"]?.arrayValue?.count == 3)
    }

    @Test func rewritingAFileChangesItInPlaceWithUndo() throws {
        let root = repository.createProject(from: .python, named: "Script")
        let tools = tools(project: root)
        let outcome = tools.run("write_file", ["path": "main.py", "content": "def main():\n    print(\"hola\")\n"])
        #expect(outcome.response["page_id"] != nil)
        #expect(outcome.change?.kind == .editedPage)
        #expect(outcome.response["check"]?["complete"]?.boolValue == true)
        #expect(repository.projectFiles(root).filter { $0.path == "main.py" }.count == 1)

        let read = tools.run("read_file", ["path": "main.py"])
        #expect(read.response["content"]?.stringValue == "def main():\n    print(\"hola\")\n")
        #expect(read.response["declares"]?.stringValue == "def main (L1)")

        if let change = outcome.change { tools.undo(change) }
        let page = try #require(repository.page(atPath: "main.py", in: root))
        #expect(repository.text(ofFile: page).contains("argparse"))
    }

    /// A long file comes in pieces, each one after the last, and undoing takes back only its own.
    @Test func aFileIsWrittenInPieces() throws {
        let root = repository.createPage(title: "Atlas")
        let tools = tools(project: root)
        _ = tools.run("write_file", ["path": "app.js", "content": "const a = 1;"])
        let middle = tools.run("write_file", ["path": "app.js", "content": "const b = 2;", "append": true, "more": true])
        #expect(middle.response["check"]?["complete"]?.boolValue == false)
        let last = tools.run("write_file", ["path": "app.js", "content": "const c = 3;", "append": true])
        let page = try #require(repository.page(atPath: "app.js", in: root))
        #expect(repository.text(ofFile: page) == "const a = 1;\nconst b = 2;\nconst c = 3;")
        #expect(last.response["lines"]?.intValue == 3)
        #expect(root.visibleChildren.count == 1)
    }

    @Test func aBrokenFileIsReportedNotJudgedByEye() {
        let root = repository.createPage(title: "App")
        let outcome = tools(project: root).run("write_file", ["path": "App.swift", "content": "struct App {\n    func run() {\n"])
        #expect(outcome.response["check"]?["complete"]?.boolValue == false)
    }

    @Test func readsPartsOfALongFile() throws {
        let root = repository.createPage(title: "Long")
        let text = (1...10).map { "line \($0)" }.joined(separator: "\n")
        try repository.writeFile(at: "notes.txt", text: text, in: root)
        let read = tools(project: root).run("read_file", ["path": "notes.txt", "from_line": 3, "to_line": 4])
        #expect(read.response["content"]?.stringValue == "line 3\nline 4")
        #expect(read.response["range"]?.stringValue == "lines 3–4")
        let missing = tools(project: root).run("read_file", ["path": "nope.swift"])
        #expect(missing.response["error"]?.stringValue?.contains("notes.txt") == true)
    }

    @Test func writesStayInsideTheJobsProject() {
        let mine = repository.createPage(title: "Mine")
        let other = repository.createProject(from: .web, named: "Other")
        let outcome = tools(project: mine).run("write_file", ["project": .string(other.uuid.uuidString), "path": "index.html", "content": "<p>hi</p>"])
        #expect(outcome.response["error"]?.stringValue?.contains("outside this job's project") == true)
    }

    @Test func rewritingSomeoneElsesFileAsks() {
        let root = repository.createProject(from: .web, named: "Web")
        let tools = tools()
        let ask = tools.permission(for: "write_file", ["project": .string(root.uuid.uuidString), "path": "index.html", "content": "<p></p>"])
        #expect(ask?.action == AssistantPermissionRequest.Action.editPage)
        let create = tools.permission(for: "write_file", ["project": .string(root.uuid.uuidString), "path": "about.html", "content": "<p></p>"])
        #expect(create == nil)
    }

    @Test func theOpenFileTellsTheModelItsProject() throws {
        let root = repository.createProject(from: .swiftUIApp, named: "Calc")
        let file = try #require(repository.page(atPath: "Views/ContentView.swift", in: root))
        let context = tools(open: file).context()
        #expect(context.contains("part of the code project “Calc”"))
        // Without naming a project, the open file's project is used.
        let tree = tools(open: file).run("project_tree", [:])
        #expect(tree.response["title"]?.stringValue == "Calc")
    }
}
