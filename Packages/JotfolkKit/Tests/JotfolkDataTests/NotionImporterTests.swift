import Foundation
import SwiftData
import Compression
import JotfolkCore
import Testing
@testable import JotfolkData

private struct MemoryFiles: NotionImport.Files {
    var files: [String: Data]
    var paths: [String] { Array(files.keys) }
    func data(at path: String) throws -> Data {
        guard let data = files[path] else { throw CocoaError(.fileNoSuchFile) }
        return data
    }
}

@MainActor
struct NotionImporterTests {
    let container: ModelContainer
    let repository: PageRepository

    init() throws {
        container = try Persistence.makeContainer(inMemory: true)
        repository = PageRepository(context: container.mainContext)
    }

    private let hub = "0123456789abcdef0123456789abcdef"
    private let db = "22222222222222222222222222222222"

    private var files: MemoryFiles {
        MemoryFiles(files: [
            "Casa \(hub).md": Data("""
            # Casa

            Lista de **cosas**.

            [Compras](Casa%20\(hub)/Compras%20\(db).csv)

            - [ ] Pintar
            ![](Casa%20\(hub)/foto.png)
            """.utf8),
            "Casa \(hub)/Compras \(db).csv": Data("Name,Estado,Precio\nLeche,Done,1.5\nPan,Not started,2\n".utf8),
            "Casa \(hub)/Compras \(db)/Leche 33333333333333333333333333333333.md": Data("# Leche\n\nEstado: Done\nPrecio: 1.5\n\nDesnatada.".utf8),
            "Casa \(hub)/foto.png": Data([0x89, 0x50, 0x4E, 0x47]),
        ])
    }

    @Test func createsPagesBlocksAndDatabases() async throws {
        let plan = try NotionImport.plan(from: files)
        let summary = try await NotionImporter(context: container.mainContext).run(plan, files: files)
        #expect(summary.pages == 1)
        #expect(summary.databases == 1)
        #expect(summary.rows == 2)
        #expect(summary.files == 1)

        let home = try #require(repository.rootPages().first { $0.title == "Casa" })
        #expect(summary.rootIDs == [home.uuid])
        let blocks = home.orderedBlocks
        #expect(blocks.map(\.type) == [.paragraph, .databaseEmbed, .todo, .image])
        #expect(blocks[0].plainText == "Lista de cosas.")
        #expect(blocks[3].asset?.data == Data([0x89, 0x50, 0x4E, 0x47]))
        #expect(home.plainTextCache.contains("Pintar"))

        let shopping = try #require(home.visibleChildren.first)
        #expect(blocks[1].linkedPageID == shopping.uuid)
        let database = try #require(shopping.database)
        #expect(database.orderedProperties.map(\.name) == ["Estado", "Precio"])
        #expect(database.orderedProperties.map(\.type) == [.status, .number])
        #expect(database.orderedViews.map(\.type) == [.table, .board])
        let rows = database.liveRows
        #expect(rows.map(\.title) == ["Leche", "Pan"])
        #expect(rows[0].orderedBlocks.map(\.plainText) == ["Desnatada."])
        let status = database.orderedProperties[0]
        let done = try #require(status.settings.options.first { $0.name == "Done" })
        #expect(done.group == .done)
        #expect(repository.value(of: status.uuid, in: rows[0]).optionIDs == [done.id])
        #expect(repository.value(of: database.orderedProperties[1].uuid, in: rows[1]).number == 2)
    }

    @Test func undoMovesTheImportToTheTrash() async throws {
        let plan = try NotionImport.plan(from: files)
        let importer = NotionImporter(context: container.mainContext)
        let summary = try await importer.run(plan, files: files)
        importer.undo(summary)
        #expect(repository.rootPages().allSatisfy { $0.title != "Casa" })
        #expect(repository.trashedRoots().contains { $0.title == "Casa" })
    }

    @Test func inflatesDeflatedFiles() throws {
        let text = Data(String(repeating: "Jotfolk lee Notion. ", count: 200).utf8)
        var compressed = Data(count: text.count + 64)
        let size = compressed.withUnsafeMutableBytes { destination in
            text.withUnsafeBytes { source in
                compression_encode_buffer(
                    destination.bindMemory(to: UInt8.self).baseAddress!, text.count + 64,
                    source.bindMemory(to: UInt8.self).baseAddress!, text.count, nil, COMPRESSION_ZLIB)
            }
        }
        compressed.count = size
        #expect(try ZipExportFiles.inflate(compressed, text.count) == text)
    }

    @Test func statusNamesFindTheirGroup() {
        #expect(NotionImporter.statusGroup(of: "Not started") == .toDo)
        #expect(NotionImporter.statusGroup(of: "In progress") == .inProgress)
        #expect(NotionImporter.statusGroup(of: "Hecho") == .done)
    }
}
