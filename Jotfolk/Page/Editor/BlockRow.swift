import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// One block in the editor: its marker (bullet, number, checkbox, toggle arrow) and its text.
struct BlockRow: View {
    @Bindable var block: Block
    let number: Int?
    let editor: PageEditor
    /// In a code file the page itself is the file: its code goes without its own card and
    /// language bar, with line numbers.
    @Environment(\.isCodeFile) private var isCodeFile

    /// Width of the marker column, so list text lines up.
    private let markerWidth: CGFloat = 22

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            if let date = block.conflictCopyDate {
                ConflictCopyLabel(date: date) {
                    editor.keepConflictCopy(block)
                } discard: {
                    editor.delete(block)
                }
            }
            content
        }
        .padding(.leading, CGFloat(block.indent) * 24)
        // Indenting slides the block in or out instead of jumping.
        .animation(Theme.Motion.quick, value: block.indent)
        .padding(.top, BlockStyle.topSpacing(block.type))
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(SelectableBlock(block: block, editor: editor))
        .id(block.uuid)
    }

    private var content: some View {
        Group {
            switch block.type {
            case .divider:
                divider
            case .pageLink:
                PageLinkRow(block: block, editor: editor)
            case .image:
                ImageBlockView(block: block, editor: editor)
            case .canvas:
                CanvasBlockView(block: block, editor: editor)
            case .table:
                TableBlockView(block: block, editor: editor)
            case .sheet:
                SheetBlockView(block: block, editor: editor)
            case .pdf:
                PDFBlockView(block: block, editor: editor)
            case .databaseEmbed:
                DatabaseEmbedBlockView(block: block, editor: editor)
            case .equation:
                EquationBlockView(block: block, editor: editor)
            case .bookmark:
                BookmarkBlockView(block: block, editor: editor)
            case .meeting:
                MeetingBlockView(block: block, editor: editor)
            case .columnBreak, .paper, .deck:
                EmptyView()
            case .slide:
                Text(verbatim: block.slide.name).font(.jfSecondary).foregroundStyle(Theme.graphite)
            case .quote:
                HStack(spacing: 14) {
                    Capsule()
                        .fill(Theme.graphite.opacity(0.45))
                        .frame(width: 2.5)
                    text
                }
                .fixedSize(horizontal: false, vertical: true)
            case .callout:
                // A note that stands out: a soft sheet of paper, the bulb on the first line.
                HStack(alignment: .top, spacing: 10) {
                    ChatSymbol("lightbulb", size: 20, weight: .regular)
                        .foregroundStyle(Theme.ink)
                        .frame(width: 20, height: BlockStyle.lineHeight(block.type))
                    text
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
            case .code where isCodeFile:
                text
            case .code:
                CodeCard(block: block, editor: editor) { text }
            case .bulleted, .numbered, .todo, .toggle:
                HStack(alignment: .top, spacing: Theme.Space.xs) {
                    marker
                        .frame(width: markerWidth, height: BlockStyle.lineHeight(block.type))
                    // Always the same stack, so adding or removing a date (or turning a list
                    // item into a to-do) keeps the text view, and with it the keyboard.
                    VStack(alignment: .leading, spacing: 0) {
                        text
                        if block.type == .todo, block.dueDay != nil || block.priority != nil {
                            DueChip(block: block, due: block.dueDay, editor: editor)
                        }
                        if block.type == .todo, block.linkedPageID != nil { TaskPageLink(block: block) }
                    }
                }
            case .heading1 where block.isToggleHeading, .heading2 where block.isToggleHeading, .heading3 where block.isToggleHeading:
                HStack(alignment: .top, spacing: Theme.Space.xs) {
                    foldButton
                        .frame(width: markerWidth, height: BlockStyle.lineHeight(block.type))
                    text
                }
            default:
                text
            }
        }
    }

    private var text: some View {
        let found = editor.findRanges(in: block)
        return BlockTextView(
            block: block,
            editor: editor,
            found: found,
            current: found.isEmpty ? nil : editor.currentMatch.flatMap { $0.blockID == block.uuid ? $0.range : nil }
        )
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
                    .frame(width: Theme.Control.compact, height: Theme.Control.compact)
                    .contentShape(.rect)
            }
            .buttonStyle(.pressable)
        case .toggle:
            foldButton
        default:
            EmptyView()
        }
    }

    /// The chevron of a toggle or toggle heading.
    private var foldButton: some View {
        Button {
            withAnimation(Theme.Motion.quick) {
                editor.toggleCollapsed(block)
            }
        } label: {
            ChatSymbol("chevron.right", size: 15, weight: .semibold)
                .foregroundStyle(Theme.graphite)
                .rotationEffect(.degrees(block.isCollapsed ? 0 : 90))
                .frame(width: Theme.Control.compact, height: Theme.Control.compact)
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(block.isCollapsed ? Text("Expand") : Text("Collapse"))
    }

    private var divider: some View {
        DrawnRule(isNew: Date.now.timeIntervalSince(block.createdAt) < 3)
            .frame(height: 24)
            .contentShape(.rect)
            .contextMenu {
                Button(role: .destructive) {
                    editor.delete(block)
                } label: {
                    Label("Delete", glyph: .trash)
                }
            }
    }
}

/// The line between sections. One just made is drawn in from the left, like a pen stroke.
private struct DrawnRule: View {
    let isNew: Bool
    @State private var drawn: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(isNew: Bool) {
        self.isNew = isNew
        _drawn = State(initialValue: isNew ? 0 : 1)
    }

    var body: some View {
        Rectangle()
            .fill(Theme.line)
            .frame(height: 1)
            .scaleEffect(x: drawn, anchor: .leading)
            .frame(maxWidth: .infinity)
            .onAppear {
                guard drawn < 1 else { return }
                if reduceMotion { drawn = 1 } else { withAnimation(Theme.Motion.standard) { drawn = 1 } }
            }
    }
}

/// The page a thing to do is about, small under it. Tapping opens it.
struct TaskPageLink: View {
    let block: Block
    @Environment(AppModel.self) private var appModel

    var body: some View {
        if let page = block.linkedPage {
            Button { if !appModel.handsFull { page.isFolder ? appModel.openFolder(page) : appModel.open(page) } } label: {
                HStack(spacing: 5) {
                    PageGlyph(page: page, size: 14)
                    Text(verbatim: page.displayTitle).lineLimit(1)
                    ChatSymbol("chevron.right", size: 10, weight: .semibold).opacity(0.6)
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(Theme.graphite)
                .padding(.vertical, 5)
                .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .accessibilityHint(Text("Open Page"))
        }
    }
}

/// A link to another page: its icon and title. Tapping opens it.
private struct PageLinkRow: View {
    let block: Block
    let editor: PageEditor
    @Environment(AppModel.self) private var appModel

    private var target: Page? {
        guard let id = block.linkedPageID, let context = block.modelContext else { return nil }
        return PageRepository(context: context).page(with: id)
    }

    var body: some View {
        let target = target
        Button {
            if let target, target.trashedAt == nil { appModel.open(target) }
        } label: {
            HStack(spacing: Theme.Space.s) {
                Group {
                    if let target { PageGlyph(page: target, size: 20) } else { PageIconView(nil, size: 18) }
                }
                .foregroundStyle(Theme.graphite)
                if let target, target.trashedAt == nil {
                    // The page's name and a small arrow that says it leads somewhere.
                    Text(target.displayTitle)
                        .font(.jfBody.weight(.medium))
                        .foregroundStyle(Theme.ink)
                    ChatSymbol("chevron.right", size: 13.75, weight: .semibold)
                        .foregroundStyle(Theme.graphite.opacity(0.6))
                } else {
                    Text("Deleted page")
                        .font(.jfBody)
                        .foregroundStyle(Theme.graphite)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, Theme.Space.rowCompact)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .contextMenu {
            Button(role: .destructive) { editor.delete(block) } label: { Label("Delete", glyph: .trash) }
        }
    }
}

/// A picture in the page. Tapping shows it full screen.
private struct ImageBlockView: View {
    let block: Block
    let editor: PageEditor
    @State private var image: Image?
    @State private var isViewing = false
    @Namespace private var zoom

    var body: some View {
        Group {
            if let image {
                image
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 460)
                    .clipShape(.rect(cornerRadius: Theme.Radius.control))
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.Radius.control)
                            .strokeBorder(Theme.line, lineWidth: 0.5)
                    }
                    .cardZoomSource(zoom, radius: Theme.Radius.control)
            } else {
                RoundedRectangle(cornerRadius: Theme.Radius.control)
                    .fill(Theme.paper)
                    .frame(height: 180)
                    .overlay { ChatSymbol("photo", size: 32.5, weight: .light).foregroundStyle(Theme.graphite) }
            }
        }
        .padding(.vertical, Theme.Space.xs)
        .contentShape(.rect)
        .onTapGesture { if image != nil { isViewing = true } }
        .contextMenu {
            Button(role: .destructive) { editor.delete(block) } label: { Label("Delete", glyph: .trash) }
        }
        .task(id: block.asset?.uuid) {
            image = await ImageData.decode(block.asset?.data)
        }
        .opensWhole($isViewing, from: zoom) { ImageViewer(image: image) }
    }
}

/// A picture on a dark background, pinch to zoom, tap the chevron to close.
private struct ImageViewer: View {
    let image: Image?
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            image?
                .resizable()
                .scaledToFit()
                .scaleEffect(scale)
                .gesture(MagnifyGesture().onChanged { scale = max(1, $0.magnification) }.onEnded { _ in
                    withAnimation(Theme.Motion.quick) { scale = 1 }
                })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Button {
                dismiss()
            } label: {
                ChatSymbol("xmark", size: 21.25, weight: .medium)
                    .foregroundStyle(.white)
                    .frame(width: Theme.Control.touch, height: Theme.Control.touch)
            }
            .buttonStyle(.pressable)
            .glassEffect(.regular.interactive(), in: .circle)
            .padding(Theme.Space.l)
            .accessibilityLabel(Text("Close"))
        }
    }
}

/// Above a block a sync kept as the other version of an edit made on two devices at once:
/// what it is, and keeping or discarding it.
private struct ConflictCopyLabel: View {
    let date: Date
    let keep: () -> Void
    let discard: () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            InkGlyph(.sync, size: Theme.Icon.s, delay: 0.25)
                .foregroundStyle(Theme.accent)
            Text("Other version · \(date, format: .relative(presentation: .named))")
                .lineLimit(1)
            Spacer(minLength: Theme.Space.s)
            Button("Keep", action: keep)
                .foregroundStyle(Theme.ink)
            Button("Discard", action: discard)
                .foregroundStyle(Theme.graphite)
        }
        .buttonStyle(.pressable)
        .font(.jfSecondary)
        .foregroundStyle(Theme.graphite)
        .padding(.horizontal, Theme.Space.s)
        .padding(.vertical, Theme.Space.xs)
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.control))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Version from another edit made at the same time."))
    }
}
