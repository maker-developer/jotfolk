import Testing
@testable import JotfolkCore

struct MarkdownBlocksTests {
    @Test func aWholePageInOneBlockBecomesBlocks() {
        let text = """
        ## Raíces, Troncos y Ramas

        - **Raíces (C5–T1)**: uniones medulares.
        - **Troncos**: superior (C5–C6), medio (C7).
        ### Ramas
        1. Musculocutáneo
        2. Radial
        - [ ] Repasar el mediano
        > Ojo con el cubital
        """
        let lines = MarkdownBlocks.lines(text)
        #expect(lines.map(\.type) == [.heading2, .bulleted, .bulleted, .heading3, .numbered, .numbered, .todo, .quote])
        #expect(lines[0].text == "Raíces, Troncos y Ramas")
        #expect(lines[1].text == "Raíces (C5–T1): uniones medulares.")
        #expect(lines[1].rich.allHave(.bold, in: 0..<14))
        #expect(!lines[1].rich.allHave(.bold, in: 14..<16))
        #expect(lines[4].text == "Musculocutáneo")
        #expect(lines[6].text == "Repasar el mediano")
    }

    @Test func aBulletedSpecLosesItsDoubledDash() {
        let lines = MarkdownBlocks.lines("- **Lateral**: nervio musculocutáneo", as: .bulleted)
        #expect(lines.count == 1)
        #expect(lines[0].type == .bulleted)
        #expect(lines[0].text == "Lateral: nervio musculocutáneo")
    }

    @Test func plainLinesKeepTheSpecType() {
        let lines = MarkdownBlocks.lines("Uno\nDos", as: .bulleted)
        #expect(lines.map(\.type) == [.bulleted, .bulleted])
        let heading = MarkdownBlocks.lines("Título\nTexto", as: .heading2)
        #expect(heading.map(\.type) == [.heading2, .paragraph])
    }

    @Test func inlineMarks() {
        let (text, rich) = MarkdownBlocks.inline("El *nervio* ==mediano== y ~~el radial~~ [ver](https://x.com)")
        #expect(text == "El nervio mediano y el radial ver")
        #expect(rich.allHave(.italic, in: 3..<9))
        #expect(rich.allHave(.highlight, in: 10..<17))
        #expect(rich.allHave(.strikethrough, in: 20..<29))
    }

    @Test func symbolsThatAreNotFormattingStay() {
        #expect(MarkdownBlocks.inline("2 * 3 * 4").0 == "2 * 3 * 4")
        #expect(MarkdownBlocks.inline("snake_case_name").0 == "snake_case_name")
        #expect(MarkdownBlocks.inline("C5–T1 → mano caída").1.isEmpty)
    }

    @Test func nestedListsIndent() {
        let lines = MarkdownBlocks.lines("- Fascículos\n  - Lateral\n    - Musculocutáneo")
        #expect(lines.map(\.indent) == [0, 1, 2])
    }

    @Test func tablesAndCodeStayWhole() {
        let lines = MarkdownBlocks.lines("Intro\n| a | b |\n|---|---|\n| 1 | 2 |\n```\nlet x = 1\n```")
        #expect(lines.map(\.type) == [.paragraph, .table, .code])
        #expect(lines[1].text == "| a | b |\n|---|---|\n| 1 | 2 |")
        #expect(lines[2].text == "let x = 1")
    }

    @Test func detectsMarkdown() {
        #expect(MarkdownBlocks.containsMarkdown("## Raíces"))
        #expect(MarkdownBlocks.containsMarkdown("- **Raíces**"))
        #expect(!MarkdownBlocks.containsMarkdown("Raíces del plexo braquial"))
    }
}
