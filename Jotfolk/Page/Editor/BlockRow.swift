import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// One block in the editor: its marker (bullet, number, checkbox, toggle arrow) and its text.
struct BlockRow: View {
    @Bindable var block: Block
    let number: Int?
    let editor: PageEditor

    /// Width of the marker column, so list text lines up.
    private let markerWidth: CGFloat = 22

    var body: some View {
        Group {
            switch block.type {
            case .divider:
                divider
            case .quote:
                HStack(spacing: Theme.Space.m) {
                    Capsule()
                        .fill(Theme.ink2)
                        .frame(width: 2)
                    text
                }
                .fixedSize(horizontal: false, vertical: true)
            case .callout:
                HStack(alignment: .top, spacing: Theme.Space.s) {
                    GlyphIcon(.bulbSoft, size: 18)
                        .foregroundStyle(Theme.accent)
                        .frame(height: BlockStyle.lineHeight(block.type))
                    text
                }
                .padding(Theme.Space.m)
                .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.control))
            case .code:
                text
                    .padding(Theme.Space.m)
                    .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.control))
            case .bulleted, .numbered, .todo, .toggle:
                HStack(alignment: .top, spacing: Theme.Space.xs) {
                    marker
                        .frame(width: markerWidth, height: BlockStyle.lineHeight(block.type))
                    text
                }
            default:
                text
            }
        }
        .padding(.leading, CGFloat(block.indent) * 24)
        .padding(.top, BlockStyle.topSpacing(block.type))
        .frame(maxWidth: .infinity, alignment: .leading)
        .id(block.uuid)
    }

    private var text: some View {
        BlockTextView(block: block, editor: editor)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var marker: some View {
        switch block.type {
        case .bulleted:
            // Alternate filled and hollow bullets by level, like printed notes.
            if block.indent.isMultiple(of: 2) {
                Circle().fill(Theme.ink2).frame(width: 5.5, height: 5.5)
            } else {
                Circle().strokeBorder(Theme.ink2, lineWidth: 1).frame(width: 6, height: 6)
            }
        case .numbered:
            Text("\(number ?? 1).")
                .font(BlockStyle.font(.paragraph).monospacedDigit())
                .foregroundStyle(Theme.graphite)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        case .todo:
            Button {
                editor.toggleChecked(block)
            } label: {
                Checkbox(isChecked: block.isChecked)
                    .frame(width: 32, height: 32)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.selection, trigger: block.isChecked)
        case .toggle:
            Button {
                withAnimation(.snappy(duration: 0.2)) {
                    editor.toggleCollapsed(block)
                }
            } label: {
                GlyphIcon(.chevronRight, size: 15)
                    .foregroundStyle(Theme.graphite)
                    .rotationEffect(.degrees(block.isCollapsed ? 0 : 90))
                    .frame(width: 32, height: 32)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(block.isCollapsed ? Text("Expand") : Text("Collapse"))
        default:
            EmptyView()
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(Theme.line)
            .frame(height: 1)
            .frame(maxWidth: .infinity)
            .frame(height: 20)
            .contentShape(.rect)
            .contextMenu {
                Button(role: .destructive) {
                    PageRepositoryAccess.delete(block)
                } label: {
                    Label("Delete", glyph: .trash)
                }
            }
    }
}

/// Deletes a block outside of the keyboard flow (context menus).
enum PageRepositoryAccess {
    static func delete(_ block: Block) {
        guard let context = block.modelContext else { return }
        PageRepository(context: context).deleteBlock(block)
    }
}
