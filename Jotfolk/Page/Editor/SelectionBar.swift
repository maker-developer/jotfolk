import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The glass bar while blocks are picked together: change their type, indent them, move,
/// duplicate, copy, colour or delete them in one go.
struct SelectionBar: View {
    let editor: PageEditor

    var body: some View {
        let count = editor.selectedCount
        let isEmpty = count == 0
        HStack(spacing: 0) {
            Text("\(count) selected")
                .font(.jfSecondary.monospacedDigit())
                .foregroundStyle(isEmpty ? Theme.graphite : Theme.ink)
                .contentTransition(.numericText())
                .lineLimit(1)
                .fixedSize()
                .padding(.leading, Theme.Space.m)
                .animation(Theme.Motion.quick, value: count)
            Spacer(minLength: Theme.Space.xs)
            Group {
                Menu {
                    ForEach(BlockTypeOption.all.filter { $0.type != .divider }) { option in
                        Button { editor.setSelectedType(option.type) } label: {
                            Label { Text(option.title) } icon: { option.glyph.controlImage }
                        }
                    }
                } label: {
                    icon(.type)
                }
                .accessibilityLabel(Text("Turn Into"))
                button(.outdent, "Outdent") { editor.outdentSelection() }
                    .disabled(!editor.canOutdentSelection)
                button(.indent, "Indent") { editor.indentSelection() }
                    .disabled(!editor.canIndentSelection)
                Menu {
                    Button { editor.moveSelection(by: -1) } label: { Label("Move Up", glyph: .arrowUp) }
                    Button { editor.moveSelection(by: 1) } label: { Label("Move Down", glyph: .arrowDown) }
                    Button { editor.duplicateSelection() } label: { Label("Duplicate", glyph: .copy) }
                    Button { editor.copySelection() } label: { Label("Copy as Text", glyph: .clipboardList) }
                    Button { editor.selectAll() } label: {
                        Label(editor.allSelected ? "Select None" : "Select All", glyph: editor.allSelected ? .close : .checkCircle)
                    }
                    Menu {
                        ColorMenuItems { editor.colorSelection($0, background: $1) }
                    } label: {
                        Label("Color", glyph: .highlighter)
                    }
                    Divider()
                    Button(role: .destructive) { editor.deleteSelection() } label: { Label("Delete", glyph: .trash) }
                } label: {
                    icon(.moreHorizontal)
                }
                .accessibilityLabel(Text("More"))
            }
            .disabled(isEmpty)
            // ⌘A still picks every block; on the bar it lives in ⋯, so the count and Done have room.
            Button { editor.selectAll() } label: { EmptyView() }
                .keyboardShortcut("a", modifiers: .command)
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)
            Button {
                editor.endSelecting()
            } label: {
                Text("Done")
                    .font(.jfBody.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, Theme.Space.m)
                    .frame(height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .keyboardShortcut(.cancelAction)
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, Theme.Space.xs)
        .frame(height: 48)
        .glassEffect(.regular.interactive(), in: .capsule)
        .padding(.horizontal, Theme.Space.m)
        .padding(.bottom, Theme.Space.s)
        .jfFeedback(.jfSelect, trigger: count)
        .transition(AnyTransition.move(edge: .bottom).combined(with: .opacity).jfMotion())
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
            .frame(width: 40, height: Theme.Control.touch)
            .contentShape(.rect)
    }
}

/// How a block looks while blocks are being picked: a tap picks it (nothing inside it opens or
/// takes the keyboard), and a picked block is tinted with a check beside it.
struct SelectableBlock: ViewModifier {
    let block: Block
    let editor: PageEditor

    func body(content: Content) -> some View {
        let isSelecting = editor.isSelecting
        let isSelected = isSelecting && editor.selection.contains(block.uuid)
        content
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                        .fill(Theme.accent.opacity(0.09))
                        .padding(.horizontal, -Theme.Space.s)
                        .padding(.vertical, -3)
                        .transition(.opacity.combined(with: .scale(scale: 0.985)))
                }
            }
            .overlay(alignment: .topLeading) {
                if isSelecting {
                    // Apple's own circle, which turns into a filled check, as in Mail and Photos.
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: Theme.Size.title, weight: .regular))
                        .foregroundStyle(isSelected ? Theme.accent : Theme.graphite.opacity(0.5))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 20, height: 20)
                        .offset(x: -24 - Theme.Space.xs, y: 2)
                    .transition(AnyTransition.scale(scale: 0.6).combined(with: .opacity).jfMotion())
                    .accessibilityHidden(true)
                }
            }
            .overlay {
                if isSelecting {
                    Color.clear
                        .contentShape(.rect)
                        .padding(.leading, -28)
                        .onTapGesture { editor.toggleSelected(block) }
                        .accessibilityElement()
                        .accessibilityLabel(Text(block.plainText.isEmpty ? String(localized: "Block") : block.plainText))
                        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                }
            }
            .animation(Theme.Motion.quick, value: isSelected)
            .animation(Theme.Motion.quick, value: isSelecting)
    }
}
