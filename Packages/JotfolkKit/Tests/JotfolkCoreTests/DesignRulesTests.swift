import Foundation
import Testing

// Jotfolk looks like one hand made it because everything is on the same few steps
// (`JotfolkDesign`: `Theme`, `Hue`). These read the app's own code and fail on any number written
// by hand, naming the file and the line, so no screen can wander off again.

@Suite struct DesignRulesTests {
    private struct Line { let file: String, number: Int, text: String }

    private static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// Drawings, characters and what people make (a slide, a board, a printed page) aren't interface.
    private static let drawn = [
        "Ink.swift", "Art.swift", "InkScenes.swift", "Gouache.swift", "FormatFace.swift", "TabIcon.swift", "Celebration.swift", "MapCanvas.swift",
        "BoardPainter.swift", "BoardTools.swift", "BoardView.swift", "BoardScreen.swift", "BoardDock.swift", "MathView.swift",
        "/Slides/", "SampleSites.swift", "PaperSetupSheet.swift", "PaperScreen.swift", "PaperPDF.swift", "PaperFigures.swift", "PaperDemo.swift", "PaperPainter.swift",
    ]
    /// What moves in its own way: the agents' bodies, a picture being uncovered, a refused code.
    private static let alive = drawn + ["AgentStage.swift", "AssistantWebViews.swift", "SignInScreen.swift"]

    private static let lines: [Line] = {
        let app = root.appending(path: "Jotfolk")
        let files = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        return files.flatMap { file in
            let name = file.path().replacingOccurrences(of: root.path(), with: "")
            return ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n", omittingEmptySubsequences: false).enumerated()
                .map { Line(file: name, number: $0.offset + 1, text: String($0.element)) }
        }
    }()

    private func found(_ pattern: String, except files: [String]) throws -> [String] {
        let rule = try Regex(pattern)
        return Self.lines.filter { line in !files.contains { line.file.contains($0) } && line.text.contains(rule) && !line.text.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .map { "\($0.file):\($0.number) \($0.text.trimmingCharacters(in: .whitespaces).prefix(110))" }
    }

    @Test func theCodeIsRead() { #expect(Self.lines.count > 20_000) }

    @Test func cornersAreOneOfFive() throws {
        #expect(try found(#"cornerRadius: [0-9]"#, except: Self.drawn) == [])
    }

    @Test func lettersOfAFixedSizeAreOneOfSeven() throws {
        #expect(try found(#"system\(size: [0-9]"#, except: Self.drawn) == [])
    }

    @Test func movementsAreOneOfFour() throws {
        #expect(try found(#"\.(spring|smooth|snappy|bouncy|easeInOut|easeOut|easeIn|timingCurve)\((duration|response|[0-9])"#, except: Self.alive) == [])
    }

    @Test func shadowsAreOneOfTwo() throws {
        // The one left is light, not height: a drawer's edge as it's pulled.
        #expect(try found(#"\)\.shadow\(|^\s*\.shadow\("#, except: Self.drawn + ["AssistantDrawer.swift"]) == [])
    }

    @Test func colorsComeFromTheTheme() throws {
        #expect(try found(#"0x[0-9A-Fa-f]{6}\b"#, except: Self.drawn) == [])
    }

    /// Glass in the page's own color looks like a white strip, not like glass.
    @Test func glassIsNotPaintedLikeThePage() throws {
        #expect(try found(#"tint\(Theme\.(page|paper)"#, except: []) == [])
    }

    /// The tools at a page's foot float on glass (`PageFoot`), never on a strip of their own.
    @Test func toolsAtTheFootFloatOnGlass() {
        for file in ["SheetScreen.swift", "DatabaseScreen.swift", "DeckScreen.swift", "PaperTools.swift"] {
            #expect(Self.lines.contains { $0.file.hasSuffix("/" + file) && $0.text.contains("PageFoot") }, "\(file)")
        }
        let strips = Self.lines.filter { $0.file.hasSuffix("/DatabaseBars.swift") && $0.text.contains(/background\(Theme\.(page|paper)/) }
        #expect(strips.isEmpty)
    }

    @Test func datesFollowTheLanguage() throws {
        #expect(try found(#"\.dateTime\b"#, except: []) == [])
    }
}
