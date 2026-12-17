import SwiftUI
import SwiftData
import UserNotifications
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The bell: what people did in shared pages, to-dos that are due or late, and reminders coming
/// up, as quiet lines on the white page under plain gray headings. Opening it marks that
/// activity as seen.
///
/// Under the title, what's waiting ("2 unread · 9 due"). Due to-dos can be checked off right
/// here (they stay crossed out until the sheet closes); a long press shows a task larger, with
/// its menu. The gear opens the bell's settings.
struct NotificationsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel
    @Query(filter: #Predicate<Block> { $0.typeRaw == "todo" })
    private var todos: [Block]
    /// Mentions and answers, as they were when the bell opened (then marked seen).
    @State private var activity: [ActivityItem] = []
    @Environment(\.modelContext) private var modelContext
    @State private var notificationsAllowed = true
    /// To-dos checked here, which stay crossed out until the sheet closes, so the check is seen.
    @State private var justDone: Set<UUID> = []
    @State private var today = DueDay.today()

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

    /// Reminders set for the next few days.
    private var upcoming: [(block: Block, page: Page, day: DueDay, time: ReminderTime)] {
        let soon = today.adding(days: 7)
        return todos.compactMap { block in
            guard !block.isChecked, let time = block.reminderTime, let day = block.dueDay, day > today, day <= soon,
                  let page = block.page, !page.isTrashed else { return nil }
            return (block, page, day, time)
        }
        .sorted { ($0.day, $0.time.hour, $0.time.minute) < ($1.day, $1.time.hour, $1.time.minute) }
    }

    /// Only the kinds the person keeps on (Account › Settings › Notifications).
    private var shownActivity: [ActivityItem] {
        let prefs = AccountPreferences.current
        return activity.filter { prefs.showsInBell($0.kind) }
    }

    var body: some View {
        let due = due
        let upcoming = upcoming
        let shown = shownActivity
        NavigationStack {
            Group {
                if (due.isEmpty && upcoming.isEmpty && shown.isEmpty) || Self.showsEmpty {
                    NoticeEmptyState()
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Theme.Space.xl) {
                            sections(due: due, upcoming: upcoming, activity: shown)
                        }
                        .frame(maxWidth: 560)
                        .padding(.horizontal, Theme.Space.l)
                        .padding(.top, Theme.Space.s)
                        .padding(.bottom, Theme.Space.xxl)
                        .frame(maxWidth: .infinity)
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .background(Theme.page)
            .navigationTitle("Notifications")
            .navigationSubtitle(Text(verbatim: summary(unread: shown.filter(\.isUnread).count, due: due.filter { !$0.block.isChecked }.count)))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                        .accessibilityLabel(Text("Close"))
                }
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink { NotificationSettings() } label: {
                        Label("Notification Settings", systemImage: "gearshape")
                    }
                }
            }
        }
        .onAppear {
            today = .today()
            if let comments = AccountSpaces.shared.current?.sync.comments {
                activity = Array(comments.activity.prefix(20))
                Task {
                    await comments.refreshActivity(force: true)
                    activity = Array(comments.activity.prefix(20)).map { fresh in
                        var item = fresh
                        if let shown = activity.first(where: { $0.id == fresh.id }) { item.readAt = shown.readAt }
                        return item
                    }
                    await comments.markRead()
                }
            }
        }
        .task {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            notificationsAllowed = settings.authorizationStatus != .denied
        }
    }

    #if DEBUG
    /// Screenshots: the sheet with nothing in it (`-bellEmpty`).
    private static let showsEmpty = ProcessInfo.processInfo.arguments.contains("-bellEmpty")
    #else
    private static let showsEmpty = false
    #endif

    /// "2 unread · 9 due", or whichever of the two there is; nothing when all is quiet.
    private func summary(unread: Int, due: Int) -> String {
        var parts: [String] = []
        if Self.showsEmpty { return "" }
        if unread > 0 { parts.append(String(localized: "\(unread) unread")) }
        if due > 0 { parts.append(String(localized: "\(due) due")) }
        return parts.joined(separator: " · ")
    }

    // MARK: - Sections

    /// The groups in their order: what someone gave the person, comments, what is due and what
    /// is coming up. Each arrives a moment after the one above it.
    @ViewBuilder
    private func sections(due: [DueEntry], upcoming: [(block: Block, page: Page, day: DueDay, time: ReminderTime)], activity: [ActivityItem]) -> some View {
        let assigned = activity.filter { $0.kind == .assigned }
        let comments = activity.filter { $0.kind != .assigned }

        if !notificationsAllowed {
            Button { openSettings() } label: {
                NoticePermissionRow()
            }
            .buttonStyle(.pressableRow)
            .jfArrival(0)
        }

        if !assigned.isEmpty {
            group("Assigned to You", count: assigned.count) {
                ForEach(assigned) { item in
                    Button { openRow(item) } label: {
                        NoticeRow(
                            icon: NoticeIcon(.person(name: who(item), symbol: "person.badge.plus"), isFresh: item.isUnread),
                            title: activityTitle(item),
                            subtitle: item.excerpt,
                            when: since(item.createdAt),
                            isUnread: item.isUnread
                        )
                    }
                    .buttonStyle(.pressableRow)
                }
            }
            .jfArrival(1)
        }

        if !comments.isEmpty {
            group("Comments", count: comments.count) {
                ForEach(comments) { item in
                    Button { openComments(item) } label: {
                        NoticeRow(
                            icon: NoticeIcon(.person(name: who(item), symbol: symbol(for: item.kind)), isFresh: item.isUnread),
                            title: activityTitle(item),
                            subtitle: item.excerpt.isEmpty ? nil : "“\(item.excerpt)”",
                            when: since(item.createdAt),
                            isUnread: item.isUnread
                        )
                    }
                    .buttonStyle(.pressableRow)
                }
            }
            .jfArrival(2)
        }

        if !due.isEmpty {
            group("Due Today and Late", count: due.filter { !$0.block.isChecked }.count) {
                ForEach(due) { entry in
                    dueRow(entry)
                }
            }
            .animation(Theme.Motion.standard, value: due.map(\.id))
            .jfArrival(3)
        }

        if !upcoming.isEmpty {
            group("Coming Up", count: upcoming.count) {
                ForEach(upcoming, id: \.block.uuid) { entry in
                    Button { open(entry.page) } label: {
                        NoticeRow(
                            icon: NoticeIcon(.symbol(ReminderFormat.symbol(for: entry.block))),
                            title: TodayTaskRow.text(of: entry.block),
                            subtitle: entry.page.displayTitle,
                            when: DueFormat.label(for: entry.day, today: today),
                            time: ReminderFormat.label(for: entry.time)
                        )
                    }
                    .buttonStyle(.pressableRow)
                    .contextMenu {
                        Button { open(entry.page) } label: { Label("Open", systemImage: "doc.text") }
                    } preview: {
                        TaskPeek(block: entry.block, page: entry.page, due: entry.day, today: today)
                    }
                }
            }
            .jfArrival(4)
        }
    }

    private func group<Content: View>(_ title: LocalizedStringKey, count: Int, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
            TodaySectionHeader(title, count: count)
            VStack(spacing: 0) {
                content()
            }
        }
    }

    /// A due to-do: its checkbox, to check it off here; tapping the line opens its page.
    private func dueRow(_ entry: DueEntry) -> some View {
        TodayTaskRow(
            block: entry.block,
            page: entry.page,
            due: entry.day,
            today: today,
            showsDay: true,
            toggle: { toggle(entry.block) }
        )
        .padding(.vertical, Theme.Space.s)
        .onTapGesture { open(entry.page) }
        .contextMenu {
            Button { toggle(entry.block) } label: {
                if entry.block.isChecked {
                    Label("Mark as not done", systemImage: "arrow.uturn.backward")
                } else {
                    Label("Mark as done", systemImage: "checkmark")
                }
            }
            if !entry.block.isChecked {
                Button { postpone(entry) } label: { Label("Postpone", systemImage: "arrow.forward") }
            }
            Divider()
            Button { open(entry.page) } label: { Label("Open", systemImage: "doc.text") }
        } preview: {
            TaskPeek(block: entry.block, page: entry.page, due: entry.day, today: today)
        }
    }

    // MARK: - Words

    /// How long ago, short: "20 min ago", "2 hr. ago", "yesterday".
    private func since(_ date: Date) -> String {
        date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
    }

    private func who(_ item: ActivityItem) -> String {
        item.actorName.isEmpty ? String(localized: "Someone") : item.actorName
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
        let who = who(item)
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

    /// Opens the row someone gave the person.
    private func openRow(_ item: ActivityItem) {
        guard let row = repository.page(with: item.page), !row.isTrashed else { return }
        open(row)
    }

    /// Opens the page of a comment, with its comments.
    private func openComments(_ item: ActivityItem) {
        guard let page = repository.page(with: item.page), !page.isTrashed else { return }
        appModel.pendingCommentsPageID = page.uuid
        open(page)
    }

    private func open(_ page: Page) {
        dismiss()
        appModel.open(page)
    }

    private func openSettings() {
        #if os(iOS)
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
        #endif
    }
}

/// How many things the bell has for the person: due to-dos and comment activity.
struct NotificationBadge {
    static func count(todos: [Block]) -> Int {
        let today = DueDay(.now)
        let due = todos.filter { block in
            guard let day = block.dueDay, day <= today, let page = block.page else { return false }
            return !page.isTrashed
        }.count
        let prefs = AccountPreferences.current
        let activity = AccountSpaces.shared.current?.sync.comments.activity ?? []
        let comments = activity.filter { $0.isUnread && prefs.showsInBell($0.kind) }.count
        return due + comments
    }
}
