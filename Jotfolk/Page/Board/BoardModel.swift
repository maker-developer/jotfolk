#if os(iOS)
import JotfolkCore
import JotfolkData
import JotfolkDesign
import PencilKit
import SwiftData
import SwiftUI
import UIKit

/// A drawing while it's open: what's on it, what the hand holds and what's picked. The view
/// (`BoardView`) shows it and reads the fingers; the panels around it act through here.
@Observable
final class BoardModel {
    let block: Block
    let canvas: PageCanvas
    @ObservationIgnored let editor: PageEditor
    /// False on a page shared to look at only: it moves and zooms, nothing else.
    @ObservationIgnored let canEdit: Bool

    private(set) var board: Board
    @ObservationIgnored private(set) var drawing: PKDrawing
    private(set) var hasInk: Bool

    var kit = BoardKit.load() { didSet { if kit != oldValue { kit.save(); view?.toolChanged() } } }
    var tool: BoardTool { didSet { if tool != oldValue { toolChanged(oldValue) } } }
    /// The palette is open.
    var showsInk = false
    var showsAdd = false
    var isRulerOn = false { didSet { view?.toolChanged() } }

    var selection: Set<UUID> = [] { didSet { if selection != oldValue { view?.selectionChanged() } } }
    private(set) var editing: UUID?
    /// Where the picked things are on screen, for the bar that goes with them.
    var selectionFrame: CGRect?
    /// A hand is on the board: the panels step back.
    var isBusy = false { didSet { if isDown != isBusy { isDown = isBusy } } }
    /// Whether the hand itself is down: the ink's canvas takes a moment more to finish a stroke,
    /// and the panels shouldn't wait for it.
    var isDown = false
    var zoom: CGFloat = 1
    private(set) var canUndo = false
    private(set) var canRedo = false
    /// A few words that show for a moment.
    var notice: LocalizedStringKey?

    @ObservationIgnored weak var view: BoardView?
    @ObservationIgnored let undoManager = UndoManager()
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var hasWritten = false
    @ObservationIgnored private var needsInk = false
    @ObservationIgnored private var needsBoard = false
    @ObservationIgnored private var images: [String: UIImage] = [:]
    @ObservationIgnored private var cards: [UUID: BoardCard?] = [:]
    @ObservationIgnored private var pictureData: [String: Data]
    @ObservationIgnored private var loadedInk: Data
    @ObservationIgnored private var lastInstrument: BoardTool

    init(block: Block, canvas: PageCanvas, editor: PageEditor, canEdit: Bool = true) {
        self.canEdit = canEdit
        self.block = block
        self.canvas = canvas
        self.editor = editor
        board = block.board
        loadedInk = canvas.drawing
        let drawing = (try? PKDrawing(data: canvas.drawing)) ?? PKDrawing()
        self.drawing = drawing
        hasInk = !drawing.strokes.isEmpty
        pictureData = canvas.pictures
        let start = BoardTool.instrument(BoardKit.load().last)
        tool = start
        lastInstrument = start
        undoManager.levelsOfUndo = 80
        undoManager.groupsByEvent = false
    }

    var isEmpty: Bool { board.items.isEmpty && !hasInk }
    var picked: [BoardItem] { board.items.filter { selection.contains($0.id) } }
    private var repository: PageRepository? { block.modelContext.map { PageRepository(context: $0) } }

    var sources: BoardSources {
        BoardSources(
            picture: { [weak self] key in
                guard let self else { return nil }
                if let image = images[key] { return image }
                guard let image = pictureData[key].flatMap({ UIImage(data: $0) }) else { return nil }
                images[key] = image
                return image
            },
            card: { [weak self] id in
                guard let self else { return nil }
                if let card = cards[id] { return card }
                let page = repository?.page(with: id).flatMap { $0.isTrashed ? nil : $0 }
                let card = page.map { BoardPicture.card(of: $0) }
                cards[id] = card
                return card
            }
        )
    }

    // MARK: - Tools

    private func toolChanged(_ old: BoardTool) {
        stopWriting()
        if case .instrument(let instrument) = tool { kit.last = instrument }
        if tool != .select { selection = [] }
        if case .instrument = old { lastInstrument = old }
        view?.toolChanged()
    }

    /// The Pencil's double tap: the eraser, and back.
    func swapEraser() { tool = tool == .eraser ? lastInstrument : .eraser }

    /// The ink in the hand (or the last one it held).
    var ink: BoardInk {
        get { kit[instrument] }
        set { kit[instrument] = newValue }
    }

    var instrument: BoardInstrument {
        if case .instrument(let instrument) = tool { return instrument }
        return kit.last
    }

    func color(_ value: UInt32) {
        ink.color = value
        if case .instrument = tool { return }
        tool = .instrument(kit.last)
    }

    // MARK: - Changing

    private struct Moment { var board: Board; var drawing: PKDrawing }

    /// Changes what's on the board, as one step to undo.
    func change(_ edit: (inout Board) -> Void) {
        var new = board
        edit(&new)
        guard new != board else { return }
        remember()
        put(new)
    }

    /// Moves things while a finger is on them; `remember()` came before.
    func put(_ new: Board, saves: Bool = true) {
        board = new
        view?.boardChanged()
        if saves { needsBoard = true; saveSoon() }
    }

    func remember() { remember(Moment(board: board, drawing: drawing)) }

    /// The ink as it was before the stroke now under way.
    func remember(ink before: PKDrawing) { remember(Moment(board: board, drawing: before)) }

    private func remember(_ moment: Moment) {
        undoManager.beginUndoGrouping()
        undoManager.registerUndo(withTarget: self) { model in
            let now = Moment(board: model.board, drawing: model.drawing)
            model.stopWriting()
            model.remember(now)
            model.selection = model.selection.filter { moment.board[$0] != nil }
            if model.drawing != moment.drawing { model.setInk(moment.drawing) }
            model.put(moment.board)
        }
        undoManager.endUndoGrouping()
        refreshUndo()
    }

    private func refreshUndo() {
        canUndo = undoManager.canUndo
        canRedo = undoManager.canRedo
    }

    func undo() {
        stopWriting()
        guard undoManager.canUndo else { return }
        undoManager.undo()
        refreshUndo()
        Sounds.play(.undo)
    }

    func redo() {
        stopWriting()
        guard undoManager.canRedo else { return }
        undoManager.redo()
        refreshUndo()
    }

    /// New ink, from the hand.
    func inked(_ new: PKDrawing) {
        drawing = new
        hasInk = !new.strokes.isEmpty
        needsInk = true
        saveSoon()
    }

    /// New ink, from the app: undone, moved or cleaned up.
    func setInk(_ new: PKDrawing) {
        inked(new)
        view?.show(new)
    }

    // MARK: - Saving

    private func saveSoon() {
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    func save() {
        saveTask?.cancel()
        saveTask = nil
        guard !block.isDeleted, block.modelContext != nil else { return }
        if needsInk {
            needsInk = false
            loadedInk = drawing.dataRepresentation()
            editor.saveDrawing(loadedInk, contentBottom: drawing.strokes.isEmpty ? 0 : Double(drawing.bounds.maxY), in: canvas)
        }
        if needsBoard {
            needsBoard = false
            editor.saveBoard(board, in: block)
        }
    }

    /// Something else changed it (a sync, a version restored): show that.
    func refresh() {
        guard saveTask == nil, !needsInk, !needsBoard, !isBusy, editing == nil else { return }
        if canvas.drawing != loadedInk {
            loadedInk = canvas.drawing
            drawing = (try? PKDrawing(data: canvas.drawing)) ?? PKDrawing()
            hasInk = !drawing.strokes.isEmpty
            view?.show(drawing)
        }
        pictureData = canvas.pictures
        if block.board != board {
            board = block.board
            selection = selection.filter { board[$0] != nil }
            view?.boardChanged()
        }
        view?.paperChanged()
    }

    func setPaper(_ paper: PaperStyle) {
        editor.setPaper(paper, of: canvas)
        view?.paperChanged()
    }

    func setTone(_ tone: BoardTone) {
        change { $0.tone = tone }
        view?.paperChanged()
    }

    // MARK: - Adding

    /// The middle of what's on screen, moved a little for each thing added in a row.
    private func place(_ width: Double, _ height: Double, at point: BoardPoint? = nil) -> BoardRect {
        let center = point ?? view?.middle ?? BoardPoint(0, 0)
        var rect = BoardRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
        var tries = 0
        while tries < 12, board.items.contains(where: { $0.kind != .section && abs($0.frame.x - rect.x) < 12 && abs($0.frame.y - rect.y) < 12 }) {
            rect.x += 26
            rect.y += 26
            tries += 1
        }
        return rect
    }

    private func add(_ item: BoardItem, writes: Bool) {
        change { $0.items.append(item) }
        tool = .select
        selection = [item.id]
        Sounds.play(.drop)
        if writes { write(in: item.id) }
    }

    func addNote(at point: BoardPoint? = nil, text: String = "") {
        let paint = board.items.last { $0.kind == .note }?.paint ?? .honey
        add(BoardItem(.note, frame: place(168, 168, at: point), text: text, paint: paint), writes: text.isEmpty)
    }

    func addText(at point: BoardPoint? = nil, text: String = "") {
        var item = BoardItem(.text, frame: place(280, 30, at: point), text: text, paint: .ink, fontSize: 24)
        item.frame.height = BoardPainter.height(ofText: item)
        add(item, writes: text.isEmpty)
    }

    func addShape(_ shape: BoardShape) {
        let size: (Double, Double) = switch shape {
        case .rectangle: (210, 130)
        case .pill: (200, 80)
        case .ellipse: (170, 170)
        case .diamond: (200, 160)
        case .triangle: (180, 160)
        case .star: (180, 180)
        }
        let paints: [BoardPaint] = [.sky, .sage, .coral, .violet, .teal, .rose]
        let paint = paints[board.items.filter { $0.kind == .shape }.count % paints.count]
        add(BoardItem(.shape, frame: place(size.0, size.1), paint: paint, shape: shape), writes: false)
    }

    func addSection() {
        let item = BoardItem(.section, frame: place(420, 320), text: String(localized: "Section"), paint: .sky)
        add(item, writes: true)
    }

    func addArrow() {
        let rect = place(220, 60)
        add(.arrow(from: BoardPoint(rect.x, rect.maxY), to: BoardPoint(rect.maxX, rect.y)), writes: false)
    }

    func addPicture(_ image: UIImage, at point: BoardPoint? = nil) {
        // Kept a little smaller than a page's photo: all of a board's travel together.
        guard let data = Self.packed(image), let repository else { return }
        let key = repository.addPicture(data, to: canvas)
        pictureData[key] = data
        let ratio = image.size.height / max(1, image.size.width)
        let width = ratio > 1 ? 280 / ratio : 280
        var item = BoardItem(.picture, frame: place(Double(width) + 14, Double(width * ratio) + 14, at: point), paint: .honey)
        item.picture = key
        add(item, writes: false)
    }

    private static func packed(_ image: UIImage) -> Data? {
        let scale = min(1, 1600 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }.jpegData(compressionQuality: 0.8)
    }

    func addCard(of page: UUID, at point: BoardPoint? = nil) {
        var item = BoardItem(.card, frame: place(270, 78, at: point), paint: .paper)
        item.page = page
        add(item, writes: false)
    }

    func paste(at point: BoardPoint? = nil) {
        let board = UIPasteboard.general
        if let data = board.data(forPasteboardType: Self.type), let items = try? JSONDecoder().decode([BoardItem].self, from: data), !items.isEmpty {
            var made: Set<UUID> = []
            change { new in
                var other = Board(items: items)
                guard let bounds = other.bounds else { return }
                let middle = point ?? view?.middle ?? bounds.center
                made = other.duplicate(Set(items.map(\.id)), by: middle - bounds.center)
                new.items += other.items.filter { made.contains($0.id) }
            }
            tool = .select
            selection = made
        } else if let image = board.image {
            addPicture(image, at: point)
        } else if let text = board.string?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            addNote(at: point, text: String(text.prefix(2000)))
        }
    }

    private static let type = "com.jotfolk.board"

    func copy() {
        guard !selection.isEmpty else { return }
        let items = board.items.filter { selection.contains($0.id) || ($0.kind == .arrow && $0.from.map(selection.contains) == true && $0.to.map(selection.contains) == true) }
        // Things that hang from a page or a photo of this board only make sense here.
        guard let data = try? JSONEncoder().encode(items.filter { $0.kind != .picture }) else { return }
        UIPasteboard.general.setItems([[Self.type: data, "public.utf8-plain-text": Board(items: items).plainText]])
    }

    func use(_ starter: BoardStarter) {
        let spanish = Bundle.main.preferredLocalizations.first?.hasPrefix("es") == true
        let made = starter.board { spanish ? $1 : $0 }
        change { $0.items += made.items }
        tool = .select
        Sounds.play(.create)
        view?.fit(animated: true)
    }

    // MARK: - What's picked

    func selectAll() {
        tool = .select
        selection = Set(board.items.map(\.id))
    }

    func deleteSelection() {
        guard !selection.isEmpty else { return }
        let gone = selection
        stopWriting()
        selection = []
        change { $0.remove(gone) }
        Sounds.delete()
    }

    func duplicateSelection() {
        var made: Set<UUID> = []
        change { made = $0.duplicate(selection) }
        selection = made
    }

    func paint(_ paint: BoardPaint) {
        change { board in for id in selection { board[id]?.paint = paint } }
    }

    func raise(toFront: Bool) { change { $0.raise(selection, toFront: toFront) } }

    func grow(from id: UUID, toward side: BoardPoint) {
        var made: UUID?
        change { made = $0.grow(from: id, toward: side) }
        guard let made else { return }
        selection = [made]
        write(in: made)
    }

    /// Joins two picked things, or lets go of the arrow between them.
    func connectSelection() {
        let ids = picked.filter { $0.kind != .arrow }.map(\.id)
        guard ids.count > 1 else { return }
        change { board in
            for (a, b) in zip(ids, ids.dropFirst()) { board.items.append(.arrow(joining: a, b)) }
        }
    }

    /// A to-do with each picked note's words, where the assistant puts them too.
    func makeTasks() {
        guard let repository else { return }
        let texts = picked.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !texts.isEmpty else { return }
        let tools = AssistantTools(repository: repository, edits: EditSession())
        let list = tools.run("create_page", ["title": "Tareas"]).response
        for text in texts {
            var args: [String: JSONValue] = ["text": .string(text.replacingOccurrences(of: "\n", with: " "))]
            if let id = (list["created_page_id"] ?? list["existing_page_id"])?.stringValue { args["page"] = .string(id) }
            _ = tools.run("create_task", .object(args))
        }
        Sounds.play(.create)
        say(texts.count == 1 ? "Added to your to-dos" : "\(texts.count) added to your to-dos")
    }

    func say(_ words: LocalizedStringKey) {
        notice = words
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.2))
            if notice == words { notice = nil }
        }
    }

    // MARK: - Writing

    func write(in id: UUID) {
        guard let item = board[id], item.kind != .picture, item.kind != .card else { return }
        editing = id
        hasWritten = false
        view?.beginWriting(item)
    }

    /// The words so far, from the field over the item.
    func wrote(_ text: String) {
        guard let editing, var item = board[editing], item.text != text else { return }
        if !hasWritten { remember(); hasWritten = true }
        item.text = text
        if item.kind == .text { item.frame.height = BoardPainter.height(ofText: item) }
        var new = board
        new[editing] = item
        put(new)
    }

    func stopWriting() {
        guard let id = editing else { return }
        // Dictation and assistive tools can fill the field without telling it was typed in.
        if let words = view?.words { wrote(words) }
        editing = nil
        view?.endWriting()
        // A text left empty isn't there.
        if board[id]?.kind == .text, board[id]?.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true {
            selection.remove(id)
            var new = board
            new.remove([id])
            put(new)
        } else {
            view?.boardChanged()
        }
    }
}
#endif
