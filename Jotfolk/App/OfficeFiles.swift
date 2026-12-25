import Foundation
import SwiftData
import UniformTypeIdentifiers
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Files of Word, PowerPoint and Excel (and plain ones with words) that come from outside: opened as
/// what they are in the app, or read for Jot when they're sent to it.
enum OfficeFiles {
    nonisolated static let word = UTType("org.openxmlformats.wordprocessingml.document") ?? .data
    nonisolated static let powerPoint = UTType("org.openxmlformats.presentationml.presentation") ?? .data
    nonisolated static let excel = UTType("org.openxmlformats.spreadsheetml.sheet") ?? .data
    /// The ones that open as a document, a presentation or a spreadsheet.
    nonisolated static let types: [UTType] = [word, powerPoint, excel]
    /// The ones Jot reads, besides PDFs.
    nonisolated static let readable: [UTType] = types + [.plainText, .commaSeparatedText, .tabSeparatedText, .rtf, .html, UTType(filenameExtension: "md") ?? .plainText]

    enum Content: Sendable {
        case document(PaperDocument), presentation(Presentation), workbook(Workbook)
    }

    enum Problem: Error { case unreadable }

    /// What a file is, by its name, and all that's in it.
    nonisolated static func content(_ data: Data, name: String) throws -> Content {
        switch (name as NSString).pathExtension.lowercased() {
        case "docx", "docm", "dotx": .document(try PaperDocument(docx: data, inflate: ZipExportFiles.inflate))
        case "pptx", "pptm", "potx", "ppsx": .presentation(try Presentation(pptx: data, inflate: ZipExportFiles.inflate))
        case "xlsx", "xlsm": .workbook(try Workbook(xlsx: data, inflate: ZipExportFiles.inflate))
        default: throw Problem.unreadable
        }
    }

    /// A file from outside as a page of its own, at the top level.
    @MainActor
    static func open(_ url: URL, in context: ModelContext) async throws -> Page {
        let name = url.lastPathComponent
        let content = try await Task.detached(priority: .userInitiated) {
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            return try Self.content(Data(contentsOf: url), name: name)
        }.value
        let page = page(of: content, title: url.deletingPathExtension().lastPathComponent, in: PageRepository(context: context))
        try? context.save()
        // What another app handed over is copied to the inbox: once it's a page, the copy is left over.
        if url.path.contains("/Documents/Inbox/") { try? FileManager.default.removeItem(at: url) }
        return page
    }

    /// A page that is what the file was.
    @MainActor
    static func page(of content: Content, title: String, parent: Page? = nil, in repository: PageRepository) -> Page {
        switch content {
        case .document(let document):
            let page = repository.createPage(title: title, icon: PageRepository.paperIcon, parent: parent)
            repository.bring(document, into: page)
            return page
        case .presentation(let presentation):
            let page = repository.createPage(title: title, icon: PageRepository.deckIcon, parent: parent)
            repository.bring(presentation, into: page)
            return page
        case .workbook(let book):
            let page = repository.createPage(title: title, icon: Glyph.spreadsheet.rawValue, parent: parent)
            repository.setWorkbook(repository.insertSheet(in: page, after: nil), book)
            return page
        }
    }

    /// The words of a file, in parts: a presentation's slides, a workbook's sheets, a document's stretches.
    nonisolated static func parts(_ data: Data, name: String) -> [String] {
        if let content = try? content(data, name: name) {
            switch content {
            case .document(let document): return stretches(document.markdown)
            case .presentation(let presentation): return presentation.pages.map(\.slide.markdown)
            case .workbook(let book): return book.sheets.indices.map { index in "# \(book.sheets[index].name)\n" + Workbook(sheets: [book.sheets[index]]).markdown(maxRows: 400) }
            }
        }
        let type = UTType(filenameExtension: (name as NSString).pathExtension) ?? .data
        if type.conforms(to: .rtf) || type.conforms(to: .html) {
            // The web's own reader runs only on the main thread; its tags are taken off by hand.
            if type.conforms(to: .html), let text = String(data: data, encoding: .utf8) { return stretches(text.replacingOccurrences(of: "<(script|style)[\\s\\S]*?</\\1>|<[^>]+>", with: " ", options: .regularExpression)) }
            return (try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)).map { stretches($0.string) } ?? []
        }
        guard type.conforms(to: .text), let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) else { return [] }
        return stretches(text)
    }

    /// Long words in parts the size of a dense page, cut between paragraphs.
    nonisolated private static func stretches(_ text: String) -> [String] {
        var parts: [String] = [], current = ""
        for line in text.components(separatedBy: "\n") {
            if current.count + line.count > 3_000, !current.isEmpty { parts.append(current); current = "" }
            current += line + "\n"
        }
        if !current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { parts.append(current) }
        return Array(parts.prefix(JotDocument.maxPages))
    }
}
