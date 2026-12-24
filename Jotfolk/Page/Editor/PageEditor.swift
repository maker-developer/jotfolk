import Foundation
import Observation
import SwiftData
import JotfolkCore
import JotfolkData

/// A block's text view, as the editor sees it: something that can take or give up the keyboard.
protocol BlockTextInput: AnyObject {
    /// Makes this block the one being edited, with the caret at a UTF-16 offset (`nil` = end).
    func focus(caret: Int?)
    func resign()
    /// Adds or removes a mark on the selection (or for the next typed text).
    func toggle(_ mark: TextMarks)
    /// Colours the selection, or the whole block when nothing is selected.
    func color(_ color: OptionColor?, background: Bool)
    /// How many letters it has.
    var wordCount: Int { get }
    /// Its words are there but not seen: an agent is about to write them.
    func coverWords()
    /// Shows them up to a part of the whole, from 0 to 1, and says where the last letter seen is
    /// in the window.
    func uncover(_ part: Double) -> CGPoint?
    func showWords()
}

/// The editing session of one page: which block has the keyboard, and what each keystroke,
/// toolbar button or tap does to the blocks. The rules themselves live in `BlockEditing`.
@Observable
final class PageEditor {
    struct Row: Identifiable {
        let block: Block
        /// The number shown before a numbered list item.
        let number: Int?
        var id: UUID { block.uuid }
    }

    struct FocusRequest: Equatable {
        var id: UUID
        var caret: Int?
    }

    /// A request to link a page from a block: typed `@` (with its position) or the toolbar.
    struct LinkRequest: Identifiable {
        let id = UUID()
        var blockID: UUID?
        /// Where the typed `@` is, to remove it once a page is chosen.
        var atLocation: Int?
    }

    /// A request to comment on the page, or on one block of it (with its words).
    struct CommentRequest: Identifiable {
        let id = UUID()
        var blockID: UUID?
        var quote: String = ""
    }

    /// A request to pick a due day on the calendar for a to-do.
    struct DueDateRequest: Identifiable {
        let id = UUID()
        var blockID: UUID
    }

    /// A request to pick the time a to-do reminds you.
    struct ReminderRequest: Identifiable {
        let id = UUID()
        var blockID: UUID
    }

    let page: Page

    /// The block being edited, if any.
    private(set) var focusedBlockID: UUID?
    /// A focus asked for a block whose text view is not on screen yet.
    var pendingFocus: FocusRequest?

    /// Length of the selection in the focused block; the toolbar shows formatting when > 0.
    private(set) var selectionLength = 0
    /// Marks at the selection, to light up the formatting buttons.
    private(set) var activeMarks: TextMarks = []

    // Sheets the page presents for the editor.
    var linkRequest: LinkRequest?
    /// Comments to show (the Comments sheet), maybe starting one on a block.
    var commentRequest: CommentRequest?
    var isPickingPhoto = false
    var isTakingPhoto = false
    var isPickingPDF = false
    /// The ready-made functions, to add one.
    var isPickingRecipe = false
    var isOrganizing = false
    var dueDateRequest: DueDateRequest?
    var reminderRequest: ReminderRequest?
    /// Set when a reminder was added but notifications are turned off for the app.
    var showsNotificationsOff = false
    /// Set when a to-do was made an alarm but alarms are turned off for the app.
    var showsAlarmsOff = false
    /// A block an agent needs in sight.
    var agentScroll: UUID?
    /// A canvas just inserted, to open full screen where there is no Apple Pencil.
    var canvasToOpen: UUID?
    /// An equation just inserted, to open its editor.
    var equationToEdit: UUID?

    @ObservationIgnored private var inputs: [UUID: WeakInput] = [:]

    init(page: Page) {
        self.page = page
    }

    private var repository: PageRepository? {
        page.modelContext.map(PageRepository.init(context:))
    }

    // MARK: - Reading

    var blocks: [Block] { page.orderedBlocks }

    /// The blocks to draw: numbered, and without the content of collapsed toggles.
    var visibleRows: [Row] {
        let blocks = blocks
        let shapes = blocks.map(\.shape)
        let numbers = BlockEditing.listNumbers(shapes)
        // Column groups draw their own blocks, so the page list skips them.
        let hidden = BlockEditing.hiddenBlocks(
            shapes,
            collapsed: blocks.map { $0.isCollapsed || $0.type == .columns },
            folds: blocks.map { $0.folds || $0.type == .columns }
        )
        return blocks.indices
            .filter { !hidden[$0] }
            .map { Row(block: blocks[$0], number: numbers[$0]) }
    }

    var focusedBlock: Block? {
        guard let focusedBlockID else { return nil }
        return blocks.first { $0.uuid == focusedBlockID }
    }

    var isEditing: Bool { focusedBlockID != nil }

    // MARK: - Focus

    func register(_ input: BlockTextInput, for id: UUID) {
        inputs[id] = WeakInput(value: input)
        if let request = pendingFocus, request.id == id {
            pendingFocus = nil
            DispatchQueue.main.async { input.focus(caret: request.caret) }
        }
    }

    func input(_ id: UUID) -> BlockTextInput? { inputs[id]?.value }

    func unregister(_ input: BlockTextInput, for id: UUID) {
        if inputs[id]?.value === input { inputs[id] = nil }
    }

    /// Moves the keyboard to a block. If its text view isn't on screen yet, it takes the
    /// focus as soon as it registers.
    func focus(_ block: Block, caret: Int? = nil) {
        if let input = inputs[block.uuid]?.value {
            pendingFocus = nil
            input.focus(caret: caret)
        } else {
            pendingFocus = FocusRequest(id: block.uuid, caret: caret)
        }
    }

    func didBeginEditing(_ block: Block) {
        if isSelecting { endSelecting() }
        focusedBlockID = block.uuid
    }

    func didEndEditing(_ block: Block) {
        if slash?.blockID == block.uuid { slash = nil }
        if focusedBlockID == block.uuid {
            focusedBlockID = nil
            selectionLength = 0
        }
    }

    func selectionDidChange(in block: Block, length: Int, marks: TextMarks) {
        guard focusedBlockID == block.uuid else { return }
        if selectionLength != length { selectionLength = length }
        if activeMarks != marks { activeMarks = marks }
    }

    func toggleMark(_ mark: TextMarks) {
        guard let id = focusedBlockID else { return }
        inputs[id]?.value?.toggle(mark)
    }

    func applyColor(_ color: OptionColor?, background: Bool) {
        guard let id = focusedBlockID else { return }
        inputs[id]?.value?.color(color, background: background)
    }

    func dismissKeyboard() {
        if let id = focusedBlockID { inputs[id]?.value?.resign() }
        if tableCell != nil { tableKeyboardDismissals += 1 }
    }

    // MARK: - Typing

    func textDidChange(_ block: Block, to text: String, rich: RichText? = nil) {
        guard let repository else { return }
        trackSlash(in: block, old: block.plainText, new: text)
        if block.type == .paragraph, let shortcut = BlockEditing.shortcut(in: text) {
            apply(shortcut.type, to: block, text: shortcut.remainder)
            return
        }
        repository.setText(block, text, rich: rich)
    }

    /// `@` typed at a word start: offer to link a page.
    func mentionTyped(in block: Block, at location: Int) {
        linkRequest = LinkRequest(blockID: block.uuid, atLocation: location)
    }

    /// Return with the caret between `before` and `after`.
    func returnPressed(in block: Block, before: String, after: String) {
        guard let repository else { return }
        // Return while `/` is open picks the first command.
        if let slash, slash.blockID == block.uuid, let first = SlashCommand.matching(slash.query).first {
            runSlash(first)
            return
        }
        if isList {
            returnInList(block, before: before, after: after)
            return
        }
        var action = BlockEditing.returnAction(for: block.shape, text: before + after)
        // A toggle heading puts what comes next inside it, like a toggle.
        if block.folds, block.type != .toggle, !(before + after).isEmpty, !before.isEmpty {
            action = .split(newType: .paragraph, newIndent: min(block.indent + 1, BlockEditing.maxIndent))
        }
        switch action {
        case .lineBreak:
            repository.setText(block, before + "\n" + after)
            focus(block, caret: (before + "\n").utf16.count)
        case .convert(let type):
            repository.setType(block, type)
        case .outdent:
            repository.setIndent(block, block.indent - 1)
        case .split(let newType, let newIndent):
            if before.isEmpty && !after.isEmpty {
                // Return at the start of a line pushes it down, like in any text editor.
                let previous = previousBlock(of: block)
                let keepsType = [.bulleted, .numbered, .todo].contains(block.type)
                repository.insertBlock(in: page, after: previous, type: keepsType ? block.type : .paragraph, indent: block.indent)
                focus(block, caret: 0)
                return
            }
            let total = block.plainText.utf16.count
            let head = block.rich.slice(0..<min(before.utf16.count, total))
            let tail = block.rich.slice(max(total - after.utf16.count, 0)..<total)
            repository.setText(block, before, rich: head)
            if block.folds, block.isCollapsed {
                repository.setCollapsed(block, false)
            }
            let next = repository.insertBlock(in: page, after: block, type: newType, text: after, indent: newIndent)
            repository.setText(next, after, rich: tail)
            focus(next, caret: 0)
        }
    }

    /// In a list, Return goes on to the next thing to do, and an empty one ends the writing.
    private func returnInList(_ block: Block, before: String, after: String) {
        guard let repository else { return }
        guard !(before + after).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            dismissKeyboard()
            return
        }
        var indent = block.type == .todo ? block.indent : 0
        if before.isEmpty {
            focus(repository.insertBlock(in: page, after: previousBlock(of: block), type: .todo, indent: indent))
            return
        }
        // After one that holds others, it's one more of them: else it would take them away.
        if let next = nextBlock(of: block), next.type == .todo, next.indent > indent { indent = next.indent }
        let total = block.plainText.utf16.count
        let head = block.rich.slice(0..<min(before.utf16.count, total)), tail = block.rich.slice(max(total - after.utf16.count, 0)..<total)
        repository.setText(block, before, rich: head)
        let next = repository.insertBlock(in: page, after: block, type: .todo, text: after, indent: indent)
        repository.setText(next, after, rich: tail)
        focus(next, caret: 0)
    }

    /// Backspace with the caret at the very start of a block.
    func backspaceAtStart(of block: Block) {
        guard let repository else { return }
        if isList {
            if !block.checklistItem.isBlank {
                if block.indent > 0 { repository.setIndent(block, block.indent - 1) }
            } else if let previous = blocks.prefix(while: { $0.uuid != block.uuid }).last(where: { !$0.isChecked && !$0.checklistItem.isBlank }) {
                // The list takes the empty line away once the keyboard has left it.
                focus(previous, caret: previous.plainText.utf16.count)
            } else {
                dismissKeyboard()
            }
            return
        }
        let previous = previousVisibleBlock(of: block)
        switch BlockEditing.backspaceAction(for: block.shape, previous: previous?.shape) {
        case .convertToParagraph:
            repository.setType(block, .paragraph)
        case .outdent:
            repository.setIndent(block, block.indent - 1)
        case .mergeIntoPrevious:
            guard let previous else { return }
            let caret = previous.plainText.utf16.count
            let merged = previous.rich.appending(block.rich, length: caret, otherLength: block.plainText.utf16.count)
            repository.setText(previous, previous.plainText + block.plainText, rich: merged)
            // Hand the keyboard over before the block disappears, so it doesn't flicker.
            focus(previous, caret: caret)
            repository.deleteBlock(block)
        case .deletePrevious:
            if let previous { repository.deleteBlock(previous) }
        case .nothing:
            break
        }
    }

    /// Text with line breaks pasted into a block: one block per line.
    func paste(in block: Block, before: String, pasted: String, after: String) {
        guard let repository else { return }
        let lines = pasted.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        guard lines.count > 1 else {
            repository.setText(block, before + pasted + after)
            focus(block, caret: (before + pasted).utf16.count)
            return
        }
        repository.setText(block, before + lines[0])
        let continues = [.bulleted, .numbered, .todo].contains(block.type)
        let next: BlockType = isList ? .todo : continues ? block.type : .paragraph
        var last = block
        for line in lines.dropFirst() {
            last = repository.insertBlock(in: page, after: last, type: next, text: line, indent: block.indent)
        }
        let caret = last.plainText.utf16.count
        repository.setText(last, last.plainText + after)
        focus(last, caret: caret)
    }

    // MARK: - Toolbar

    func setType(_ type: BlockType) {
        guard let block = focusedBlock else { return }
        apply(type, to: block, text: block.plainText)
    }

    func toggleTodo() {
        guard let block = focusedBlock else { return }
        apply(block.type == .todo ? .paragraph : .todo, to: block, text: block.plainText)
    }

    func indent() {
        guard let repository, let block = focusedBlock else { return }
        let allowed = BlockEditing.allowedIndent(after: previousBlock(of: block)?.shape)
        repository.setIndent(block, min(block.indent + 1, allowed))
    }

    func outdent() {
        guard let repository, let block = focusedBlock else { return }
        repository.setIndent(block, block.indent - 1)
    }

    func moveFocused(by offset: Int) {
        guard let repository, let block = focusedBlock else { return }
        repository.moveBlock(block, by: offset)
        focus(block)
    }

    func duplicateFocused() {
        guard let repository, let block = focusedBlock else { return }
        guard let copy = repository.copyBlocks([block], into: page, after: block).first else { return }
        ReminderScheduler.shared.refreshSoon()
        if copy.type.hasText { focus(copy) }
    }

    func deleteFocused() {
        guard let repository, let block = focusedBlock else { return }
        if let previous = previousVisibleBlock(of: block), previous.type.hasText {
            focus(previous)
        } else if let next = nextBlock(of: block), next.type.hasText {
            focus(next, caret: 0)
        } else {
            dismissKeyboard()
        }
        repository.deleteBlock(block)
    }

    // MARK: - Selecting blocks

    /// Picking blocks to change together: tapping a block selects it instead of writing in it.
    private(set) var isSelecting = false
    /// The blocks picked (as drawn; what a collapsed toggle hides goes with it).
    private(set) var selection: Set<UUID> = []

    func beginSelecting(with block: Block? = nil) {
        if isFinding { endFinding() }
        dismissKeyboard()
        slash = nil
        selection = block.map { [$0.uuid] } ?? []
        isSelecting = true
    }

    func endSelecting() {
        isSelecting = false
        selection = []
    }

    func toggleSelected(_ block: Block) {
        if selection.contains(block.uuid) {
            selection.remove(block.uuid)
        } else {
            selection.insert(block.uuid)
        }
    }

    var allSelected: Bool {
        let rows = visibleRows
        return !rows.isEmpty && rows.allSatisfy { selection.contains($0.id) }
    }

    func selectAll() {
        selection = allSelected ? [] : Set(visibleRows.map(\.id))
    }

    /// The selected blocks in page order, with the blocks folded inside them.
    var selectedBlocks: [Block] {
        let visible = Set(visibleRows.map(\.id))
        var picked: [Block] = []
        var insideSelected = false
        for block in blocks {
            if visible.contains(block.uuid) { insideSelected = selection.contains(block.uuid) }
            if insideSelected { picked.append(block) }
        }
        return picked
    }

    /// The selected blocks as drawn (not what is folded inside them).
    private var selectedRows: [Block] {
        visibleRows.map(\.block).filter { selection.contains($0.uuid) }
    }

    /// How many blocks are picked (as drawn; an undo can take some away).
    var selectedCount: Int { selectedRows.count }

    var canIndentSelection: Bool {
        guard let first = selectedBlocks.first else { return false }
        return first.indent + 1 <= BlockEditing.allowedIndent(after: previousBlock(of: first)?.shape)
    }

    var canOutdentSelection: Bool {
        selectedBlocks.contains { $0.indent > 0 }
    }

    func setSelectedType(_ type: BlockType) {
        guard let repository else { return }
        for block in selectedRows where block.type.hasText && block.type != type {
            repository.setType(block, type)
        }
    }

    func indentSelection() {
        guard let repository, canIndentSelection else { return }
        for block in selectedBlocks { repository.setIndent(block, block.indent + 1) }
    }

    func outdentSelection() {
        guard let repository else { return }
        for block in selectedBlocks where block.indent > 0 { repository.setIndent(block, block.indent - 1) }
    }

    /// Moves the selected blocks together past the block above (`-1`) or below (`+1`), with
    /// what is folded inside that block.
    func moveSelection(by offset: Int) {
        guard let repository else { return }
        let all = blocks
        let picked = Set(selectedBlocks.map(\.uuid))
        let rows = visibleRows.map(\.block)
        let source = IndexSet(all.indices.filter { picked.contains(all[$0].uuid) })
        guard let firstPicked = source.first, let lastPicked = source.last else { return }
        let destination: Int
        if offset < 0 {
            // Above the nearest drawn block before the selection.
            guard let above = rows.last(where: { row in
                all.firstIndex { $0.uuid == row.uuid }.map { $0 < firstPicked } ?? false
            }), let index = all.firstIndex(where: { $0.uuid == above.uuid }) else { return }
            destination = index
        } else {
            // Below the nearest drawn block after the selection, and what it folds.
            guard let below = rows.first(where: { row in
                all.firstIndex { $0.uuid == row.uuid }.map { $0 > lastPicked } ?? false
            }), let index = all.firstIndex(where: { $0.uuid == below.uuid }) else { return }
            let nextRow = rows.first { row in
                all.firstIndex { $0.uuid == row.uuid }.map { $0 > index } ?? false
            }
            destination = nextRow.flatMap { row in all.firstIndex { $0.uuid == row.uuid } } ?? all.count
        }
        repository.reorderBlocks(in: page, fromOffsets: source, toOffset: destination)
    }

    /// Copies of the selected blocks right after them; the copies become the selection.
    func duplicateSelection() {
        guard let repository else { return }
        let picked = selectedBlocks
        guard let last = picked.last else { return }
        let copies = repository.copyBlocks(picked, into: page, after: last)
        selection = Set(copies.map(\.uuid))
        ReminderScheduler.shared.refreshSoon()
    }

    /// Puts the selected blocks on the clipboard as Markdown, to paste anywhere.
    func copySelection() {
        guard let repository else { return }
        let picked = selectedBlocks
        guard !picked.isEmpty else { return }
        let text = PageExport.exporter(for: page, repository: repository).markdown(of: picked)
        Clipboard.copy(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Colours the whole text of the selected blocks.
    func colorSelection(_ color: OptionColor?, background: Bool) {
        guard let repository else { return }
        for block in selectedRows where block.type.hasText {
            let length = (block.plainText as NSString).length
            guard length > 0 else { continue }
            repository.setText(block, block.plainText, rich: block.rich.coloring(color, background: background, in: 0..<length, textLength: length))
        }
    }

    func deleteSelection() {
        guard let repository else { return }
        let picked = selectedBlocks
        guard !picked.isEmpty else { return }
        let hadReminders = picked.contains { $0.reminderTime != nil }
        Sounds.delete()
        for block in picked { repository.deleteBlock(block) }
        if hadReminders { ReminderScheduler.shared.refreshSoon() }
        endSelecting()
    }

    // MARK: - Find and replace

    /// A place where the words being looked for appear.
    struct FindMatch: Equatable {
        var blockID: UUID
        var range: Range<Int>
    }

    /// The find bar is open.
    private(set) var isFinding = false
    var findQuery = "" {
        didSet { if findQuery != oldValue { currentMatchIndex = 0 } }
    }
    var replacement = ""
    var showsReplace = false
    private(set) var currentMatchIndex = 0
    /// Bumped to scroll the page to the current match.
    private(set) var findScroll: FindMatch?

    func beginFinding(replacing: Bool = false) {
        if isSelecting { endSelecting() }
        dismissKeyboard()
        if replacing { showsReplace = true }
        isFinding = true
    }

    func endFinding() {
        isFinding = false
        showsReplace = false
        findScroll = nil
    }

    /// Every match in the page as drawn, in order (tables and what collapsed toggles hide aren't
    /// searched).
    var matches: [FindMatch] {
        guard isFinding, !findQuery.isEmpty else { return [] }
        let rows = visibleRows
        // Every row asks while drawing, so the search runs once per change of the page.
        var hasher = Hasher()
        hasher.combine(findQuery)
        hasher.combine(page.updatedAt)
        for row in rows { hasher.combine(row.id) }
        let key = hasher.finalize()
        if let matchCache, matchCache.key == key { return matchCache.matches }
        let found = rows.flatMap { row in
            findRanges(of: row.block).map { FindMatch(blockID: row.id, range: $0) }
        }
        matchCache = (key, found)
        return found
    }

    @ObservationIgnored private var matchCache: (key: Int, matches: [FindMatch])?

    var currentMatch: FindMatch? {
        let matches = matches
        guard !matches.isEmpty else { return nil }
        return matches[min(currentMatchIndex, matches.count - 1)]
    }

    /// Where the words appear in one block, to highlight them.
    func findRanges(in block: Block) -> [Range<Int>] {
        guard isFinding, !findQuery.isEmpty else { return [] }
        return findRanges(of: block)
    }

    private func findRanges(of block: Block) -> [Range<Int>] {
        guard block.type.hasText else { return [] }
        return TextFind.ranges(of: findQuery, in: block.plainText)
    }

    func nextMatch() { stepMatch(by: 1) }
    func previousMatch() { stepMatch(by: -1) }

    private func stepMatch(by offset: Int) {
        let count = matches.count
        guard count > 0 else { return }
        currentMatchIndex = ((min(currentMatchIndex, count - 1) + offset) % count + count) % count
        findScroll = currentMatch
    }

    /// Scrolls to the current match (after typing in the find field).
    func showCurrentMatch() {
        findScroll = currentMatch
    }

    func replaceCurrent() {
        guard let repository, let match = currentMatch,
              let block = blocks.first(where: { $0.uuid == match.blockID }) else { return }
        let (text, rich) = TextFind.replacing([match.range], in: block.plainText, rich: block.rich, with: replacement)
        repository.setText(block, text, rich: rich)
        // The next match now sits where this one was.
        let count = matches.count
        if count > 0 { currentMatchIndex = min(currentMatchIndex, count - 1) }
        findScroll = currentMatch
    }

    /// Replaces every match in the page; answers how many.
    @discardableResult
    func replaceAll() -> Int {
        guard let repository else { return 0 }
        let grouped = Dictionary(grouping: matches, by: \.blockID)
        var count = 0
        for block in blocks {
            guard let found = grouped[block.uuid] else { continue }
            let (text, rich) = TextFind.replacing(found.map(\.range), in: block.plainText, rich: block.rich, with: replacement)
            repository.setText(block, text, rich: rich)
            count += found.count
        }
        currentMatchIndex = 0
        return count
    }

    // MARK: - Undo

    private var undoManager: UndoManager? { page.modelContext?.undoManager }

    var canUndo: Bool { undoManager?.canUndo ?? false }
    var canRedo: Bool { undoManager?.canRedo ?? false }

    func undo() {
        undoManager?.undo()
    }

    func redo() {
        undoManager?.redo()
    }

    // MARK: - Inserting

    /// Links a page where the `@` was typed, or after the focused block.
    func insertLink(to target: Page, for request: LinkRequest) {
        guard let repository else { return }
        let block = request.blockID.flatMap { id in blocks.first { $0.uuid == id } }
        if let block, let location = request.atLocation {
            let text = block.plainText as NSString
            if location < text.length, text.substring(with: NSRange(location: location, length: 1)) == "@" {
                let rich = block.rich
                let length = text.length
                let without = rich.slice(0..<location).appending(rich.slice(location + 1..<length), length: location, otherLength: length - location - 1)
                repository.setText(block, text.replacingCharacters(in: NSRange(location: location, length: 1), with: ""), rich: without)
            }
        }
        let link: Block
        if let block, block.type == .paragraph, block.plainText.isEmpty {
            repository.makePageLink(block, to: target)
            link = block
        } else {
            link = repository.insertPageLink(in: page, after: block ?? blocks.last, to: target)
        }
        // Keep writing on the line after the link.
        if let next = nextBlock(of: link), next.type == .paragraph, next.plainText.isEmpty {
            focus(next)
        } else {
            focus(repository.insertBlock(in: page, after: link, indent: link.indent))
        }
    }

    /// A date chosen after typing `@`. On a to-do it becomes the due day (and, with `remind`,
    /// a 9:00 reminder that day); anywhere else the date is written in place, marked so it
    /// stands out.
    func insertDate(_ date: Date, remind: Bool, for request: LinkRequest) {
        guard let repository,
              let block = request.blockID.flatMap({ id in blocks.first { $0.uuid == id } }) else { return }
        let text = block.plainText as NSString
        var location = min(request.atLocation ?? text.length, text.length)
        var length = 0
        if location < text.length, text.substring(with: NSRange(location: location, length: 1)) == "@" {
            length = 1
        }
        if block.type == .todo {
            if length == 1 {
                let rich = block.rich.replacing(location..<location + 1, textLength: text.length, with: 0, marks: [])
                repository.setText(block, text.replacingCharacters(in: NSRange(location: location, length: 1), with: ""), rich: rich)
            }
            setDue(DueDay(date), for: block)
            if remind { setReminder(AccountPreferences.current.reminderTime, for: block) }
            focus(block, caret: location)
            return
        }
        let words = Self.mention(for: date)
        let inserted = words as NSString
        let rich = block.rich.replacing(location..<location + length, textLength: text.length, with: inserted.length, marks: .date)
        // A space after the date, so what comes next isn't part of it.
        let spaced = text.replacingCharacters(in: NSRange(location: location, length: length), with: words + " ")
        let finalRich = rich.replacing(location + inserted.length..<location + inserted.length, textLength: text.length - length + inserted.length, with: 1, marks: [])
        repository.setText(block, spaced, rich: finalRich)
        location += inserted.length + 1
        focus(block, caret: location)
    }

    /// "Today", "Tomorrow" or the date written out ("Mon 15 Dec").
    static func mention(for date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return String(localized: "Today") }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return String(localized: "Tomorrow")
        }
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        return sameYear
            ? date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
            : date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    /// Creates a subpage with `title` and links it.
    func insertNewPageLink(titled title: String, for request: LinkRequest) {
        guard let repository else { return }
        let child = repository.createPage(title: title, parent: page)
        insertLink(to: child, for: request)
    }

    /// Adds a picture after the focused block (or at the end).
    func insertImage(_ data: Data) {
        guard let repository else { return }
        let anchor = focusedBlock ?? blocks.last
        let image = repository.insertImage(in: page, after: anchor, data: data)
        if nextBlock(of: image) == nil {
            focus(repository.insertBlock(in: page, after: image, indent: image.indent))
        }
    }

    /// Adds a handwriting canvas after the focused block (or at the end), with a line to keep
    /// writing after it. The keyboard goes away so the Apple Pencil can start at once.
    func insertCanvas() {
        guard let repository else { return }
        let anchor = focusedBlock ?? blocks.last
        let block = repository.insertCanvas(in: page, after: anchor)
        if nextBlock(of: block) == nil {
            repository.insertBlock(in: page, after: block)
        }
        dismissKeyboard()
        canvasToOpen = block.uuid
    }

    /// Stores what was drawn and makes the canvas taller when the writing reaches its bottom.
    /// PencilKit keeps its own undo for strokes, so these saves stay out of the page's undo.
    func saveDrawing(_ data: Data, contentBottom: Double, in canvas: PageCanvas) {
        guard let repository else { return }
        withoutUndo {
            repository.setDrawing(canvas, data)
            let grown = CanvasMetrics.grownHeight(current: canvas.height, contentBottom: contentBottom)
            if grown != canvas.height { repository.setHeight(canvas, grown) }
        }
    }

    /// Stores what lies on a drawing besides its ink. The board has its own undo.
    func saveBoard(_ board: Board, in block: Block) {
        guard let repository else { return }
        withoutUndo { repository.setBoard(block, board) }
    }

    func setHeight(_ height: Double, of canvas: PageCanvas) {
        guard let repository else { return }
        withoutUndo { repository.setHeight(canvas, height) }
    }

    func setPaper(_ paper: PaperStyle, of canvas: PageCanvas) {
        repository?.setPaper(canvas, paper)
    }

    /// Keeps what running a code block gave. Results come and go, so they stay out of undo.
    func saveRun(_ state: CodeRunState?, in block: Block) {
        guard let repository else { return }
        withoutUndo { repository.setCodeRun(block, state) }
    }

    /// Adds a ready-made function after the focused block, its code hidden, reading `source`.
    func insertRecipe(_ recipe: CodeRecipe, source: String?) {
        guard let repository else { return }
        let anchor = focusedBlock ?? blocks.last
        let block = repository.insertBlock(in: page, after: anchor, type: .code, text: recipe.code(spanish: SheetWords.isSpanish), indent: anchor?.indent ?? 0)
        repository.setCodeLanguage(block, .javascript)
        repository.setCodeRun(block, CodeRunState(recipe: recipe.rawValue, source: recipe.usesData ? source : nil))
        if let anchor, anchor.type == .paragraph, anchor.plainText.isEmpty { repository.deleteBlock(anchor) }
        if nextBlock(of: block) == nil { repository.insertBlock(in: page, after: block) }
    }

    /// Another piece of code in the page, under the last.
    func addCode(after anchor: Block?, language: CodeLanguage) -> Block? {
        guard let repository else { return nil }
        let block = repository.insertBlock(in: page, after: anchor ?? blocks.last, type: .code)
        repository.setCodeLanguage(block, language)
        return block
    }

    /// Keeps a result as a spreadsheet under its code.
    func keepAsSheet(_ output: CodeOutput, from block: Block) {
        guard let repository, let sheet = output.sheet(named: output.title ?? String(localized: "Result")) else { return }
        let made = repository.insertSheet(in: page, after: block)
        repository.setWorkbook(made, Workbook(sheets: [sheet]))
    }

    private func withoutUndo(_ change: () -> Void) {
        let undoManager = page.modelContext?.undoManager
        undoManager?.disableUndoRegistration()
        change()
        undoManager?.enableUndoRegistration()
    }

    func reorder(fromOffsets source: IndexSet, toOffset destination: Int) {
        repository?.reorderBlocks(in: page, fromOffsets: source, toOffset: destination)
    }

    /// Keeps a block a sync made from an edit on two devices at once as an ordinary block.
    func keepConflictCopy(_ block: Block) {
        block.keepConflictCopy()
        block.updatedAt = .now
    }

    func delete(_ block: Block) {
        if focusedBlockID == block.uuid || tableCell?.blockID == block.uuid { dismissKeyboard() }
        Sounds.delete()
        repository?.deleteBlock(block)
    }

    // MARK: - Slash menu

    /// `/` typed at the start of a word, and what has been typed after it.
    struct SlashRequest: Equatable {
        var blockID: UUID
        /// Where the `/` is, in UTF-16 units.
        var location: Int
        var query: String = ""
    }

    private(set) var slash: SlashRequest?

    /// Opens the menu when one `/` is typed at a word start, follows the words after it, and
    /// closes it when the `/` goes away or the words find nothing and end in a space.
    private func trackSlash(in block: Block, old: String, new: String) {
        guard !isList else { return }
        let newUnits = Array(new.utf16)
        if var request = slash, request.blockID == block.uuid {
            guard request.location < newUnits.count, newUnits[request.location] == UInt16(UInt8(ascii: "/")) else {
                slash = nil
                return
            }
            let after = String(utf16CodeUnits: Array(newUnits[(request.location + 1)...]), count: newUnits.count - request.location - 1)
            let query = String(after.prefix { !$0.isNewline })
            let word = query.prefix { $0 != " " }
            if query.count > 24 || (query.contains(" ") && SlashCommand.matching(query).isEmpty && SlashCommand.matching(String(word)).isEmpty) {
                slash = nil
                return
            }
            request.query = query.contains(" ") && !SlashCommand.matching(query).isEmpty ? query : String(word)
            slash = request
            return
        }
        let oldUnits = Array(old.utf16)
        guard newUnits.count == oldUnits.count + 1 else { return }
        var index = 0
        while index < oldUnits.count, oldUnits[index] == newUnits[index] { index += 1 }
        guard newUnits[index] == UInt16(UInt8(ascii: "/")) else { return }
        let atWordStart = index == 0 || [0x20, 0x0A, 0x09].contains(newUnits[index - 1])
        guard atWordStart, block.type != .code else { return }
        slash = SlashRequest(blockID: block.uuid, location: index)
    }

    #if DEBUG
    /// Screenshots: the `/` menu open on the focused block, as if `/` had just been typed.
    func debugOpenSlash() {
        guard let id = focusedBlockID else { return }
        slash = SlashRequest(blockID: id, location: 0)
    }
    #endif

    /// Takes out the `/` and what was typed after it, then inserts or turns the line into the
    /// command: an empty line becomes it; a line with words keeps them and gets it below.
    func runSlash(_ command: SlashCommand) {
        guard let repository, let request = slash,
              let block = blocks.first(where: { $0.uuid == request.blockID }) else { return }
        slash = nil
        let text = block.plainText as NSString
        let length = min(1 + request.query.utf16.count, text.length - request.location)
        if length > 0, request.location + length <= text.length {
            let rich = block.rich
            let total = text.length
            let without = rich.slice(0..<request.location)
                .appending(rich.slice(request.location + length..<total), length: request.location, otherLength: total - request.location - length)
            repository.setText(block, text.replacingCharacters(in: NSRange(location: request.location, length: length), with: ""), rich: without)
        }
        let isEmptyLine = block.type.hasText && block.plainText.isEmpty

        switch command {
        case .type(let type):
            if isEmptyLine {
                apply(type, to: block, text: "")
            } else if type == .divider {
                let divider = repository.insertBlock(in: page, after: block, type: .divider, indent: block.indent)
                focus(repository.insertBlock(in: page, after: divider, indent: block.indent))
            } else {
                focus(repository.insertBlock(in: page, after: block, type: type, indent: block.indent))
            }
        case .table:
            insertTable()
            if isEmptyLine, block.type == .paragraph { repository.deleteBlock(block) }
        case .database:
            insertDatabase(after: block)
            if isEmptyLine, block.type == .paragraph { repository.deleteBlock(block) }
        case .canvas:
            insertCanvas()
            if isEmptyLine, block.type == .paragraph { repository.deleteBlock(block) }
        case .spreadsheet:
            insertSpreadsheet()
            if isEmptyLine, block.type == .paragraph { repository.deleteBlock(block) }
        case .meeting:
            insertMeeting()
            if isEmptyLine, block.type == .paragraph { repository.deleteBlock(block) }
        case .photo:
            isPickingPhoto = true
        case .camera:
            isTakingPhoto = true
        case .pdf:
            isPickingPDF = true
        case .linkPage:
            linkRequest = LinkRequest(blockID: block.uuid)
        case .subpage:
            let child = repository.createPage(title: "", parent: page)
            insertLink(to: child, for: LinkRequest(blockID: block.uuid))
        case .equation:
            insertEquation()
        case .recipe:
            isPickingRecipe = true
        }
    }

    /// A meeting after the focused block (or at the end), with a line under it to write on meanwhile.
    func insertMeeting() {
        guard let repository else { return }
        let anchor = focusedBlock ?? blocks.last
        let block = repository.insertBlock(in: page, after: anchor, type: .meeting)
        if nextBlock(of: block) == nil { repository.insertBlock(in: page, after: block) }
        dismissKeyboard()
    }

    // MARK: - PDFs

    /// Adds a PDF after the focused block (or at the end), with a line to keep writing after it.
    func insertPDF(_ data: Data, filename: String) {
        guard let repository else { return }
        let anchor = focusedBlock ?? blocks.last
        let block = repository.insertPDF(in: page, after: anchor, data: data, filename: filename, pageCount: PDFThumbnail.pageCount(data))
        if nextBlock(of: block) == nil {
            repository.insertBlock(in: page, after: block, indent: block.indent)
        }
    }

    func pdfAnnotation(of asset: Asset, page index: Int) -> Data? {
        repository?.annotation(of: asset, page: index)?.drawing
    }

    /// Handwriting on a PDF has PencilKit's own undo, so it stays out of the page's.
    func savePDFAnnotation(of asset: Asset, page index: Int, drawing: Data, isEmpty: Bool) {
        withoutUndo {
            repository?.setAnnotation(of: asset, page: index, drawing: drawing, isEmpty: isEmpty)
        }
    }

    // MARK: - Databases

    /// Adds a database after `anchor`. Filled in with the databases work.
    /// Adds a database (a new page under this one) after `anchor`, shown in place, with a line
    /// to keep writing after it.
    func insertDatabase(after anchor: Block?) {
        guard let repository else { return }
        let (block, _) = repository.insertDatabase(in: page, after: anchor ?? focusedBlock ?? blocks.last, names: .localized)
        if nextBlock(of: block) == nil {
            repository.insertBlock(in: page, after: block, indent: block.indent)
        }
        focusedBlockID = nil
    }

    // MARK: - Equations

    func insertEquation() {
        guard let repository else { return }
        let anchor = focusedBlock ?? blocks.last
        let block: Block
        if let anchor, anchor.type == .paragraph, anchor.plainText.isEmpty {
            repository.setType(anchor, .equation)
            block = anchor
        } else {
            block = repository.insertBlock(in: page, after: anchor, type: .equation, indent: anchor?.indent ?? 0)
        }
        dismissKeyboard()
        equationToEdit = block.uuid
    }

    // MARK: - Tables

    /// A cell of a table block.
    struct TableCell: Hashable {
        var blockID: UUID
        var row: Int
        var column: Int
    }

    /// The table cell being written in, if any: the glass bar shows table tools for it.
    private(set) var tableCell: TableCell?
    /// A cell that should take the keyboard (a new table, row or column).
    var tableCellToFocus: TableCell?
    /// Bumped to ask the table being edited to let go of the keyboard.
    private(set) var tableKeyboardDismissals = 0

    /// The table block being written in.
    var tableBeingEdited: Block? {
        guard let tableCell else { return nil }
        return blocks.first { $0.uuid == tableCell.blockID }
    }

    func didFocusTableCell(_ cell: TableCell?, in block: Block) {
        if let cell {
            tableCell = cell
        } else if tableCell?.blockID == block.uuid {
            tableCell = nil
        }
    }

    /// Adds a 3 × 3 table after the focused block (or at the end), with a line to keep writing
    /// after it, and starts writing in its first cell.
    func insertTable() {
        guard let repository else { return }
        let anchor = focusedBlock ?? blocks.last
        let block = repository.insertTable(in: page, after: anchor)
        if nextBlock(of: block) == nil {
            repository.insertBlock(in: page, after: block)
        }
        tableCellToFocus = TableCell(blockID: block.uuid, row: 0, column: 0)
    }

    /// Changes a table's cells in one step (one undo).
    /// Whether the block is all the page holds (empty lines after it aside): a spreadsheet
    /// alone on its page takes the screen.
    func isOnlyContent(_ block: Block) -> Bool {
        guard blocks.first?.uuid == block.uuid else { return false }
        return blocks.dropFirst().allSatisfy { $0.type == .paragraph && $0.plainText.isEmpty }
    }

    /// Changes a spreadsheet's workbook and saves it.
    func editSheet(_ block: Block, _ change: (inout Workbook) -> Void) {
        var workbook = block.workbook
        change(&workbook)
        repository?.setWorkbook(block, workbook)
    }

    /// Adds a spreadsheet after the focused block (or at the end), with a line after it.
    func insertSpreadsheet() {
        guard let repository else { return }
        let anchor = focusedBlock ?? blocks.last
        let block = repository.insertSheet(in: page, after: anchor, sheetName: String(localized: "Sheet 1"))
        if nextBlock(of: block) == nil {
            repository.insertBlock(in: page, after: block)
        }
        dismissKeyboard()
    }

    func editTable(_ block: Block, _ change: (inout TableContent) -> Void) {
        var table = block.table
        change(&table)
        repository?.setTable(block, table)
    }

    func addTableRow(to block: Block) {
        var row = 0
        editTable(block) { row = $0.rowCount; $0.insertRow(at: row) }
        tableCellToFocus = TableCell(blockID: block.uuid, row: row, column: 0)
    }

    func addTableColumn(to block: Block) {
        var column = 0
        editTable(block) { column = $0.columnCount; $0.insertColumn(at: column) }
        tableCellToFocus = TableCell(blockID: block.uuid, row: 0, column: column)
    }

    func insertTableRow(near cell: TableCell, below: Bool) {
        guard let block = table(of: cell) else { return }
        let row = below ? cell.row + 1 : cell.row
        editTable(block) { $0.insertRow(at: row) }
        tableCellToFocus = TableCell(blockID: cell.blockID, row: row, column: cell.column)
    }

    func insertTableColumn(near cell: TableCell, right: Bool) {
        guard let block = table(of: cell) else { return }
        let column = right ? cell.column + 1 : cell.column
        editTable(block) { $0.insertColumn(at: column) }
        tableCellToFocus = TableCell(blockID: cell.blockID, row: cell.row, column: column)
    }

    func moveTableRow(_ cell: TableCell, by offset: Int) {
        guard let block = table(of: cell) else { return }
        let row = cell.row + offset
        guard row >= 0, row < block.table.rowCount else { return }
        editTable(block) { $0.moveRow(from: cell.row, to: row) }
        tableCellToFocus = TableCell(blockID: cell.blockID, row: row, column: cell.column)
    }

    func moveTableColumn(_ cell: TableCell, by offset: Int) {
        guard let block = table(of: cell) else { return }
        let column = cell.column + offset
        guard column >= 0, column < block.table.columnCount else { return }
        editTable(block) { $0.moveColumn(from: cell.column, to: column) }
        tableCellToFocus = TableCell(blockID: cell.blockID, row: cell.row, column: column)
    }

    func deleteTableRow(_ cell: TableCell) {
        Sounds.delete()
        guard let block = table(of: cell), block.table.rowCount > 1 else { return }
        editTable(block) { $0.removeRow(at: cell.row) }
        tableCellToFocus = TableCell(blockID: cell.blockID, row: min(cell.row, block.table.rowCount - 1), column: cell.column)
    }

    func deleteTableColumn(_ cell: TableCell) {
        Sounds.delete()
        guard let block = table(of: cell), block.table.columnCount > 1 else { return }
        editTable(block) { $0.removeColumn(at: cell.column) }
        tableCellToFocus = TableCell(blockID: cell.blockID, row: cell.row, column: min(cell.column, block.table.columnCount - 1))
    }

    func deleteTable(_ block: Block) {
        delete(block)
        if tableCell?.blockID == block.uuid { tableCell = nil }
    }

    private func table(of cell: TableCell) -> Block? {
        blocks.first { $0.uuid == cell.blockID && $0.type == .table }
    }

    // MARK: - Taps

    /// Checks a to-do off or on; a repeating one moves to its next day instead.
    func toggleChecked(_ block: Block) {
        let wasOpen = DayProgress.isOpenToday(block)
        repository?.toggleDone(block)
        DayProgress.didToggle(block, wasOpenToday: wasOpen)
        if block.reminderTime != nil { ReminderScheduler.shared.refreshSoon() }
    }

    /// Sets or clears the day a to-do is due. A weekly or monthly repeat follows the new day.
    func setDue(_ day: DueDay?, for block: Block) {
        repository?.setDue(block, day)
        if let rule = block.repeatRule {
            repository?.setRepeat(block, rule)
        }
        ReminderScheduler.shared.refreshSoon()
    }

    /// Sets or clears how often a to-do comes back; undated to-dos start on the first day the
    /// rule allows.
    func setRepeat(_ rule: RepeatRule?, for block: Block) {
        repository?.setRepeat(block, rule)
        ReminderScheduler.shared.refreshSoon()
    }

    func setPriority(_ priority: TaskPriority?, for block: Block) {
        repository?.setPriority(block, priority)
    }

    /// Sets or clears the time a to-do reminds you; undated to-dos get the next day that
    /// time comes round. The first reminder asks for permission to send notifications.
    func setReminder(_ time: ReminderTime?, for block: Block) {
        let isNew = block.reminderTime == nil
        repository?.setReminder(block, time)
        // A new reminder rings as an alarm when Settings says so (where alarms exist).
        if isNew, time != nil, AlarmRinger.isAvailable, AccountPreferences.current.alarmByDefault {
            repository?.setAlarm(block, true)
        }
        ReminderScheduler.shared.refreshSoon()
        guard time != nil else { return }
        Task {
            let allowed = await ReminderScheduler.shared.ensureAuthorization()
            if allowed {
                // The first yes: schedule every reminder waiting for it, samples included.
                ReminderScheduler.shared.refreshSoon(after: .zero)
            } else {
                showsNotificationsOff = true
            }
        }
    }

    func setCodeLanguage(_ language: CodeLanguage?, for block: Block) {
        repository?.setCodeLanguage(block, language)
    }

    /// Makes a to-do's reminder ring as an alarm. The first time asks the person; if they
    /// say no, the reminder still arrives as a notification.
    func setAlarm(_ isAlarm: Bool, for block: Block) {
        repository?.setAlarm(block, isAlarm)
        ReminderScheduler.shared.refreshSoon()
        guard isAlarm else { return }
        Task {
            if await AlarmRinger.ensureAuthorization(ask: true) {
                ReminderScheduler.shared.refreshSoon(after: .zero)
            } else {
                showsAlarmsOff = true
            }
        }
    }

    func setToggleHeading(_ block: Block, _ isToggle: Bool) {
        repository?.setToggleHeading(block, isToggle)
    }

    func toggleCollapsed(_ block: Block) {
        repository?.setCollapsed(block, !block.isCollapsed)
    }

    /// True while the page is a code file: its one code block is the file, so writing at the
    /// end goes on in the code instead of starting a paragraph under it.
    var isCodeFile = false

    /// True while the page shows as a list: every line in it is something to do, or a section.
    @ObservationIgnored var isList = false

    /// A tap below the last block: keep writing at the end of the page.
    func continueAtEnd() {
        guard let repository else { return }
        if isCodeFile, let code = blocks.last(where: { $0.type == .code }) {
            focus(code, caret: code.plainText.utf16.count)
            return
        }
        if let last = blocks.last, last.type == .paragraph, last.plainText.isEmpty {
            focus(last)
        } else {
            let block = repository.insertBlock(in: page, after: blocks.last)
            focus(block)
        }
    }

    /// Return in the page title: start writing in the first block.
    func startWriting() {
        guard let repository else { return }
        if let first = blocks.first, first.type.hasText {
            focus(first, caret: 0)
        } else {
            let block = repository.insertBlock(in: page, after: nil)
            focus(block)
        }
    }

    // MARK: - Helpers

    private func apply(_ type: BlockType, to block: Block, text: String) {
        guard let repository else { return }
        if type == .divider {
            repository.setText(block, "")
            repository.setType(block, .divider)
            let next = nextBlock(of: block)
            if let next, next.type.hasText {
                focus(next, caret: 0)
            } else {
                let paragraph = repository.insertBlock(in: page, after: block, indent: block.indent)
                focus(paragraph)
            }
            return
        }
        repository.setType(block, type)
        repository.setText(block, text)
        focus(block, caret: text.utf16.count)
    }

    private func previousBlock(of block: Block) -> Block? {
        let blocks = blocks
        guard let index = blocks.firstIndex(where: { $0.uuid == block.uuid }), index > 0 else { return nil }
        return blocks[index - 1]
    }

    private func nextBlock(of block: Block) -> Block? {
        let blocks = blocks
        guard let index = blocks.firstIndex(where: { $0.uuid == block.uuid }), index + 1 < blocks.count else { return nil }
        return blocks[index + 1]
    }

    /// The block drawn just above, skipping content hidden in collapsed toggles.
    private func previousVisibleBlock(of block: Block) -> Block? {
        let rows = visibleRows
        guard let index = rows.firstIndex(where: { $0.id == block.uuid }), index > 0 else { return nil }
        return rows[index - 1].block
    }
}

private struct WeakInput {
    weak var value: BlockTextInput?
}

extension Block {
    var shape: BlockEditing.Shape {
        BlockEditing.Shape(type, indent: indent)
    }
}
