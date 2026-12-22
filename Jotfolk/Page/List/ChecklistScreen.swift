#if os(iOS)
import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// What the page's menu asks of the list on screen.
enum ChecklistRequest: Equatable {
    case sort(Checklist.Order), startOver, clearDone, newSection
}

/// A list on the whole screen: how much is left, big boxes to tick with a thumb, and a line at the
/// foot to add as fast as things come to mind. The blocks are the page's own, so it's still a page
/// for everything else: search, the calendar, agents, sharing.
struct ChecklistScreen: View {
    let page: Page
    let editor: PageEditor
    let canEdit: Bool
    @Binding var request: ChecklistRequest?

    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @AppStorage("list.showsDone") private var showsDone = true
    /// Just ticked: they wait in their place a moment before joining what's done.
    @State private var staying: Set<UUID> = []
    @State private var settling: Task<Void, Never>?
    /// The row being written in.
    @State private var writing: UUID?
    /// The section new things go to; the end of the list without one.
    @State private var section: UUID?
    @State private var side: CGFloat = Theme.Space.l
    @State private var timesFinished = 0
    @FocusState private var isAdding: Bool

    private var repository: PageRepository { PageRepository(context: modelContext) }
    /// The list's own paint, or the one the person gave the page.
    private var paint: Color { page.format == nil ? page.gouache.paint : PageFormat.checklist.paint }

    var body: some View {
        let blocks = editor.blocks, items = blocks.map(\.checklistItem)
        let rows = Checklist.rows(items, staying: staying, writing: writing), tally = Checklist.tally(items)
        let found = Dictionary(blocks.map { ($0.uuid, $0) }) { first, _ in first }
        ScrollViewReader { proxy in
            List {
                if tally.total > 0 {
                    ChecklistHeader(tally: tally, paint: paint, startOver: canEdit ? { startOver() } : nil)
                        .modifier(ListLine(side: side))
                }
                ForEach(rows.open) { row in
                    if let block = found[row.id] { line(row, block, isFirst: row.id == rows.open.first?.id) }
                }
                .onMove(perform: canEdit ? { source, destination in move(source, destination, items, rows.open) } : nil)
                if !rows.done.isEmpty {
                    DoneHeader(count: rows.done.count, isOpen: showsDone) { withAnimation(Theme.Motion.standard) { showsDone.toggle() } }
                        .modifier(ListLine(side: side))
                    if showsDone {
                        ForEach(rows.done) { row in
                            if let block = found[row.id] { line(row, block) }
                        }
                    }
                }
                // Below the last one, a tap goes on writing the list.
                Color.clear.frame(height: 120).contentShape(.rect).onTapGesture { if writing == nil { isAdding = canEdit } else { editor.dismissKeyboard() } }
                    .agentPlace(.end(of: page.uuid))
                    .modifier(ListLine(side: side))
                    .accessibilityHidden(true)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 1)
            .scrollDismissesKeyboard(.interactively)
            .pullToSync()
            .onChange(of: editor.pendingFocus) { _, new in
                guard let id = new?.id else { return }
                writing = id
                withAnimation(Theme.Motion.quick) { proxy.scrollTo(id) }
            }
            .task(id: editor.focusedBlockID) {
                // Once the keyboard is up, over whatever was at the foot.
                guard let id = editor.focusedBlockID, (try? await Task.sleep(for: .milliseconds(380))) != nil else { return }
                withAnimation(Theme.Motion.quick) { proxy.scrollTo(id) }
            }
            .overlay { if tally.total == 0, rows.open.isEmpty { EmptyChecklist() } }
            .overlay(alignment: .bottom) { UndoPill(offer: appModel.undo) }
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .safeAreaBar(edge: .bottom, spacing: 0) {
                if canEdit {
                    ZStack(alignment: .bottom) {
                        ChecklistAddBar(section: section.flatMap { found[$0] }, isFocused: $isAdding, leaveSection: { section = nil }) { draft in
                            if let last = add(draft, under: section.flatMap { found[$0] }) {
                                withAnimation(Theme.Motion.standard) { proxy.scrollTo(last, anchor: .center) }
                            }
                        }
                        // Out of the way, and not gone: what was being written is still there after.
                        .opacity(writing == nil ? 1 : 0)
                        .allowsHitTesting(writing == nil)
                        .accessibilityHidden(writing != nil)
                        if let block = editor.focusedBlock { ChecklistRowBar(block: block, editor: editor) { delete(block) }.transition(.opacity) }
                    }
                    .animation(Theme.Motion.quick, value: writing == nil)
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { side = max(Theme.Space.l, ($0 - Theme.readingWidth) / 2) }
        .onChange(of: editor.focusedBlockID) { old, new in
            if let new { writing = new } else if old == writing { writing = nil }
            // Lines left empty aren't things to do.
            let blank = editor.blocks.filter { $0.checklistItem.isBlank && $0.uuid != new && (new == nil || $0.uuid == old) }
            if !blank.isEmpty { withAnimation(Theme.Motion.quick) { repository.delete(blank, from: page) } }
        }
        .onChange(of: tally.isFinished) { _, isFinished in if isFinished { timesFinished += 1 } }
        .jfFeedback(.jfSuccess, trigger: timesFinished)
        .onChange(of: request) { _, new in
            guard let new else { return }
            request = nil
            carryOut(new)
        }
        .onAppear {
            // A new list opens ready to write in.
            if canEdit, tally.total == 0, page.createdAt.timeIntervalSinceNow > -5 { isAdding = true }
            #if DEBUG
            openForScreenshots()
            #endif
        }
    }

    private func line(_ row: Checklist.Row, _ block: Block, isFirst: Bool = false) -> some View {
        ChecklistRow(
            block: block, row: row, editor: editor, canEdit: canEdit,
            isWriting: writing == row.id || editor.focusedBlockID == row.id,
            isFound: editor.currentMatch?.blockID == row.id,
            isFirst: isFirst,
            startsWritten: appModel.stage.unwritten.contains(row.id),
            tick: { tick(block) },
            write: { writing = block.uuid; editor.focus(block) },
            addHere: { section = block.uuid; isAdding = true },
            delete: { delete(block) }
        )
        .agentPlace(.block(block.uuid, in: page.uuid))
        .modifier(ListLine(side: side))
        .id(row.id)
    }

    // MARK: - Doing

    private func tick(_ block: Block) {
        let comesBack = !block.isChecked && block.repeatRule != nil, before = repository.rememberWhen([block])
        // Its place is kept before it's ticked, or it would leave in between.
        if block.isChecked { staying.remove(block.uuid) } else { staying.insert(block.uuid) }
        withAnimation(Theme.Motion.standard) { editor.toggleChecked(block) }
        // It isn't crossed out but gone to its next day, which says nothing by itself.
        if comesBack, let next = block.dueDay {
            staying.remove(block.uuid)
            appModel.undo.offer("Done. It comes back: \(DueFormat.label(for: next))") { repository.putBack(when: before) }
        }
        // They all go together, a moment after the last one: nothing moves while one's ticking.
        settling?.cancel()
        settling = Task {
            try? await Task.sleep(for: .seconds(1.3))
            guard !Task.isCancelled else { return }
            withAnimation(Theme.Motion.gentle) { staying = [] }
        }
    }

    private func add(_ draft: ChecklistDraft, under section: Block?) -> UUID? {
        var made: [Block] = []
        withAnimation(Theme.Motion.standard) {
            made = repository.add(draft.lines, to: page, under: section)
            if made.count == 1, let block = made.first, block.type == .todo {
                if let day = draft.day { editor.setDue(day, for: block) }
                if let time = draft.time { editor.setReminder(time, for: block) }
                if let minutes = draft.minutes { repository.setPlannedMinutes(block, minutes) }
                if let rule = draft.rule { editor.setRepeat(rule, for: block) }
                if let priority = draft.priority { editor.setPriority(priority, for: block) }
            }
        }
        // A section just made is where what comes next goes.
        if let last = made.last(where: { $0.type != .todo }) { self.section = last.uuid }
        if made.count > 1 {
            let ids = Set(made.map(\.uuid))
            appModel.undo.offer("\(made.count) added") { repository.delete(editor.blocks.filter { ids.contains($0.uuid) }, from: page) }
        }
        return made.last?.uuid
    }

    /// With what hangs from it, or that would hang from something else.
    private func delete(_ block: Block) {
        let blocks = editor.blocks
        guard let index = blocks.firstIndex(where: { $0.uuid == block.uuid }) else { return }
        let family = Array(blocks[Checklist.family(blocks.map(\.checklistItem), at: index)])
        delete(family, family.count > 1 ? "\(family.count) deleted" : "Deleted")
    }

    private func delete(_ blocks: [Block], _ words: LocalizedStringResource) {
        guard !blocks.isEmpty else { return }
        let memory = repository.remember(blocks: blocks), ids = Set(blocks.map(\.uuid))
        if let id = editor.focusedBlockID, ids.contains(id) { editor.dismissKeyboard() }
        if let section, ids.contains(section) { self.section = nil }
        Sounds.delete()
        withAnimation(Theme.Motion.standard) { repository.delete(blocks, from: page) }
        ReminderScheduler.shared.refreshSoon()
        appModel.undo.offer(words) {
            repository.bringBack(memory, to: page)
            ReminderScheduler.shared.refreshSoon()
        }
    }

    private func move(_ source: IndexSet, _ destination: Int, _ items: [Checklist.Item], _ open: [Checklist.Row]) {
        guard let from = source.first, let move = Checklist.move(items, open: open, from: from, to: destination) else { return }
        repository.move(move, in: page)
    }

    private func startOver() {
        let done = editor.blocks.filter { $0.type == .todo && $0.isChecked }, ids = Set(done.map(\.uuid))
        guard !done.isEmpty else { return }
        settling?.cancel()
        staying = []
        withAnimation(Theme.Motion.gentle) { repository.setChecked(done, false, in: page) }
        ReminderScheduler.shared.refreshSoon()
        appModel.undo.offer("Everything to do again") {
            repository.setChecked(editor.blocks.filter { ids.contains($0.uuid) }, true, in: page)
            ReminderScheduler.shared.refreshSoon()
        }
    }

    private func carryOut(_ request: ChecklistRequest) {
        switch request {
        case .startOver: startOver()
        case .clearDone:
            let done = editor.blocks.filter { $0.type == .todo && $0.isChecked }
            delete(done, "\(done.count) deleted")
        case .newSection:
            let made = repository.add([Checklist.Line(text: "", isSection: true)], to: page)
            guard let block = made.first else { return }
            section = block.uuid
            editor.focus(block)
        case .sort(let order):
            let before = repository.blockKeys(of: page)
            withAnimation(Theme.Motion.gentle) { repository.arrange(page, as: Checklist.sorted(editor.blocks.map(\.checklistItem), by: order)) }
            appModel.undo.offer("Sorted") { repository.putBack(blockKeys: before, in: page) }
        }
    }

    #if DEBUG
    /// Screenshots: `-listDo tick|add|write|finish|again|sort`.
    private func openForScreenshots() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-listDo"), index + 1 < arguments.count else { return }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            let open = editor.blocks.filter { $0.type == .todo && !$0.isChecked }
            switch arguments[index + 1] {
            case "tick": if let first = open.first { tick(first) }
            case "add": isAdding = true
            case "write": if let first = open.first { writing = first.uuid; editor.focus(first) }
            case "finish": for block in open { tick(block); try? await Task.sleep(for: .milliseconds(120)) }
            case "again": startOver()
            case "sort": carryOut(.sort(.name))
            case "section": carryOut(.newSection)
            default: break
            }
        }
    }
    #endif
}

/// How every line sits in the list: in the page's column, on the page's paper.
private struct ListLine: ViewModifier {
    let side: CGFloat
    func body(content: Content) -> some View {
        content
            .listRowInsets(EdgeInsets(top: 0, leading: side, bottom: 0, trailing: side))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

// MARK: - How it's going

/// What's left, said once, over a stroke of the list's paint that grows as things get done.
private struct ChecklistHeader: View {
    let tally: Checklist.Tally
    let paint: Color
    let startOver: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                Group {
                    if tally.isFinished { Text("All done") } else { Text("\(tally.left) left") }
                }
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .contentTransition(.numericText(value: Double(-tally.left)))
                Spacer(minLength: Theme.Space.s)
                if tally.isFinished, let startOver {
                    Button(action: startOver) {
                        Text("Start Over").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent).padding(.vertical, 8).contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .agentButton("Start Over", press: startOver)
                    .transition(.opacity)
                } else if tally.late > 0 {
                    Text("\(tally.late) late").font(.subheadline.weight(.medium)).foregroundStyle(Theme.overdue)
                } else if tally.today > 0 {
                    Text("\(tally.today) for today").font(.subheadline.weight(.medium)).foregroundStyle(Theme.accent)
                }
            }
            ProgressStroke(share: tally.share, paint: paint).frame(height: 13)
        }
        .animation(Theme.Motion.gentle, value: tally)
        .padding(.top, Theme.Space.m)
        .padding(.bottom, Theme.Space.m)
        .accessibilityElement(children: tally.isFinished ? .contain : .combine)
        .accessibilityValue(Text("\(tally.done) of \(tally.total) done"))
    }
}

/// A brushstroke painted as far as things have got; the rest is only its dry outline.
private struct ProgressStroke: View {
    let share: Double
    let paint: Color

    var body: some View {
        ZStack {
            InkStroke().fill(Theme.well)
            InkStroke().fill(paint).mask(alignment: .leading) { WetEdge(share: share) }
        }
        .accessibilityHidden(true)
    }
}

private struct WetEdge: Shape {
    var share: Double
    var animatableData: Double {
        get { share }
        set { share = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard share > 0 else { return Path() }
        // Slanted, as a flat brush leaves it.
        let x = rect.width * min(share, 1) + (share >= 1 ? 8 : 0)
        var path = Path()
        path.move(to: CGPoint(x: 0, y: 0))
        path.addLine(to: CGPoint(x: x + 2, y: 0))
        path.addQuadCurve(to: CGPoint(x: x - 4, y: rect.height), control: CGPoint(x: x + 3, y: rect.height * 0.7))
        path.addLine(to: CGPoint(x: 0, y: rect.height))
        path.closeSubpath()
        return path
    }
}

private struct DoneHeader: View {
    let count: Int
    let isOpen: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 6) {
                Text("Done").font(.subheadline.weight(.semibold))
                Text(verbatim: "\(count)").font(.subheadline.monospacedDigit()).opacity(0.75).contentTransition(.numericText())
                ChatSymbol("chevron.right", size: 13, weight: .semibold).rotationEffect(.degrees(isOpen ? 90 : 0))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Theme.graphite)
            .padding(.top, Theme.Space.xl)
            .padding(.bottom, Theme.Space.s)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(isOpen ? Text("Expanded") : Text("Collapsed"))
    }
}

/// A list with nothing in it yet: what it is, and nothing more.
private struct EmptyChecklist: View {
    var body: some View {
        VStack(spacing: Theme.Space.m) {
            FormatFace(format: .checklist, size: 56)
            Text("Write the first thing below").font(.jfSecondary).foregroundStyle(Theme.graphite)
        }
        .padding(.bottom, 60)
        .jfArrival(0)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }
}
#endif
