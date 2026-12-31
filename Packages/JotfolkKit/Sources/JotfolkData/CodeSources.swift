import Foundation
import JotfolkCore
import SwiftData

/// Something code can read: a database, a spreadsheet, or a table of its own page.
public struct CodeSource: Hashable, Identifiable, Sendable {
    public enum Kind: Hashable, Sendable { case database, sheet, table, example }
    public var name: String
    public var kind: Kind
    /// Whether it's in the page the code is in.
    public var isHere: Bool
    public var id: String { name }
    /// The page the data is.
    public var page: UUID?
    fileprivate var block: UUID?
    fileprivate var place = 0
}

extension PageRepository {
    /// All the data code in `page` can name, that page's first and then the latest changed.
    /// Two with one name keep the nearest. Without a page, all there is anywhere.
    public func codeSources(for page: Page?, untitled: String, tableName: String, exampleName: String) -> [CodeSource] {
        var found: [(source: CodeSource, at: Date)] = []
        let embedded = Set((page?.orderedBlocks ?? []).filter { $0.type == .databaseEmbed }.compactMap(\.linkedPageID))
        for database in databasePages() where !database.isTrashed && !database.title.isEmpty {
            found.append((CodeSource(name: database.title, kind: .database, isHere: embedded.contains(database.uuid), page: database.uuid), database.updatedAt))
        }
        let sheet = BlockType.sheet.rawValue
        let sheets = (try? context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.typeRaw == sheet }))) ?? []
        for block in sheets {
            guard let owner = block.page, !owner.isTrashed else { continue }
            let title = owner.title.isEmpty ? untitled : owner.title
            let book = block.workbook
            for (index, sheet) in book.sheets.enumerated() where sheet.usedExtent != nil {
                let name = book.sheets.count > 1 ? "\(title) · \(sheet.name)" : title
                found.append((CodeSource(name: name, kind: .sheet, isHere: owner.uuid == page?.uuid, page: owner.uuid, block: block.uuid, place: index), block.updatedAt))
            }
        }
        for (index, block) in (page?.orderedBlocks ?? []).filter({ $0.type == .table }).enumerated() {
            found.append((CodeSource(name: "\(tableName) \(index + 1)", kind: .table, isHere: true, block: block.uuid), block.updatedAt))
        }
        found.sort { $0.source.isHere != $1.source.isHere ? $0.source.isHere : $0.at > $1.at }
        var seen: Set<String> = []
        var list = found.map(\.source).filter { seen.insert($0.name.lowercased()).inserted }
        if seen.insert(exampleName.lowercased()).inserted { list.append(CodeSource(name: exampleName, kind: .example, isHere: false)) }
        return list
    }

    /// The rows of a source, as code reads them.
    public func codeTable(_ source: CodeSource, titleColumn: String, spanish: Bool) -> SheetTable? {
        switch source.kind {
        case .database: return sheetTable(named: source.name, titleColumn: titleColumn)
        case .example: return CodeTables.example(spanish: spanish)
        case .sheet, .table:
            guard let id = source.block, let block = try? context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.uuid == id })).first else { return nil }
            return source.kind == .table ? CodeTables.table(block.table) : CodeTables.table(in: block.workbook, sheet: source.place)
        }
    }

    /// Keeps what a code block's run gave, and what was chosen for it.
    public func setCodeRun(_ block: Block, _ state: CodeRunState?) {
        guard block.type == .code, block.codeRun != state else { return }
        block.codeRun = state
        block.updatedAt = .now
        block.page?.updatedAt = .now
    }
}
