import Foundation
import Testing
@testable import JotfolkCore

/// The files of an export, held in memory.
private struct MemoryFiles: NotionImport.Files {
    var files: [String: Data]
    var paths: [String] { Array(files.keys) }
    func data(at path: String) throws -> Data {
        guard let data = files[path] else { throw CocoaError(.fileNoSuchFile) }
        return data
    }
}

private func export(_ files: [String: String], binary: [String: Data] = [:]) -> MemoryFiles {
    var all = files.mapValues { Data($0.utf8) }
    for (path, data) in binary { all[path] = data }
    return MemoryFiles(files: all)
}

private let hubID = "0123456789abcdef0123456789abcdef"
private let classID = "11111111111111111111111111111111"
private let dbID = "22222222222222222222222222222222"
private let rowID = "33333333333333333333333333333333"

/// A small but typical export: a hub page with a subpage, an inline database with rows, a
/// picture, a callout, an equation, a table and a code block.
private func sampleExport() -> MemoryFiles {
    export([
        "Universidad \(hubID).md": """
        # Universidad

        Mis apuntes de **primer año**.

        ## Asignaturas

        [Fisiología](Universidad%20\(hubID)/Fisiolog%C3%ADa%20\(classID).md)

        [Exámenes](Universidad%20\(hubID)/Ex%C3%A1menes%20\(dbID).csv)

        <aside>
        💡 Repasar cada **domingo**.

        </aside>

        - Tarea
            - Subtarea
        - [ ] Comprar libro
        - [x] Matrícula

        $$
        E = mc^2
        $$

        | Día | Hora |
        | --- | --- |
        | Lunes | 9:00 |

        ---

        ```swift
        let a = 1
        ```

        Primera línea
        segunda línea

        https://www.notion.so

        ![](Universidad%20\(hubID)/corazon.png)

        ![](Universidad%20\(hubID)/falta.png)
        """,
        "Universidad \(hubID)/Fisiología \(classID).md": """
        # Fisiología

        # Tema 1

        ### Detalle
        """,
        "Universidad \(hubID)/Exámenes \(dbID).csv": "Nombre,Fecha,Estado,Nota,Hecho\nParcial,\"December 12, 2026\",Done,8.5,Yes\n",
        "Universidad \(hubID)/Exámenes \(dbID)_all.csv": """
        \u{FEFF}Nombre,Fecha,Estado,Nota,Hecho,Temas,Notas
        Parcial,"December 12, 2026",Done,8.5,Yes,"Cardio, Renal","Con calma, sin prisa"
        Final,"January 20, 2027 → January 21, 2027",Not started,,No,Cardio,
        Recuperación,"February 3, 2027",In progress,"1,200",No,"Renal, Neuro","Línea uno
        línea dos"
        """,
        "Universidad \(hubID)/Exámenes \(dbID)/Parcial \(rowID).md": """
        # Parcial

        Fecha: December 12, 2026
        Estado: Done

        Llevar **calculadora**.
        """,
    ], binary: ["Universidad \(hubID)/corazon.png": Data([0x89, 0x50, 0x4E, 0x47])])
}

struct NotionImportTests {
    @Test func namesLoseTheirNotionIDs() {
        #expect(NotionImport.cleanName("Notas de clase \(hubID).md") == "Notas de clase")
        #expect(NotionImport.cleanName("Exámenes \(dbID)_all.csv") == "Exámenes")
        #expect(NotionImport.cleanName("Sin id.md") == "Sin id")
        #expect(NotionImport.cleanName("Versión 2.0") == "Versión 2.0")
    }

    @Test func buildsThePageTree() throws {
        let plan = try NotionImport.plan(from: sampleExport())
        #expect(plan.roots.count == 1)
        let hub = try #require(plan.roots.first)
        #expect(hub.title == "Universidad")
        #expect(hub.children.map(\.title) == ["Fisiología", "Exámenes"])
        #expect(plan.pageCount == 2)
        #expect(plan.databaseCount == 1)
        #expect(plan.rowCount == 3)
        #expect(plan.fileCount == 1)
        #expect(plan.missingFiles == 1)
    }

    @Test func keepsTheBlocksOfAPage() throws {
        let hub = try #require(NotionImport.plan(from: sampleExport()).roots.first)
        let types = hub.blocks.map(\.type)
        #expect(types == [
            .paragraph, .heading2, .pageLink, .databaseEmbed, .callout,
            .bulleted, .bulleted, .todo, .todo, .equation, .table, .divider, .code,
            .paragraph, .bookmark, .image,
        ])
        let blocks = hub.blocks
        #expect(blocks[0].text == "Mis apuntes de primer año.")
        #expect(!blocks[0].rich.isEmpty)
        #expect(blocks[2].target == hub.children[0].id)
        #expect(blocks[3].target == hub.children[1].id)
        #expect(blocks[4].text == "💡 Repasar cada domingo.")
        #expect(blocks[6].indent == 1)
        #expect(blocks[7].isChecked == false)
        #expect(blocks[8].isChecked == true)
        #expect(blocks[9].text == "E = mc^2")
        #expect(blocks[10].table?.rows == [["Día", "Hora"], ["Lunes", "9:00"]])
        #expect(blocks[12].text == "let a = 1")
        #expect(blocks[13].text == "Primera línea\nsegunda línea")
        #expect(blocks[14].url == "https://www.notion.so")
        #expect(blocks[15].file == "Universidad \(hubID)/corazon.png")
    }

    @Test func headingsKeepTheirSize() throws {
        let hub = try #require(NotionImport.plan(from: sampleExport()).roots.first)
        let page = hub.children[0]
        #expect(page.blocks.map(\.type) == [.heading1, .heading3])
        #expect(page.blocks[0].text == "Tema 1")
    }

    @Test func readsADatabase() throws {
        let hub = try #require(NotionImport.plan(from: sampleExport()).roots.first)
        let database = try #require(hub.children[1].database)
        #expect(database.titleName == "Nombre")
        #expect(database.columns.map(\.name) == ["Fecha", "Estado", "Nota", "Hecho", "Temas", "Notas"])
        #expect(database.columns.map(\.type) == [.date, .status, .number, .checkbox, .multiSelect, .text])
        #expect(database.columns[1].options == ["Done", "Not started", "In progress"])
        #expect(database.columns[4].options == ["Cardio", "Renal", "Neuro"])
        #expect(database.rows.map(\.title) == ["Parcial", "Final", "Recuperación"])

        let first = database.rows[0]
        #expect(first.blocks.map(\.text) == ["Llevar calculadora."])
        #expect(database.columns[2].value(of: database.rows[2].cells[2]).number == 1200)
        #expect(database.columns[3].value(of: first.cells[3]).bool)
        let date = try #require(database.columns[0].value(of: database.rows[1].cells[0]).date)
        #expect(Calendar(identifier: .gregorian).component(.month, from: date) == 1)
        #expect(database.columns[4].value(of: first.cells[4]).optionIDs == ["Cardio", "Renal"])
        #expect(database.rows[2].cells[5] == "Línea uno\nlínea dos")
    }

    @Test func relationsKeepOnlyNames() {
        #expect(NotionImport.plan_cleanCell("Tema 1 (../Temas%20abc/Tema%201%20\(hubID).md), Tema 2 (Tema%202.md)") == "Tema 1, Tema 2")
        #expect(NotionImport.plan_cleanCell("Café (con leche)") == "Café (con leche)")
    }

    @Test func emptyExportsSayWhy() {
        #expect(throws: NotionImport.Failure.nothingToImport) {
            try NotionImport.plan(from: export(["foto.png": "x"]))
        }
    }

    @Test func foldersWithoutPagesPassThrough() throws {
        let plan = try NotionImport.plan(from: export([
            "Private & Shared/Diario \(hubID).md": "# Diario\n\nHoy.",
            "Private & Shared/Diario \(hubID)/Lunes \(classID).md": "# Lunes",
        ]))
        #expect(plan.roots.map(\.title) == ["Diario"])
        #expect(plan.roots[0].children.map(\.title) == ["Lunes"])
    }

    @Test func linksBetweenSiblingsResolve() throws {
        let plan = try NotionImport.plan(from: export([
            "A \(hubID).md": "# A\n\n[B](B%20\(classID).md)",
            "B \(classID).md": "# B",
        ]))
        let a = try #require(plan.roots.first { $0.title == "A" })
        let b = try #require(plan.roots.first { $0.title == "B" })
        #expect(a.blocks.first?.type == .pageLink)
        #expect(a.blocks.first?.target == b.id)
    }

    @Test func readsAStoredZip() throws {
        let data = try #require(Data(base64Encoded: "UEsDBBQAAAAAAPqbjV3wgHayGAAAABgAAAApAAAATm90YXMgMDEyMzQ1Njc4OWFiY2RlZjAxMjM0NTY3ODlhYmNkZWYubWQjIE5vdGFzCgpIb2xhICoqbXVuZG8qKgpQSwMEFAAAAAAA+puNXUtIS7kOAAAADgAAAE4AAABOb3RhcyAwMTIzNDU2Nzg5YWJjZGVmMDEyMzQ1Njc4OWFiY2RlZi9TdWIgZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmYubWQjIFN1YgoKRGVudHJvClBLAQIUAxQAAAAAAPqbjV3wgHayGAAAABgAAAApAAAAAAAAAAAAAACAAQAAAABOb3RhcyAwMTIzNDU2Nzg5YWJjZGVmMDEyMzQ1Njc4OWFiY2RlZi5tZFBLAQIUAxQAAAAAAPqbjV1LSEu5DgAAAA4AAABOAAAAAAAAAAAAAACAAV8AAABOb3RhcyAwMTIzNDU2Nzg5YWJjZGVmMDEyMzQ1Njc4OWFiY2RlZi9TdWIgZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmZmYubWRQSwUGAAAAAAIAAgDTAAAA2QAAAAAA"))
        let zip = try ZipReader(data: data)
        #expect(zip.files.count == 2)
        let first = try #require(zip.files.first)
        let text = try zip.contents(of: first) { _, _ in Data() }
        #expect(String(decoding: text, as: UTF8.self) == "# Notas\n\nHola **mundo**\n")
    }

    @Test func rejectsWhatIsNotAZip() {
        #expect(throws: ZipReader.Failure.notAnArchive) {
            try ZipReader(data: Data("hola".utf8))
        }
    }

    @Test func readsQuotedCSV() {
        let table = CSVTable(text: "a,b\r\n\"x, y\",\"di \"\"hola\"\"\"\r\n,\r\n")
        #expect(table.header == ["a", "b"])
        #expect(table.rows == [["x, y", "di \"hola\""]])
    }
}

extension NotionImport {
    /// Test access to the cell cleaner.
    static func plan_cleanCell(_ cell: String) -> String {
        Reader.cleanCell(cell)
    }
}
