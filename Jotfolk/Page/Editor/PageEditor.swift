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

    let page: Page

    /// The block being edited, if any.
    private(set) var focusedBlockID: UUID?
    /// A focus asked for a block whose text view is not on screen yet.
    var pendingFocus: FocusRequest?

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
        let hidden = BlockEditing.hiddenBlocks(shapes, collapsed: blocks.map(\.isCollapsed))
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
        focusedBlockID = block.uuid
    }

    func didEndEditing(_ block: Block) {
        if focusedBlockID == block.uuid { focusedBlockID = nil }
    }

    func dismissKeyboard() {
        if let id = focusedBlockID { inputs[id]?.value?.resign() }
    }

    // MARK: - Typing

    func textDidChange(_ block: Block, to text: String) {
        guard let repository else { return }
        if block.type == .paragraph, let shortcut = BlockEditing.shortcut(in: text) {
            apply(shortcut.type, to: block, text: shortcut.remainder)
            return
        }
        repository.setText(block, text)
    }

    /// Return with the caret between `before` and `after`.
    func returnPressed(in block: Block, before: String, after: String) {
        guard let repository else { return }
        switch BlockEditing.returnAction(for: block.shape, text: before + after) {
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
            repository.setText(block, before)
            if block.type == .toggle, block.isCollapsed {
                repository.setCollapsed(block, false)
            }
            let next = repository.insertBlock(in: page, after: block, type: newType, text: after, indent: newIndent)
            focus(next, caret: 0)
        }
    }

    /// Backspace with the caret at the very start of a block.
    func backspaceAtStart(of block: Block) {
        guard let repository else { return }
        let previous = previousVisibleBlock(of: block)
        switch BlockEditing.backspaceAction(for: block.shape, previous: previous?.shape) {
        case .convertToParagraph:
            repository.setType(block, .paragraph)
        case .outdent:
            repository.setIndent(block, block.indent - 1)
        case .mergeIntoPrevious:
            guard let previous else { return }
            let caret = previous.plainText.utf16.count
            repository.setText(previous, previous.plainText + block.plainText)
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
        var last = block
        for line in lines.dropFirst() {
            last = repository.insertBlock(in: page, after: last, type: continues ? block.type : .paragraph, text: line, indent: block.indent)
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
        let copy = repository.insertBlock(in: page, after: block, type: block.type, text: block.plainText, indent: block.indent)
        copy.isChecked = block.isChecked
        focus(copy)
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

    // MARK: - Taps

    func toggleChecked(_ block: Block) {
        repository?.setChecked(block, !block.isChecked)
    }

    func toggleCollapsed(_ block: Block) {
        repository?.setCollapsed(block, !block.isCollapsed)
    }

    /// A tap below the last block: keep writing at the end of the page.
    func continueAtEnd() {
        guard let repository else { return }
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
