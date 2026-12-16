import Foundation
import SwiftData
import JotfolkCore
import Testing
@testable import JotfolkData

/// Code projects made of pages: recognised by their names, written by path, packed as a ZIP
/// or a Swift Playgrounds app, and unpacked again.
@MainActor
struct ProjectsTests {
    let container: ModelContainer
    let repository: PageRepository

    init() throws {
        container = try Persistence.makeContainer(inMemory: true)
        repository = PageRepository(context: container.mainContext)
    }

    /// Stored entries only, so the tests need no Compression framework.
    private let noInflate: ZipReader.Inflate = { _, _ in throw ZipReader.Failure.unsupported("") }

    // MARK: - Recognising

    @Test func pagesNamedLikeFilesMakeAProject() throws {
        let hub = repository.createPage(title: "Programación")
        repository.appendBlock(to: hub, text: "Mis proyectos")
        let calc = repository.createPage(title: "Calculadora v1", parent: hub)
        repository.appendBlock(to: calc, text: "Una calculadora.")
        let views = repository.createPage(title: "Views", parent: calc)
        let content = repository.createPage(title: "ContentView.swift", parent: views)
        repository.createPage(title: "README.md", parent: calc)
        let notes = repository.createPage(title: "Resumen:", parent: calc)
        repository.appendBlock(to: notes, text: "Lo que falta")

        #expect(repository.projectRoot(of: content)?.uuid == calc.uuid)
        #expect(repository.projectRoot(of: views)?.uuid == calc.uuid)
        #expect(repository.projectRoot(of: notes)?.uuid == calc.uuid)
        #expect(repository.projectRoot(of: hub) == nil)
        #expect(repository.isProjectRoot(calc))
        #expect(!repository.isProjectRoot(views))

        let tree = repository.projectTree(calc)
        #expect(tree.flatMap(\.flattened).map(\.path) == ["Views", "Views/ContentView.swift", "README.md", "Resumen-.md"])
        #expect(tree[0].isFolder)
        #expect(tree[0].children[0].fileType?.language == .swift)
        #expect(tree[2].role == .note)
    }

    @Test func ordinaryPagesAreNotProjects() {
        let page = repository.createPage(title: "Versión 2.0")
        repository.createPage(title: "Capítulo 1", parent: page)
        #expect(repository.projectRoot(of: page) == nil)
        #expect(repository.fileType(of: page) == nil)
    }

    // MARK: - Files

    @Test func filesAreWrittenByPathWithTheirFolders() throws {
        let root = repository.createPage(title: "App")
        let first = try repository.writeFile(at: "Sources/Model/Item.swift", text: "struct Item {}\n", in: root)
        #expect(first.created.map(\.title) == ["Sources", "Model", "Item.swift"])
        #expect(first.page.orderedBlocks.count == 1)
        #expect(first.page.orderedBlocks[0].type == .code)
        #expect(first.page.orderedBlocks[0].codeLanguage == .swift)
        #expect(repository.text(ofFile: first.page) == "struct Item {}\n")

        // Writing again rewrites the same page, never a copy.
        let second = try repository.writeFile(at: "sources/model/Item.swift", text: "struct Item { var name = \"\" }", in: root)
        #expect(second.created.isEmpty)
        #expect(second.page.uuid == first.page.uuid)
        #expect(repository.text(ofFile: second.page) == "struct Item { var name = \"\" }")
        #expect(repository.page(atPath: "Sources/Model/Item.swift", in: root)?.uuid == first.page.uuid)

        #expect(throws: ProjectError.self) { try repository.writeFile(at: "../out.txt", text: "", in: root) }
        #expect(throws: ProjectError.self) { try repository.writeFile(at: "Sources/Model/Item.swift/Inner.swift", text: "", in: root) }
    }

    @Test func markdownFilesAreBlocks() throws {
        let root = repository.createPage(title: "Docs")
        let readme = try repository.writeFile(at: "README.md", text: "# Docs\n\nUna **guía**.\n\n- uno\n- dos\n", in: root).page
        #expect(readme.orderedBlocks.map(\.type) == [.heading1, .paragraph, .bulleted, .bulleted], "\(readme.orderedBlocks.map(\.type))")
        #expect(repository.text(ofFile: readme) == "# Docs\n\nUna **guía**.\n\n- uno\n- dos\n", "\(repository.text(ofFile: readme).debugDescription)")
    }

    @Test func aFileInSeveralBlocksMergesIntoOne() {
        let page = repository.createPage(title: "main.py")
        repository.appendBlock(to: page, type: .code, text: "def a():\n    pass")
        repository.appendBlock(to: page, type: .code, text: "def b():\n    pass")
        #expect(!repository.isSingleFile(page))
        repository.mergeIntoOneFile(page)
        #expect(repository.isSingleFile(page))
        #expect(page.orderedBlocks[0].plainText == "def a():\n    pass\ndef b():\n    pass")
        #expect(page.orderedBlocks[0].codeLanguage == .python)
    }

    // MARK: - Templates and map

    @Test func templatesMakeWholeProjects() throws {
        let root = repository.createProject(from: .swiftUIApp, named: "Calculadora")
        #expect(root.icon == "folder")
        #expect(repository.isProjectRoot(root))
        let paths = repository.projectFiles(root).map(\.path)
        #expect(paths == ["Model/Counter.swift", "Views/ContentView.swift", "CalculadoraApp.swift", "Package.swift", "README.md"])
        let summary = repository.summary(of: root)
        #expect(summary.kind == .swiftUIApp)
        #expect(summary.fileCount == 5)
        #expect(summary.folderCount == 2)
        #expect(summary.languages.first?.label == "Swift")
        let content = try #require(summary.index.files.first { $0.path == "Views/ContentView.swift" })
        #expect(content.uses == ["Model/Counter.swift"])
        #expect(content.symbols.map(\.signature) == ["struct ContentView"])
    }

    @Test func readmeIsWrittenFromTheFiles() throws {
        let root = repository.createProject(from: .web, named: "Mi web")
        let readme = try #require(repository.writeReadme(for: root))
        #expect(readme.title == "README.md")
        #expect(repository.projectFiles(root).filter { $0.path == "README.md" }.count == 1)
        #expect(repository.text(ofFile: readme).contains("Página web · 4 archivos"))
    }

    // MARK: - Export and import

    @Test func exportsAZipAndAPlayground() throws {
        let root = repository.createProject(from: .swiftUIApp, named: "Calculadora")
        let zip = repository.exportArchive(of: root)
        #expect(zip.filename == "Calculadora.zip")
        #expect(zip.fileCount == 5)
        let reader = try ZipReader(data: zip.data)
        #expect(reader.files.map(\.path).contains("Calculadora/Views/ContentView.swift"))

        let playground = repository.exportArchive(of: root, asPlayground: true)
        #expect(playground.filename == "Calculadora.swiftpm.zip")
        let files = try ZipReader(data: playground.data).files
        let manifest = try #require(files.first { $0.path == "Calculadora.swiftpm/Package.swift" })
        let text = String(decoding: try ZipReader(data: playground.data).contents(of: manifest, inflate: noInflate), as: UTF8.self)
        #expect(PlaygroundManifest.isPlayground(text))
    }

    @Test func aPlaygroundGetsItsManifestWhenTheProjectHasNone() throws {
        let root = repository.createPage(title: "Notas")
        try repository.writeFile(at: "NotasApp.swift", text: "import SwiftUI\n@main struct NotasApp: App { var body: some Scene { WindowGroup { Text(\"Hola\") } } }\n", in: root)
        try repository.writeFile(at: "Package.swift", text: "// swift-tools-version: 5.9\nimport PackageDescription\nlet package = Package(name: \"x\")\n", in: root)
        let archive = repository.exportArchive(of: root, asPlayground: true)
        let reader = try ZipReader(data: archive.data)
        let manifest = try #require(reader.files.first { $0.path == "Notas.swiftpm/Package.swift" })
        let text = String(decoding: try reader.contents(of: manifest, inflate: noInflate), as: UTF8.self)
        #expect(PlaygroundManifest.isPlayground(text))
        // No README of its own: one is written from the files.
        #expect(reader.files.contains { $0.path == "Notas.swiftpm/README.md" })
    }

    @Test func importsAZipAsAProject() throws {
        var writer = ZipWriter()
        writer.add("Juego/index.html", text: "<h1>Hola</h1>\n")
        writer.add("Juego/js/app.js", text: "function start() {}\n")
        writer.add("Juego/README.md", text: "# Juego\n\nUn juego.\n")
        writer.add("Juego/node_modules/lib/index.js", text: "skip me")
        writer.add("Juego/.DS_Store", Data([0, 0, 1]))
        writer.add("Juego/logo.bin", Data([0, 159, 146, 150]))
        writer.add("Juego/Podfile.lock", text: "PODS: []\n")
        let result = try repository.importProject(zip: writer.archive(), named: "Archivo", inflate: noInflate)
        #expect(result.root.title == "Juego")
        #expect(result.fileCount == 4)
        #expect(result.skipped == ["logo.bin"])
        #expect(repository.projectFiles(result.root).map(\.path) == ["js/app.js", "index.html", "Podfile.lock", "README.md"])
        #expect(repository.isProjectRoot(result.root))
        let script = try #require(repository.page(atPath: "js/app.js", in: result.root))
        #expect(script.orderedBlocks.first?.codeLanguage == .javascript)
        #expect(repository.summary(of: result.root).kind == .web)
    }

    // MARK: - The sample

    @Test func sampleCalculatorIsAProjectThatExportsAsAPlayground() throws {
        SampleContent.seedProject(using: repository)
        let root = try #require(repository.page(with: SampleContent.IDs.project))
        #expect(repository.isProjectRoot(root))
        let paths = Set(repository.projectFiles(root).map(\.path))
        #expect(paths.isSuperset(of: ["Package.swift", "CalculadoraApp.swift", "Views/ContentView.swift", "Views/KeyButton.swift", "Model/Calculator.swift", "README.md"]))
        // Every file reads back exactly as it was written.
        for file in SampleContent.projectFiles {
            let page = try #require(repository.page(atPath: file.path, in: root))
            #expect(repository.text(ofFile: page) == file.text, "\(file.path)")
            #expect(repository.isSingleFile(page))
        }
        let summary = repository.summary(of: root)
        #expect(summary.kind == .swiftUIApp)
        #expect(summary.languages.first?.label == "Swift")
        #expect(summary.index.files.first { $0.path == "Views/ContentView.swift" }?.uses.contains("Model/Calculator.swift") == true)

        let archive = repository.exportArchive(of: root, asPlayground: true)
        #expect(archive.filename == "Calculadora.swiftpm.zip")
        // Left where a build check can unpack it and compile it with Xcode.
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(archive.filename)
        try archive.data.write(to: url)
        print("Sample playground written to \(url.path)")
    }

    // MARK: - Restore points

    @Test func restoringPutsTheFilesBackAsTheyWere() throws {
        let root = repository.createProject(from: .web, named: "Gotas")
        let before = repository.projectSnapshotFiles(root)
        #expect(before.keys.contains("index.html"))

        // Changed, added and removed after the point.
        _ = try repository.writeFile(at: "script.js", text: "console.log('nuevo')", in: root)
        _ = try repository.writeFile(at: "extra/notes.txt", text: "hola", in: root)
        let styles = try #require(repository.page(atPath: "styles.css", in: root))
        repository.trash(styles)
        let changes = ProjectFileChange.between(before, repository.projectSnapshotFiles(root))
        #expect(Set(changes.map(\.path)) == ["script.js", "extra/notes.txt", "styles.css"])

        let count = repository.restore(before, in: root)
        #expect(count == 3)
        #expect(repository.projectSnapshotFiles(root) == before)
    }

    @Test func oneFileCanGoBackAlone() throws {
        let root = repository.createProject(from: .python, named: "Script")
        let old = repository.projectSnapshotFiles(root)["main.py"]
        _ = try repository.writeFile(at: "main.py", text: "print('otro')", in: root)
        #expect(repository.restoreFile("main.py", to: old, in: root))
        #expect(repository.projectSnapshotFiles(root)["main.py"] == old)
        // A file that wasn't there goes to the trash.
        _ = try repository.writeFile(at: "nuevo.py", text: "x = 1", in: root)
        #expect(repository.restoreFile("nuevo.py", to: nil, in: root))
        #expect(repository.page(atPath: "nuevo.py", in: root) == nil)
    }

    @Test func theWebEntryIsIndexFirst() throws {
        let root = repository.createProject(from: .web, named: "Sitio")
        #expect(repository.webEntry(of: root) == "index.html")
        _ = try repository.writeFile(at: "juegos/snake.html", text: "<p>snake</p>", in: root)
        #expect(repository.webEntry(of: root, path: "juegos/snake.html") == "juegos/snake.html")
        #expect(repository.hasWebPage(root))
        let swift = repository.createProject(from: .swiftUIApp, named: "App")
        #expect(!repository.hasWebPage(swift))
        #expect(repository.webEntry(of: swift) == nil)
    }

    @Test func sampleWebProjectOpensAtItsIndex() throws {
        SampleContent.seedWebProject(using: repository)
        let root = try #require(repository.page(with: SampleContent.IDs.webProject))
        #expect(repository.isProjectRoot(root))
        #expect(repository.hasWebPage(root))
        #expect(repository.webEntry(of: root) == "index.html")
        let files = repository.projectWebFiles(root)
        #expect(Set(files.keys) == ["index.html", "styles.css", "js/paint.js", "README.md"])
        let html = String(decoding: try #require(files["index.html"]), as: UTF8.self)
        #expect(html.contains("js/paint.js") && html.contains("styles.css"))
        let page = try #require(repository.page(atPath: "js/paint.js", in: root))
        #expect(repository.projectPath(of: page, in: root) == "js/paint.js")
    }
}
