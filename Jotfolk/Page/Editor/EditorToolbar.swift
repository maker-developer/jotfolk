import SwiftUI
import JotfolkCore
import JotfolkDesign

/// The glass bar above the keyboard while writing: block type, to-do, indentation, more, and
/// hide the keyboard. Thumb-sized and always in the same place.
struct EditorToolbar: View {
    let editor: PageEditor

    var body: some View {
        if let block = editor.focusedBlock {
            HStack(spacing: 0) {
                Menu {
                    ForEach(BlockTypeOption.all) { option in
                        Button {
                            editor.setType(option.type)
                        } label: {
                            Label {
                                Text(option.title)
                            } icon: {
                                option.glyph.image
                            }
                        }
                    }
                } label: {
                    toolbarIcon(BlockTypeOption.all.first { $0.type == block.type }?.glyph ?? .type)
                        .foregroundStyle(Theme.ink)
                }
                .accessibilityLabel(Text("Turn Into"))

                button(.checkSquare, "To-do", isOn: block.type == .todo) { editor.toggleTodo() }
                button(.outdent, "Outdent") { editor.outdent() }
                    .disabled(block.indent == 0)
                button(.indent, "Indent") { editor.indent() }

                Menu {
                    Button { editor.moveFocused(by: -1) } label: { Label("Move Up", glyph: .arrowUp) }
                    Button { editor.moveFocused(by: 1) } label: { Label("Move Down", glyph: .arrowDown) }
                    Button { editor.duplicateFocused() } label: { Label("Duplicate", glyph: .copy) }
                    Divider()
                    Button(role: .destructive) { editor.deleteFocused() } label: { Label("Delete", glyph: .trash) }
                } label: {
                    toolbarIcon(.moreHorizontal)
                        .foregroundStyle(Theme.ink)
                }
                .accessibilityLabel(Text("More"))

                Spacer(minLength: Theme.Space.s)

                button(.keyboard, "Hide Keyboard") { editor.dismissKeyboard() }
            }
            .padding(.horizontal, Theme.Space.xs)
            .frame(height: 48)
            .glassEffect(.regular.interactive(), in: .capsule)
            .padding(.horizontal, Theme.Space.m)
            .padding(.bottom, Theme.Space.s)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func button(_ glyph: Glyph, _ title: LocalizedStringKey, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            toolbarIcon(glyph)
                .foregroundStyle(isOn ? Theme.accent : Theme.ink)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
    }

    private func toolbarIcon(_ glyph: Glyph) -> some View {
        GlyphIcon(glyph, size: 22)
            .frame(width: 46, height: 44)
            .contentShape(.rect)
    }
}
