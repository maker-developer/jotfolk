import SwiftUI
import SwiftData
import UserNotifications
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The bell: what happened while the person was elsewhere, newest first. Who waits for an answer is
/// on top; then what's new since the last time it was opened (agents that finished, mentions,
/// reminders that rang, answers to a form, pages shared), the tasks that are due as one line that
/// opens there, and what was already seen. Opening it marks everything as seen.
///
/// Tasks can be checked off right here (they stay crossed out until the sheet closes); a long press
/// shows one larger, with its menu. The gear opens the bell's settings.
struct NotificationsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel
    @Query(filter: #Predicate<Block> { $0.typeRaw == "todo" })
    private var todos: [Block]
    /// Mentions and answers, as they were when the bell opened (then marked seen).
    @State private var activity: [ActivityItem] = []
    /// When it was last opened: what came later is new, until it closes.
    @State private var seenBefore = Bell.shared.seenAt
    @State private var showsDue = false
    @Environment(\.modelContext) private var modelContext
    @State private var notificationsOff = false
    /// To-dos checked here, which stay crossed out until the sheet closes, so the check is seen.
    @State private var justDone: Set<UUID> = []
    @State private var today = DueDay.today()

    private var bell: Bell { Bell.shared }

    struct DueEntry: Identifiable {
        let block: Block
        let page: Page
        let day: DueDay
        var id: UUID { block.uuid }
    }

    /// Open to-dos due today or earlier (and those just checked here), soonest first.
    private var due: [DueEntry] {
        todos.compactMap { block in
            guard !block.isChecked || justDone.contains(block.uuid),
                  let day = block.dueDay, day <= today, let page = block.page, !page.isTrashed else { return nil }
            return DueEntry(block: block, page: page, day: day)
        }
        // Same day: by page, then by place in the page, so the order never shuffles.
        .sorted { ($0.day, $0.page.displayTitle, $0.block.sortKey) < ($1.day, $1.page.displayTitle, $1.block.sortKey) }
    }

    /// Everything that happened, newest first, of the kinds the person keeps on.
    private func entries(due: [DueEntry]) -> [BellEntry] {
        let prefs = AccountPreferences.current
        let start = Date.now.addingTimeInterval(-Bell.keeps)
        let store = AgentsStore.shared
        var all: [BellEntry] = activity.filter { prefs.showsInBell($0.kind) }.map(BellEntry.activity)
        all += store.agents.compactMap { agent in
            guard let run = store.latest[agent.id], run.isNews else { return nil }
            return .agent(run, agent)
        }
        all += bell.notes.map(BellEntry.note)
        if prefs.reminders {
            all += due.compactMap { entry in
                // One just checked keeps its place until the sheet closes.
                let rang = Bell.rang(entry.block) ?? (justDone.contains(entry.id) ? entry.block.reminderTime.map { $0.date(on: entry.day) } : nil)
                return rang.map { .rang(entry, at: $0) }
            }
        }
        return all.filter { $0.date > start }.sorted { $0.date > $1.date }
    }

    private func isNew(_ entry: BellEntry) -> Bool {
        if case .activity(let item) = entry { return item.isUnread }
        return entry.date > seenBefore
    }

    var body: some View {
        let due = due
        let entries = entries(due: due)
        let waiting = bell.waiting
        let asksJot = appModel.assistant.openRequest != nil
        let isEmpty = Self.showsEmpty || (due.isEmpty && entries.isEmpty && waiting.isEmpty && !asksJot)
        NavigationStack {
            ZStack {
                if isEmpty {
                    NoticeEmptyState().transition(.opacity)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Theme.Space.xl) {
                            if notificationsOff {
                                NoticePermissionRow { allow() }.transition(.opacity)
                            }
                            if asksJot || !waiting.isEmpty {
                                VStack(spacing: 0) {
                                    if asksJot { jotRow }
                                    ForEach(waiting, id: \.run.id) { agentRow($0.run, $0.agent) }
                                }
                            }
                            // A reminder already seen is only a task that's due.
                            let new = entries.filter(isNew), old = entries.filter { !isNew($0) && !$0.isTask }.prefix(20)
                            let rang = Set(new.filter(\.isTask).map(\.id)), due = due.filter { !rang.contains($0.id) }
                            if !new.isEmpty {
                                VStack(spacing: 0) { ForEach(new) { row($0) } }
                            }
                            if !due.isEmpty { dueGroup(due) }
                            if !old.isEmpty {
                                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                                    CalendarSectionHeader(title: Text("Earlier")) { EmptyView() }
                                    VStack(spacing: 0) { ForEach(Array(old)) { row($0) } }
                                }
                            }
                        }
                        .frame(maxWidth: 560)
                        .padding(.horizontal, Theme.Space.l)
                        .padding(.top, Theme.Space.s)
                        .padding(.bottom, Theme.Space.xxl)
                        .frame(maxWidth: .infinity)
                        .animation(Theme.Motion.standard, value: entries.map(\.id))
                    }
                    .scrollIndicators(.hidden)
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.page)
            .navigationTitle("Notifications")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .sheetClose()
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink { NotificationSettings() } label: {
                        Label("Notification Settings", glyph: .settings)
                    }
                }
            }
        }
        .onAppear(perform: open)
        .task { await readPermission() }
        .task { await AgentsStore.shared.refresh() }
    }

    private func open() {
        today = .today()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-bellDemo") {
            bell.pretend(page: todos.first?.page)
            seenBefore = bell.seenAt
            activity = Bell.demoActivity
            showsDue = ProcessInfo.processInfo.arguments.contains("-bellDue")
        }
        #endif
        let comments = AccountSpaces.shared.current?.sync.comments
        if let comments, !comments.activity.isEmpty { activity = Array(comments.activity.prefix(30)) }
        // With nothing else in it, what's due opens by itself.
        if !showsDue, entries(due: due).filter(isNew).isEmpty, bell.waiting.isEmpty { showsDue = true }
        bell.markSeen()
        guard let comments, CloudAccount.shared.isSignedIn else { return }
        Task {
            await comments.refreshActivity(force: true)
            let fresh = Array(comments.activity.prefix(30)).map { fresh in
                var item = fresh
                if let shown = activity.first(where: { $0.id == fresh.id }) { item.readAt = shown.readAt }
                return item
            }
            withAnimation(Theme.Motion.standard) { activity = fresh }
            await comments.markRead()
        }
    }

    #if DEBUG
    /// Screenshots: the sheet with nothing in it (`-bellEmpty`), or one of each (`-bellDemo`).
    private static let showsEmpty = ProcessInfo.processInfo.arguments.contains("-bellEmpty")
    #else
    private static let showsEmpty = false
    #endif

    // MARK: - Lines

    @ViewBuilder
    private func row(_ entry: BellEntry) -> some View {
        switch entry {
        case .agent(let run, let agent): agentRow(run, agent, isNew: isNew(entry))
        case .activity(let item): activityRow(item)
        case .rang(let entry, _): dueRow(entry, showsDay: entry.day != today)
        case .note(let note): noteRow(note, isNew: isNew(entry))
        }
    }

    private var jotRow: some View {
        line(NoticeRow(title: Crew.shared.jotName, subtitle: String(localized: "Waiting for your answer"), isUnread: true) {
            AgentCursor(Crew.shared.jotLook, mood: .asking, size: NoticeMetrics.icon, hasShadow: false)
        }) {
            dismiss()
            appModel.openJot()
        }
    }

    private func agentRow(_ run: AgentRun, _ agent: Agent, isNew: Bool = true) -> some View {
        let words = run.status == .done ? AgentNotices.headline(run.summary ?? "") : AgentText.status(run)
        return line(NoticeRow(title: agent.name, subtitle: words.isEmpty ? String(localized: "Done") : words, when: run.status == .waiting ? nil : run.finishedAt.map(since), isUnread: isNew) {
            AgentCursor(agent.look, mood: run.status == .waiting ? .asking : run.status == .failed ? .sorry : .happy, size: NoticeMetrics.icon, hasShadow: false)
        }) {
            dismiss()
            appModel.openAgent(agent.id)
        }
    }

    private func activityRow(_ item: ActivityItem) -> some View {
        line(NoticeRow(title: activityTitle(item), subtitle: item.excerpt.isEmpty ? nil : item.kind == .assigned ? item.excerpt : "“\(item.excerpt)”",
                       when: since(item.createdAt), isUnread: item.isUnread) {
            NoticePerson(name: item.actorName, symbol: symbol(for: item.kind), isFresh: item.isUnread)
        }) { open(item) }
            .disabled(repository.page(with: item.page).map(\.isTrashed) ?? true)
    }

    private func noteRow(_ note: BellNote, isNew: Bool) -> some View {
        let title = note.title.isEmpty ? String(localized: "Untitled") : note.title
        return line(NoticeRow(title: note.kind == .answers ? String(localized: "\(note.count) new answers") : String(localized: "\(note.who) shared a page with you"),
                              subtitle: title, when: since(note.date), isUnread: isNew) {
            if note.kind == .shared {
                NoticePerson(name: note.who, symbol: "person.2", isFresh: isNew)
            } else {
                NoticeSymbol(name: "tray.and.arrow.down", isFresh: isNew)
            }
        }) {
            guard let page = repository.page(with: note.page), !page.isTrashed else { return }
            open(page)
        }
    }

    private func line(_ row: some View, action: @escaping () -> Void) -> some View {
        Button(action: action) { row }
            .buttonStyle(.pressableRow)
    }

    // MARK: - What's due

    /// Today's tasks and the late ones: a line that says how many, and opens on them.
    private func dueGroup(_ due: [DueEntry]) -> some View {
        let left = due.filter { !$0.block.isChecked }.count
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(Theme.Motion.standard) { showsDue.toggle() }
            } label: {
                HStack(spacing: Theme.Space.xs) {
                    Text("For today and late")
                    Text(verbatim: "\(left)")
                        .monospacedDigit()
                        .foregroundStyle(Theme.graphite.opacity(0.6))
                        .contentTransition(.numericText(value: Double(left)))
                    Spacer(minLength: Theme.Space.s)
                    GlyphIcon(.chevronDown, size: Theme.Icon.m)
                        .rotationEffect(.degrees(showsDue ? 180 : 0))
                }
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
                .frame(minHeight: Theme.Control.touch)
                .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .accessibilityAddTraits(.isHeader)
            .accessibilityValue(showsDue ? Text("Expanded") : Text("Collapsed"))
            if showsDue {
                VStack(spacing: 0) { ForEach(due) { dueRow($0, showsDay: true) } }
                    .transition(.opacity)
            }
        }
    }

    /// A due to-do: its checkbox, to check it off here; tapping the line opens its page.
    private func dueRow(_ entry: DueEntry, showsDay: Bool) -> some View {
        CalendarTaskRow(
            block: entry.block,
            page: entry.page,
            due: entry.day,
            today: today,
            showsDay: showsDay,
            toggle: { toggle(entry.block) }
        )
        .padding(.leading, NoticeMetrics.check)
        .padding(.vertical, Theme.Space.s)
        .onTapGesture { open(entry.page, at: entry.block) }
        .contextMenu {
            Button { toggle(entry.block) } label: {
                if entry.block.isChecked {
                    Label("Mark as not done", glyph: .undo)
                } else {
                    Label("Mark as done", glyph: .check)
                }
            }
            if !entry.block.isChecked {
                Button { postpone(entry) } label: { Label("Postpone", glyph: .arrowRight) }
            }
            Divider()
            Button { open(entry.page, at: entry.block) } label: { Label("Open", glyph: .fileText) }
        } preview: {
            TaskPeek(block: entry.block, page: entry.page, due: entry.day, today: today)
        }
    }

    // MARK: - Words

    /// How long ago, short: "20 min ago", "2 hr. ago", "yesterday".
    private func since(_ date: Date) -> String {
        date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
    }

    private func symbol(for kind: ActivityItem.Kind) -> String {
        switch kind {
        case .mention: "at"
        case .reply: "arrowshape.turn.up.left"
        case .comment: "bubble.left"
        case .assigned: "person.badge.plus"
        }
    }

    private func activityTitle(_ item: ActivityItem) -> String {
        let who = item.actorName.isEmpty ? String(localized: "Someone") : item.actorName
        let page = item.pageTitle.isEmpty ? String(localized: "Untitled") : item.pageTitle
        switch item.kind {
        case .mention: return String(localized: "\(who) mentioned you in \(page)")
        case .reply: return String(localized: "\(who) replied in \(page)")
        case .comment: return String(localized: "\(who) commented on \(page)")
        case .assigned: return String(localized: "\(who) assigned you \(page)")
        }
    }

    // MARK: - Actions

    private var repository: PageRepository { PageRepository(context: modelContext) }

    private func toggle(_ block: Block) {
        let wasOpen = DayProgress.isOpenToday(block, today: today)
        if !block.isChecked { justDone.insert(block.uuid) }
        withAnimation { repository.toggleDone(block, today: today) }
        DayProgress.didToggle(block, wasOpenToday: wasOpen, today: today)
        if block.reminderTime != nil { ReminderScheduler.shared.refreshSoon() }
    }

    /// To the day after it was due, or to tomorrow if it is already late.
    private func postpone(_ entry: DueEntry) {
        withAnimation(Theme.Motion.standard) { repository.setDue(entry.block, max(entry.day, today).adding(days: 1)) }
        if entry.block.reminderTime != nil { ReminderScheduler.shared.refreshSoon() }
    }

    /// The row someone gave the person, or the page of a comment with its comments.
    private func open(_ item: ActivityItem) {
        guard let page = repository.page(with: item.page), !page.isTrashed else { return }
        if item.kind != .assigned { appModel.pendingCommentsPageID = page.uuid }
        open(page)
    }

    private func open(_ page: Page, at block: Block? = nil) {
        appModel.pendingBlock = block.map { .init(page: page.uuid, block: $0.uuid) }
        dismiss()
        appModel.open(page)
    }

    private func readPermission() async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        withAnimation(Theme.Motion.standard) { notificationsOff = status == .denied }
    }

    private func allow() {
        Task {
            await NoticePermission.ask()
            await readPermission()
        }
    }
}
