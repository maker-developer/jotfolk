import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The glass bar above the keyboard while writing. Thumb-sized and always in the same place.
///
/// With text selected it turns into the formatting bar (bold, italic, highlighter,
/// strikethrough, colour); otherwise it offers block type, to-do, indentation, insert, more, undo and
/// hide the keyboard.
struct EditorToolbar: View {
    let editor: PageEditor

    var body: some View {
        if let block = editor.focusedBlock {
            VStack(spacing: Theme.Space.s) {
                if let slash = editor.slash, slash.blockID == block.uuid {
                    SlashMenu(editor: editor, request: slash)
                }
                bar(for: block)
            }
            .animation(Theme.Motion.lively, value: editor.slash == nil)
        } else if let table = editor.tableBeingEdited, let cell = editor.tableCell {
            HStack(spacing: 0) {
                TableToolbarItems(block: table, cell: cell, editor: editor)
                Spacer(minLength: Theme.Space.xs)
                button(.keyboard, "Hide Keyboard") { editor.dismissKeyboard() }
            }
            .padding(.horizontal, Theme.Space.xs)
            .frame(height: 48)
            .glassEffect(.regular.interactive(), in: .capsule)
            .padding(.horizontal, Theme.Space.m)
            .padding(.bottom, Theme.Space.s)
            .transition(AnyTransition.move(edge: .bottom).combined(with: .opacity).jfMotion())
        }
    }

    private func bar(for block: Block) -> some View {
            HStack(spacing: 0) {
                // Selecting text swaps the block tools for formatting, through a soft blur.
                Group {
                    if editor.selectionLength > 0 {
                        formatting
                    } else {
                        blockTools(for: block)
                    }
                }
                .transition(.blurReplace)
                Spacer(minLength: Theme.Space.xs)
                button(.keyboard, "Hide Keyboard") { editor.dismissKeyboard() }
            }
            .padding(.horizontal, Theme.Space.xs)
            .frame(height: 48)
            .glassEffect(.regular.interactive(), in: .capsule)
            .padding(.horizontal, Theme.Space.m)
            .padding(.bottom, Theme.Space.s)
            .transition(AnyTransition.move(edge: .bottom).combined(with: .opacity).jfMotion())
            .animation(Theme.Motion.quick, value: editor.selectionLength > 0)
    }

    // MARK: - Modes

    @ViewBuilder
    private var formatting: some View {
        mark(.bold, glyph: .bold, "Bold")
        mark(.italic, glyph: .italic, "Italic")
        mark(.highlight, glyph: .highlighter, "Highlight")
        mark(.strikethrough, glyph: .strikethrough, "Strikethrough")
        colorMenu
    }

    /// Text and background colours for the selection (or the whole block).
    private var colorMenu: some View {
        let current = editor.activeMarks
        return Menu {
            colorItems
        } label: {
            colorLabel(current)
        }
        .accessibilityLabel(Text("Color"))
    }

    private var colorItems: some View {
        ColorMenuItems { editor.applyColor($0, background: $1) }
    }

    private func colorLabel(_ current: TextMarks) -> some View {
            Text("A")
                .font(.system(size: Theme.Size.title, weight: .semibold, design: .serif))
                .foregroundStyle(current.color?.ink ?? Theme.ink)
                .frame(width: 22, height: 22)
                .background(current.background?.fill ?? .clear, in: .rect(cornerRadius: Theme.Radius.small))
                .overlay(alignment: .bottom) {
                    Capsule().fill(current.color?.ink ?? Theme.accent).frame(width: 14, height: 2.5).offset(y: 2)
                }
                .frame(width: Theme.Control.touch, height: Theme.Control.touch)
                .contentShape(.rect)
    }

    @ViewBuilder
    private func blockTools(for block: Block) -> some View {
        Menu {
            ForEach(BlockTypeOption.all) { option in
                Button {
                    editor.setType(option.type)
                } label: {
                    Label {
                        Text(option.title)
                    } icon: {
                        option.glyph.controlImage
                    }
                }
            }
        } label: {
            icon(BlockTypeOption.all.first { $0.type == block.type }?.glyph ?? .type)
                .foregroundStyle(Theme.ink)
        }
        .accessibilityLabel(Text("Turn Into"))

        button(.checkSquare, "To-do", isOn: block.type == .todo) { editor.toggleTodo() }
        button(.outdent, "Outdent") { editor.outdent() }
            .disabled(block.indent == 0)
        button(.indent, "Indent") { editor.indent() }

        Menu {
            Button { editor.isPickingPhoto = true } label: { Label("Photo Library", glyph: .images) }
            #if os(iOS)
            if CameraPicker.isAvailable {
                Button { editor.isTakingPhoto = true } label: { Label("Take Photo", glyph: .camera) }
            }
            #endif
            Button { editor.insertCanvas() } label: { Label("Canvas", glyph: .pencil) }
            Button { editor.insertTable() } label: { Label("Table", glyph: .table) }
            Button { editor.insertEquation() } label: { Label("Formula", glyph: .function) }
            Button { editor.isPickingRecipe = true } label: { Label("Ready-made Function", glyph: .barChart) }
            Button { editor.insertDatabase(after: nil) } label: { Label("Database", glyph: .layoutList) }
            Button { editor.isPickingPDF = true } label: { Label("PDF", glyph: .fileText) }
            Button {
                editor.linkRequest = PageEditor.LinkRequest(blockID: block.uuid)
            } label: {
                Label("Link to Page", glyph: .link)
            }
        } label: {
            icon(.plus)
                .foregroundStyle(Theme.ink)
        }
        .accessibilityLabel(Text("Insert"))

        Menu {
            if block.type == .todo {
                Menu {
                    DueDateMenuItems(block: block, editor: editor)
                } label: {
                    Label("Due Date", glyph: .calendarCheck)
                }
                Menu {
                    ReminderMenuItems(block: block, editor: editor)
                } label: {
                    Label("Reminder", glyph: .bellClassic)
                }
                Menu {
                    RepeatMenuItems(block: block, editor: editor)
                } label: {
                    Label("Repeat", glyph: .sync)
                }
                Menu {
                    PriorityMenuItems(block: block, editor: editor)
                } label: {
                    Label("Priority", glyph: .flag)
                }
                Divider()
            }
            Button { editor.redo() } label: { Label("Redo", glyph: .redo) }
                .disabled(!editor.canRedo)
            Button { editor.isOrganizing = true } label: { Label("Organize Blocks", glyph: .gripVertical) }
            Button { editor.moveFocused(by: -1) } label: { Label("Move Up", glyph: .arrowUp) }
            Button { editor.moveFocused(by: 1) } label: { Label("Move Down", glyph: .arrowDown) }
            Button { editor.duplicateFocused() } label: { Label("Duplicate", glyph: .copy) }
            Button {
                editor.dismissKeyboard()
                editor.commentRequest = .init(blockID: block.uuid, quote: String(block.plainText.prefix(200)))
            } label: { Label("Comment", glyph: .message) }
            Button { editor.beginSelecting(with: block) } label: { Label("Select Blocks", glyph: .lasso) }
            if block.type.hasText {
                Menu { colorItems } label: { Label("Color", glyph: .highlighter) }
            }
            if [.heading1, .heading2, .heading3].contains(block.type) {
                Button { editor.setToggleHeading(block, !block.isToggleHeading) } label: {
                    Label(block.isToggleHeading ? "Plain Heading" : "Toggle Heading", glyph: .toggle)
                }
            }
            Divider()
            Button(role: .destructive) { editor.deleteFocused() } label: { Label("Delete", glyph: .trash) }
        } label: {
            icon(.moreHorizontal)
                .foregroundStyle(Theme.ink)
        }
        .accessibilityLabel(Text("More"))

        button(.undo, "Undo") { editor.undo() }
            .disabled(!editor.canUndo)
    }

    // MARK: - Pieces

    private func mark(_ mark: TextMarks, glyph: Glyph, _ title: LocalizedStringKey) -> some View {
        let isOn = editor.activeMarks.contains(mark)
        return Button {
            editor.toggleMark(mark)
        } label: {
            icon(glyph)
                .foregroundStyle(isOn ? Theme.accent : Theme.ink)
                .background {
                    if isOn {
                        RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                            .fill(Theme.accent.opacity(0.12))
                            .padding(Theme.Space.xs)
                            .transition(AnyTransition.scale(scale: 0.5).combined(with: .opacity).jfMotion())
                    }
                }
                .animation(Theme.Motion.lively, value: isOn)
        }
        .buttonStyle(.pressable)
        .jfFeedback(.jfSelect, trigger: isOn)
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func button(_ glyph: Glyph, _ title: LocalizedStringKey, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            icon(glyph)
                .foregroundStyle(isOn ? Theme.accent : Theme.ink)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(title))
    }

    private func icon(_ glyph: Glyph) -> some View {
        ControlSymbol(glyph, size: Theme.Icon.l)
            .frame(width: Theme.Control.touch, height: Theme.Control.touch)
            .contentShape(.rect)
    }
}

/// Text and background colours, for the selection or for blocks picked together.
struct ColorMenuItems: View {
    let apply: (OptionColor?, _ background: Bool) -> Void

    var body: some View {
        Section("Text Color") {
            Button { apply(nil, false) } label: {
                Label { Text("Default") } icon: { Self.swatch(Theme.ink, filled: false) }
            }
            ForEach(OptionColor.allCases, id: \.self) { color in
                Button { apply(color, false) } label: {
                    Label { Text(color.name) } icon: { Self.swatch(color.ink, filled: false) }
                }
            }
        }
        Section("Background") {
            Button { apply(nil, true) } label: {
                Label { Text("No Background") } icon: { Self.swatch(Theme.paper, filled: true) }
            }
            ForEach(OptionColor.allCases, id: \.self) { color in
                Button { apply(color, true) } label: {
                    Label { Text(color.name) } icon: { Self.swatch(color.fill, filled: true) }
                }
            }
        }
    }

    /// A menu icon for a colour: a letter in that colour, or a filled square.
    private static func swatch(_ color: Color, filled: Bool) -> Image {
        let size = CGSize(width: 20, height: 20)
        let renderer = ImageRenderer(content:
            ZStack {
                if filled {
                    RoundedRectangle(cornerRadius: Theme.Radius.small).fill(color)
                    RoundedRectangle(cornerRadius: Theme.Radius.small).strokeBorder(Theme.line)
                } else {
                    Text("A").font(.system(size: Theme.Size.control, weight: .semibold, design: .serif)).foregroundStyle(color)
                }
            }
            .frame(width: size.width, height: size.height)
        )
        renderer.scale = 3
        #if os(iOS)
        if let image = renderer.uiImage { return Image(uiImage: image).renderingMode(.original) }
        #else
        if let image = renderer.nsImage { return Image(nsImage: image).renderingMode(.original) }
        #endif
        return Image(systemName: "circle")
    }
}
