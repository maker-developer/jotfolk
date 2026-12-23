#if os(iOS)
import JotfolkCore
import JotfolkData
import JotfolkDesign
import Observation
import SwiftData
import SwiftUI
import UIKit

/// What the tools show: how the words at the caret are.
struct PaperCaret: Equatable {
    var type = BlockType.paragraph
    var role = PaperRole.body
    var marks = TextMarks()
    var size = 11.0
    var face = PaperFace.helvetica
    var align = PaperAlign.left
    var spacing = 1.0
    var indent = 0
    var breaksPage = false
}

/// A cell of a table being written in.
struct PaperCell: Hashable {
    var line: UUID
    var row: Int
    var column: Int
}

/// A document open on screen: its text (`PaperGalley`), the blocks it's kept in, and what's done to it.
/// The text is what the person sees at once; the blocks follow a moment after they stop, only the ones
/// that changed. What changes in the blocks from elsewhere comes to the text the same way.
@Observable
final class PaperModel {
    @ObservationIgnored let page: Page
    @ObservationIgnored let paper: Block
    @ObservationIgnored let editor: PageEditor
    @ObservationIgnored let canEdit: Bool
    @ObservationIgnored let pictures = PaperPictures()
    @ObservationIgnored let galley: PaperGalley
    @ObservationIgnored let undo = PaperUndo()
    @ObservationIgnored weak var view: PaperTextView? { didSet { readCaret() } }
    @ObservationIgnored weak var stage: AgentStage?

    private(set) var setup: PaperSetup
    var sight: PaperSight { didSet { if sight != oldValue { view?.turn() } } }
    private(set) var caret = PaperCaret()
    private(set) var isWriting = false
    /// Nothing written: it offers somewhere to start from.
    private(set) var isEmpty = false
    private(set) var canUndo = false
    private(set) var canRedo = false
    /// A picture, a formula or a line chosen by touching it.
    private(set) var picked: UUID?
    private(set) var cell: PaperCell?
    /// How many sheets it takes, and the one in sight.
    var pages = 1
    var pageShown = 0
    var isScrolling = false
    private(set) var headings: [PaperHeading] = []
    private(set) var words = 0

    // Find.
    var isFinding = false { didSet { if isFinding != oldValue { find() } } }
    var query = "" { didSet { if query != oldValue { foundIndex = 0; find() } } }
    private(set) var found: [NSRange] = []
    private(set) var foundIndex = 0

    /// What's asked for that opens over the document.
    var asks: Ask?
    enum Ask: Identifiable, Equatable {
        case photos(replacing: UUID?), camera, formula(UUID)
        var id: String { switch self { case .photos(let id): "photos\(id?.uuidString ?? "")"; case .camera: "camera"; case .formula(let id): id.uuidString } }
    }

    // How it's kept.
    /// The lines as the blocks say them, the last time both agreed.
    @ObservationIgnored private(set) var written: [PaperLine] = []
    @ObservationIgnored private var writtenSetup = PaperSetup()
    /// The block a line is kept in, when it isn't the one it was born in.
    @ObservationIgnored private var homes: [UUID: UUID] = [:]
    /// What blocks that were deleted had, for the day they come back.
    @ObservationIgnored private var kept: [UUID: PaperKeep] = [:]
    @ObservationIgnored private var inputs: [UUID: PaperLineInput] = [:]
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var dirtySince: Date?
    @ObservationIgnored private var watch = 0
    @ObservationIgnored private var following: Task<Void, Never>?
    /// The edit going on, until the text is at rest.
    @ObservationIgnored private var change: PaperChange?
    @ObservationIgnored private var before: PaperSelection?
    @ObservationIgnored private var kind = PaperUndo.Kind.other
    /// The marks for the next letter, when they aren't the ones of the letter before.
    @ObservationIgnored private(set) var typing: TextMarks?
    @ObservationIgnored private var counting: Task<Void, Never>?
    /// The picture being made wider, as it was.
    @ObservationIgnored var widening: PaperLine?
    /// Opens what a line stands for: a page, a drawing, a spreadsheet.
    @ObservationIgnored var onOpen: (Block) -> Void = { _ in }
    /// Across the screen, the same text on its sheets, to know where they'd end.
    @ObservationIgnored private var sheets: PaperGalley?

    init(page: Page, paper: Block, editor: PageEditor, canEdit: Bool, sight: PaperSight, stage: AgentStage?) {
        self.page = page
        self.paper = paper
        self.editor = editor
        self.canEdit = canEdit
        self.sight = sight
        self.stage = stage
        let setup = paper.paperSetup
        self.setup = setup
        writtenSetup = setup
        galley = PaperGalley(ink: PaperInk(writing: setup, width: 340, size: 17), pictures: pictures, gap: 18)
        written = read()
        galley.set(written)
        galley.onEdit = { [weak self] in self?.note($0) }
        undo.apply = { [weak self] in self?.go($0, back: $1) ?? false }
        undo.onChange = { [weak self] in
            guard let self else { return }
            if canUndo != undo.canUndo { canUndo = undo.canUndo }
            if canRedo != undo.canRedo { canRedo = undo.canRedo }
        }
        pictures.onReady = { [weak self] key in self?.galley.redraw(picture: key) }
        refresh()
        register()
        track()
    }

    var lines: [PaperLine] { galley.lines }
    private var repository: PageRepository? { page.modelContext.map(PageRepository.init(context:)) }

    // MARK: - From the blocks

    /// The page's blocks as lines.
    private func read() -> [PaperLine] {
        let back = Dictionary(homes.map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let repository = repository
        let lines = page.orderedBlocks.compactMap { block in PaperLine(block, id: back[block.uuid], pictures: pictures) { repository?.page(with: $0)?.displayTitle } }
        return lines.isEmpty ? [emptyLine] : lines
    }

    /// Stands for a document that has no line yet, always the same.
    @ObservationIgnored private lazy var emptyLine = PaperLine()

    /// Has the blocks say when any of them changes, once.
    private func track() {
        watch += 1
        let mine = watch
        withObservationTracking { _ = read(); _ = paper.payload } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.watch == mine else { return }
                self.follow()
            }
        }
    }

    /// Something changed the blocks from elsewhere: another device, Jot, an agent. The text follows,
    /// with whatever was being written here kept.
    func follow() {
        guard !page.isDeleted, !paper.isDeleted, page.modelContext != nil else { return }
        // In the middle of a letter being composed nothing is moved.
        guard view?.markedTextRange == nil, change == nil else {
            following?.cancel()
            following = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                if !Task.isCancelled { self?.follow() }
            }
            return
        }
        let now = read(), paperNow = paper.paperSetup
        if paperNow != writtenSetup {
            let mine = setup
            writtenSetup = paperNow
            if mine != paperNow { setup = paperNow; view?.restyle() }
        }
        if now != written {
            let merged = PaperMerge.lines(base: written, mine: lines, theirs: now)
            written = now
            bring(merged)
            if merged != now { touched() }
            refresh()
        }
        register()
        track()
    }

    /// Changes the text to other lines touching only what's different, with the caret and what's in
    /// sight where they were. Not something the person did, so it isn't theirs to undo.
    private func bring(_ new: [PaperLine]) {
        let old = lines
        guard new != old else { return }
        view?.holding {
            if old.map(\.id) == new.map(\.id) {
                for index in new.indices where new[index] != old[index] { swap(index..<index + 1, [new[index]]) }
            } else {
                let change = PaperChange(index: 0, before: old, after: new).trimmed
                swap(change.index..<change.index + change.before.count, change.after)
            }
        } ?? galley.set(new)
        if let cell, !new.contains(where: { $0.id == cell.line }) { endCell() }
        if let picked, !new.contains(where: { $0.id == picked }) { self.picked = nil }
    }

    /// Lines in place of others; a table that only has other words is laid out again where it is.
    private func swap(_ range: Range<Int>, _ new: [PaperLine]) {
        if range.count == 1, new.count == 1, new[0].object != nil, lines[range.lowerBound].object != nil, lines[range.lowerBound].id == new[0].id {
            galley.reset(range.lowerBound, to: new[0])
        } else {
            galley.replace(range, with: new)
        }
    }

    // MARK: - To the blocks

    private func touched() {
        guard canEdit else { return }
        let since = dirtySince ?? .now
        dirtySince = since
        saving?.cancel()
        // A moment after the last letter, but never long after the first.
        let wait = Date.now.timeIntervalSince(since) > 4 ? 0.05 : 0.7
        saving = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            if !Task.isCancelled { self?.save() }
        }
    }

    /// Writes in the blocks what changed, and nothing else.
    func save() {
        saving?.cancel()
        settle()
        guard dirtySince != nil, canEdit, !page.isDeleted, !paper.isDeleted, let context = page.modelContext, let repository else { return }
        dirtySince = nil
        // SwiftData's undo has no part in this: the document has its own.
        let memory = context.undoManager
        context.processPendingChanges()
        memory?.disableUndoRegistration()
        watch += 1
        if setup != writtenSetup { repository.setPaper(paper, setup); writtenSetup = setup }
        if lines != written { write(in: context, repository) }
        context.processPendingChanges()
        memory?.enableUndoRegistration()
        register()
        track()
    }

    private func write(in context: ModelContext, _ repository: PageRepository) {
        let old = Dictionary(written.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var blocks = Dictionary(page.orderedBlocks.map { ($0.uuid, $0) }, uniquingKeysWith: { first, _ in first })
        let here = Set(lines.map(\.id))
        for line in written where !here.contains(line.id) {
            guard let block = blocks.removeValue(forKey: home(line.id)) else { continue }
            kept[line.id] = PaperKeep(block)
            block.page = nil
            context.delete(block)
        }
        // The new ones, in the place they have between those that stay.
        var fresh: [(line: PaperLine, block: Block)] = []
        var order = page.orderedBlocks, at = 0
        var last = order.lastIndex { $0.uuid == paper.uuid } ?? -1
        let places = Dictionary(order.enumerated().map { ($1.uuid, $0) }, uniquingKeysWith: { first, _ in first })
        var runs: [(after: Int, lines: [PaperLine])] = []
        while at < lines.count {
            if let place = blocks[home(lines[at].id)].flatMap({ places[$0.uuid] }) { last = max(last, place); at += 1; continue }
            var run: [PaperLine] = []
            while at < lines.count, blocks[home(lines[at].id)] == nil { run.append(lines[at]); at += 1 }
            runs.append((last, run))
        }
        for run in runs.reversed() {
            let lower = run.after >= 0 ? order[run.after].sortKey : nil, upper = run.after + 1 < order.count ? order[run.after + 1].sortKey : nil
            let keys = try? FractionalIndex.keys(count: run.lines.count, between: lower, and: upper)
            var made: [Block] = []
            for (index, line) in run.lines.enumerated() {
                let block = Block(type: line.type, sortKey: keys?[index] ?? "")
                context.insert(block)
                block.page = page
                kept[line.id]?.fill(block, context)
                homes[line.id] = block.uuid
                made.append(block)
                fresh.append((line, block))
            }
            order.insert(contentsOf: made, at: run.after + 1)
            // Two neighbors with the same key, from two devices at once: all of them are numbered again.
            if keys == nil, let all = try? FractionalIndex.keys(count: order.count) { for (block, key) in zip(order, all) where block.sortKey != key { block.sortKey = key } }
        }
        for (line, block) in fresh { put(line, nil, in: block, context); block.updatedAt = .now }
        for line in lines {
            guard let was = old[line.id], was != line, let block = blocks[home(line.id)] else { continue }
            put(line, was, in: block, context)
            block.updatedAt = .now
        }
        // The blocks in the order of the text, whatever happened on the way.
        let homes = lines.map { home($0.id) }, seen = Set(homes), all = page.orderedBlocks
        if all.map(\.uuid).filter(seen.contains) != homes {
            let byID = Dictionary(all.map { ($0.uuid, $0) }, uniquingKeysWith: { first, _ in first })
            let first = all.prefix { !seen.contains($0.uuid) }, rest = all.dropFirst(first.count).filter { !seen.contains($0.uuid) }
            let right = first + homes.compactMap { byID[$0] } + rest
            if let keys = try? FractionalIndex.keys(count: right.count) { for (block, key) in zip(right, keys) where block.sortKey != key { block.sortKey = key } }
        }
        written = lines
        repository.refreshPlainText(of: page)
    }

    /// Writes a line in its block, field by field: only those that aren't what they were.
    private func put(_ line: PaperLine, _ was: PaperLine?, in block: Block, _ context: ModelContext) {
        if was?.look != line.look, block.paragraphLook != line.look { block.paragraphLook = line.look }
        // What names something else only comes and goes.
        guard !line.isFixed else { return }
        if block.type != line.type {
            block.type = line.type
            if !block.folds { block.isCollapsed = false }
        }
        if block.indent != line.indent { block.indent = line.indent }
        switch line.object {
        case nil:
            if was?.text != line.text { block.plainText = line.text }
            if was?.text != line.text || was?.rich != line.rich { block.rich = line.rich.normalized(textLength: line.text.utf16.count) }
            if block.isChecked != line.isChecked { block.isChecked = line.isChecked }
        case .table(let table):
            guard was?.object != line.object || was == nil else { return }
            block.table = table
            block.plainText = table.plainText
        case .formula(let source):
            if block.plainText != source { block.plainText = source }
        case .picture(let photo):
            guard line.type == .image else { return }
            if block.plainText != photo.words { block.plainText = photo.words }
            guard block.asset?.uuid.uuidString != photo.key else { return }
            // Its own file, still there when it comes back; or a new one.
            if let id = UUID(uuidString: photo.key), let asset = try? context.fetch(FetchDescriptor<Asset>(predicate: #Predicate { $0.uuid == id })).first {
                block.asset = asset
            } else if let bytes = pictures.bytes(photo.key), !bytes.isEmpty {
                let asset = Asset(kind: .image, filename: "picture.\(PageExporter.mime(of: bytes) == "image/png" ? "png" : "jpg")")
                // Under the same name it already has here, so the line needn't change.
                if let id = UUID(uuidString: photo.key) { asset.uuid = id }
                asset.data = bytes
                context.insert(asset)
                block.asset = asset
            }
        case .rule, .contents, .sheets: break
        }
    }

    /// The block a line is kept in.
    func home(_ line: UUID) -> UUID { homes[line] ?? line }

    // MARK: - Agents

    /// Has every line answer for its block when an agent goes to write in it.
    private func register() {
        let here = Set(lines.map(\.id))
        for (id, input) in inputs where !here.contains(id) {
            editor.unregister(input, for: input.block)
            inputs[id] = nil
        }
        for line in lines where line.object == nil && inputs[line.id]?.block != home(line.id) {
            let input = PaperLineInput(line.id, block: home(line.id), model: self)
            inputs[line.id] = input
            editor.register(input, for: input.block)
            if stage?.unwritten.contains(input.block) == true { input.coverWords() }
        }
    }

    func block(of line: UUID) -> Block? {
        let id = home(line)
        return page.blocks?.first { $0.uuid == id }
    }

    /// The line a block is, to go to it.
    func line(ofBlock id: UUID) -> Int? { lines.firstIndex { home($0.id) == id } }

    // MARK: - An edit, from beginning to end

    /// The keyboard or the system is about to change the text.
    func willEdit(_ kind: PaperUndo.Kind) {
        if change == nil { before = view?.selection; self.kind = kind }
    }

    private func note(_ new: PaperChange) {
        view?.willRelay()
        change = change.map { $0.then(new, now: lines) } ?? new
    }

    /// Changes some lines for others, as one thing that can be undone, and leaves the caret there.
    func edit(_ range: Range<Int>, _ new: [PaperLine], kind: PaperUndo.Kind = .other, select: PaperSelection? = nil) {
        guard canEdit else { return }
        willEdit(kind)
        let old = Array(lines[range]), new = new.isEmpty && range.count == lines.count ? [PaperLine()] : new
        guard old != new else { if let select { view?.select(select) }; return }
        view?.willRelay()
        view?.quietly { swap(range, new) }
        let made = PaperChange(index: range.lowerBound, before: old, after: new)
        change = change.map { $0.then(made, now: lines) } ?? made
        if let select { view?.select(select) }
        settle(after: select)
    }

    /// The text is at rest: puts right what the system may have left wrong, dresses what's new, and
    /// remembers the change.
    func settle(after select: PaperSelection? = nil) {
        guard change != nil, view?.markedTextRange == nil else { return }
        mend()
        guard let made = change else { return }
        change = nil
        for index in made.index..<min(made.index + made.after.count, lines.count) { galley.dress(index) }
        galley.freshen()
        let trimmed = made.trimmed
        if !trimmed.isNothing {
            undo.add(PaperUndo.Step(change: full(trimmed), before: before, after: select ?? view?.selection, kind: kind))
            touched()
        }
        kind = .other
        before = nil
        refresh()
        view?.didRelay()
    }

    /// A step is found again by its lines, so it can't have none on either side.
    private func full(_ change: PaperChange) -> PaperChange {
        guard change.before.isEmpty || change.after.isEmpty else { return change }
        if change.index > 0 {
            let near = lines[change.index - 1]
            return PaperChange(index: change.index - 1, before: [near] + change.before, after: [near] + change.after)
        }
        guard change.after.count < lines.count else { return change }
        let near = lines[change.after.count]
        return PaperChange(index: change.index, before: change.before + [near], after: change.after + [near])
    }

    /// A thing has a line of its own, always; its sign without the thing is nothing; and the text ends
    /// where its last line does.
    private func mend() {
        guard var made = change else { return }
        if galley.storage.length == 0 || galley.storage.mutableString.character(at: galley.storage.length - 1) != 10 { galley.close() }
        var index = made.index
        while index < min(made.index + made.after.count, lines.count) {
            let line = lines[index]
            // The words of what names something else can't be changed.
            if line.isFixed, let was = made.before.first(where: { $0.id == line.id }), was.text != line.text {
                view?.quietly { galley.replace(index..<index + 1, with: [was]) }
                made = made.then(PaperChange(index: index, before: [line], after: [was]), now: lines)
                index += 1
                continue
            }
            let isWhole = line.object != nil && line.text.isEmpty
            guard !isWhole, line.object != nil || line.text.contains(PaperLine.sign) else { index += 1; continue }
            var parts: [PaperLine] = []
            let text = line.text as NSString
            var at = 0
            func words(_ range: NSRange) {
                guard range.length > 0 else { return }
                var part = line.object == nil && parts.allSatisfy({ $0.object != nil }) ? line : PaperLine()
                part.text = text.substring(with: range)
                part.rich = line.rich.slice(range.location..<NSMaxRange(range))
                parts.append(part)
            }
            while at < text.length {
                let sign = text.range(of: PaperLine.sign, range: NSRange(location: at, length: text.length - at))
                words(NSRange(location: at, length: (sign.location == NSNotFound ? text.length : sign.location) - at))
                guard sign.location != NSNotFound else { break }
                let place = galley.starts[index] + sign.location
                let mark = galley.storage.attribute(.attachment, at: place, effectiveRange: nil) as? PaperAttachment
                if let id = mark?.line, let thing = made.before.first(where: { $0.id == id }) ?? lines.first(where: { $0.id == id && $0.object != nil }) {
                    var thing = thing
                    thing.text = ""
                    if parts.contains(where: { $0.id == id }) || lines.enumerated().contains(where: { $0.offset != index && $0.element.id == id }) { thing.id = UUID() }
                    parts.append(thing)
                }
                at = NSMaxRange(sign)
            }
            if parts.isEmpty {
                var plain = line.object == nil ? line : PaperLine()
                plain.text = ""
                plain.rich = .empty
                parts = [plain]
            }
            view?.quietly { galley.replace(index..<index + 1, with: parts) }
            made = made.then(PaperChange(index: index, before: [line], after: parts), now: lines)
            index += parts.count
        }
        change = made
    }

    /// Undoes or does again. The lines are found by who they are, wherever they've gone since; if one was
    /// changed from elsewhere meanwhile, that stays.
    private func go(_ step: PaperUndo.Step, back: Bool) -> Bool {
        view?.unmarkText()
        settle()
        if let papers = step.setup {
            setup = back ? papers.before : papers.after
            view?.restyle()
        }
        if let change = step.change {
            let from = back ? change.after : change.before, to = back ? change.before : change.after
            let all = lines
            var start = change.index
            if start >= all.count || all[start].id != from[0].id { start = all.firstIndex { $0.id == from[0].id } ?? -1 }
            guard start >= 0, start + from.count <= all.count, all[start..<start + from.count].map(\.id) == from.map(\.id) else { return false }
            let now = Array(all[start..<start + from.count])
            let new = now == from ? to : PaperMerge.lines(base: from, mine: to, theirs: now)
            view?.willRelay()
            view?.quietly { swap(start..<start + from.count, new) }
            if let cell, !new.contains(where: { $0.id == cell.line }), !lines.contains(where: { $0.id == cell.line }) { endCell() }
        }
        typing = nil
        touched()
        galley.freshen()
        if let cell { view?.refresh(cell) } else if let select = back ? step.before : step.after { view?.select(select, scrolls: true) }
        refresh()
        view?.didRelay()
        return true
    }

    // MARK: - What the tools show

    /// Reads again what the screen shows beside the text.
    func refresh() {
        let blank = lines.allSatisfy { $0.isEmpty }
        if isEmpty != blank { isEmpty = blank }
        if headings != galley.headings { headings = galley.headings }
        if isFinding { find() }
        readCaret()
        counting?.cancel()
        counting = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard let self, !Task.isCancelled else { return }
            count()
        }
    }

    private func count() {
        var total = 0
        for line in lines {
            switch line.object {
            case nil: total += Self.words(line.text)
            case .table(let table): total += Self.words(table.plainText)
            default: break
            }
        }
        if words != total { words = total }
        if sight == .write { layOnSheets() }
    }

    private static func words(_ text: String) -> Int {
        var count = 0, isIn = false
        for unit in text.utf16 {
            let isSpace = unit == 32 || unit == 10 || unit == 9 || unit == 0xA0
            if isIn, isSpace { isIn = false } else if !isIn, !isSpace { isIn = true; count += 1 }
        }
        return count
    }

    /// Where each sheet would begin, for the fine line across the screen and the count of pages. The same
    /// text, set aside on paper: only what changed is set again.
    private func layOnSheets() {
        let ink = PaperInk(sheets: setup, scale: 1)
        let aside = sheets ?? PaperGalley(ink: ink, pictures: pictures)
        if sheets == nil || aside.ink.setup != setup {
            sheets = aside
            aside.hold(at: 4000)
            aside.set(lines, ink: ink)
        } else if aside.lines != lines {
            let change = PaperChange(index: 0, before: aside.lines, after: lines).trimmed
            aside.hold(at: 4000)
            aside.replace(change.index..<change.index + change.before.count, with: change.after)
        }
        counting = Task { [weak self] in
            while aside.goOn(by: 5000) {
                await Task.yield()
                try? await Task.sleep(for: .milliseconds(4))
                if Task.isCancelled { return }
            }
            guard let self, sight == .write, aside.lines == lines else { return }
            let turns = Array(aside.pageStarts().dropFirst())
            pages = turns.count + 1
            if galley.manager.turns != turns { galley.manager.turns = turns; galley.redrawAll() }
        }
    }

    /// The styles and marks at the caret, for the tools and for the next letter.
    func readCaret() {
        guard let view else { return }
        let range = view.selectedRange, index = galley.line(at: range.location), line = lines[index]
        let marks = typing ?? marks(at: range)
        let style = galley.ink.style(of: line)
        let new = PaperCaret(type: line.type, role: line.role, marks: marks, size: marks.size ?? style.size, face: marks.face ?? style.face,
                             align: style.align, spacing: style.line, indent: line.indent, breaksPage: line.look.breaksPage == true)
        if caret != new { caret = new }
        let chosen = line.object != nil && range.length == 1 ? line.id : nil
        if picked != chosen { picked = chosen }
    }

    private func marks(at range: NSRange) -> TextMarks {
        let index = galley.line(at: range.location), line = lines[index]
        guard line.object == nil, !line.text.isEmpty else { return [] }
        let start = galley.starts[index]
        // Between two, a letter follows the one before it; at the start of a line, the one after.
        let at = range.length > 0 ? range.location - start : max(range.location - start - 1, 0)
        return line.rich.marks(at: min(at, line.text.utf16.count - 1))
    }

    /// The caret went somewhere else.
    func didMove(byTyping: Bool) {
        if !byTyping { typing = nil }
        readCaret()
        if let view, view.selectedRange.length == 0 { view.typingAttributes = galley.ink.attributes(lines[galley.line(at: view.selectedRange.location)], caret.marks) }
    }

    func write(with marks: TextMarks) {
        typing = marks
        didMove(byTyping: true)
    }

    func didBegin() {
        if !isWriting { isWriting = true }
        readCaret()
        guard let view, let block = block(of: lines[galley.line(at: view.selectedRange.location)].id) ?? page.orderedBlocks.last else { return }
        editor.didBeginEditing(block)
    }

    func didEnd() {
        guard cell == nil, view?.isFirstResponder != true else { return }
        isWriting = false
        if let id = editor.focusedBlockID, let block = page.orderedBlocks.first(where: { $0.uuid == id }) { editor.didEndEditing(block) }
        save()
    }

    // MARK: - The paper

    /// Another look or another paper, at once.
    func set(_ new: PaperSetup) {
        guard canEdit, new != setup else { return }
        settle()
        let old = setup
        setup = new
        undo.add(PaperUndo.Step(setup: (old, new), before: view?.selection, after: view?.selection))
        view?.restyle()
        touched()
        refresh()
    }

    /// Fills it with another document, over what it had.
    func bring(_ document: PaperDocument, keepsPaper: Bool = false) {
        guard canEdit else { return }
        endCell()
        settle()
        let new = PaperLine.lines(of: document, pictures), old = lines, was = setup
        if !keepsPaper { setup = document.setup }
        view?.willRelay()
        view?.quietly { galley.set(new.isEmpty ? [PaperLine()] : new) }
        undo.add(PaperUndo.Step(change: PaperChange(index: 0, before: old, after: lines), setup: keepsPaper ? nil : (was, setup), before: view?.selection,
                                after: PaperSelection(lines[0].id)))
        view?.restyle()
        view?.select(PaperSelection(lines[0].id))
        view?.setContentOffset(CGPoint(x: 0, y: -(view?.adjustedContentInset.top ?? 0)), animated: false)
        touched()
        refresh()
        view?.didRelay()
    }

    // MARK: - Tables

    func begin(_ new: PaperCell) {
        guard canEdit, let index = galley.index(of: new.line), case .table(let table) = lines[index].object,
              new.row < table.rowCount, new.column < table.columnCount, new.row >= 0, new.column >= 0 else { return }
        settle()
        picked = nil
        cell = new
        isWriting = true
        view?.show(new)
    }

    func endCell() {
        guard let old = cell else { return }
        cell = nil
        view?.hideCell(old)
    }

    /// The table being written in.
    var table: TableContent? {
        guard let cell, let index = galley.index(of: cell.line), case .table(let table) = lines[index].object else { return nil }
        return table
    }

    func write(_ text: String, in cell: PaperCell) {
        change(cell.line, kind: .cell) { $0[cell.row, cell.column] = text }
    }

    /// Changes a table in one step.
    func change(_ line: UUID, kind: PaperUndo.Kind = .other, _ work: (inout TableContent) -> Void) {
        guard let index = galley.index(of: line), case .table(var table) = lines[index].object else { return }
        work(&table)
        var new = lines[index]
        new.object = .table(table)
        let here = view?.selection
        willEdit(kind)
        before = here
        edit(index..<index + 1, [new], kind: kind)
        if let cell, cell.line == line { view?.refresh(cell) }
    }

    // MARK: - Looking for words

    private func find() {
        guard isFinding, !query.isEmpty else {
            if !found.isEmpty || galley.manager.current != nil { found = []; galley.manager.found = []; galley.manager.current = nil; galley.redrawAll() }
            return
        }
        var all: [NSRange] = []
        for (index, line) in lines.enumerated() where line.object == nil {
            all += TextFind.ranges(of: query, in: line.text).map { NSRange(location: galley.starts[index] + $0.lowerBound, length: $0.count) }
        }
        if foundIndex >= all.count { foundIndex = 0 }
        found = all
        galley.manager.found = all
        galley.manager.current = all.isEmpty ? nil : all[foundIndex]
        galley.redrawAll()
    }

    func step(_ by: Int) {
        guard !found.isEmpty else { return }
        foundIndex = ((foundIndex + by) % found.count + found.count) % found.count
        galley.manager.current = found[foundIndex]
        galley.redrawAll()
        view?.reveal(found[foundIndex])
    }

    func showFound() { if !found.isEmpty { step(0) } }

    func replaceFound(with text: String) {
        guard canEdit, !found.isEmpty else { return }
        let range = found[foundIndex], index = galley.line(at: range.location)
        guard lines[index].isWords else { step(1); return }
        edit(index..<index + 1, [replaced([range], in: index, with: text)])
        showFound()
    }

    /// Answers how many there were.
    func replaceAll(with text: String) -> Int {
        guard canEdit, !found.isEmpty else { return 0 }
        let groups = Dictionary(grouping: found) { galley.line(at: $0.location) }.filter { lines[$0.key].isWords }
        guard let first = groups.keys.min(), let last = groups.keys.max() else { return 0 }
        var new = Array(lines[first...last])
        for (index, ranges) in groups { new[index - first] = replaced(ranges, in: index, with: text) }
        edit(first..<last + 1, new)
        return groups.values.reduce(0) { $0 + $1.count }
    }

    private func replaced(_ ranges: [NSRange], in index: Int, with text: String) -> PaperLine {
        var line = lines[index]
        let local = ranges.map { $0.location - galley.starts[index]..<NSMaxRange($0) - galley.starts[index] }
        (line.text, line.rich) = TextFind.replacing(local, in: line.text, rich: line.rich, with: text)
        return line
    }
}

extension PaperSelection {
    /// The caret in a line.
    init(_ line: UUID, _ offset: Int = 0) {
        start = PaperSpot(line: line, offset: offset)
        end = start
    }
}

/// What a deleted block had, to have it again if it's brought back.
struct PaperKeep {
    private let type: String, payload: Data, plain: String, isChecked: Bool
    private let asset: Asset?
    private let canvas: (drawing: Data, thumbnail: Data?, height: Double, paper: PaperStyle, words: String)?

    init(_ block: Block) {
        type = block.typeRaw
        payload = block.payload
        plain = block.plainText
        isChecked = block.isChecked
        asset = block.asset
        canvas = block.canvas.map { ($0.drawing, $0.thumbnail, $0.height, $0.paper, $0.recognizedText) }
    }

    func fill(_ block: Block, _ context: ModelContext) {
        block.typeRaw = type
        block.payload = payload
        block.plainText = plain
        block.isChecked = isChecked
        if let asset, !asset.isDeleted, asset.modelContext != nil { block.asset = asset }
        if let canvas {
            let new = PageCanvas(height: canvas.height, paper: canvas.paper)
            new.drawing = canvas.drawing
            new.thumbnail = canvas.thumbnail
            new.recognizedText = canvas.words
            context.insert(new)
            block.canvas = new
        }
    }
}

/// Puts together two ways a document went from the same place, line by line and word by word.
enum PaperMerge {
    static func lines(base: [PaperLine], mine: [PaperLine], theirs: [PaperLine]) -> [PaperLine] {
        if mine == base { return theirs }
        if theirs == base { return mine }
        func table(_ lines: [PaperLine]) -> [UUID: PaperLine] { Dictionary(lines.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }) }
        let was = table(base), here = table(mine), there = table(theirs)
        var result: [PaperLine] = []
        for line in theirs {
            guard let old = was[line.id] else {
                // New there; or in both, the same line.
                result.append(line)
                continue
            }
            // Taken away here: it goes, unless there it says something new.
            guard let my = here[line.id] else { if line != old { result.append(line) }; continue }
            result.append(one(base: old, mine: my, theirs: line))
        }
        // What's only here goes after the line it follows here.
        let placed = Set(result.map(\.id))
        var above: UUID?
        for line in mine {
            defer { above = line.id }
            guard !placed.contains(line.id) else { continue }
            // Taken away there and the same here: it's gone.
            if let old = was[line.id], there[line.id] == nil, old == line { continue }
            let place = above.flatMap { id in result.firstIndex { $0.id == id } }.map { $0 + 1 } ?? 0
            result.insert(line, at: place)
        }
        return result.isEmpty ? [PaperLine()] : result
    }

    static func one(base: PaperLine, mine: PaperLine, theirs: PaperLine) -> PaperLine {
        if mine == base { return theirs }
        if theirs == base || mine == theirs { return mine }
        var result = mine
        if mine.type == base.type { result.type = theirs.type }
        if mine.indent == base.indent { result.indent = theirs.indent }
        if mine.isChecked == base.isChecked { result.isChecked = theirs.isChecked }
        if mine.look == base.look { result.look = theirs.look }
        if mine.object == base.object { result.object = theirs.object }
        if mine.isFixed == base.isFixed { result.isFixed = theirs.isFixed }
        if mine.text == base.text, mine.rich == base.rich {
            result.text = theirs.text
            result.rich = theirs.rich
        } else if theirs.text != base.text || theirs.rich != base.rich {
            let merged = TextMerge.merge(base: (base.text, base.rich), mine: (mine.text, mine.rich), theirs: (theirs.text, theirs.rich), preferMine: true)
            result.text = merged.text
            result.rich = merged.rich
        }
        return result
    }
}

/// A line, for an agent that comes to write in it.
final class PaperLineInput: BlockTextInput {
    let line: UUID
    let block: UUID
    private weak var model: PaperModel?

    init(_ line: UUID, block: UUID, model: PaperModel) {
        self.line = line
        self.block = block
        self.model = model
    }

    private var index: Int? { model?.galley.index(of: line) }

    func focus(caret: Int?) {
        guard let model, let index else { return }
        model.view?.becomeFirstResponder()
        model.view?.select(PaperSelection(line, caret ?? model.lines[index].text.utf16.count), scrolls: true)
    }

    func resign() { model?.view?.resignFirstResponder() }
    func toggle(_ mark: TextMarks) { model?.toggle(mark) }
    func color(_ color: OptionColor?, background: Bool) { model?.color(color, background: background) }
    var wordCount: Int { index.flatMap { model?.lines[$0].text.utf16.count } ?? 0 }

    func coverWords() { show(0) }
    func showWords() { show(nil) }

    private func show(_ count: Int?) {
        guard let model, let index, model.galley.manager.covered[line] != count else { return }
        model.galley.manager.covered[line] = count
        model.galley.redraw(index)
    }

    /// The words are all there from the start, so nothing under them moves: only what's seen of them grows.
    func uncover(_ part: Double) -> CGPoint? {
        guard let model, let view = model.view, let index, view.window != nil else { return nil }
        let count = wordCount, at = min(count, Int((Double(count) * part).rounded()))
        show(part >= 1 ? nil : at)
        return view.point(at: model.galley.starts[index] + at)
    }
}
#endif
