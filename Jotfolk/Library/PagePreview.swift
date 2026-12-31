#if os(iOS)
import JotfolkCore
import JotfolkData
import JotfolkDesign
import PDFKit
import SwiftData
import SwiftUI
import UIKit

// A page seen small, as it is: a presentation's slides, a spreadsheet's cells, a document's sheet, a
// database's rows, code in its colors, and a page with its photos and tables. Each is drawn once for
// every version of its page and kept as a picture, so a shelf of them scrolls by without a stumble.

/// What a page looks like from far.
enum PreviewKind {
    case empty
    case deck
    case paper
    case sheet(Block)
    case board(Block)
    case photo(Block)
    case pdf(Block)
    case database(Database)
    case code
    case page

    @MainActor
    init(_ page: Page) {
        if page.kind == .database, let database = page.database { self = .database(database); return }
        if page.isCodeProject { self = .code; return }
        if let kind = page.fileType?.kind, kind == .code || kind == .text {
            self = page.plainTextCache.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .empty : .code
            return
        }
        let written = (page.blocks ?? []).filter { !Self.isBlank($0) }
        if page.deckBlock != nil { self = written.contains { $0.type == .slide } ? .deck : .empty; return }
        if page.paperBlock != nil { self = written.isEmpty ? .empty : .paper; return }
        guard written.count == 1, let only = written.first else { self = written.isEmpty ? .empty : .page; return }
        // One thing that is all the page: it takes the whole sheet.
        switch only.type {
        case .sheet: self = .sheet(only)
        case .canvas: self = .board(only)
        case .image where only.asset != nil: self = .photo(only)
        case .pdf where only.asset != nil: self = .pdf(only)
        default: self = .page
        }
    }

    /// Nothing that could be seen.
    static func isBlank(_ block: Block) -> Bool {
        switch block.type {
        case .paragraph, .heading1, .heading2, .heading3, .bulleted, .numbered, .todo, .toggle, .quote, .callout, .code, .equation:
            block.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .canvas: block.canvas?.drawing.isEmpty != false && block.board.items.isEmpty
        case .meeting: block.meeting.isNew
        case .columnBreak, .columns, .tableOfContents, .paper, .deck: true
        default: false
        }
    }
}

// MARK: - Making and keeping them

@MainActor
enum PagePreviews {
    private static let kept: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 90 << 20
        return cache
    }()
    /// They're drawn one after another, with room between them for the finger that scrolls.
    private static var line: Task<Void, Never>?

    static func key(_ page: Page, _ size: CGSize, isDark: Bool) -> String {
        "\(page.uuid)|\(changed(page))|\(page.coverAssetUUID?.uuidString ?? "")|\(Int(size.width))x\(Int(size.height))|\(isDark)"
    }

    /// When what's seen of it last changed: its blocks, a database's rows or a project's files, which
    /// change without their page's knowing.
    private static func changed(_ page: Page) -> String {
        var last = page.updatedAt, count = 0
        func see(_ date: Date) { last = max(last, date); count += 1 }
        for block in page.blocks ?? [] {
            see(block.updatedAt)
            if block.type == .canvas, let drawn = block.canvas?.updatedAt { see(drawn) }
        }
        if page.kind == .database { for row in page.database?.rows ?? [] where !row.isTrashed { see(row.updatedAt) } }
        if page.isCodeProject {
            var next = page.children ?? []
            while let file = next.popLast() {
                guard !file.isTrashed else { continue }
                see(file.updatedAt)
                next += file.children ?? []
            }
        }
        return "\(last.timeIntervalSinceReferenceDate)+\(count)"
    }

    /// Comes back once no finger is moving the list, for what takes long enough to be felt in it.
    private static func rest() async {
        await withCheckedContinuation { waiting in RunLoop.main.perform(inModes: [.default]) { waiting.resume() } }
    }

    static func known(_ key: String) -> UIImage? { kept.object(forKey: key as NSString) }

    static func picture(of page: Page, key: String, size: CGSize, radius: CGFloat, isDark: Bool, scale: CGFloat) async -> UIImage? {
        if let ready = known(key) { return ready }
        guard let made = await make(page, size, radius, isDark, scale) else { return nil }
        kept.setObject(made, forKey: key as NSString, cost: Int(made.size.width * made.size.height * made.scale * made.scale * 4))
        return made
    }

    private static func make(_ page: Page, _ size: CGSize, _ radius: CGFloat, _ isDark: Bool, _ scale: CGFloat) async -> UIImage? {
        guard isThere(page) else { return nil }
        func draw<Face: View>(_ face: @escaping @MainActor () -> Face) async -> UIImage? {
            await turn { isThere(page) ? shoot(face(), size, isDark, scale) : nil }
        }
        switch PreviewKind(page) {
        case .empty, .board: return nil
        case .deck:
            let setup = page.deckBlock?.deckSetup ?? DeckSetup(), width = DeckFace.width(in: size)
            var slides: [UIImage] = []
            for shot in shots(page, setup) {
                guard let slide = await SlideThumbs.shared.image(shot, key: shot.key(width), width: width, scale: scale, isBare: false) else { return nil }
                slides.append(slide)
            }
            return await draw { [slides] in DeckFace(slides: slides, ratio: setup.shape.height / setup.shape.width, size: size, radius: radius) }
        case .paper:
            return await turn { isThere(page) ? paper(page, size, scale) : nil }
        case .sheet(let block):
            await rest()
            return await draw { SheetFace(block: block, page: page, size: size) }
        case .photo(let block):
            guard let photo = await FolderPapers.shrink(block.asset?.data ?? Data(), to: Int(max(size.width, size.height) * scale * 1.4)) else { return nil }
            return await draw { FullFace(picture: photo, size: size, alignment: .center) }
        case .pdf(let block):
            guard let sheet = await firstSheet(block.asset?.data, width: size.width * scale) else { return nil }
            return await draw { FullFace(picture: sheet, size: size, alignment: .top) }
        case .database(let database):
            return await draw { DatabaseFace(database: database, repository: page.modelContext.map(PageRepository.init(context:)), width: 380, limit: 11).fitted(size, from: 380) }
        case .code:
            guard let file = CodeFace.file(of: page) else { return nil }
            return await draw { CodeFace(file: file).fitted(size, from: 290) }
        case .page:
            let rows = PageFace.rows(page), pictures = await gather(page, rows.map(\.block), isDark)
            return await draw {
                PageFace(page: page, rows: rows, pictures: pictures).fitted(size, from: 350).clipped()
                    // The page runs on past the foot of the sheet.
                    .overlay(alignment: .bottom) {
                        LinearGradient(colors: [Theme.page.opacity(0), Theme.page], startPoint: .top, endPoint: .bottom).frame(height: size.height * 0.2)
                    }
            }
        }
    }

    private static func isThere(_ page: Page) -> Bool { !page.isDeleted && page.modelContext != nil }

    private static func turn(_ work: @escaping @MainActor () -> UIImage?) async -> UIImage? {
        let before = line
        let mine = Task { @MainActor () -> UIImage? in
            await before?.value
            guard !Task.isCancelled else { return nil }
            try? await Task.sleep(for: .milliseconds(4))
            guard !Task.isCancelled else { return nil }
            return work()
        }
        line = Task { _ = await mine.value }
        return await withTaskCancellationHandler { await mine.value } onCancel: { mine.cancel() }
    }

    private static func shoot<Face: View>(_ face: Face, _ size: CGSize, _ isDark: Bool, _ scale: CGFloat) -> UIImage? {
        let renderer = ImageRenderer(content: face
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .background(Theme.page)
            .clipped()
            .environment(\.colorScheme, isDark ? .dark : .light)
            .environment(\.locale, .written))
        renderer.scale = scale
        renderer.isOpaque = true
        return renderer.uiImage
    }

    // MARK: What each needs

    /// The slides that fit, the ones left out of the show aside.
    private static func shots(_ page: Page, _ setup: DeckSetup) -> [SlideShot] {
        let blocks = page.slideBlocks, shown = blocks.enumerated().filter { !$0.element.slide.isHidden }
        return (shown.isEmpty ? Array(blocks.enumerated()) : shown).prefix(DeckFace.limit).map { place, block in
            let slide = block.slide, canvas = block.canvas
            let photos = slide.items.contains { $0.picture != nil } ? canvas?.pictures ?? [:] : [:]
            return SlideShot(slide: slide, setup: setup, pictures: photos, ink: canvas.flatMap { $0.drawing.isEmpty ? nil : $0.drawing }, number: place + 1)
        }
    }

    private static func paper(_ page: Page, _ size: CGSize, _ scale: CGFloat) -> UIImage? {
        let pictures = PaperPictures(), repository = page.modelContext.map(PageRepository.init(context:))
        let lines = page.orderedBlocks.prefix(40).compactMap { block in PaperLine(block, pictures: pictures) { repository?.page(with: $0)?.displayTitle } }
        return PaperMiniature.draw(lines, page.paperBlock?.paperSetup ?? PaperSetup(), pictures, size, scale: scale)
    }

    /// The photos, drawings and files of what's seen, and the page's cover.
    private static func gather(_ page: Page, _ blocks: [Block], _ isDark: Bool) async -> PagePictures {
        var found = PagePictures()
        if let context = page.modelContext, let cover = PageRepository(context: context).cover(of: page) {
            if let name = PageRepository.coverPreset(of: cover) { found.preset = CoverPreset(rawValue: name) } else {
                found.cover = await FolderPapers.shrink(cover.thumbnail ?? cover.data, to: 900)
            }
        }
        for block in blocks where found.blocks.count < 5 {
            guard !block.isDeleted, block.modelContext != nil else { continue }
            switch block.type {
            case .image: if let data = block.asset?.data { found.blocks[block.uuid] = await FolderPapers.shrink(data, to: 1000) }
            case .pdf: found.blocks[block.uuid] = await firstSheet(block.asset?.data, width: 700)
            case .canvas: found.blocks[block.uuid] = BoardPicture.image(of: block, dark: isDark, longest: 700, padding: 16)
            default: break
            }
        }
        return found
    }

    private static func firstSheet(_ data: Data?, width: CGFloat) async -> UIImage? {
        guard let data else { return nil }
        return await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let sheet = PDFDocument(data: data)?.page(at: 0) else { return nil }
            let box = sheet.bounds(for: .cropBox), isTurned = abs(sheet.rotation) % 180 == 90
            let ratio = isTurned ? box.width / max(box.height, 1) : box.height / max(box.width, 1)
            return sheet.thumbnail(of: CGSize(width: width, height: width * ratio), for: .cropBox)
        }.value
    }
}

private struct PagePictures {
    var cover: UIImage?
    var preset: CoverPreset?
    var blocks: [UUID: UIImage] = [:]
}

private extension View {
    /// Set this wide, as on a phone, and made small to fill `size`.
    func fitted(_ size: CGSize, from width: CGFloat) -> some View {
        let scale = size.width / width
        return frame(width: width, height: size.height / scale, alignment: .topLeading)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

// MARK: - Presentation

/// Its first slides, one over another on the light table.
private struct DeckFace: View {
    let slides: [UIImage]
    let ratio: CGFloat
    let size: CGSize
    let radius: CGFloat

    static let limit = 2
    private static let air: CGFloat = 10
    static func width(in size: CGSize) -> CGFloat { size.width - air * 2 }

    var body: some View {
        let width = Self.width(in: size), height = width * ratio, tall = height * CGFloat(slides.count) + Self.air * CGFloat(slides.count + 1)
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.inside(radius, by: Self.air), style: .continuous)
        VStack(spacing: Self.air) {
            ForEach(slides.indices, id: \.self) { index in
                Image(uiImage: slides[index]).resizable()
                    .frame(width: width, height: height)
                    .clipShape(shape)
                    .overlay { shape.strokeBorder(Theme.ink.opacity(0.12), lineWidth: 0.7) }
            }
        }
        .padding(Self.air)
        .frame(width: size.width, height: size.height, alignment: tall <= size.height ? .center : .top)
        .background(Theme.paper)
    }
}

// MARK: - Spreadsheet

/// Its first cells, letters and numbers included, with their values, colors and charts.
private struct SheetFace: View {
    let block: Block
    let page: Page
    let size: CGSize

    var body: some View {
        let model = SheetModel(block: block, editor: PageEditor(page: page))
        SheetGrid(model: model, isStill: true, scale: .constant(1)).fitted(size, from: Self.width(model.sheet))
    }

    /// Across as many whole columns as come closest to three of the usual width.
    private static func width(_ sheet: Sheet) -> CGFloat {
        let usual = SheetLayout.columnWidth * 3, lefts = SheetLayout(sheet: sheet, columns: 8, rows: 1, scale: 1).lefts.dropFirst()
        let best = lefts.min { abs($0 - usual) < abs($1 - usual) } ?? usual
        return SheetLayout.gutter + min(max(best, usual * 0.8), usual * 1.3)
    }
}

// MARK: - A picture or a PDF

private struct FullFace: View {
    let picture: UIImage
    let size: CGSize
    let alignment: Alignment

    var body: some View {
        Color.clear
            .frame(width: size.width, height: size.height)
            .overlay(alignment: alignment) { Image(uiImage: picture).resizable().interpolation(.high).scaledToFill() }
            .clipped()
    }
}

// MARK: - Database

/// Its rows the way its first view has them: a table, or the columns of a board.
private struct DatabaseFace: View {
    let database: Database
    let repository: PageRepository?
    let width: CGFloat
    let limit: Int

    var body: some View {
        if let repository {
            let view = database.orderedViews.first, config = view?.settings ?? ViewConfig()
            let columns = database.orderedProperties.filter { !config.hidden.contains($0.uuid) }.map { DatabaseColumn($0, view: config) }
            let rows = repository.rows(of: database, in: view)
            if view?.type == .board, let grouping = config.groupBy.flatMap(database.property) ?? database.orderedProperties.first(where: { $0.type == .status || $0.type == .select }) {
                board(rows, columns.filter { $0.id != grouping.uuid }, grouping, repository)
            } else {
                table(Array(rows.prefix(limit)), columns, repository)
            }
        }
    }

    private func table(_ rows: [Page], _ columns: [DatabaseColumn], _ repository: PageRepository) -> some View {
        // The first ones, whole, from side to side.
        let shown = columns.prefix(width > 340 ? 2 : 1), lead = shown.isEmpty ? width : width * 0.38
        let room = (width - lead) / max(shown.reduce(0) { $0 + $1.width }, 1)
        let status = columns.first { $0.type == .status }
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                heading(String(localized: "Name"), .type).frame(width: lead, alignment: .leading)
                ForEach(shown) { heading($0.property.name, $0.type.glyph).frame(width: $0.width * room, alignment: .leading) }
            }
            .frame(width: width, height: DatabaseGrid.headerHeight, alignment: .leading)
            .background(Theme.paper)
            .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
            ForEach(rows, id: \.uuid) { row in
                let isDone = status.map { $0.config.option(repository.storedValue(of: $0.id, in: row).optionIDs.first)?.group == .done } ?? false
                HStack(spacing: 0) {
                    HStack(spacing: 7) {
                        if row.icon != nil { PageIconView(row.icon, size: 16).foregroundStyle(Theme.graphite) }
                        Text(verbatim: row.displayTitle).font(.system(size: Theme.Size.label, weight: .medium)).foregroundStyle(row.title.isEmpty ? Theme.graphite : Theme.ink).lineLimit(1)
                    }
                    .padding(.leading, 12)
                    .padding(.trailing, 6)
                    .frame(width: lead, height: 44, alignment: .leading)
                    .overlay(alignment: .trailing) { Theme.line.frame(width: 1) }
                    ForEach(shown) { column in
                        cell(column, row, repository.value(of: column.property, in: row), isDone: isDone || status == nil)
                            .padding(.horizontal, 10)
                            .frame(width: column.width * room, height: 44, alignment: .leading)
                            .clipped()
                            .overlay(alignment: .trailing) { Theme.line.opacity(0.6).frame(width: 1) }
                    }
                }
                .frame(width: width, alignment: .leading)
                .overlay(alignment: .bottom) { Theme.line.opacity(0.8).frame(height: 1) }
            }
        }
        .frame(width: width, alignment: .topLeading)
        .clipped()
    }

    private func heading(_ name: String, _ glyph: Glyph) -> some View {
        HStack(spacing: 5) {
            GlyphIcon(glyph, size: 14, weight: GlyphStroke.control)
            Text(verbatim: name).font(.system(size: Theme.Size.label, weight: .medium)).lineLimit(1)
        }
        .foregroundStyle(Theme.graphite)
        .padding(.leading, 12)
        .padding(.trailing, 6)
    }

    @ViewBuilder
    private func cell(_ column: DatabaseColumn, _ row: Page, _ value: CellValue, isDone: Bool) -> some View {
        switch column.type {
        case .person, .relation, .formula, .rollup:
            if !value.isEmpty(for: column.type) { CardValue(property: column.property, value: value).fixedSize(horizontal: true, vertical: false) }
        default:
            CellFace(column: column, row: row, value: value, isLate: !isDone && (value.dateEnd ?? value.date).map { $0 < Calendar.current.startOfDay(for: .now) } ?? false)
        }
    }

    private func board(_ rows: [Page], _ columns: [DatabaseColumn], _ grouping: PropertyDefinition, _ repository: PageRepository) -> some View {
        let groups = repository.groups(of: rows, by: grouping).filter { $0.option != nil || !$0.rows.isEmpty }
        return HStack(alignment: .top, spacing: 10) {
            // Two of them, whole.
            ForEach(Array(groups.prefix(2).enumerated()), id: \.offset) { _, group in
                VStack(spacing: Theme.Space.s) {
                    HStack(spacing: 7) {
                        Circle().fill(group.option?.color.chart ?? Theme.graphite).frame(width: 8, height: 8)
                        Text(verbatim: group.option?.name ?? String(localized: "No \(grouping.name)")).font(.system(size: Theme.Size.label, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                        Text(verbatim: "\(group.rows.count)").font(.system(size: Theme.Size.label)).monospacedDigit().foregroundStyle(Theme.graphite)
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, Theme.Space.xs)
                    .frame(height: 28)
                    ForEach(group.rows.prefix(5), id: \.uuid) { card($0, columns, repository) }
                    Spacer(minLength: 0)
                }
                .padding(Theme.Space.s)
                .frame(width: (width - 10 - Theme.Space.m * 2) / 2)
                .background(group.option?.color.fill.opacity(0.42) ?? Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
            }
        }
        .padding(Theme.Space.m)
        .frame(width: width, alignment: .topLeading)
        .frame(maxHeight: .infinity)
    }

    private func card(_ row: Page, _ columns: [DatabaseColumn], _ repository: PageRepository) -> some View {
        let shown = columns.compactMap { column -> (column: DatabaseColumn, value: CellValue)? in
            let value = repository.value(of: column.property, in: row)
            return value.isEmpty(for: column.type) ? nil : (column, value)
        }.prefix(2)
        return VStack(alignment: .leading, spacing: 7) {
            Text(verbatim: row.displayTitle).font(.system(size: Theme.Size.label, weight: .medium)).foregroundStyle(row.title.isEmpty ? Theme.graphite : Theme.ink).lineLimit(2)
            ForEach(shown, id: \.column.id) { CardValue(property: $0.column.property, value: $0.value).lineLimit(1) }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: .rect(cornerRadius: Theme.Radius.control, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.line, lineWidth: 1) }
    }
}

// MARK: - Code

/// A file's first lines in their colors, numbered. A project shows the file it starts from, with its name.
private struct CodeFace: View {
    struct File {
        var name: String?
        var type: FileType?
        var text: String
        var language: CodeLanguage
    }

    let file: File
    private static let lines = 34

    @MainActor
    static func file(of page: Page) -> File? {
        guard let context = page.modelContext else { return nil }
        let repository = PageRepository(context: context)
        guard page.isCodeProject else { return made(page, page.fileType, nil, repository) }
        let files = repository.projectFiles(page).filter { $0.fileType?.kind == .code }
        let start = repository.webEntry(of: page).flatMap { path in files.first { $0.path == path } }
            ?? files.first { node in ["main", "app", "contentview", "index"].contains((node.name as NSString).deletingPathExtension.lowercased()) }
            ?? files.first ?? repository.projectFiles(page).first { $0.fileType?.kind != .image }
        return start.flatMap { made($0.page, $0.fileType, $0.name, repository) }
    }

    @MainActor
    private static func made(_ page: Page, _ type: FileType?, _ name: String?, _ repository: PageRepository) -> File {
        let text = repository.text(ofFile: page).split(separator: "\n", maxSplits: lines, omittingEmptySubsequences: false).prefix(lines).joined(separator: "\n")
        return File(name: name, type: type, text: text.replacingOccurrences(of: "\t", with: "    "), language: type?.language ?? CodeLanguage.detect(text))
    }

    var body: some View {
        let count = file.text.reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
        VStack(alignment: .leading, spacing: 0) {
            if let name = file.name {
                HStack(spacing: 6) {
                    FileSymbol(type: file.type, size: Theme.Size.label)
                    Text(verbatim: name).font(.system(size: Theme.Size.label, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(Theme.paper)
                .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
            }
            HStack(alignment: .top, spacing: 12) {
                Text(verbatim: (1...count).map(String.init).joined(separator: "\n"))
                    .foregroundStyle(Theme.graphite.opacity(0.55))
                    .multilineTextAlignment(.trailing)
                Text(CodeColors.attributed(file.text, language: file.language)).foregroundStyle(Theme.ink)
            }
            .font(.system(size: Theme.Size.note, design: .monospaced))
            .lineSpacing(3)
            .fixedSize()
            .padding(.horizontal, 12)
            .padding(.vertical, 14)
        }
    }
}

// MARK: - Page

/// The page as it's read, from its cover down.
private struct PageFace: View {
    let page: Page
    let rows: [PageEditor.Row]
    let pictures: PagePictures

    private static let limit = 22
    private static let side: CGFloat = 24

    @MainActor
    static func rows(_ page: Page) -> [PageEditor.Row] {
        Array(PageEditor(page: page).visibleRows.lazy.filter { !PreviewKind.isBlank($0.block) }.prefix(limit))
    }

    var body: some View {
        let isList = page.madeAs == .checklist, hasCover = pictures.cover != nil || pictures.preset != nil
        VStack(alignment: .leading, spacing: 0) {
            cover
            VStack(alignment: .leading, spacing: isList ? 15 : 7) {
                ForEach(rows) { row in
                    piece(row.block, number: row.number)
                        .padding(.leading, CGFloat(min(row.block.indent, 3)) * 20)
                        .padding(.top, row.id == rows.first?.id ? 0 : BlockStyle.topSpacing(row.block.type))
                }
            }
            .padding(.horizontal, Self.side)
            .padding(.top, hasCover ? 18 : Self.side)
        }
    }

    @ViewBuilder
    private var cover: some View {
        if let photo = pictures.cover {
            Color.clear.frame(height: 150).overlay { Image(uiImage: photo).resizable().scaledToFill() }.clipped()
        } else if let preset = pictures.preset {
            Rectangle().fill(preset.gradient).frame(height: 150)
        }
    }

    @ViewBuilder
    private func piece(_ block: Block, number: Int?) -> some View {
        switch block.type {
        case .bulleted:
            marked(block) { Circle().fill(Theme.ink2).frame(width: 5.5, height: 5.5).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3.5 } }
        case .numbered:
            marked(block) { Text(verbatim: "\(number ?? 1).").font(BlockStyle.stillFont(.paragraph)).monospacedDigit().foregroundStyle(Theme.graphite).fixedSize() }
        case .toggle:
            marked(block) { ChatSymbol("chevron.right", size: 13, weight: .semibold).foregroundStyle(Theme.graphite).rotationEffect(.degrees(block.isCollapsed ? 0 : 90)) }
        case .todo:
            HStack(alignment: .top, spacing: 10) {
                Checkbox(isChecked: block.isChecked).padding(.top, 1.5)
                VStack(alignment: .leading, spacing: 3) {
                    words(block)
                    if let due = block.dueDay {
                        let today = DueDay.today()
                        Text(verbatim: DueFormat.label(for: due, today: today))
                            .font(.system(size: Theme.Size.label, weight: .medium))
                            .foregroundStyle(block.isChecked || due > today ? Theme.graphite : due < today ? Theme.overdue : Theme.accent)
                    }
                }
            }
        case .quote:
            HStack(spacing: 14) {
                Capsule().fill(Theme.graphite.opacity(0.45)).frame(width: 2.5)
                words(block)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .callout:
            HStack(alignment: .top, spacing: 10) {
                ChatSymbol("lightbulb", size: 20, weight: .regular).foregroundStyle(Theme.ink).frame(width: 20, height: 21)
                words(block)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        case .code:
            Text(CodeColors.attributed(block.plainText.split(separator: "\n", maxSplits: 12, omittingEmptySubsequences: false).prefix(12).joined(separator: "\n"), language: block.effectiveCodeLanguage))
                .font(BlockStyle.stillFont(.code))
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        case .divider:
            Theme.line.frame(height: 1).padding(.vertical, 8)
        case .image, .canvas:
            if let picture = pictures.blocks[block.uuid] {
                // From side to side, as tall as it is up to a point.
                Color.clear.frame(height: min(picture.size.height / max(picture.size.width, 1) * (350 - Self.side * 2), 250))
                    .overlay { Image(uiImage: picture).resizable().scaledToFill() }
                    .modifier(Framed())
            } else { missing(block.type == .image ? .image : .penNib) }
        case .pdf:
            if let picture = pictures.blocks[block.uuid] {
                Color.clear.frame(height: 220).overlay(alignment: .top) { Image(uiImage: picture).resizable().scaledToFill() }.modifier(Framed())
            } else { missing(.fileText) }
        case .table: table(block.table)
        case .sheet:
            SheetGrid(model: SheetModel(block: block, editor: PageEditor(page: page)), isStill: true, scale: .constant(0.86))
                .frame(height: 246)
                .modifier(Framed())
        case .databaseEmbed:
            if let target = linked(block), let database = target.database {
                VStack(alignment: .leading, spacing: 10) {
                    link(target)
                    DatabaseFace(database: database, repository: page.modelContext.map(PageRepository.init(context:)), width: 350 - Self.side * 2, limit: 5)
                        .frame(maxHeight: database.orderedViews.first?.type == .board ? 260 : nil)
                        .modifier(Framed())
                }
            }
        case .meeting: meeting(block)
        case .pageLink: if let target = linked(block) { link(target) }
        case .bookmark: bookmark(block.bookmark)
        case .file, .audio:
            HStack(spacing: Theme.Space.s) {
                GlyphIcon(block.type == .file ? .paperclip : .waveform, size: 20, weight: GlyphStroke.control).foregroundStyle(Theme.graphite)
                Text(verbatim: block.asset?.filename ?? block.plainText).font(BlockStyle.stillFont(.paragraph)).foregroundStyle(Theme.ink).lineLimit(1)
            }
        case .equation:
            MathView(block.plainText, size: 21).padding(.vertical, Theme.Space.s).frame(maxWidth: .infinity)
        default: words(block)
        }
    }

    /// The words with their bold, their colors and their highlighter.
    private func words(_ block: Block) -> some View {
        let font = BlockStyle.stillFont(block.type)
        let text = block.rich.segments(of: block.plainText).reduce(into: AttributedString()) { whole, segment in
            var piece = AttributedString(segment.text)
            let marks = segment.marks
            if marks.contains(.bold) || marks.contains(.italic) || marks.contains(.date) {
                var shown = marks.contains(.date) ? font.weight(.medium) : marks.contains(.bold) ? font.bold() : font
                if marks.contains(.italic) { shown = shown.italic() }
                piece.font = shown
            }
            if marks.contains(.date) { piece.foregroundColor = Theme.accent }
            if marks.contains(.highlight) { piece.backgroundColor = Theme.marker }
            if marks.contains(.underline) { piece.underlineStyle = .single }
            if marks.contains(.strikethrough) { piece.strikethroughStyle = .single }
            if let color = marks.color { piece.foregroundColor = color.ink }
            if let background = marks.background { piece.backgroundColor = background.fill }
            whole.append(piece)
        }
        return Text(text)
            .font(font)
            .kerning(BlockStyle.kern(block.type))
            .strikethrough(block.type == .todo && block.isChecked, color: Theme.graphite)
            .foregroundStyle(BlockStyle.textColor(block.type, isChecked: block.isChecked))
            .lineSpacing(2)
            .lineLimit(8)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func marked<Mark: View>(_ block: Block, @ViewBuilder mark: () -> Mark) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            mark().frame(width: 20)
            words(block)
        }
    }

    private func table(_ table: TableContent) -> some View {
        let room = 350 - Self.side * 2, width = max(TableBlockView.minColumnWidth, room / CGFloat(max(table.columnCount, 1)))
        return VStack(spacing: 0) {
            ForEach(0..<min(table.rowCount, 9), id: \.self) { row in
                HStack(alignment: .top, spacing: 0) {
                    ForEach(0..<min(table.columnCount, 4), id: \.self) { column in
                        let isHeader = (table.hasHeaderRow && row == 0) || (table.hasHeaderColumn && column == 0)
                        Text(verbatim: table[row, column].isEmpty ? " " : table[row, column])
                            .font(.system(size: Theme.Size.control, weight: isHeader ? .semibold : .regular))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(3)
                            .padding(.horizontal, 10)
                            .padding(.vertical, Theme.Space.s)
                            .frame(width: width, alignment: .topLeading)
                            .frame(maxHeight: .infinity, alignment: .topLeading)
                            .background(isHeader ? Theme.paper : .clear)
                            .overlay(alignment: .trailing) { if column < table.columnCount - 1 { Theme.line.frame(width: 1) } }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .overlay(alignment: .bottom) { if row < table.rowCount - 1 { Theme.line.frame(height: 1) } }
            }
        }
        .frame(width: room, alignment: .leading)
        .modifier(Framed())
    }

    private func meeting(_ block: Block) -> some View {
        let meeting = block.meeting, paint = PageFormat.meeting.paint
        return HStack(spacing: Theme.Space.m) {
            Circle().fill(paint.opacity(0.16)).frame(width: 40, height: 40)
                .overlay { ChatSymbol("play.fill", size: 15, weight: .semibold).foregroundStyle(paint) }
            MeetingWave(wave: meeting.wave, part: 0, paint: paint) { _ in }.frame(height: 30)
            Text(verbatim: Meeting.clock(meeting.seconds)).font(.system(size: Theme.Size.label, weight: .medium)).monospacedDigit().foregroundStyle(Theme.graphite)
        }
        .padding(Theme.Space.m)
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
    }

    private func linked(_ block: Block) -> Page? {
        guard let id = block.linkedPageID, let context = page.modelContext, let target = PageRepository(context: context).page(with: id), !target.isTrashed else { return nil }
        return target
    }

    private func link(_ target: Page) -> some View {
        HStack(spacing: Theme.Space.s) {
            PageGlyph(page: target, size: 22).foregroundStyle(Theme.graphite)
            Text(verbatim: target.displayTitle).font(BlockStyle.stillFont(.paragraph).weight(.medium)).foregroundStyle(Theme.ink).lineLimit(1)
            ChatSymbol("chevron.right", size: 13, weight: .semibold).foregroundStyle(Theme.graphite.opacity(0.6))
        }
        .padding(.vertical, 3)
    }

    @ViewBuilder
    private func bookmark(_ bookmark: Bookmark?) -> some View {
        if let bookmark {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                ChatSymbol(bookmark.youTubeID != nil ? "play.rectangle" : "globe", size: 21, weight: .regular).foregroundStyle(Theme.accent).frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: bookmark.title.flatMap { $0.isEmpty ? nil : $0 } ?? bookmark.host).font(BlockStyle.stillFont(.paragraph).weight(.medium)).foregroundStyle(Theme.ink).lineLimit(2)
                    Text(verbatim: bookmark.host).font(.system(size: Theme.Size.label)).foregroundStyle(Theme.graphite).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        }
    }

    /// Something whose picture can't be read.
    private func missing(_ glyph: Glyph) -> some View {
        Theme.paper.frame(height: 120)
            .overlay { GlyphIcon(glyph, size: 28, weight: GlyphStroke.control).foregroundStyle(Theme.graphite.opacity(0.6)) }
            .modifier(Framed())
    }
}

private struct Framed: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
        content.clipShape(shape).overlay { shape.strokeBorder(Theme.line, lineWidth: 1) }
    }
}
#endif

#if DEBUG && os(iOS)
/// Screenshots: `-projects formats` puts a page of each format on the shelf.
@MainActor
enum PreviewDemo {
    static func fill(_ context: ModelContext) {
        let repository = PageRepository(context: context), photo = DeckDemo.photo(.sea)
        func written(_ title: String, _ text: String) -> Page {
            let page = repository.createPage(title: title)
            for line in MarkdownBlocks.lines(text, exactHeadings: true) {
                let block = repository.insertBlock(in: page, after: page.orderedBlocks.last, type: line.type)
                if line.type == .table, let table = TableContent(markdown: line.text) { block.table = table } else { block.plainText = line.text }
                block.rich = line.rich
                block.isChecked = line.isChecked
            }
            return page
        }
        _ = DeckDemo.make(repository)
        repository.makeDeck(title: "Informe", slides: DeckStarter.report.slides(spanish: true))
        _ = PaperDemo.make(repository)
        for starter in [SheetStarter.budget, .grades] {
            let page = repository.createPage(title: starter.title, icon: Glyph.spreadsheet.rawValue)
            let block = repository.insertBlock(in: page, after: nil, type: .sheet)
            block.workbook = Workbook(sheets: [starter.sheet()])
        }
        for starter in [DatabaseStarter.clients, .tasks] {
            let page = repository.createDatabase(title: starter.rawValue.capitalized, parent: nil)
            if let database = page.database { starter.fill(database, with: repository) }
            if starter == .tasks, let board = page.database?.orderedViews.first(where: { $0.type == .board }) { board.sortKey = "0" }
        }
        let trip = written("Con portada", "## Un fin de semana\n\nTres días con **poco equipaje** y muchas ganas de *andar*.\n\n> Lo mejor fue el tranvía.\n\n| Día | Plan |\n| --- | --- |\n| Viernes | Llegar |\n| Sábado | Museo |\n\n- [x] Billetes\n- [ ] Hotel")
        repository.setCover(trip, imageData: photo)
        let recipe = written("Con foto", "# Pan de casa\n\nHarina, agua, sal y tiempo.\n\n1. Mezclar\n2. Esperar\n3. Hornear")
        _ = repository.insertImage(in: recipe, after: recipe.orderedBlocks.first, data: photo)
        let alone = repository.createPage(title: "Solo una foto")
        _ = repository.insertImage(in: alone, after: nil, data: photo)
        repository.createProject(from: .web, named: "Mi web")
        let talk = written("Reunión", "## Resumen\n\nSe aprobó el presupuesto de la web.\n\n- [ ] Enviar el contrato")
        let recorded = repository.insertBlock(in: talk, after: nil, type: .meeting)
        recorded.meeting = Meeting(seconds: 160, lines: MeetingDemo.lines, wave: (0..<90).map { 12 + ($0 * 37) % 70 })
        let new = repository.createPage(title: "Reunión nueva")
        _ = repository.insertBlock(in: new, after: nil, type: .meeting)
        try? context.save()
    }
}
#endif
