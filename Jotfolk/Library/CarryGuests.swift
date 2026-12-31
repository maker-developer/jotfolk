#if os(iOS)
import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import JotfolkCore
import JotfolkData
import JotfolkDesign

// Things dragged in from other apps: a photo, a PDF, a file of Word, PowerPoint or Excel, a link,
// some words. Left on a shelf they're a page there; on a day, a task; inside
// a page, part of it; on a thread, in its field, with nothing sent.

/// One thing brought from outside, already on this device.
enum Guest: Sendable {
    case photo(Data, name: String?)
    /// A copy of ours, with its own name.
    case file(URL)
    case link(URL)
    case words(String)

    nonisolated private static let files: [UTType] = [.pdf] + OfficeFiles.readable

    nonisolated static func canTake(_ provider: NSItemProvider) -> Bool {
        ([.image, .url, .text] + files).contains { provider.hasItemConformingToTypeIdentifier($0.identifier) }
    }

    /// Starts reading at once, as the system asks, and answers when it's all here.
    nonisolated static func load(_ provider: NSItemProvider) -> AsyncStream<Guest?> {
        AsyncStream { stream in
            let name = provider.suggestedName
            let give: @Sendable (Guest?) -> Void = { stream.yield($0); stream.finish() }
            if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in give(data.map { .photo($0, name: name) }) }
            } else if let type = files.first(where: { type in provider.registeredTypeIdentifiers.contains { UTType($0)?.conforms(to: type) == true } }),
                      // Words picked in another app aren't a file; a text of Files is, and has a name.
                      !type.conforms(to: .text) || name.map({ !($0 as NSString).pathExtension.isEmpty }) == true || !provider.canLoadObject(ofClass: NSString.self) {
                provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in give(url.flatMap { keep($0, name: name, type: type) }.map(Guest.file)) }
            } else if provider.canLoadObject(ofClass: NSURL.self) {
                _ = provider.loadObject(ofClass: NSURL.self) { url, _ in give((url as? URL).flatMap { $0.isFileURL ? nil : .link($0) }) }
            } else if provider.canLoadObject(ofClass: NSString.self) {
                _ = provider.loadObject(ofClass: NSString.self) { text, _ in give((text as? String).map { .words($0) }) }
            } else { give(nil) }
        }
    }

    /// The system takes its copy back as soon as it's been handed over.
    nonisolated private static func keep(_ url: URL, name: String?, type: UTType) -> URL? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Guest-\(UUID().uuidString)", isDirectory: true)
        var file = (name ?? url.lastPathComponent).replacingOccurrences(of: "/", with: "-")
        let end = url.pathExtension.isEmpty ? type.preferredFilenameExtension ?? "" : url.pathExtension
        if !end.isEmpty, (file as NSString).pathExtension.lowercased() != end.lowercased() { file += ".\(end)" }
        let copy = folder.appendingPathComponent(file)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: url, to: copy)
            return copy
        } catch { return nil }
    }
}

@MainActor
final class CarryGuests: NSObject, UIDropInteractionDelegate {
    private let traveller: Traveller
    private static let most = 10

    init(_ traveller: Traveller) { self.traveller = traveller }

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: any UIDropSession) -> Bool {
        // What's dragged inside the app has its own places, and a sheet isn't one.
        session.localDragSession == nil && (interaction.view as? UIWindow)?.rootViewController?.presentedViewController == nil
            && session.items.contains { Guest.canTake($0.itemProvider) }
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnter session: any UIDropSession) {
        traveller.welcome(at: session.location(in: interaction.view!))
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: any UIDropSession) -> UIDropProposal {
        let isTaken = traveller.move(to: session.location(in: interaction.view!), in: interaction.view as? UIWindow)
        return UIDropProposal(operation: isTaken ? .copy : .cancel)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: any UIDropSession) { _ = traveller.finishGuest(false, in: nil) }
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: any UIDropSession) { _ = traveller.finishGuest(false, in: nil) }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: any UIDropSession) {
        let place = traveller.finishGuest(true, in: interaction.view as? UIWindow)
        guard let place, let appModel = traveller.appModel, let context = traveller.context else { return }
        appModel.take(session.items.prefix(Self.most).map(\.itemProvider).filter(Guest.canTake), at: place, context)
    }
}

extension AppModel {
    /// What's been dropped, read and put where it was let go.
    func take(_ providers: [NSItemProvider], at place: Traveller.Place, _ context: ModelContext) {
        let loads = providers.map(Guest.load)
        Task {
            var guests: [Guest] = []
            for load in loads { for await guest in load { if let guest { guests.append(guest) } } }
            await take(guests, at: place, context)
        }
    }

    private func take(_ guests: [Guest], at place: Traveller.Place, _ context: ModelContext) async {
        func fail() { undo.offer("That file couldn't be read", button: "OK") {} }
        guard !guests.isEmpty else { return fail() }
        let repository = PageRepository(context: context)
        switch place.landing {
        case .thread:
            handedGuests = guests
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .page(let id):
            guard let page = repository.page(with: id) else { return }
            var previous = place.line?.after.flatMap { id in page.orderedBlocks.first { $0.uuid == id } }, made: [Block] = [], pages: [Page] = []
            for guest in guests {
                let new = await write(guest, in: page, after: previous, repository, context, pages: &pages)
                made += new
                previous = new.last ?? previous
            }
            guard !made.isEmpty else { return fail() }
            try? context.save()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            undo.offer("Added to \(page.displayTitle)") {
                for block in made where !block.isDeleted && block.modelContext != nil { repository.deleteBlock(block) }
                for page in pages where !page.isDeleted { repository.trash(page) }
            }
        case .days, .shelf:
            let folder = place.folder.flatMap(repository.page(with:))
            var pages: [Page] = []
            for guest in guests { if let page = await bring(guest, into: folder, repository, context) { pages.append(page) } }
            guard !pages.isEmpty else { return fail() }
            try? context.save()
            guard case .shelf = place.landing else { return give(pages, at: place, context) }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            undo.offer("Added to \(folder?.displayTitle ?? String(localized: "Projects"))") { for page in pages where !page.isDeleted { repository.trash(page) } }
        }
    }

    /// A page of its own with it.
    private func bring(_ guest: Guest, into folder: Page?, _ repository: PageRepository, _ context: ModelContext) async -> Page? {
        if case .file(let url) = guest, Self.isOffice(url) {
            defer { Self.forget(url) }
            guard let page = try? await OfficeFiles.open(url, in: context) else { return nil }
            if let folder { _ = try? repository.place([page], in: folder) }
            return page
        }
        let title: String = switch guest {
        case .photo(_, let name): name.map { ($0 as NSString).deletingPathExtension } ?? String(localized: "Photo")
        case .file(let url): url.deletingPathExtension().lastPathComponent
        case .link(let url): url.host()?.replacingOccurrences(of: "www.", with: "") ?? String(localized: "Link")
        case .words(let text): String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix { !$0.isNewline }.prefix(60))
        }
        let page = repository.createPage(title: title, parent: folder)
        var pages: [Page] = []
        if await write(guest, in: page, after: nil, repository, context, pages: &pages).isEmpty {
            repository.deletePermanently(page)
            return nil
        }
        return page
    }

    /// What was shared with Jotfolk from other apps while it wasn't open: each lot is a page with all of
    /// it, or goes at the end of the one chosen. Whatever can't be read is let go, so it isn't tried for ever.
    func takeShared(for owner: String, _ context: ModelContext) async {
        let waiting = Inbox.waiting(for: owner)
        guard !waiting.isEmpty else { return }
        let repository = PageRepository(context: context)
        var pages: [Page] = [], blocks: [Block] = [], places: Set<String> = [], failed = false
        for (parcel, folder) in waiting {
            // Two windows could be looking at once.
            guard !Self.taking.contains(parcel.id) else { continue }
            Self.taking.insert(parcel.id)
            let guests = parcel.things.compactMap { thing -> Guest? in
                let url = thing.file.map { folder.appendingPathComponent($0) }
                return switch thing.kind {
                case .photo: url.flatMap { try? Data(contentsOf: $0) }.map { .photo($0, name: nil) }
                case .file: url.flatMap(Self.own).map { .file($0) }
                case .link: thing.text.flatMap(URL.init(string:)).map { .link($0) }
                case .words: thing.text.map { .words($0) }
                }
            }
            if let page = parcel.page.flatMap(repository.page(with:)), !page.isTrashed {
                var made: [Block] = []
                for guest in guests { made += await write(guest, in: page, after: made.last ?? page.orderedBlocks.last, repository, context, pages: &pages) }
                if made.isEmpty { failed = true } else { places.insert(page.displayTitle) }
                blocks += made
            } else {
                let home = parcel.folder.flatMap(repository.page(with:)).flatMap { $0.isTrashed ? nil : $0 }
                if let page = await bring(guests, named: parcel.title, into: home, repository, context) {
                    pages.append(page)
                    places.insert(home?.displayTitle ?? String(localized: "Projects"))
                } else { failed = true }
            }
            try? context.save()
            Inbox.remove(folder)
        }
        guard !pages.isEmpty || !blocks.isEmpty else {
            if failed { undo.offer("That file couldn't be read", button: "OK") {} }
            return
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        let names = places.sorted().formatted(.list(type: .and))
        undo.offer(pages.isEmpty ? "Added at the end of \(names)" : "Added to \(names)") {
            for block in blocks where !block.isDeleted && block.modelContext != nil { repository.deleteBlock(block) }
            for page in pages where !page.isDeleted { repository.trash(page) }
        }
    }
    private static var taking: Set<UUID> = []

    /// A page with everything of a lot, called as they said. A file of Office alone is its own page.
    private func bring(_ guests: [Guest], named title: String, into folder: Page?, _ repository: PageRepository, _ context: ModelContext) async -> Page? {
        guard let first = guests.first else { return nil }
        if guests.count == 1 {
            guard let page = await bring(first, into: folder, repository, context) else { return nil }
            // Without a name, a link's page takes the one its site gives.
            if !title.isEmpty { repository.rename(page, to: title) }
            return page
        }
        let page = repository.createPage(title: title, parent: folder)
        var inside: [Page] = []
        for guest in guests { _ = await write(guest, in: page, after: page.orderedBlocks.last, repository, context, pages: &inside) }
        guard page.orderedBlocks.isEmpty else { return page }
        repository.deletePermanently(page)
        return nil
    }

    /// A copy to work with, under its own name: ours are thrown away once read.
    private static func own(_ url: URL) -> URL? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Guest-\(UUID().uuidString)", isDirectory: true)
        let name = url.lastPathComponent, copy = folder.appendingPathComponent(String(name.drop { $0 != "-" }.dropFirst()))
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (try? FileManager.default.copyItem(at: url, to: copy)) == nil ? nil : copy
    }

    /// It becomes part of a page: a picture, a PDF, a card of its link, its words. A file of Word,
    /// PowerPoint or Excel is a page under this one, linked where it was left.
    private func write(_ guest: Guest, in page: Page, after previous: Block?, _ repository: PageRepository, _ context: ModelContext, pages: inout [Page]) async -> [Block] {
        switch guest {
        case .photo(let data, _):
            guard let picture = ImageData.prepared(data) else { return [] }
            return [repository.insertImage(in: page, after: previous, data: picture)]
        case .file(let url) where Self.isOffice(url):
            guard let made = await bring(guest, into: page, repository, context) else { return [] }
            pages.append(made)
            return [repository.insertPageLink(in: page, after: previous, to: made)]
        case .file(let url):
            defer { Self.forget(url) }
            guard let data = try? Data(contentsOf: url) else { return [] }
            if DocumentReader.isPDF(data) {
                return [repository.insertPDF(in: page, after: previous, data: data, filename: url.lastPathComponent, pageCount: PDFThumbnail.pageCount(data))]
            }
            return write(OfficeFiles.parts(data, name: url.lastPathComponent).joined(separator: "\n"), in: page, after: previous, repository)
        case .link(let url):
            let block = repository.insertBlock(in: page, after: previous, type: .bookmark, indent: previous?.indent ?? 0)
            block.bookmark = Bookmark(url: url.absoluteString)
            let isAlone = previous == nil && page.orderedBlocks.count == 1, first = page.title
            // The card is there at once; its name comes when the site answers.
            Task {
                guard case .success(let article) = await LinkReader.read(url.absoluteString), !block.isDeleted, block.modelContext != nil else { return }
                block.bookmark = Bookmark(url: url.absoluteString, title: article.title, site: article.site, summary: article.summary)
                block.updatedAt = .now
                if isAlone, page.title == first, !article.title.isEmpty { repository.rename(page, to: article.title) }
                try? context.save()
            }
            return [block]
        case .words(let text): return write(text, in: page, after: previous, repository)
        }
    }

    private func write(_ text: String, in page: Page, after previous: Block?, _ repository: PageRepository) -> [Block] {
        var made: [Block] = []
        for line in text.components(separatedBy: .newlines).prefix(2_000) {
            let line = line.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let mark = BlockEditing.shortcut(in: line)
            made.append(repository.insertBlock(in: page, after: made.last ?? previous, type: mark?.type ?? .paragraph, text: mark?.remainder ?? line))
        }
        return made
    }

    private static func isOffice(_ url: URL) -> Bool {
        OfficeFiles.types.contains { UTType(filenameExtension: url.pathExtension)?.conforms(to: $0) == true }
    }

    /// Our copy is left over once it's in a page.
    private static func forget(_ url: URL) { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
}

extension AttachmentTray {
    /// What was dropped on a thread, with the photos and files read here; what's only words is for the field.
    func take(_ guests: [Guest]) -> String {
        var words: [String] = []
        for guest in guests {
            switch guest {
            case .photo(let data, _): addPhoto(data)
            case .file(let url): addFile(at: url)
            case .link(let url): words.append(url.absoluteString)
            case .words(let text): words.append(text)
            }
        }
        return words.joined(separator: " ")
    }
}

#if DEBUG
extension Guest {
    /// What another app would hand over, for trying it from the command line.
    @MainActor
    static func samples(_ kind: String) -> [NSItemProvider] {
        let folder = FileManager.default.temporaryDirectory
        func file(_ name: String, _ data: Data) -> [NSItemProvider] {
            let url = folder.appendingPathComponent(name)
            try? data.write(to: url)
            let provider = NSItemProvider(contentsOf: url)
            provider?.suggestedName = name
            return provider.map { [$0] } ?? []
        }
        let room = CGRect(x: 0, y: 0, width: 600, height: 400)
        switch kind {
        case "photo":
            let image = UIGraphicsImageRenderer(bounds: room).image { UIColor.systemTeal.setFill(); $0.fill(room); UIColor.white.setFill(); $0.cgContext.fillEllipse(in: room.insetBy(dx: 200, dy: 100)) }
            return file("Playa.jpg", image.jpegData(compressionQuality: 0.8) ?? Data())
        case "pdf":
            return file("Factura de la luz.pdf", UIGraphicsPDFRenderer(bounds: room).pdfData { $0.beginPage(); ("Factura de la luz: 42,10 €" as NSString).draw(at: CGPoint(x: 40, y: 40)) })
        case "docx": return file("Contrato.docx", PaperDocument(parts: PaperMarkdown.parts("# Contrato\n\nEntre las dos partes.")).docx())
        case "text": return file("Notas.txt", Data("# Ideas\n- Una\n- Dos\nY una línea suelta.".utf8))
        case "link": return [NSItemProvider(object: URL(string: "https://www.apple.com/es/ipad/")! as NSURL)]
        default: return [NSItemProvider(object: "Llamar a Marta por lo del viaje\n- Billetes\n- Hotel" as NSString)]
        }
    }
}
#endif
#endif
