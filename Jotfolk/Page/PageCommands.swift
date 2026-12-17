import SwiftUI
import JotfolkCore
import JotfolkData

/// What the page on screen offers the menu bar and the keyboard.
struct PageCommandActions {
    var duplicatePage: () -> Void
    var newSubpage: () -> Void
    var showHistory: () -> Void
}

extension FocusedValues {
    /// The editor of the page on screen.
    @Entry var pageEditor: PageEditor?
    @Entry var pageActions: PageCommandActions?
}

/// The Page and Block menus (Mac and iPad with a keyboard). Block commands act on the
/// block being written in, or on the blocks picked together.
struct PageCommands: Commands {
    @FocusedValue(\.pageEditor) private var editor
    @FocusedValue(\.pageActions) private var actions

    var body: some Commands {
        CommandMenu("Page") {
            Button("Find in Page") { editor?.beginFinding() }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(editor == nil)
            Button("Find and Replace") { editor?.beginFinding(replacing: true) }
                .keyboardShortcut("f", modifiers: [.command, .option])
                .disabled(editor == nil)
            Divider()
            Button("Select Blocks") { editor?.beginSelecting(with: editor?.focusedBlock) }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(editor == nil)
            Divider()
            Button("New Subpage") { actions?.newSubpage() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(actions == nil)
            Button("Duplicate Page") { actions?.duplicatePage() }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(actions == nil)
            Button("Page History") { actions?.showHistory() }
                .keyboardShortcut("y", modifiers: [.command, .shift])
                .disabled(actions == nil)
        }
        CommandMenu("Block") {
            Menu("Turn Into") {
                turnInto(.paragraph, "Text", "0")
                turnInto(.heading1, "Heading 1", "1")
                turnInto(.heading2, "Heading 2", "2")
                turnInto(.heading3, "Heading 3", "3")
                turnInto(.todo, "To-do", "4")
                turnInto(.bulleted, "Bulleted List", "5")
                turnInto(.numbered, "Numbered List", "6")
                turnInto(.toggle, "Toggle", "7")
                turnInto(.code, "Code", "8")
                turnInto(.quote, "Quote", "9")
            }
            Divider()
            Button("Bold") { editor?.toggleMark(.bold) }
                .keyboardShortcut("b", modifiers: .command)
                .disabled(editor?.isEditing != true)
            Button("Italic") { editor?.toggleMark(.italic) }
                .keyboardShortcut("i", modifiers: .command)
                .disabled(editor?.isEditing != true)
            Button("Highlight") { editor?.toggleMark(.highlight) }
                .keyboardShortcut("h", modifiers: [.command, .shift])
                .disabled(editor?.isEditing != true)
            Button("Strikethrough") { editor?.toggleMark(.strikethrough) }
                .keyboardShortcut("x", modifiers: [.command, .shift])
                .disabled(editor?.isEditing != true)
            Divider()
            // ⌘[ and ⌘] go back and forward (Go menu); on the Mac, Tab and ⇧Tab also indent.
            Button("Indent") { act(block: { $0.indent() }, selection: { $0.indentSelection() }) }
                .keyboardShortcut("]", modifiers: [.command, .option])
                .disabled(!canAct)
            Button("Outdent") { act(block: { $0.outdent() }, selection: { $0.outdentSelection() }) }
                .keyboardShortcut("[", modifiers: [.command, .option])
                .disabled(!canAct)
            Button("Move Up") { act(block: { $0.moveFocused(by: -1) }, selection: { $0.moveSelection(by: -1) }) }
                .keyboardShortcut(.upArrow, modifiers: [.command, .shift])
                .disabled(!canAct)
            Button("Move Down") { act(block: { $0.moveFocused(by: 1) }, selection: { $0.moveSelection(by: 1) }) }
                .keyboardShortcut(.downArrow, modifiers: [.command, .shift])
                .disabled(!canAct)
            Button("Duplicate") { act(block: { $0.duplicateFocused() }, selection: { $0.duplicateSelection() }) }
                .keyboardShortcut("d", modifiers: .command)
                .disabled(!canAct)
            Button("Copy Blocks as Text") { editor?.copySelection() }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(editor?.isSelecting != true)
            Divider()
            // Only for picked blocks: while writing, ⌘⌫ deletes to the start of the line.
            Button("Delete Blocks") { editor?.deleteSelection() }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(editor?.isSelecting != true || editor?.selectedCount == 0)
        }
    }

    /// A block is being written in, or blocks are picked.
    private var canAct: Bool {
        guard let editor else { return false }
        return editor.isEditing || (editor.isSelecting && editor.selectedCount > 0)
    }

    private func act(block: (PageEditor) -> Void, selection: (PageEditor) -> Void) {
        guard let editor else { return }
        if editor.isSelecting { selection(editor) } else { block(editor) }
    }

    private func turnInto(_ type: BlockType, _ title: LocalizedStringKey, _ key: KeyEquivalent) -> some View {
        Button(title) {
            act(block: { $0.setType(type) }, selection: { $0.setSelectedType(type) })
        }
        .keyboardShortcut(key, modifiers: [.command, .option])
        .disabled(!canAct)
    }
}
