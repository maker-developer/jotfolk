#if os(iOS)
import JotfolkCore
import JotfolkData
import JotfolkDesign
import PencilKit
import SwiftData
import SwiftUI
import UIKit

/// SwiftUI has a `SlideTransition` of its own.
typealias SlideChange = JotfolkCore.SlideTransition

/// A presentation while it's open: its slides, the one on the canvas, what's picked on it and every
/// way of changing it. The canvas (`DeckCanvas`) reads the fingers and the tools around it act
/// through here.
@Observable
final class DeckModel {
    /// Everything that can be undone. Slides are known here by an id of their own, which stays when
    /// one that was deleted comes back as another block.
    struct State: Equatable {
        var setup = DeckSetup()
        var order: [UUID] = []
        var slides: [UUID: Slide] = [:]
        /// What's drawn by hand on each (`PKDrawing`), when there's something.
        var ink: [UUID: Data] = [:]
    }

    let page: Page
    @ObservationIgnored let editor: PageEditor
    /// False on a page shared to look at only: it's read and shown, nothing else.
    let canEdit: Bool

    private(set) var state = State()
    /// The slide on the canvas.
    private(set) var current: UUID
    /// That slide while a finger moves something on it or it's being written: apart from the rest,
    /// so the thumbnails don't follow every step of a drag.
    private var work: Slide?
    var selection: Set<UUID> = [] { didSet { if selection != oldValue { canvas?.selectionChanged() } } }
    /// The item whose words are being written.
    private(set) var writing: UUID?
    /// How the words at the cursor are, for the keys over the keyboard.
    var pen = SlidePen()
    var isDrawing = false { didSet { if isDrawing != oldValue { canvas?.drawingChanged() } } }
    /// A finger is moving something: the tools step back and nothing from outside gets in.
    var isBusy = false
    private(set) var canUndo = false
    private(set) var canRedo = false
    /// Goes up when the slide on the canvas is another one, or in another order.
    private(set) var turns = 0

    @ObservationIgnored weak var canvas: DeckCanvas?
    @ObservationIgnored private var blocks: [UUID: Block] = [:]
    @ObservationIgnored private var pictures: [UUID: [String: Data]] = [:]
    /// When each slide's photos were read, to read them again only if they've changed.
    @ObservationIgnored private var readAt: [UUID: Date] = [:]
    /// Each slide as it was written the last time it was read: only what changed is decoded again.
    @ObservationIgnored private var written: [UUID: (Data, Slide)] = [:]
    @ObservationIgnored private var steps: [Step] = []
    @ObservationIgnored private var undone: [Step] = []
    /// The slide on the canvas as it was when the gesture or the writing now under way began.
    @ObservationIgnored private var before: Slide?
    @ObservationIgnored private var saving: Task<Void, Never>?

    init(page: Page, editor: PageEditor, canEdit: Bool) {
        self.page = page
        self.editor = editor
        self.canEdit = canEdit
        current = UUID()
        state = read()
        current = state.order.first ?? current
    }

    // MARK: - Reading

    private var repository: PageRepository? { page.modelContext.map { PageRepository(context: $0) } }

    var setup: DeckSetup { state.setup }
    var slide: Slide { work ?? state.slides[current] ?? Slide(layout: .blank) }
    var index: Int { state.order.firstIndex(of: current) ?? 0 }
    var picked: [SlideItem] { slide.items.filter { selection.contains($0.id) } }
    var single: SlideItem? { selection.count == 1 ? picked.first : nil }
    func slide(_ id: UUID) -> Slide { state.slides[id] ?? Slide(layout: .blank) }
    func photos(_ id: UUID) -> [String: Data] { pictures[id] ?? [:] }
    /// The block a slide is kept in, for the agents to find it.
    func block(_ id: UUID) -> UUID? { blocks[id]?.uuid }

    /// Nothing written yet: it's offered something to start from.
    var isEmpty: Bool {
        state.order.count <= 1 && state.slides.values.allSatisfy { $0.items.allSatisfy(\.isEmpty) && $0.notes.isEmpty && $0.background == nil } && state.ink.isEmpty
    }

    /// What's needed to draw a slide.
    func shot(_ id: UUID) -> SlideShot {
        SlideShot(slide: slide(id), setup: setup, pictures: photos(id), ink: state.ink[id], number: (state.order.firstIndex(of: id) ?? 0) + 1)
    }

    func painter(density: CGFloat) -> SlidePainter {
        var painter = SlidePainter(setup: setup, slide: slide, pictures: photos(current), density: density)
        painter.showsPlaces = canEdit
        return painter
    }

    /// The presentation as it's kept.
    private func read() -> State {
        var new = State()
        new.setup = page.deckBlock?.deckSetup ?? DeckSetup()
        let known = Dictionary(blocks.map { ($1.uuid, $0) }, uniquingKeysWith: { a, _ in a })
        var kept: [UUID: Block] = [:]
        for block in page.slideBlocks {
            let id = known[block.uuid] ?? block.uuid
            kept[id] = block
            new.order.append(id)
            let payload = block.payload
            if let known = written[id], known.0 == payload { new.slides[id] = known.1 } else {
                let slide = block.slide
                written[id] = (payload, slide)
                new.slides[id] = slide
            }
            if let canvas = block.canvas {
                if !canvas.drawing.isEmpty { new.ink[id] = canvas.drawing }
                if readAt[id] != canvas.updatedAt {
                    readAt[id] = canvas.updatedAt
                    pictures[id] = canvas.pictures
                }
            }
        }
        blocks = kept
        return new
    }

    // MARK: - Changing

    /// What a step changed, before and after: only that is put back, so what someone else did
    /// meanwhile on another slide, or on something else of this one, stays.
    private struct Step {
        var setup: (DeckSetup, DeckSetup)?
        var order: ([UUID], [UUID])?
        var slides: [UUID: (Slide?, Slide?)] = [:]
        var ink: [UUID: (Data?, Data?)] = [:]
        var current: (UUID, UUID)

        init(_ old: State, _ new: State, from: UUID, to: UUID) {
            if old.setup != new.setup { setup = (old.setup, new.setup) }
            if old.order != new.order { order = (old.order, new.order) }
            for id in Set(old.slides.keys).union(new.slides.keys) where old.slides[id] != new.slides[id] { slides[id] = (old.slides[id], new.slides[id]) }
            for id in Set(old.ink.keys).union(new.ink.keys) where old.ink[id] != new.ink[id] { ink[id] = (old.ink[id], new.ink[id]) }
            current = (from, to)
        }

        var turned: Step {
            var step = self
            step.setup = setup.map { ($1, $0) }
            step.order = order.map { ($1, $0) }
            step.slides = slides.mapValues { ($1, $0) }
            step.ink = ink.mapValues { ($1, $0) }
            step.current = (current.1, current.0)
            return step
        }
    }

    /// Changes anything, as one step to undo.
    func perform(goingTo next: UUID? = nil, _ edit: (inout State) -> Void) {
        guard canEdit else { return }
        stopWriting()
        settle()
        let old = state, from = current
        var new = state
        edit(&new)
        let to = next ?? (new.order.contains(from) ? from : new.order[min(old.order.firstIndex(of: from) ?? 0, new.order.count - 1)])
        guard new != old else { if to != from { show(to) }; return }
        remember(Step(old, new, from: from, to: to))
        put(new, on: to)
        write(old, new)
    }

    /// Changes the slide on the canvas, as one step.
    func edit(_ edit: (inout Slide) -> Void) {
        perform { state in
            guard var slide = state.slides[current] else { return }
            edit(&slide)
            state.slides[current] = slide
        }
    }

    /// Changes everything that's picked, as one step.
    func editPicked(_ edit: (inout SlideItem) -> Void) {
        self.edit { slide in for index in slide.items.indices where selection.contains(slide.items[index].id) { edit(&slide.items[index]) } }
    }

    /// Changes the slide while a finger or a slider moves: seen at once, kept when it's let go.
    func live(_ edit: (inout Slide) -> Void) {
        guard canEdit, state.slides[current] != nil else { return }
        let old = slide
        var new = old
        edit(&new)
        guard new != old else { return }
        if before == nil { before = old }
        work = new
        canvas?.slideChanged()
    }

    func livePicked(_ edit: (inout SlideItem) -> Void) {
        live { slide in for index in slide.items.indices where selection.contains(slide.items[index].id) { edit(&slide.items[index]) } }
    }

    /// The finger is up: the whole gesture is one step.
    func settle() {
        guard let old = before else { return }
        saving?.cancel()
        saving = nil
        keepWork()
        before = nil
        work = nil
        var was = state
        was.slides[current] = old
        guard was != state else { return }
        remember(Step(was, state, from: current, to: current))
    }

    /// What's under way, to the page: words are kept as they're written, without waiting for the end.
    private func keepWork() {
        guard let work, state.slides[current] != work else { return }
        let old = state
        state.slides[current] = work
        write(old, state)
    }

    /// Given up: as it was.
    func letGo() {
        guard let old = before else { return }
        work = old
        keepWork()
        before = nil
        work = nil
        canvas?.slideChanged()
    }

    private func put(_ new: State, on id: UUID) {
        state = new
        if id != current { selection = []; isDrawing = false }
        current = id
        let items = Set(slide.items.map(\.id))
        if !selection.isSubset(of: items) { selection.formIntersection(items) }
        turns += 1
        canvas?.slideChanged()
    }

    private func remember(_ step: Step) {
        steps.append(step)
        if steps.count > 100 { steps.removeFirst() }
        undone = []
        refreshUndo()
    }

    private func refreshUndo() {
        canUndo = !steps.isEmpty
        canRedo = !undone.isEmpty
    }

    func undo() {
        stopWriting()
        settle()
        guard let step = steps.popLast() else { return }
        undone.append(step)
        apply(step.turned)
        refreshUndo()
        Haptics.tick()
    }

    func redo() {
        stopWriting()
        settle()
        guard let step = undone.popLast() else { return }
        steps.append(step)
        apply(step)
        refreshUndo()
        Haptics.tick()
    }

    private func apply(_ step: Step) {
        let old = state
        var new = state
        if let setup = step.setup { new.setup = setup.1 }
        for (id, change) in step.slides {
            switch (change.0, change.1) {
            case (let from?, let to?): new.slides[id] = new.slides[id].map { Self.patched($0, from: from, to: to) }
            case (nil, let to?): new.slides[id] = to
            case (_, nil): new.slides[id] = nil
            }
        }
        for (id, change) in step.ink where new.slides[id] != nil || change.1 != nil { new.ink[id] = change.1 }
        if let order = step.order {
            var wanted = order.1.filter { new.slides[$0] != nil }
            // Slides that came from elsewhere keep to the one they were after.
            for (index, id) in new.order.enumerated() where !order.0.contains(id) && !wanted.contains(id) && new.slides[id] != nil {
                let place = new.order[..<index].last { wanted.contains($0) }.flatMap { wanted.firstIndex(of: $0) }
                wanted.insert(id, at: place.map { $0 + 1 } ?? 0)
            }
            new.order = wanted
        }
        new.slides = new.slides.filter { new.order.contains($0.key) }
        guard !new.order.isEmpty else { return }
        put(new, on: new.order.contains(step.current.1) ? step.current.1 : new.order.contains(current) ? current : new.order[0])
        write(old, new)
    }

    /// What went from one slide to another, done to a third: things nobody touched stay as they are now.
    static func patched(_ now: Slide, from: Slide, to: Slide) -> Slide {
        if now == from { return to }
        var new = now
        if from.layout != to.layout { new.layout = to.layout }
        if from.notes != to.notes { new.notes = to.notes }
        if from.background != to.background { new.background = to.background }
        if from.isHidden != to.isHidden { new.isHidden = to.isHidden }
        if from.transition != to.transition { new.transition = to.transition }
        let was = Dictionary(from.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), will = Dictionary(to.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        new.items.removeAll { was[$0.id] != nil && will[$0.id] == nil }
        for index in new.items.indices { if let item = will[new.items[index].id], item != was[item.id] { new.items[index] = item } }
        for (index, item) in to.items.enumerated() where was[item.id] == nil && !new.items.contains(where: { $0.id == item.id }) {
            let place = to.items[..<index].last { one in new.items.contains { $0.id == one.id } }.flatMap { one in new.items.firstIndex { $0.id == one.id } }
            new.items.insert(item, at: place.map { $0 + 1 } ?? 0)
        }
        let common = from.items.map(\.id).filter { will[$0] != nil }, turned = to.items.map(\.id).filter { was[$0] != nil }
        if common != turned {
            let place = Dictionary(uniqueKeysWithValues: to.items.enumerated().map { ($1.id, $0) })
            new.items = new.items.enumerated().sorted { (place[$0.element.id] ?? $0.offset, $0.offset) < (place[$1.element.id] ?? $1.offset, $1.offset) }.map(\.element)
        }
        return new
    }

    // MARK: - Keeping

    /// Takes a change to the page's blocks: only what's different.
    private func write(_ old: State, _ new: State) {
        guard let repository, !page.isDeleted else { return }
        let undo = page.modelContext?.undoManager
        undo?.disableUndoRegistration()
        defer { undo?.enableUndoRegistration() }
        if old.setup != new.setup, let deck = page.deckBlock { repository.setDeck(deck, new.setup) }
        for id in old.order where new.slides[id] == nil {
            if let block = blocks[id], !block.isDeleted { repository.deleteBlock(block) }
            blocks[id] = nil
            readAt[id] = nil
        }
        var last: Block?
        for id in new.order {
            if blocks[id] == nil, let slide = new.slides[id] {
                let block = repository.insertSlide(in: page, after: last, slide)
                blocks[id] = block
                if let photos = pictures[id], !photos.isEmpty { repository.slideCanvas(block).pictures = photos }
                if let ink = new.ink[id] { repository.setDrawing(repository.slideCanvas(block), ink) }
                readAt[id] = block.canvas?.updatedAt
            } else if let block = blocks[id] {
                if old.slides[id] != new.slides[id], let slide = new.slides[id] { repository.setSlide(block, slide) }
                if old.ink[id] != new.ink[id] { repository.setDrawing(repository.slideCanvas(block), new.ink[id] ?? Data()); readAt[id] = block.canvas?.updatedAt }
            }
            last = blocks[id] ?? last
        }
        if old.order != new.order {
            for (index, id) in new.order.enumerated() {
                guard let block = blocks[id] else { continue }
                let now = page.slideBlocks
                if index < now.count, now[index].uuid != block.uuid { repository.moveSlide(block, to: index) }
            }
        }
    }

    private func saveSoon() {
        guard saving == nil else { return }
        saving = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled, let self else { return }
            saving = nil
            keepWork()
        }
    }

    /// Before leaving: what's half done is kept, and photos nobody shows any more go.
    func close() {
        stopWriting()
        settle()
        guard canEdit, !page.isDeleted else { return }
        for (id, block) in blocks where !block.isDeleted {
            guard let photos = pictures[id], let slide = state.slides[id] else { continue }
            let used = Set(slide.items.compactMap(\.picture)), rest = photos.filter { used.contains($0.key) }
            guard rest.count < photos.count, let canvas = block.canvas else { continue }
            canvas.pictures = rest
            canvas.updatedAt = .now
            block.updatedAt = .now
        }
    }

    /// Something else changed the page (another device, Jot): show that, except under a finger.
    func refresh() {
        guard !page.isDeleted, page.modelContext != nil else { return }
        let mine = state
        let new = read()
        guard !new.order.isEmpty, new != mine else { return }
        let place = mine.order.firstIndex(of: current) ?? 0
        if let theirs = new.slides[current] {
            // What's in the hand stays as the hand has it; the rest of the slide comes in.
            if let work, let started = before, let known = mine.slides[current], theirs != known {
                self.work = Self.patched(theirs, from: known, to: work)
                before = Self.patched(started, from: known, to: theirs)
            }
        } else {
            before = nil
            work = nil
            writing = nil
            canvas?.endWriting()
        }
        put(new, on: new.slides[current] != nil ? current : new.order[min(place, new.order.count - 1)])
    }

    // MARK: - Slides

    func show(_ id: UUID) {
        guard id != current, state.slides[id] != nil else { return }
        stopWriting()
        settle()
        put(state, on: id)
    }

    /// The slide kept in a block, when an agent works on it. Not while something's in the hand.
    func show(block: UUID) {
        guard before == nil, writing == nil, let id = blocks.first(where: { $1.uuid == block })?.key else { return }
        show(id)
    }

    func turn(by step: Int) {
        let next = index + step
        guard state.order.indices.contains(next) else { return }
        show(state.order[next])
    }

    func addSlide(_ layout: SlideLayout) {
        let id = UUID()
        perform(goingTo: id) { state in
            state.slides[id] = Slide(layout: layout)
            state.order.insert(id, at: min(index + 1, state.order.count))
        }
        Haptics.tick()
    }

    func duplicate(_ id: UUID) {
        let new = UUID()
        pictures[new] = pictures[id]
        perform(goingTo: new) { state in
            state.slides[new] = state.slides[id]
            state.ink[new] = state.ink[id]
            state.order.insert(new, at: (state.order.firstIndex(of: id) ?? state.order.count - 1) + 1)
        }
    }

    /// There's always one: the last one goes and an empty one comes.
    func delete(_ id: UUID) {
        let place = state.order.firstIndex(of: id) ?? 0, fresh = UUID()
        let next = state.order.count == 1 ? fresh : id == current ? state.order[place == state.order.count - 1 ? place - 1 : place + 1] : current
        perform(goingTo: next) { state in
            state.order.remove(at: place)
            state.slides[id] = nil
            state.ink[id] = nil
            if state.order.isEmpty {
                state.order = [fresh]
                state.slides[fresh] = Slide(layout: .title)
            }
        }
        Haptics.tick()
    }

    func hide(_ id: UUID) { perform { $0.slides[id]?.isHidden.toggle() } }

    func move(_ id: UUID, to place: Int) {
        perform { state in
            guard let now = state.order.firstIndex(of: id) else { return }
            state.order.remove(at: now)
            state.order.insert(id, at: min(max(place, 0), state.order.count))
        }
    }

    func relayout(_ layout: SlideLayout) {
        let shape = setup.shape
        edit { $0.relayout(layout, shape) }
    }

    func setSetup(_ change: (inout DeckSetup) -> Void) {
        perform { state in
            let shape = state.setup.shape
            change(&state.setup)
            guard state.setup.shape != shape else { return }
            for id in state.order { state.slides[id]?.fit(from: shape, to: state.setup.shape) }
        }
    }

    /// Slides brought from a file or an example, over what there was.
    func bring(_ deck: Presentation) {
        guard !deck.pages.isEmpty else { return }
        var made: [UUID] = []
        for one in deck.pages {
            let id = UUID()
            made.append(id)
            pictures[id] = one.pictures
        }
        perform(goingTo: made[0]) { state in
            state = State(setup: deck.setup, order: made, slides: Dictionary(uniqueKeysWithValues: zip(made, deck.pages.map(\.slide))))
        }
    }

    func setInk(_ drawing: PKDrawing) {
        let data = drawing.strokes.isEmpty ? nil : drawing.dataRepresentation()
        guard state.ink[current] != data else { return }
        perform { $0.ink[current] = data }
    }

    // MARK: - Things on the slide

    /// Room for something new in the middle, a little further each time so none hides another.
    private func place(_ width: Double, _ height: Double) -> BoardRect {
        let shape = setup.shape, width = min(width, shape.width - 40), height = min(height, shape.height - 40)
        var rect = BoardRect(x: (shape.width - width) / 2, y: (shape.height - height) / 2, width: width, height: height), tries = 0
        while tries < 10, slide.items.contains(where: { item in item.frame.map { abs($0.x - rect.x) < 10 && abs($0.y - rect.y) < 10 } ?? false }) {
            rect.x += 22
            rect.y += 22
            tries += 1
        }
        return rect
    }

    func add(_ item: SlideItem) {
        edit { $0.items.append(item) }
        selection = [item.id]
        Haptics.tick()
    }

    func addText(_ text: String = "") {
        var item = SlideItem(.text, frame: place(420, 40), paragraphs: text.isEmpty ? [] : text.split(separator: "\n", omittingEmptySubsequences: false).map { SlideParagraph(String($0)) })
        snug(&item)
        add(item)
        if text.isEmpty { write(in: item.id) }
    }

    func addShape(_ shape: BoardShape) {
        let size: (Double, Double) = switch shape {
        case .rectangle: (240, 150)
        case .pill: (240, 84)
        case .ellipse, .diamond: (190, 190)
        case .triangle: (200, 176)
        case .star: (190, 182)
        }
        var item = SlideItem(.shape, frame: place(size.0, size.1))
        item.shape = shape
        let used = slide.items.filter { $0.kind == .shape }.count, slots: [SlidePaint.Slot] = [.accent, .second, .third, .fourth]
        item.fill = .theme(slots[used % slots.count])
        add(item)
    }

    func addLine(hasHead: Bool) {
        var item = SlideItem(.line, frame: place(260, 0))
        item.stroke = .theme(.ink)
        item.strokeWidth = 4
        item.hasHead = hasHead
        add(item)
    }

    func addTable() {
        var table = TableContent.empty(rows: 4, columns: 3)
        table.hasHeaderRow = true
        fill(.table) { $0.table = table } or: {
            var item = SlideItem(.table, frame: self.place(640, 220))
            item.table = table
            return item
        }
    }

    func addChart() {
        let chart = SlideChart(kind: .columns, labels: ["A", "B", "C", "D"], series: [.init(name: "", values: [4, 7, 5, 9])])
        fill(.chart) { $0.chart = chart } or: {
            var item = SlideItem(.chart, frame: self.place(560, 300))
            item.chart = chart
            return item
        }
    }

    /// Something new goes in the empty place that waits for it, or else in the middle.
    private func fill(_ kind: SlideItemKind, _ change: @escaping (inout SlideItem) -> Void, or make: () -> SlideItem) {
        guard let empty = picked.first(where: { $0.kind == kind && $0.isEmpty }) ?? slide.items.first(where: { $0.kind == kind && $0.isEmpty }) else { add(make()); return }
        edit { slide in
            guard var item = slide[empty.id] else { return }
            change(&item)
            slide[empty.id] = item
        }
        selection = [empty.id]
        Haptics.tick()
    }

    /// Puts a photo in `target`, in the place that waits for one, or in the middle.
    func addPicture(_ image: UIImage, replacing target: UUID? = nil) {
        guard let packed = Self.packed(image) else { return }
        let key = UUID().uuidString
        keep(packed, key)
        if let target, slide[target]?.kind == .picture {
            edit { $0[target]?.picture = key }
            selection = [target]
            return
        }
        fill(.picture) { $0.picture = key } or: {
            let ratio = Double(image.size.width / max(1, image.size.height)), height = min(320, 460 / ratio)
            var item = SlideItem(.picture, frame: self.place(height * ratio, height))
            item.picture = key
            return item
        }
    }

    /// Photos go straight to the slide's canvas: undoing takes them off the slide, and leaving, out of it.
    private func keep(_ data: Data, _ key: String) {
        pictures[current, default: [:]][key] = data
        guard let repository, let block = blocks[current] else { return }
        let undo = page.modelContext?.undoManager
        undo?.disableUndoRegistration()
        let canvas = repository.slideCanvas(block)
        canvas.pictures = pictures[current] ?? [:]
        canvas.updatedAt = .now
        readAt[current] = canvas.updatedAt
        block.updatedAt = .now
        undo?.enableUndoRegistration()
    }

    static func packed(_ image: UIImage) -> Data? {
        let scale = min(1, 2000 / max(image.size.width * image.scale, image.size.height * image.scale, 1))
        let size = CGSize(width: image.size.width * image.scale * scale, height: image.size.height * image.scale * scale)
        guard size.width >= 1, size.height >= 1 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        // What can be seen through stays that way: a logo, a drawing cut out.
        let isClear = image.cgImage.map { ![.none, .noneSkipFirst, .noneSkipLast].contains($0.alphaInfo) } ?? false
        format.opaque = !isClear
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let draw: (UIGraphicsImageRendererContext) -> Void = { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return isClear ? renderer.pngData(actions: draw) : renderer.jpegData(withCompressionQuality: 0.84, actions: draw)
    }

    /// A text of its own is as tall as its words.
    func snug(_ item: inout SlideItem) {
        guard item.kind == .text, item.role == nil, var frame = item.frame else { return }
        let painter = painter(density: 1), style = painter.style(item), room = SlidePainter.room(item, in: frame.cgRect), edge = frame.height - room.height
        let words = SlideWords.laid(item.paragraphs.isEmpty ? [SlideParagraph("")] : item.paragraphs, style, painter.palette, in: room.size, isLoose: true)
        frame.height = (words.height + edge).rounded(.up)
        item.frame = frame
    }

    /// A text whose box was pulled is never shorter than its words.
    func snugIfText(_ item: inout SlideItem) {
        guard item.kind == .text, item.role == nil, let was = item.frame else { return }
        snug(&item)
        guard item.stroke != nil || item.fill != nil, var frame = item.frame else { return }
        frame.height = max(was.height, frame.height)
        item.frame = frame
    }

    func deletePicked() {
        guard !selection.isEmpty else { return }
        let gone = selection
        edit { slide in
            slide.items = slide.items.compactMap { item in
                guard gone.contains(item.id) else { return item }
                // A place of the layout is emptied first, and waits for something else.
                guard let role = item.role, !item.isEmpty else { return nil }
                var place = SlideItem.place(role)
                place.id = item.id
                place.frame = item.frame
                return place
            }
        }
        selection = []
        Haptics.tick()
    }

    func duplicatePicked() {
        guard !selection.isEmpty else { return }
        put(copies(picked, movedBy: 20))
    }

    private func copies(_ items: [SlideItem], movedBy shift: Double) -> [SlideItem] {
        items.map { item in
            var copy = item
            copy.id = UUID()
            var frame = setup.frame(of: item, in: slide.layout)
            frame.x += shift
            frame.y += shift
            copy.frame = frame
            // Out of its place it still looks as it did there.
            if item.role != nil {
                let style = setup.style(of: item, in: slide.layout), plain = setup.style(nil, in: slide.layout)
                copy.role = nil
                if item.kind == .text {
                    copy.size = style.size
                    if style.face != plain.face { copy.face = style.face }
                    if style.isBold { copy.isBold = true }
                    if style.paint != plain.paint { copy.paint = style.paint }
                    if style.anchor != plain.anchor { copy.anchor = style.anchor }
                }
            }
            return copy
        }
    }

    private func put(_ items: [SlideItem]) {
        guard !items.isEmpty else { return }
        edit { $0.items += items }
        selection = Set(items.map(\.id))
    }

    /// Things already at the very front or back change nothing.
    func raise(toFront: Bool) {
        edit { slide in
            let up = slide.items.filter { selection.contains($0.id) }, rest = slide.items.filter { !selection.contains($0.id) }
            slide.items = toFront ? rest + up : up + rest
        }
    }

    func raise(by step: Int) {
        guard let id = selection.first, selection.count == 1 else { raise(toFront: step > 0); return }
        edit { slide in
            guard let now = slide.items.firstIndex(where: { $0.id == id }) else { return }
            let item = slide.items.remove(at: now)
            slide.items.insert(item, at: min(max(now + step, 0), slide.items.count))
        }
    }

    enum Edge { case left, center, right, top, middle, bottom }

    /// To an edge or the middle of the slide; several, all together as they are.
    func align(_ edge: Edge) {
        let shape = setup.shape, layout = slide.layout
        let frames = picked.map { setup.frame(of: $0, in: layout) }
        guard let first = frames.first else { return }
        let all = frames.dropFirst().reduce(first) { $0.union($1) }
        let dx: Double = switch edge { case .left: -all.x; case .center: shape.width / 2 - all.center.x; case .right: shape.width - all.maxX; default: 0 }
        let dy: Double = switch edge { case .top: -all.y; case .middle: shape.height / 2 - all.center.y; case .bottom: shape.height - all.maxY; default: 0 }
        shift(dx, dy)
    }

    func shift(_ dx: Double, _ dy: Double) {
        guard dx != 0 || dy != 0 else { return }
        let setup = setup, layout = slide.layout
        editPicked { item in
            var frame = setup.frame(of: item, in: layout)
            frame.x += dx
            frame.y += dy
            item.frame = frame
        }
    }

    /// Back where its layout puts it.
    func backToPlace() { editPicked { if $0.role != nil { $0.frame = nil; $0.angle = 0 } } }

    // MARK: - Words

    func write(in id: UUID, selectingAll: Bool = false) {
        guard canEdit, let item = slide[id], item.kind == .text || item.kind == .shape, writing != id else { return }
        stopWriting()
        settle()
        selection = [id]
        writing = id
        canvas?.beginWriting(id, selectingAll: selectingAll)
    }

    /// The words so far, from the field over the item.
    func wrote(_ paragraphs: [SlideParagraph]) {
        guard let id = writing, let item = slide[id] else { return }
        let isBlank = paragraphs.allSatisfy { $0.text.isEmpty }
        let words = isBlank && item.role != nil && paragraphs.count == 1 ? [] : paragraphs
        guard item.paragraphs != words else { return }
        let wasSnug = isSnug(item)
        live { slide in
            slide[id]?.paragraphs = words
            if wasSnug, var item = slide[id] { snug(&item); slide[id] = item }
        }
        saveSoon()
    }

    /// What to say with the slide, as it's written: one step when it's left.
    func writeNotes(_ text: String) {
        guard slide.notes != text else { return }
        live { $0.notes = text }
        saveSoon()
    }

    private func isSnug(_ item: SlideItem) -> Bool {
        guard item.kind == .text, item.role == nil, let frame = item.frame else { return false }
        var tight = item
        snug(&tight)
        return abs((tight.frame?.height ?? 0) - frame.height) < 2 || (tight.frame?.height ?? 0) > frame.height
    }

    func stopWriting() {
        guard let id = writing else { return }
        // Dictation can fill the field without telling it was typed in.
        if let words = canvas?.words { wrote(words) }
        writing = nil
        canvas?.endWriting()
        // A text left empty isn't there.
        if let item = slide[id], item.kind == .text, item.role == nil, item.isEmpty {
            selection.remove(id)
            live { $0[id] = nil }
        }
        settle()
        canvas?.slideChanged()
    }

    // MARK: - Copying

    private struct Copied: Codable { var items: [SlideItem]; var pictures: [String: Data] }
    private struct CopiedSlide: Codable { var slide: Slide; var pictures: [String: Data]; var ink: Data? }
    static let itemsType = "com.jotfolk.slide.items", slideType = "com.jotfolk.slide"

    func copyPicked() {
        guard !selection.isEmpty else { return }
        let items = picked, used = Set(items.compactMap(\.picture))
        guard let data = try? PropertyListEncoder().encode(Copied(items: copies(items, movedBy: 0), pictures: photos(current).filter { used.contains($0.key) })) else { return }
        let words = items.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n")
        UIPasteboard.general.setItems([[Self.itemsType: data].merging(words.isEmpty ? [:] : ["public.utf8-plain-text": words]) { a, _ in a }])
        Haptics.tick()
    }

    func copy(_ id: UUID) {
        settle()
        let used = Set(slide(id).items.compactMap(\.picture))
        guard let data = try? PropertyListEncoder().encode(CopiedSlide(slide: slide(id), pictures: photos(id).filter { used.contains($0.key) }, ink: state.ink[id])) else { return }
        UIPasteboard.general.setItems([[Self.slideType: data, "public.utf8-plain-text": slide(id).markdown]])
        Haptics.tick()
    }

    var canPaste: Bool { UIPasteboard.general.contains(pasteboardTypes: [Self.itemsType, Self.slideType]) || UIPasteboard.general.hasImages || UIPasteboard.general.hasStrings }

    func paste() {
        let board = UIPasteboard.general
        if let data = board.data(forPasteboardType: Self.slideType), let one = try? PropertyListDecoder().decode(CopiedSlide.self, from: data) {
            let id = UUID()
            pictures[id] = one.pictures
            perform(goingTo: id) { state in
                state.slides[id] = one.slide
                state.ink[id] = one.ink
                state.order.insert(id, at: min(index + 1, state.order.count))
            }
        } else if let data = board.data(forPasteboardType: Self.itemsType), let some = try? PropertyListDecoder().decode(Copied.self, from: data) {
            for (key, photo) in some.pictures where photos(current)[key] == nil { keep(photo, key) }
            // On the slide they came from they'd fall right on top of themselves.
            let isHere = some.items.contains { new in slide.items.contains { setup.frame(of: $0, in: slide.layout) == new.frame } }
            put(some.items.map { item in
                var item = item
                item.id = UUID()
                if isHere { item.frame?.x += 20; item.frame?.y += 20 }
                return item
            })
        } else if let image = board.image {
            addPicture(image)
        } else if let text = board.string?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            addText(String(text.prefix(4000)))
        }
    }
}

/// How the words at the cursor are.
struct SlidePen: Equatable {
    var marks: TextMarks = []
    var level = 0
    var marker = SlideParagraph.Marker.none
    var size = 24.0
    var isRange = false
}

extension Slide {
    /// Its own things, moved from one shape of slide to the other: what's round stays round.
    mutating func fit(from old: DeckShape, to new: DeckShape) {
        let k = new.width / old.width
        for index in items.indices {
            guard var frame = items[index].frame else { continue }
            let middle = frame.center.x * k
            if [.shape, .picture].contains(items[index].kind) {
                let y = frame.center.y
                frame.width *= min(k, 1)
                frame.height *= min(k, 1)
                frame.y = y - frame.height / 2
            } else { frame.width *= k }
            frame.x = middle - frame.width / 2
            items[index].frame = frame
        }
    }
}

extension Haptics {
    /// The light tick of something falling into place, for what the fingers do outside SwiftUI.
    static func tick() { if isEnabled { UISelectionFeedbackGenerator().selectionChanged() } }
}
#endif
