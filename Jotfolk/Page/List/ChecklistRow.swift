#if os(iOS)
import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// One thing of the list, or the name of a section. The words are only read until they're touched,
/// so a finger resting on them picks the row up instead of its letters; nothing else answers to
/// that, or it would be in the way of moving it.
struct ChecklistRow: View {
    let block: Block
    let row: Checklist.Row
    let editor: PageEditor
    let canEdit: Bool
    let isWriting: Bool
    let isFound: Bool
    let isFirst: Bool
    let tick: () -> Void
    let write: () -> Void
    let addHere: () -> Void
    let delete: () -> Void

    /// An agent is writing it: its letters appear one after another, which only the field does.
    @State private var isBeingWritten: Bool

    init(block: Block, row: Checklist.Row, editor: PageEditor, canEdit: Bool, isWriting: Bool, isFound: Bool, isFirst: Bool, startsWritten: Bool,
         tick: @escaping () -> Void, write: @escaping () -> Void, addHere: @escaping () -> Void, delete: @escaping () -> Void) {
        self.block = block
        self.row = row
        self.editor = editor
        self.canEdit = canEdit
        self.isWriting = isWriting
        self.isFound = isFound
        self.isFirst = isFirst
        self.tick = tick
        self.write = write
        self.addHere = addHere
        self.delete = delete
        _isBeingWritten = State(initialValue: startsWritten)
    }

    private static let air: CGFloat = 14
    private static let box: CGFloat = 44

    var body: some View {
        Group { if row.isSection { section } else { thing } }
            .background { if isFound { RoundedRectangle(cornerRadius: Theme.Radius.card).fill(Theme.accentWash).padding(.horizontal, -Theme.Space.s) } }
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                if canEdit {
                    Button(role: .destructive, action: delete) { Label("Delete", glyph: .trash) }.tint(Theme.overdue)
                    if !row.isSection {
                        Button { editor.dueDateRequest = .init(blockID: block.uuid) } label: { Label("Due Date", glyph: .calendar) }.tint(Theme.accent)
                    }
                }
            }
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                if canEdit, !row.isSection {
                    Button { withAnimation(Theme.Motion.quick) { editor.setPriority(block.priority == .high ? nil : .high, for: block) } } label: {
                        Label(block.priority == .high ? "No Priority" : "High Priority", glyph: .flag)
                    }
                    .tint(Gouache.coral.paint)
                }
            }
    }

    private var thing: some View {
        let height = BlockStyle.lineHeight(.todo) + Self.air * 2
        return HStack(alignment: .top, spacing: 0) {
            Button(action: tick) {
                Checkbox(isChecked: block.isChecked)
                    .scaleEffect(1.28)
                    .frame(width: Self.box, height: height)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!canEdit)
            .padding(.leading, -11)
            VStack(alignment: .leading, spacing: 1) {
                words
                if block.dueDay != nil || block.priority != nil { DueChip(block: block, due: block.dueDay, editor: editor).disabled(!canEdit) }
                if block.linkedPageID != nil { TaskPageLink(block: block) }
            }
            .padding(.vertical, Self.air)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, CGFloat(row.indent) * 28)
        .overlay(alignment: .bottom) {
            // Where the words start, as the app's other lists.
            Rectangle().fill(Theme.line).frame(height: 0.5).padding(.leading, CGFloat(row.indent) * 28 + Self.box - 11)
        }
        .animation(Theme.Motion.quick, value: row.indent)
    }

    private var section: some View {
        HStack(alignment: .center, spacing: Theme.Space.s) {
            words
            if canEdit, !isWriting {
                Button(action: addHere) {
                    GlyphIcon(.plus, size: 18, weight: GlyphStroke.control).foregroundStyle(Theme.graphite).frame(width: 44, height: 36).contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .padding(.trailing, -12)
                .accessibilityLabel(Text("Add to \(block.plainText)"))
            }
        }
        .frame(minHeight: 36)
        .padding(.top, isFirst ? Theme.Space.xs : Theme.Space.l)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var words: some View {
        if isWriting || isBeingWritten {
            BlockTextView(block: block, editor: editor).frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text(block.styledText)
                .font(BlockStyle.font(block.type))
                .foregroundStyle(BlockStyle.textColor(block.type, isChecked: block.isChecked && !row.isSection))
                .modifier(CrossedOut(isOn: block.isChecked && !row.isSection, isPlain: block.rich.runs.isEmpty))
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
                .onTapGesture { if canEdit { write() } }
        }
    }

    /// The line is drawn through plain words; ones with their own look keep it, with a plain line.
    private struct CrossedOut: ViewModifier {
        let isOn: Bool
        let isPlain: Bool
        func body(content: Content) -> some View {
            if isPlain { content.animatedStrikethrough(isOn) } else { content.strikethrough(isOn, color: Theme.graphite) }
        }
    }
}

extension Block {
    /// The words with their bold, highlighter and colors, to read.
    var styledText: AttributedString {
        var text = AttributedString(plainText)
        for run in rich.runs {
            guard let range = Range(NSRange(location: run.location, length: run.length), in: text) else { continue }
            var intent: InlinePresentationIntent = []
            if run.marks.contains(.bold) || run.marks.contains(.date) { intent.insert(.stronglyEmphasized) }
            if run.marks.contains(.italic) { intent.insert(.emphasized) }
            if !intent.isEmpty { text[range].inlinePresentationIntent = intent }
            if run.marks.contains(.strikethrough) { text[range].strikethroughStyle = .single }
            if run.marks.contains(.date) { text[range].foregroundColor = Theme.accent }
            if let color = run.marks.color { text[range].foregroundColor = color.ink }
            if let background = run.marks.background { text[range].backgroundColor = background.fill } else if run.marks.contains(.highlight) { text[range].backgroundColor = Theme.marker }
        }
        return text
    }
}

/// Over the keyboard while a row is written: when, how much it matters, and how far in it sits.
struct ChecklistRowBar: View {
    let block: Block
    let editor: PageEditor
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            if block.type == .todo {
                Menu {
                    DueDateMenuItems(block: block, editor: editor)
                    Divider()
                    Menu { ReminderMenuItems(block: block, editor: editor) } label: { Label("Reminder", glyph: .bellClassic) }
                    Menu { RepeatMenuItems(block: block, editor: editor) } label: { Label("Repeat", glyph: .sync) }
                } label: { icon(.calendar, isOn: block.dueDay != nil) }
                .accessibilityLabel(Text("Due Date"))
                Menu { PriorityMenuItems(block: block, editor: editor) } label: { icon(.flag, isOn: block.priority != nil) }
                    .accessibilityLabel(Text("Priority"))
                Button { withAnimation(Theme.Motion.quick) { editor.outdent() } } label: { icon(.outdent) }
                    .disabled(block.indent == 0).opacity(block.indent == 0 ? 0.35 : 1).accessibilityLabel(Text("Outdent"))
                Button { withAnimation(Theme.Motion.quick) { editor.indent() } } label: { icon(.indent) }
                    .accessibilityLabel(Text("Indent"))
            }
            Button {
                editor.dismissKeyboard()
                editor.commentRequest = .init(blockID: block.uuid, quote: String(block.plainText.prefix(200)))
            } label: { icon(.message) }
                .accessibilityLabel(Text("Comment"))
            Button(action: delete) { icon(.trash) }
                .accessibilityLabel(Text("Delete"))
            Spacer(minLength: Theme.Space.xs)
            Button { editor.dismissKeyboard() } label: { icon(.keyboard) }
                .accessibilityLabel(Text("Hide Keyboard"))
        }
        .buttonStyle(.pressable)
        .padding(.horizontal, Theme.Space.xs)
        .frame(height: 50)
        .glassEffect(.regular.interactive(), in: .capsule)
        .padding(.horizontal, Theme.Space.m)
        .padding(.bottom, Theme.Space.s)
    }

    private func icon(_ glyph: Glyph, isOn: Bool = false) -> some View {
        GlyphIcon(glyph, size: 21, weight: GlyphStroke.control)
            .foregroundStyle(isOn ? Theme.accent : Theme.ink)
            .frame(width: Theme.Control.touch, height: Theme.Control.touch)
            .contentShape(.rect)
    }
}
#endif
