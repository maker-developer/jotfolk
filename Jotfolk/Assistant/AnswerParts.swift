import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// What an answer is made of besides its words, the same in Jot's thread and in every agent's:
// one line that says what it's doing, one block with what it made, and one line of quiet
// actions under it all. Anything else (each step, the time, sharing) waits to be asked for.

// MARK: - At work

/// What it's doing right now, in one line that turns over as the work moves on: the last thing
/// leaves upwards and the next one comes in from below, with a band of its color drifting
/// through the words. A tap opens every step under it, or folds them again.
struct WorkLine: View {
    let words: String
    /// From the third second on it says how long it has been at it.
    var since: Date?
    var isOpen = false
    /// There's something under it to open.
    var canOpen = true
    var color = CursorLook.jot.color
    var onToggle: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: Theme.Space.s) {
                ZStack(alignment: .leading) {
                    shining
                        .id(words)
                        .transition(AnyTransition.asymmetric(
                            insertion: .offset(y: 14).combined(with: .opacity),
                            removal: .offset(y: -14).combined(with: .opacity)
                        ).jfMotion())
                }
                if let since { ElapsedTime(since: since) }
                if canOpen {
                    GlyphIcon(.chevronDown, size: 11)
                        .foregroundStyle(Theme.graphite.opacity(0.8))
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                        .transition(.opacity)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 28)
            .clipped()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!canOpen)
        .animation(Theme.Motion.standard, value: words)
        .animation(Theme.Motion.standard, value: isOpen)
        .animation(Theme.Motion.quick, value: canOpen)
        .accessibilityValue(!canOpen ? Text(verbatim: "") : isOpen ? Text("Expanded") : Text("Collapsed"))
    }

    private var shining: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            let cycle = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4) / 2.4
            let x = reduceMotion ? 0.5 : CGFloat(cycle) * 2.4 - 0.7
            Text(verbatim: words)
                .font(.jfSecondary.weight(.medium))
                .lineLimit(1)
                .foregroundStyle(LinearGradient(
                    stops: [
                        .init(color: Theme.graphite, location: 0),
                        .init(color: color.glow.edge, location: 0.42),
                        .init(color: color.glow.heart, location: 0.5),
                        .init(color: color.glow.edge, location: 0.58),
                        .init(color: Theme.graphite, location: 1),
                    ],
                    startPoint: UnitPoint(x: x - 0.6, y: 0.5),
                    endPoint: UnitPoint(x: x + 0.6, y: 0.5)
                ))
        }
    }
}

// MARK: - What it made

/// The soft well the things it made share: no edge, no shadow, no lines between them.
struct MadeWell<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(.vertical, 5)
            .background(ChatInk.bubble, in: .rect(cornerRadius: MadeRow.radius, style: .continuous))
            .clipShape(.rect(cornerRadius: MadeRow.radius, style: .continuous))
    }
}

/// Everything an answer made, in one block: a line each with its mark, its name and what
/// happened to it. More than a handful fold under a line that counts them, from the notes
/// themselves.
struct MadeList: View {
    let changes: [AssistantChange]
    let undone: Set<UUID>
    /// Still answering: each arrives with its little spring.
    var isLive = false
    let onOpen: (UUID) -> Void
    let onUndo: (AssistantChange) -> Void
    @State private var showsAll = false
    @Environment(\.modelContext) private var modelContext

    private static let handful = 5

    /// What to show of an answer: a project's own files are told by its review, not twice.
    @MainActor
    static func changes(of message: AssistantModel.Message, context: ModelContext) -> [AssistantChange] {
        guard !message.isLive, !message.projectReviews.isEmpty else { return message.changes }
        let repository = PageRepository(context: context)
        let told = Set(message.projectReviews.filter { ProjectHistoryStore.shared.point($0.point, of: $0.root) != nil }.map(\.root))
        guard !told.isEmpty else { return message.changes }
        return message.changes.filter { change in
            guard let page = repository.page(with: change.pageID), let root = repository.projectRoot(of: page), told.contains(root.uuid) else { return true }
            return page.uuid == root.uuid && change.kind == .createdPage
        }
    }

    var body: some View {
        let folds = !showsAll && changes.count > Self.handful
        // At work the latest are seen; done, the first.
        let shown = !folds ? changes : isLive ? Array(changes.suffix(Self.handful - 1)) : Array(changes.prefix(Self.handful - 1))
        MadeWell {
            if folds, isLive { more(changes.count - shown.count) }
            ForEach(shown) { change in
                MadeRow(change: change, isUndone: undone.contains(change.id), isFresh: isLive,
                        onOpen: { onOpen(change.pageID) }, onUndo: { onUndo(change) })
                    .transition(AnyTransition.opacity.combined(with: .offset(y: 8)).jfMotion())
            }
            if folds, !isLive { more(changes.count - shown.count) }
        }
        .animation(Theme.Motion.standard, value: changes.count)
    }

    private func more(_ count: Int) -> some View {
        Button { withAnimation(Theme.Motion.standard) { showsAll = true } } label: {
            HStack(spacing: Theme.Space.s) {
                Text("\(count) more").contentTransition(.numericText())
                if !isLive {
                    let record = AssistantTools(repository: PageRepository(context: modelContext)).record(of: changes.filter { !undone.contains($0.id) })
                    Text(verbatim: WorkRecord.parts(of: record).joined(separator: " · "))
                        .foregroundStyle(Theme.graphite.opacity(0.8))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                GlyphIcon(.chevronDown, size: 11)
            }
            .font(.jfLabel)
            .foregroundStyle(Theme.graphite)
            .padding(.horizontal, MadeRow.inset)
            .frame(minHeight: 34)
            .contentShape(.rect)
        }
        .buttonStyle(.pressableRow)
    }
}

/// One thing it made or changed: tap to open it, hold to undo only that.
struct MadeRow: View {
    let change: AssistantChange
    var isUndone = false
    var isFresh = false
    var onOpen: () -> Void = {}
    var onUndo: () -> Void = {}
    @State private var isShowingEdit = false
    @State private var opens = 0
    @Environment(\.modelContext) private var modelContext

    static let radius: CGFloat = 18
    static let inset: CGFloat = 14

    /// A page in the Trash has nothing to open; Undo brings it back.
    private var canOpen: Bool { change.kind != .trashedPage && !isUndone }

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            ElementIcon(mark: ElementMark.of(change, context: modelContext), size: 19, ground: ChatInk.bubble, isFaded: isUndone, isFresh: isFresh)
            name
                .font(.jfBody)
                .lineLimit(1)
                .animatedStrikethrough(isUndone)
            Spacer(minLength: Theme.Space.s)
            if change.kind == .editedPage, change.edit != nil, !isUndone {
                Button { isShowingEdit = true } label: {
                    Text("See Changes")
                        .font(.jfLabel.weight(.medium))
                        .foregroundStyle(Theme.accent)
                        .frame(minHeight: 36)
                        .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .fixedSize()
            } else {
                Text(verbatim: isUndone ? String(localized: "Undone") : what)
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
                    .lineLimit(1)
                    .fixedSize()
                    .contentTransition(.opacity)
            }
        }
        .padding(.horizontal, Self.inset)
        .frame(minHeight: 42)
        .contentShape(.rect)
        .onTapGesture {
            guard canOpen else { return }
            opens += 1
            onOpen()
        }
        .chatHover(Rectangle(), onTop: true)
        .contextMenu {
            if canOpen { Button(action: onOpen) { Label("Open", glyph: .fileText) } }
            if !isUndone { Button(action: onUndo) { Label("Undo", glyph: .undo) } }
        }
        .animation(Theme.Motion.standard, value: isUndone)
        .jfFeedback(.jfSelect, trigger: opens)
        .jfFeedback(.jfDone, trigger: isUndone) { old, new in new && !old }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(headline))
        .accessibilityAction(named: Text("Open")) { if canOpen { onOpen() } }
        .accessibilityAction(named: Text("Undo")) { if !isUndone { onUndo() } }
        .sheet(isPresented: $isShowingEdit) {
            if let edit = change.edit {
                PageEditSheet(title: change.pageTitle, edit: edit)
            }
        }
    }

    /// The thing's own name: a file's with its extension set back in gray, a task's words.
    @ViewBuilder
    private var name: some View {
        switch change.kind {
        case .addedTask, .updatedTask:
            Text(verbatim: change.detail).foregroundStyle(isUndone ? Theme.graphite : Theme.ink)
        case .plannedTasks:
            Text("Overdue, spread out").foregroundStyle(isUndone ? Theme.graphite : Theme.ink)
        case .trashedPage where !change.otherPageIDs.isEmpty:
            Text(verbatim: change.detail.isEmpty ? String(localized: "Untitled") : change.detail).foregroundStyle(isUndone ? Theme.graphite : Theme.ink)
        default:
            let title = change.pageTitle.isEmpty ? String(localized: "Untitled") : change.pageTitle
            if !isUndone, let type = FileType(fileName: title) {
                FileNameText(name: title, type: type)
            } else {
                Text(verbatim: title).foregroundStyle(isUndone ? Theme.graphite : Theme.ink)
            }
        }
    }

    /// What happened, in a word or two: a task says when, a table how much there is in it.
    private var what: String {
        switch change.kind {
        case .addedTask, .updatedTask:
            guard let due = change.due else { return change.kind.actionTitle }
            let today = DueDay.today()
            var text = due == today ? String(localized: "Today") : due == today.adding(days: 1) ? String(localized: "Tomorrow")
                : due.date().formatted(.written.weekday(.abbreviated).day().month(.abbreviated))
            if let time = change.reminder { text += " · " + time.date(on: due).formatted(date: .omitted, time: .shortened) }
            return text
        case .plannedTasks: return String(localized: "\(change.memory?.tasks.count ?? 0) to-dos")
        case .createdPage where change.database != nil: return String(localized: "\(Int(change.detail) ?? 0) rows")
        case .editedDatabase:
            guard let edit = change.database else { return change.kind.actionTitle }
            if !edit.addedRows.isEmpty { return String(localized: "\(edit.addedRows.count) rows added") }
            if let rows = edit.trashedRows, !rows.isEmpty { return String(localized: "\(rows.count) rows in the Trash") }
            if edit.changedRows > 0 { return String(localized: "\(edit.changedRows) rows changed") }
            return change.kind.actionTitle
        case .trashedPage: return change.otherPageIDs.isEmpty ? String(localized: "Trash") : String(localized: "\(change.otherPageIDs.count + 1) in the Trash")
        case .arrangedPages:
            let count = Int(change.detail) ?? 0
            return switch change.memory?.action {
            case .merged: String(localized: "\(count) in one")
            case .split, .replaced: String(localized: "\(count) pages")
            case .version: String(localized: "As it was")
            default: change.kind.actionTitle
            }
        default: return change.kind.actionTitle
        }
    }

    private var headline: String {
        switch change.kind {
        case .createdPage: String(localized: "Created “\(change.pageTitle)”")
        case .addedBlocks: String(localized: "Added to “\(change.pageTitle)”")
        case .addedTask, .updatedTask: change.detail
        case .trashedPage where !change.otherPageIDs.isEmpty: String(localized: "Moved \(change.otherPageIDs.count + 1) pages to the Trash")
        case .trashedPage: String(localized: "Moved “\(change.pageTitle)” to the Trash")
        case .renamedPage: String(localized: "Renamed “\(change.pageTitle)”")
        case .movedPage: String(localized: "Moved “\(change.pageTitle)”")
        case .editedPage: String(localized: "Edited “\(change.pageTitle)”")
        case .editedDatabase, .editedSheet: String(localized: "Updated “\(change.pageTitle)”")
        case .plannedTasks: String(localized: "\(change.memory?.tasks.count ?? 0) to-dos moved")
        case .arrangedPages: Self.arranged(change)
        }
    }

    /// What was done to a page, in the words of the app's own menus.
    static func arranged(_ change: AssistantChange) -> String {
        let title = change.pageTitle
        return switch change.memory?.action {
        case .folder: String(localized: "Made the folder “\(title)”")
        case .look: String(localized: "New look for “\(title)”")
        case .favorite: String(localized: "“\(title)” in Favorites")
        case .unfavorite: String(localized: "“\(title)” out of Favorites")
        case .duplicate: String(localized: "Copied “\(title)”")
        case .restore: String(localized: "“\(title)” back from the Trash")
        case .view, .newView: String(localized: "New view of “\(title)”")
        case .merged: String(localized: "Joined pages in “\(title)”")
        case .split: String(localized: "“\(title)” in several pages")
        case .replaced: String(localized: "Changed \(title)")
        case .version: String(localized: "“\(title)” as it was")
        default: String(localized: "“\(title)” in its place")
        }
    }
}

// MARK: - Under an answer

/// The things it read, as a small stack of their own marks and how many: a tap opens the list.
struct SourcesChip: View {
    let pages: [UUID]
    let web: Int
    @Binding var isOpen: Bool
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        let marks = marks
        Button { withAnimation(Theme.Motion.standard) { isOpen.toggle() } } label: {
            HStack(spacing: 6) {
                HStack(spacing: -7) {
                    ForEach(Array(marks.enumerated()), id: \.offset) { index, mark in
                        ElementIcon(mark: mark, size: 12)
                            .frame(width: 24, height: 24)
                            .background(Theme.page, in: .circle)
                            .overlay { Circle().strokeBorder(Theme.line, lineWidth: 1) }
                            .zIndex(Double(-index))
                    }
                }
                Text(verbatim: "\(pages.count + web)")
                    .font(.jfLabel.monospacedDigit())
            }
            .foregroundStyle(isOpen ? Theme.ink : Theme.graphite)
            .padding(.horizontal, Theme.Space.s)
            .frame(height: AnswerIconLabel.square)
            .chatHover(Capsule())
            .contentShape(.capsule)
        }
        .buttonStyle(.pressable)
        .jfFeedback(.jfSelect, trigger: isOpen)
        .accessibilityLabel(Text("Sources"))
        .accessibilityValue(Text(verbatim: "\(pages.count + web)"))
    }

    private var marks: [ElementMark] {
        let repository = PageRepository(context: modelContext)
        var marks = pages.prefix(web > 0 ? 2 : 3).compactMap { repository.page(with: $0) }.map { ElementMark.of($0, repository: repository) }
        if web > 0 { marks.append(.symbol("globe", Theme.ink2)) }
        return marks
    }
}

/// Undoes everything in an answer's block. More than one thing is asked about first.
struct UndoAllButton: View {
    let count: Int
    let action: () -> Void
    @State private var isAsking = false

    var body: some View {
        Button { if count > 1 { isAsking = true } else { action() } } label: { AnswerIconLabel(glyph: .undo) }
            .buttonStyle(.pressable)
            .accessibilityLabel(Text("Undo"))
            .confirmationDialog("Undo these \(count) things?", isPresented: $isAsking, titleVisibility: .visible) {
                Button("Undo All", role: .destructive, action: action)
                Button("Cancel", role: .cancel) {}
            }
    }
}

/// ⋯ under an answer: what is seldom needed, with when it was said on top.
struct AnswerMenu<Items: View>: View {
    var date: Date?
    @ViewBuilder var items: Items

    var body: some View {
        Menu {
            if let date { Section(Calendar.current.isDateInToday(date) ? date.formatted(date: .omitted, time: .shortened) : date.formatted(.written.day().month(.abbreviated).hour().minute())) { items } } else { items }
        } label: {
            AnswerIconLabel(glyph: .moreHorizontal)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.pressable)
        .accessibilityLabel(Text("More"))
    }
}

// MARK: - Waiting its turn

/// Words said while it was still working: they wait at the end of the thread, pale, and go by
/// themselves when it finishes, one message at a time. A tap takes them back to the field; Send Now
/// has them read at its next pause.
struct QueuedBubble: View {
    let text: String
    /// What goes with them, or by itself.
    var files: [AssistantModel.Attachment] = []
    /// They won't go by themselves: something went wrong before their turn.
    var isHeld = false
    /// Sent now: it's about to read them.
    var isGoing = false
    /// The first in line says how it is; the ones behind just wait.
    var isNext = true
    let onEdit: () -> Void
    let onRemove: () -> Void
    /// To read it before it finishes; `nil` when that would cut what it's on.
    let onSend: (() -> Void)?

    @ViewBuilder
    private var menu: some View {
        if !isGoing, let onSend { Button(action: onSend) { Label("Send Now", glyph: .arrowUp) } }
        Button(action: onEdit) { Label("Edit", glyph: .pencil) }
        Button(role: .destructive, action: onRemove) { Label("Delete", glyph: .trash) }
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            if !files.isEmpty {
                SentAttachments(attachments: files).opacity(0.6).contextMenu { menu }
            }
            if !text.isEmpty { HStack {
                Spacer(minLength: Theme.Space.xxl)
                Text(text)
                    .font(.jfBody)
                    .foregroundStyle(Theme.ink2)
                    .lineSpacing(2)
                    .padding(.horizontal, Theme.Space.m + 2)
                    .padding(.vertical, Theme.Space.s + Theme.Space.xxs)
                    .overlay { ChatBubbleShape().stroke(Theme.accent.opacity(0.35), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [4, 4])) }
                    .contentShape(ChatBubbleShape())
                    #if os(iOS)
                    .contentShape(.contextMenuPreview, ChatBubbleShape())
                    #endif
                    .onTapGesture(perform: onEdit)
                    .contextMenu { menu }
                    .accessibilityAddTraits(.isButton)
            } }
            if isNext {
                HStack(spacing: Theme.Space.s) {
                    Text(isGoing ? "Reading it in a moment" : isHeld ? "Not sent" : "When it finishes")
                        .foregroundStyle(Theme.graphite)
                        .contentTransition(.opacity)
                        .frame(minHeight: 32)
                    if !isGoing, let onSend {
                        Button(action: onSend) {
                            Text("Send Now")
                                .fontWeight(.medium)
                                .foregroundStyle(Theme.accent)
                                .frame(minHeight: 32)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.pressable)
                    }
                }
                .font(.jfLabel)
                .padding(.trailing, Theme.Space.xs)
            }
        }
        .frame(maxWidth: ChatInk.readingWidth, alignment: .trailing)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
    }
}
