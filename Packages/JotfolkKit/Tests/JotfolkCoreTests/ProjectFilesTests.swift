import Foundation
import Testing
@testable import JotfolkCore

/// Files known by their names, the map of a project's code, and the archives it travels in.
struct ProjectFilesTests {
    // MARK: - File types

    @Test func knowsCodeAndDocumentNames() {
        #expect(FileType(fileName: "ContentView.swift")?.language == .swift)
        #expect(FileType(fileName: "ContentView.swift")?.baseName == "ContentView")
        #expect(FileType(fileName: "main.py")?.kind == .code)
        #expect(FileType(fileName: "index.html")?.language == .html)
        #expect(FileType(fileName: "styles.SCSS")?.language == .css)
        #expect(FileType(fileName: "README.md")?.kind == .markdown)
        #expect(FileType(fileName: "foto.JPG")?.kind == .image)
        #expect(FileType(fileName: "Package.swift")?.label == "Swift Package")
        #expect(FileType(fileName: "Makefile")?.language == .shell)
        #expect(FileType(fileName: ".gitignore")?.kind == .text)
        #expect(FileType(fileName: "main.c")?.language == .c)
    }

    @Test func ordinaryTitlesAreNotFiles() {
        for title in ["Versión 2.0", "Dr. López", "Capítulo 3.c", "Plan", ".swift", "notas .md", "Ensayo.docx", "1.5", "Fisiología · Tema 3"] {
            #expect(FileType(fileName: title) == nil, "\(title)")
        }
    }

    @Test func insideAProjectAnyShortExtensionIsAFile() {
        #expect(FileType(projectFileName: "Podfile.lock")?.kind == .text)
        #expect(FileType(projectFileName: ".swiftlint")?.kind == .text)
        #expect(FileType(projectFileName: "notes") == nil)
        #expect(FileType(projectFileName: "Mis notas") == nil)
        #expect(FileType(projectFileName: "App.swift")?.language == .swift)
    }

    @Test func pathsStayInside() {
        #expect(ProjectPath.components("/Sources//App.swift") == ["Sources", "App.swift"])
        #expect(ProjectPath.components("./a/./b.txt") == ["a", "b.txt"])
        #expect(ProjectPath.components("../secret") == nil)
        #expect(ProjectPath.components("a\\b.swift") == ["a", "b.swift"])
        #expect(ProjectPath.safeName("Mi app: v2/3?") == "Mi app- v2-3-")
        #expect(ProjectPath.safeName("  ") == "Untitled")
    }

    // MARK: - Index

    @Test func indexesSwiftDeclarations() {
        let code = """
        import SwiftUI

        /// The calculator.
        @Observable
        final class CalculatorViewModel {
            private(set) var display = "0"
            init() {}
            func tap(_ key: Key) { }
            /* func commented() {} */
            @MainActor static func reset() {}
        }

        enum Key: String { case one }
        extension Key: Identifiable { var id: String { rawValue } }
        @main struct CalcApp: App { var body: some Scene { WindowGroup { Text("") } } }
        """
        let symbols = ProjectIndex.symbols(in: code, language: .swift)
        #expect(symbols.map(\.signature) == [
            "class CalculatorViewModel", "init", "func tap", "func reset", "enum Key", "extension Key", "struct CalcApp",
        ])
        #expect(symbols.first?.line == 5)
        #expect(symbols.first?.kind == .type)
        #expect(symbols.first { $0.name == "Key" && $0.keyword == "extension" }?.kind == .extension)
    }

    @Test func indexesOtherLanguages() {
        let python = "class Greeter:\n    def hello(self):\n        pass\n\nasync def main():\n    # def hidden(): pass\n    pass\n"
        #expect(ProjectIndex.symbols(in: python, language: .python).map(\.name) == ["Greeter", "hello", "main"])
        let js = "export default function App() {}\nconst add = (a, b) => a + b;\nclass Store {}\n"
        #expect(ProjectIndex.symbols(in: js, language: .javascript).map(\.name) == ["App", "add", "Store"])
        let go = "package main\nfunc (s *Server) Start() {}\ntype Server struct {}\n"
        #expect(ProjectIndex.symbols(in: go, language: .go).map(\.name) == ["Start", "Server"])
        let markdown = "# Calculadora\n\nTexto\n\n## Cómo abrirlo ##\n"
        #expect(ProjectIndex.symbols(in: markdown, language: nil, path: "README.md").map(\.signature) == ["# Calculadora", "## Cómo abrirlo"])
    }

    @Test func linksFilesThatUseEachOther() {
        let index = ProjectIndex(files: [
            (path: "Views/ContentView.swift", text: "struct ContentView: View {\n    @State var model = CalculatorViewModel()\n}\n", language: .swift),
            (path: "Model/CalculatorViewModel.swift", text: "final class CalculatorViewModel {\n    var display = \"0\"\n}", language: .swift),
            (path: "README.md", text: "# Calc\n", language: nil),
        ])
        #expect(index.files[0].uses == ["Model/CalculatorViewModel.swift"])
        #expect(index.files[1].uses.isEmpty)
        #expect(index.files[0].lines == 3)
        #expect(index.files[1].lines == 3)
        #expect(index.totalLines == 7)
        #expect(index.symbolCount == 2)
        #expect(index.outline().contains("Views/ContentView.swift — 3 lines: struct ContentView (L1) · uses Model/CalculatorViewModel.swift"))
    }

    @Test func countsLines() {
        #expect(ProjectIndex.lineCount("") == 0)
        #expect(ProjectIndex.lineCount("a") == 1)
        #expect(ProjectIndex.lineCount("a\nb\n") == 2)
        #expect(ProjectIndex.lineCount("a\n\nb") == 3)
    }

    // MARK: - ZIP

    @Test func zipRoundTrips() throws {
        var writer = ZipWriter(date: Date(timeIntervalSince1970: 1_800_000_000))
        writer.add("Calculadora/Views/ContentView.swift", text: "struct ContentView {}\n")
        writer.add("Calculadora/README.md", text: "# Calculadora · ñ\n")
        writer.add("Calculadora/Views/Botón.swift", Data([0, 1, 2, 255]))
        let reader = try ZipReader(data: writer.archive())
        #expect(reader.entries.map(\.path) == [
            "Calculadora/", "Calculadora/Views/", "Calculadora/Views/ContentView.swift", "Calculadora/README.md", "Calculadora/Views/Botón.swift",
        ])
        let readme = try #require(reader.files.first { $0.path.hasSuffix("README.md") })
        let text = try reader.contents(of: readme) { _, _ in Data() }
        #expect(String(decoding: text, as: UTF8.self) == "# Calculadora · ñ\n")
        let binary = try #require(reader.files.last)
        #expect(try reader.contents(of: binary) { _, _ in Data() } == Data([0, 1, 2, 255]))
    }

    @Test func crcMatchesTheStandard() {
        #expect(ZipWriter.crc32(Data("123456789".utf8)) == 0xCBF4_3926)
        #expect(ZipWriter.crc32(Data()) == 0)
    }

    // MARK: - Templates

    @Test func templatesAreWhole() {
        let app = ProjectTemplate.swiftUIApp.files(named: "Mi app de notas")
        #expect(app.map(\.path) == ["Package.swift", "MiAppDeNotasApp.swift", "Views/ContentView.swift", "Model/Counter.swift", "README.md"])
        #expect(app[0].text.contains("name: \"Mi app de notas\""))
        #expect(app[0].text.contains("com.jotfolk.miappdenotas"))
        #expect(PlaygroundManifest.isPlayground(app[0].text))
        #expect(app[1].text.contains("struct MiAppDeNotasApp: App"))
        #expect(ProjectKind.detect(app.map { ($0.path, $0.text) }) == .swiftUIApp)
        for file in app where file.path.hasSuffix(".swift") {
            #expect(CodeCheck.check(file.text, language: .swift).isComplete, "\(file.path)")
        }
        #expect(ProjectKind.detect(ProjectTemplate.web.files(named: "Web").map { ($0.path, $0.text) }) == .web)
        #expect(ProjectKind.detect(ProjectTemplate.python.files(named: "Script").map { ($0.path, $0.text) }) == .python)
        #expect(ProjectTemplate.typeName("2048 juego") == "App2048Juego")
        #expect(ProjectTemplate.typeName("¡Ñandú!") == "Nandu")
    }

    @Test func generatedReadmeDescribesEachFile() {
        let index = ProjectIndex(files: [
            (path: "CalcApp.swift", text: "@main struct CalcApp: App {}\n", language: .swift),
            (path: "Model.swift", text: "struct Model {\n  func add() {}\n  func clear() {}\n}\n", language: .swift),
        ])
        let readme = ProjectReadme.generated(name: "Calc", kind: .swiftUIApp, index: index)
        #expect(readme.hasPrefix("# Calc\n\nApp SwiftUI · 2 archivos · 5 líneas"))
        #expect(readme.contains("- `Model.swift` — declara `struct Model`; 2 funciones."))
        #expect(readme.contains("Calc.swiftpm"))
    }
}
