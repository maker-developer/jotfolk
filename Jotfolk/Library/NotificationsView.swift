import SwiftUI
import SwiftData
import UserNotifications
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The bell: to-dos that are due or late, reminders coming up, and news such as new
/// templates in the marketplace. Opening it marks the news as seen.
struct NotificationsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel
    @Environment(MarketplaceStore.self) private var store
    @Query(filter: #Predicate<Block> { $0.typeRaw == "todo" && $0.isChecked == false })
    private var openTodos: [Block]
    @State private var news: [MarketplaceItem] = []
    /// Mentions and answers, as they were when the bell opened (then marked seen).
    @State private var activity: [ActivityItem] = []
    @Environment(\.modelContext) private var modelContext
    @State private var notificationsAllowed = true

    /// Open to-dos due today or earlier, soonest first.
    private var due: [(block: Block, page: Page, day: DueDay)] {
        let today = DueDay(.now)
        return openTodos.compactMap { block in
            guard let day = block.dueDay, day <= today, let page = block.page, !page.isTrashed else { return nil }
            return (block, page, day)
        }
        // Same day: by page, then by place in the page, so the order never shuffles.
        .sorted { ($0.day, $0.page.displayTitle, $0.block.sortKey) < ($1.day, $1.page.displayTitle, $1.block.sortKey) }
    }

    /// Reminders set for the next few days.
    private var upcoming: [(block: Block, page: Page, day: DueDay, time: ReminderTime)] {
        let today = DueDay(.now)
        let soon = DueDay(Calendar.current.date(byAdding: .day, value: 7, to: .now) ?? .now)
        return openTodos.compactMap { block in
            guard let time = block.reminderTime, let day = block.dueDay, day > today, day <= soon,
                  let page = block.page, !page.isTrashed else { return nil }
            return (block, page, day, time)
        }
        .sorted { ($0.day, $0.time.hour, $0.time.minute) < ($1.day, $1.time.hour, $1.time.minute) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if due.isEmpty && upcoming.isEmpty && news.isEmpty && activity.isEmpty {
                    NoticeEmptyState()
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Theme.Space.xl) {
                            sections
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
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Glyph.chevronDown.image(size: Theme.Icon.l, weight: GlyphStroke.bar) }
                        .accessibilityLabel(Text("Close"))
                }
            }
        }
        .onAppear {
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
            // Keep what was new when the bell opened, then mark it seen.
            if Features.marketplace {
                news = store.unseenNews
                store.markNewsSeen()
            }
        }
        .task {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            notificationsAllowed = settings.authorizationStatus != .denied
        }
    }

    // MARK: - Sections

    /// The groups in their order: what someone gave the person, comments, what is due, what
    /// is coming up and what is new. Each arrives a moment after the one above it.
    @ViewBuilder
    private var sections: some View {
        let today = DueDay(.now)
        let assigned = activity.filter { $0.kind == .assigned }
        let comments = activity.filter { $0.kind != .assigned }

        if !notificationsAllowed {
            Button { openSettings() } label: {
                NoticePermissionCard()
            }
            .buttonStyle(.pressableRow)
            .jfArrival(0)
        }

        if !assigned.isEmpty {
            NoticeGroup("Assigned to You") {
                ForEach(Array(assigned.enumerated()), id: \.element.id) { index, item in
                    Button { openRow(item) } label: {
                        NoticeRow(
                            badge: NoticeBadge(.lavender, glyph: .user, variant: index,
                                               isQuiet: !item.isUnread, isFresh: item.isUnread),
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
            NoticeGroup("Comments") {
                ForEach(Array(comments.enumerated()), id: \.element.id) { index, item in
                    Button { openComments(item) } label: {
                        NoticeRow(
                            badge: NoticeBadge(item.kind == .mention ? .peach : .sky,
                                               glyph: item.kind == .mention ? .atSign : item.kind == .reply ? .reply : .message,
                                               variant: index + 1, isQuiet: !item.isUnread, isFresh: item.isUnread),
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
            NoticeGroup("Due Today and Late") {
                ForEach(Array(due.enumerated()), id: \.element.block.uuid) { index, entry in
                    let isLate = entry.day < today
                    Button { open(entry.page) } label: {
                        NoticeRow(
                            badge: NoticeBadge(isLate ? .rose : .honey, glyph: .calendarCheck, variant: index),
                            title: entry.block.plainText.isEmpty ? String(localized: "To-do") : entry.block.plainText,
                            subtitle: entry.page.displayTitle,
                            when: DueFormat.label(for: entry.day, today: today),
                            whenColor: isLate ? Theme.overdue : Theme.graphite
                        )
                    }
                    .buttonStyle(.pressableRow)
                }
            }
            .jfArrival(3)
        }

        if !upcoming.isEmpty {
            NoticeGroup("Coming Up") {
                ForEach(Array(upcoming.enumerated()), id: \.element.block.uuid) { index, entry in
                    Button { open(entry.page) } label: {
                        NoticeRow(
                            badge: NoticeBadge(.sage, glyph: .bellClassic, variant: index + 2),
                            title: entry.block.plainText.isEmpty ? String(localized: "To-do") : entry.block.plainText,
                            subtitle: entry.page.displayTitle,
                            when: DueFormat.label(for: entry.day, today: today),
                            time: ReminderFormat.label(for: entry.time)
                        )
                    }
                    .buttonStyle(.pressableRow)
                }
            }
            .jfArrival(4)
        }

        if !news.isEmpty {
            NoticeGroup("What's New") {
                ForEach(Array(news.enumerated()), id: \.element.id) { index, item in
                    Button {
                        dismiss()
                        appModel.tab = .marketplace
                        appModel.selection = .marketplace
                    } label: {
                        NoticeRow(
                            badge: NoticeBadge(.honey, glyph: .store, variant: index, isFresh: true),
                            title: String(localized: "New template: \(item.name.value())"),
                            subtitle: item.subtitle.value()
                        )
                    }
                    .buttonStyle(.pressableRow)
                }
            }
            .jfArrival(5)
        }
    }

    /// How long ago, short: "20 min ago", "2 hr. ago", "yesterday".
    private func since(_ date: Date) -> String {
        date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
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

    /// Opens the row someone gave the person.
    private func openRow(_ item: ActivityItem) {
        guard let row = PageRepository(context: modelContext).page(with: item.page), !row.isTrashed else { return }
        open(row)
    }

    /// Opens the page of a comment, with its comments.
    private func openComments(_ item: ActivityItem) {
        guard let page = PageRepository(context: modelContext).page(with: item.page), !page.isTrashed else { return }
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

/// How many things the bell has for the person: due to-dos, unseen news and comment activity.
struct NotificationBadge {
    static func count(todos: [Block], store: MarketplaceStore) -> Int {
        let today = DueDay(.now)
        let due = todos.filter { block in
            guard let day = block.dueDay, day <= today, let page = block.page else { return false }
            return !page.isTrashed
        }.count
        let comments = AccountSpaces.shared.current?.sync.comments.unreadCount ?? 0
        return due + (Features.marketplace ? store.unseenNews.count : 0) + comments
    }
}
