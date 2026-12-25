import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// Taking folders and pages out of the app: everything in them, in folders like theirs, in one ZIP.

/// Writes pages and all that's in them, a little at a time so the screen stays alive.
@MainActor
@Observable
final class FolderExport {
    private(set) var done = 0
    private(set) var total = 0
    private(set) var isWorking = false
    var url: URL?
    var problem: String?
    @ObservationIgnored private var work: Task<Void, Never>?

    /// The ZIP is made in memory: past this, it wouldn't be safe.
    private static let most = 300_000_000

    static func count(_ pages: [Page]) -> Int {
        pages.reduce(0) { $0 + (goesAsCode($1) ? 1 : 1 + count($1.visibleChildren.filter { $0.kind != .row }) + count(writtenRows($1))) }
    }

    private static let filed: Set<BlockType> = [.image, .canvas, .pdf, .file, .audio]

    /// Code and nothing else goes as the project it is; with a database or pictures in it, that
    /// would leave them behind.
    private static func goesAsCode(_ page: Page) -> Bool {
        func isPlain(_ page: Page) -> Bool {
            page.visibleChildren.allSatisfy { child in
                child.kind == .document && (child.fileType != nil || !(child.blocks ?? []).contains { filed.contains($0.type) || $0.type == .databaseEmbed }) && isPlain(child)
            }
        }
        return page.isCodeProject && isPlain(page)
    }

    /// The rows of a database that are pages with something in them.
    private static func writtenRows(_ page: Page) -> [Page] {
        guard page.kind == .database, let database = page.database else { return [] }
        return database.liveRows.filter { !($0.blocks ?? []).isEmpty || !$0.visibleChildren.isEmpty }
    }

    func start(_ pages: [Page], as format: PageExport.Format, repository: PageRepository) {
        stop()
        let pages = repository.topmost(pages)
        done = 0
        total = Self.count(pages)
        isWorking = true
        url = nil
        problem = nil
        work = Task {
            do {
                let made = try await make(pages, format, repository)
                guard !Task.isCancelled else { return }
                url = made
            } catch is CancellationError {
            } catch { problem = error.localizedDescription }
            isWorking = false
        }
    }

    func stop() {
        work?.cancel()
        work = nil
        isWorking = false
    }

    private struct TooLarge: LocalizedError {
        var errorDescription: String? { String(localized: "Too large to export at once") }
    }

    /// The same without a screen that follows it.
    static func file(_ pages: [Page], as format: PageExport.Format, repository: PageRepository) async throws -> URL {
        try await FolderExport().make(repository.topmost(pages), format, repository)
    }

    private func make(_ pages: [Page], _ format: PageExport.Format, _ repository: PageRepository) async throws -> URL {
        let name = ProjectPath.safeName(pages.count == 1 ? pages[0].displayTitle : String(localized: "Pages"), fallback: String(localized: "Untitled"))
        // One page alone is its own file.
        if pages.count == 1, pages[0].kind == .document, !pages[0].isCodeProject, pages[0].visibleChildren.isEmpty,
           format == .pdf || !(pages[0].blocks ?? []).contains(where: { Self.filed.contains($0.type) }) {
            let url = try await PageExport.file(for: pages[0], format: format, repository: repository)
            done = 1
            return url
        }
        var writer = ZipWriter(), size = 0, taken = Set<String>()
        /// Two of the same name are told apart.
        func free(_ path: String, _ ending: String) -> String {
            var name = path, count = 2
            while !taken.insert((name + ending).lowercased()).inserted { name = "\(path) \(count)"; count += 1 }
            return name + ending
        }
        func add(_ path: String, _ data: Data) throws {
            size += data.count
            guard size < Self.most else { throw TooLarge() }
            writer.add(path, data)
        }
        func write(_ page: Page, in folder: String) async throws {
            try Task.checkCancellation()
            await Task.yield()
            let title = ProjectPath.safeName(page.displayTitle, fallback: String(localized: "Untitled"))
            if Self.goesAsCode(page) {
                try add(free(folder + title, ".zip"), repository.exportArchive(of: page).data)
                done += 1
                return
            }
            let inside = page.visibleChildren.filter { $0.kind != .row }
            if let type = page.fileType, inside.isEmpty {
                // A file is itself, under its own name.
                let name = type.name, ending = name.contains(".") ? "." + (name.split(separator: ".").last ?? "") : ""
                let data = type.kind == .image ? repository.imageData(ofFile: page) ?? Data() : Data(repository.text(ofFile: page).utf8)
                try add(free(folder + ProjectPath.safeName(String(name.dropLast(ending.count))), ending), data)
            } else if page.kind == .database, let database = page.database {
                try add(free(folder + title, ".xlsx"), repository.workbook(of: database, titleColumn: String(localized: "Name"), sheetName: String(localized: "Sheet 1")).xlsx())
                let rows = Self.writtenRows(page)
                if !rows.isEmpty {
                    let place = free(folder + title, "/")
                    for row in rows { try await write(row, in: place) }
                }
            } else if inside.isEmpty || !page.plainTextCache.isEmpty || !(page.blocks ?? []).isEmpty {
                var exporter = PageExport.exporter(for: page, repository: repository)
                if format == .markdown {
                    // Pictures and files go beside the page, and it points at them.
                    var problem: Error?
                    exporter.attachment = { block in
                        guard let file = Self.attachment(block, exporter.image) else { return nil }
                        let ending = file.name.contains(".") ? "." + (file.name.split(separator: ".").last ?? "") : ""
                        let path = free(folder + "Attachments/" + ProjectPath.safeName(String(file.name.dropLast(ending.count)), fallback: "file"), ending)
                        do { try add(path, file.data) } catch { problem = error }
                        return String(path.dropFirst(folder.count))
                    }
                    let text = exporter.markdown
                    if let problem { throw problem }
                    try add(free(folder + title, ".md"), Data(text.utf8))
                } else {
                    try add(free(folder + title, ".pdf"), await PageExport.pdf(fromHTML: exporter.html))
                }
            }
            done += 1
            if !inside.isEmpty {
                let place = free(folder + title, "/")
                for child in inside { try await write(child, in: place) }
            }
        }
        for page in pages { try await write(page, in: pages.count == 1 ? "" : name + "/") }
        try Task.checkCancellation()
        let place = FileManager.default.temporaryDirectory.appendingPathComponent("Export-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        let url = place.appendingPathComponent(name + ".zip")
        try writer.archive().write(to: url, options: .atomic)
        return url
    }

    private static func attachment(_ block: Block, _ picture: (Block) -> (data: Data, mime: String)?) -> (name: String, data: Data)? {
        switch block.type {
        case .image, .canvas:
            guard let picture = picture(block) else { return nil }
            let ending = ["image/png": "png", "image/heic": "heic", "image/gif": "gif"][picture.mime] ?? "jpg"
            return ((block.type == .canvas ? String(localized: "Handwriting") : String(localized: "Photo")) + "." + ending, picture.data)
        case .pdf, .file, .audio, .meeting:
            guard let asset = block.asset, !asset.data.isEmpty else { return nil }
            return (asset.filename.isEmpty ? "file" : asset.filename, asset.data)
        default: return nil
        }
    }
}

/// How it goes out: to be read or to be edited; and then where, from the system's own sheet.
struct ExportSheet: View {
    let pages: [Page]
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var export = FolderExport()
    @State private var format: PageExport.Format?
    @State private var showsShare = false
    /// Counted once: it goes through everything in them.
    @State private var count: Int

    init(pages: [Page]) {
        self.pages = pages
        _count = State(initialValue: FolderExport.count(pages))
    }

    var body: some View {
        let first = pages.first
        let format = format ?? (count > 40 ? .markdown : .pdf)
        NavigationStack {
            VStack(spacing: Theme.Space.l) {
                if let first {
                    let part = export.total > 0 ? CGFloat(export.done) / CGFloat(export.total) : 0
                    FolderPicture(paint: first.gouache, sign: first.mark.sign == Glyph.fileText.rawValue ? nil : first.mark.sign, pattern: first.mark.pattern == .photo ? nil : first.mark.pattern,
                                  papers: FolderPapers.shared.papers(Array((first.isFolder && pages.count == 1 ? first.visibleChildren.filter { $0.kind != .row } : pages).prefix(3))),
                                  open: export.isWorking ? 0.4 + 0.6 * part : 0.3, width: 176)
                        .animation(Theme.Motion.gentle, value: part)
                        .padding(.top, Theme.Space.s)
                }
                VStack(spacing: 2) {
                    Text(verbatim: pages.count == 1 ? first?.displayTitle ?? "" : String(localized: "Pages")).font(.title3.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.center)
                    Text(export.isWorking ? "Preparing \(export.done) of \(export.total)" : "\(count) pages").font(.jfSecondary).foregroundStyle(Theme.graphite).monospacedDigit().contentTransition(.numericText())
                }
                VStack(spacing: Theme.Space.s) {
                    choice("To Read", "PDF", .fileText, .pdf, format)
                    choice("To Edit", "Markdown, with pictures and files beside it", .pencil, .markdown, format)
                }
                .disabled(export.isWorking)
                .opacity(export.isWorking ? 0.5 : 1)
                Spacer(minLength: 0)
                Button {
                    if export.isWorking { export.stop() } else { export.start(pages, as: format, repository: PageRepository(context: modelContext)) }
                } label: {
                    Text(export.isWorking ? "Stop" : "Export").font(.jfBody.weight(.semibold)).frame(maxWidth: 340).frame(height: 34)
                }
                .buttonStyle(.glassProminent)
                .tint(export.isWorking ? Theme.graphite : Theme.accent)
            }
            .padding(Theme.Space.l)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.page)
            .navigationTitle("Export")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onChange(of: export.url) { showsShare = export.url != nil }
            .sheet(isPresented: $showsShare, onDismiss: { dismiss() }) { if let url = export.url { ShareSheet(url: url).presentationDetents([.medium, .large]) } }
            .alert("Export", isPresented: Binding(get: { export.problem != nil }, set: { if !$0 { export.problem = nil } })) { Button("OK", role: .cancel) {} } message: { Text(verbatim: export.problem ?? "") }
        }
        .presentationDetents([.large])
        .presentationBackground(Theme.page)
        .onDisappear { export.stop() }
    }

    private func choice(_ title: LocalizedStringKey, _ detail: LocalizedStringKey, _ glyph: Glyph, _ option: PageExport.Format, _ now: PageExport.Format) -> some View {
        let isOn = option == now
        return Button { withAnimation(Theme.Motion.quick) { format = option } } label: {
            HStack(spacing: Theme.Space.m) {
                GlyphIcon(glyph, size: 24, weight: GlyphStroke.control).foregroundStyle(isOn ? Theme.accent : Theme.ink).frame(width: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.jfBody.weight(.medium)).foregroundStyle(Theme.ink)
                    Text(detail).font(.footnote).foregroundStyle(Theme.graphite).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                ChoiceMark(isOn: isOn)
            }
            .multilineTextAlignment(.leading)
            .padding(14)
            .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous).strokeBorder(Theme.accent, lineWidth: isOn ? 1.6 : 0) }
            .contentShape(.rect)
        }
        .buttonStyle(.pressableCard)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
