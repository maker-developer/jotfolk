import Foundation
import SwiftData
import Testing
@testable import JotfolkCore
@testable import JotfolkData

@MainActor
struct ConnectionsTests {
    let repository: PageRepository

    init() throws {
        let container = try ModelContainer(for: Schema(versionedSchema: SchemaV1.self), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        repository = PageRepository(context: ModelContext(container))
    }

    @Test func everythingThatTiesTwoPagesIsFoundOnce() throws {
        let one = repository.createPage(title: "Uno"), two = repository.createPage(title: "Dos"), child = repository.createPage(title: "Dentro", parent: one)
        repository.insertPageLink(in: one, after: nil, to: two)
        repository.insertPageLink(in: two, after: nil, to: one)
        repository.insertPageLink(in: one, after: nil, to: child)
        repository.appendBlock(to: two, type: .todo, text: "Leerla").linkedPageID = child.uuid
        let clients = repository.createDatabase(parent: nil), jobs = repository.createDatabase(parent: nil)
        repository.addRelation("Cliente", to: jobs.database!, target: clients)
        let gone = repository.createPage(title: "Fuera")
        repository.insertPageLink(in: one, after: nil, to: gone)
        gone.trashedAt = .now
        let found = Set(repository.connections().map(\.kind))
        #expect(repository.connections().count == 3 && found == [.link, .task, .relation("Cliente")])
    }

    @Test func aTieIsWrittenWhereItsRead() throws {
        let page = repository.createPage(title: "Página"), folder = repository.createPage(title: "Carpeta", icon: "folder")
        repository.appendBlock(to: page, text: "Hola")
        repository.appendBlock(to: page)
        let block = try #require(repository.connect(folder, page))
        #expect(block.page?.uuid == page.uuid && block.linkedPageID == folder.uuid && page.orderedBlocks.map(\.type) == [.paragraph, .pageLink, .paragraph])
        #expect(repository.connect(page, folder) == nil && repository.connect(page, page) == nil)
        let one = repository.createDatabase(parent: nil), other = repository.createDatabase(parent: nil)
        #expect(repository.connect(one, other) == nil && repository.connect(one, page)?.page?.uuid == page.uuid)
    }
}
