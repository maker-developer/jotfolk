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
                    empty
                } else {
                    List {
                        Group {
                            if !notificationsAllowed {
                                Section {
                                    Button { openSettings() } label: {
                                        Label("Turn on notifications to get reminders on time", glyph: .bellClassic)
                                            .foregroundStyle(Theme.accent)
                                    }
                                }
                            }
                            let assigned = activity.filter { $0.kind == .assigned }
                            let comments = activity.filter { $0.kind != .assigned }
                            if !assigned.isEmpty {
                                Section {
                                    ForEach(assigned) { item in
                                        row(glyph: .user,
                                            tint: item.isUnread ? Theme.accent : Theme.graphite,
                                            title: activityTitle(item),
                                            detail: (item.excerpt.isEmpty ? "" : item.excerpt + " · ")
                                                + item.createdAt.formatted(.relative(presentation: .named))) {
                                            openRow(item)
                                        }
                                    }
                                } header: {
                                    SectionLabel("Assigned to You")
                                }
                            }
                            if !comments.isEmpty {
                                Section {
                                    ForEach(comments) { item in
                                        row(glyph: item.kind == .mention ? .atSign : item.kind == .reply ? .reply : .message,
                                            tint: item.isUnread ? Theme.accent : Theme.graphite,
                                            title: activityTitle(item),
                                            detail: (item.excerpt.isEmpty ? "" : "“\(item.excerpt)” · ")
                                                + item.createdAt.formatted(.relative(presentation: .named))) {
                                            openComments(item)
                                        }
                                    }
                                } header: {
                                    SectionLabel("Comments")
                                }
                            }
                            if !due.isEmpty {
                                Section {
                                    ForEach(Array(due.enumerated()), id: \.element.block.uuid) { index, entry in
                                        row(glyph: .calendarCheck, tint: entry.day < DueDay(.now) ? Theme.overdue : Theme.accent,
                                            title: entry.block.plainText.isEmpty ? String(localized: "To-do") : entry.block.plainText,
                                            detail: entry.page.displayTitle + " · " + DueFormat.label(for: entry.day, today: DueDay(.now))) {
                                            open(entry.page)
                                        }
                                        .jfArrival(index)
                                    }
                                } header: {
                                    SectionLabel("Due Today and Late")
                                }
                            }
                            if !upcoming.isEmpty {
                                Section {
                                    ForEach(Array(upcoming.enumerated()), id: \.element.block.uuid) { index, entry in
                                        row(glyph: .bellClassic, tint: Theme.graphite,
                                            title: entry.block.plainText.isEmpty ? String(localized: "To-do") : entry.block.plainText,
                                            detail: DueFormat.label(for: entry.day, today: DueDay(.now)) + " · " + ReminderFormat.label(for: entry.time)) {
                                            open(entry.page)
                                        }
                                        .jfArrival(due.count + index)
                                    }
                                } header: {
                                    SectionLabel("Coming Up")
                                }
                            }
                            if !news.isEmpty {
                                Section {
                                    ForEach(news) { item in
                                        row(glyph: .store, tint: MarketplacePalette.named(item.palette).deep,
                                            title: String(localized: "New template: \(item.name.value())"),
                                            detail: item.subtitle.value()) {
                                            dismiss()
                                            appModel.tab = .marketplace
                                            appModel.selection = .marketplace
                                        }
                                    }
                                } header: {
                                    SectionLabel("What's New")
                                }
                            }
                        }
                        .listRowBackground(Theme.paper)
                    }
                    .jfGroupedBackground()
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

    /// The same empty state as every other screen: a drawing, a title and one line.
    private var empty: some View {
        ContentUnavailableView {
            Label {
                Text("No New Notifications")
            } icon: {
                InkGlyph(.bellClassic, size: Theme.Icon.empty, delay: 0.2)
            }
        } description: {
            Text("Reminders, to-dos that are due and new templates will show up here.")
        }
        .foregroundStyle(Theme.graphite)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func row(glyph: Glyph, tint: Color, title: String, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.m) {
                GlyphIcon(glyph, size: Theme.Icon.m)
                    .foregroundStyle(tint)
                    .frame(width: Theme.Control.regular, height: Theme.Control.regular)
                    .background(tint.opacity(0.12), in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.jfBody).foregroundStyle(Theme.ink).lineLimit(2)
                    Text(detail).font(.jfSecondary).foregroundStyle(Theme.graphite).lineLimit(1)
                }
            }
        }
        .listRowBackground(Theme.paper)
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
