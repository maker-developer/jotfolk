import SwiftUI
import SwiftData
import Combine
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Every dated to-do from every page, under the day it is due.
///
/// At the top, the day card: a ring of today's progress around Jot's cat, what is left, and the
/// coming week (a day takes the list to its tasks). Below it, the dated rows of databases given
/// to the person ("Assigned to You") as small cards, then the tasks: overdue, today, tomorrow,
/// each of the next five days, and later.
///
/// Tasks done today stay in the list, crossed out, so the day's progress shows. Tapping a
/// task opens its page; swiping left postpones it by a day, swiping right checks it off.
struct TodayView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    @Query private var todos: [Block]
    /// Person properties: when one changes (someone is added to a row), the rows are read again.
    @Query(filter: #Predicate<PropertyDefinition> { $0.typeRaw == "person" }) private var personProperties: [PropertyDefinition]
    @State private var today = DueDay.today()
    @State private var assigned: [AssignedRow] = []

    init() {
        let todo = BlockType.todo.rawValue
        _todos = Query(filter: #Predicate<Block> { $0.typeRaw == todo })
    }

    struct Item: Identifiable {
        let block: Block
        let page: Page
        let due: DueDay
        var id: UUID { block.uuid }
    }

    private var items: [Item] {
        todos
            .compactMap { block -> Item? in
                guard let page = block.page, page.trashedAt == nil, let due = block.dueDay else { return nil }
                if block.isChecked && due != today { return nil }
                return Item(block: block, page: page, due: due)
            }
            .sorted { a, b in
                (a.due, a.page.displayTitle, a.block.sortKey) < (b.due, b.page.displayTitle, b.block.sortKey)
            }
    }

    /// Where a task is listed: late, one of the next seven days (0 is today), or later.
    enum Bucket: Hashable, Comparable {
        case overdue
        case day(Int)
        case later

        init(due: DueDay, today: DueDay) {
            let days = today.days(to: due)
            switch days {
            case ..<0: self = .overdue
            case 0...6: self = .day(days)
            default: self = .later
            }
        }

        /// The id the list scrolls to.
        var key: String {
            switch self {
            case .overdue: "overdue"
            case .day(let offset): "day-\(offset)"
            case .later: "later"
            }
        }
    }

    struct DayGroup: Identifiable {
        let bucket: Bucket
        let items: [Item]
        var id: String { bucket.key }
    }

    private func groups(of items: [Item]) -> [DayGroup] {
        let grouped = Dictionary(grouping: items) { Bucket(due: $0.due, today: today) }
        return grouped.keys.sorted().compactMap { bucket in
            guard let items = grouped[bucket], !items.isEmpty else { return nil }
            return DayGroup(bucket: bucket, items: items)
        }
    }

    private func summary(of items: [Item]) -> DaySummary {
        var summary = DaySummary()
        for item in items {
            if item.due > today {
                if summary.next == nil, !item.block.isChecked {
                    summary.next = DueFormat.label(for: item.due, today: today)
                }
                continue
            }
            if item.block.isChecked {
                summary.done += 1
            } else {
                summary.open += 1
                if item.due < today { summary.overdue += 1 }
            }
        }
        return summary
    }

    /// Open tasks and rows given to the person on each of the next seven days.
    private func week(of items: [Item]) -> [WeekDayCount] {
        (0..<7).map { offset in
            let day = today.adding(days: offset)
            let tasks = items.filter { !$0.block.isChecked && $0.due == day }.count
            let rows = assigned.filter { DueDay($0.date) == day }.count
            return WeekDayCount(offset: offset, day: day, count: tasks + rows)
        }
    }

    var body: some View {
        let all = items
        let shown = groups(of: all)
        let order = Dictionary(shown.flatMap(\.items).enumerated().map { ($1.id, $0) }) { first, _ in first }
        ScrollViewReader { proxy in
            List {
                Section {
                    TodayDayCard(
                        summary: summary(of: all),
                        week: week(of: all),
                        select: { offset in scroll(proxy, to: .day(offset), in: shown) },
                        showOverdue: { scroll(proxy, to: .overdue, in: shown) }
                    )
                    .listRowInsets(EdgeInsets(top: Theme.Space.xs, leading: 0, bottom: Theme.Space.xs, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .jfArrival(0)
                }

                if !assigned.isEmpty {
                    Section {
                        assignedShelf
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    } header: {
                        header("Assigned to You", count: assigned.count)
                    }
                }

                ForEach(shown) { group in
                    Section {
                        ForEach(group.items) { item in
                            row(item, in: group.bucket, arrival: 1 + (order[item.id] ?? 0))
                        }
                    } header: {
                        header(for: group)
                    }
                    .id(group.id)
                }
            }
            .pullToSync()
            // Each day is one card, like a paper list: calmer than lines from edge to edge.
            .jfCardList()
        }
        .animation(Theme.Motion.quick, value: all.map(\.id))
        .navigationTitle("Today")
        .onAppear {
            today = .today()
            readAssigned()
        }
        .onChange(of: scenePhase) {
            if scenePhase == .active {
                today = .today()
                readAssigned()
            }
        }
        .onChange(of: personProperties.map(\.config)) { readAssigned() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            today = .today()
        }
    }

    // MARK: - Parts

    /// Rows given to the person, side by side like the pinned conversations in Jot.
    private var assignedShelf: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: Theme.Space.m) {
                ForEach(Array(assigned.enumerated()), id: \.element.id) { index, item in
                    Button { appModel.open(item.row) } label: {
                        AssignedCard(item: item, today: today)
                    }
                    .buttonStyle(.pressableCard)
                    .jfArrival(1 + index, rise: 14)
                }
            }
            .padding(.vertical, Theme.Space.s)
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func row(_ item: Item, in bucket: Bucket, arrival: Int) -> some View {
        let showsDay = bucket == .overdue || bucket == .later
        return TodayTaskRow(
            block: item.block,
            page: item.page,
            due: item.due,
            today: today,
            showsDay: showsDay,
            toggle: { toggle(item) }
        )
        .onTapGesture { open(item) }
        .jfArrival(arrival)
        .listRowBackground(Theme.paper)
        .listRowInsets(EdgeInsets(top: Theme.Space.s, leading: Theme.Space.s, bottom: Theme.Space.s, trailing: Theme.Space.l))
        .alignmentGuide(.listRowSeparatorLeading) { _ in Theme.Control.compact + Theme.Space.l }
        .swipeActions(edge: .trailing) {
            if !item.block.isChecked {
                Button { postpone(item) } label: { Label("Postpone", glyph: .arrowRight) }
                    .tint(Theme.accent)
            }
        }
        .swipeActions(edge: .leading) {
            Button { toggle(item) } label: {
                if item.block.isChecked {
                    Label("Mark as not done", glyph: .undo)
                } else {
                    Label("Mark as done", glyph: .check)
                }
            }
            .tint(Theme.accent)
        }
        .contextMenu {
            Button { toggle(item) } label: {
                if item.block.isChecked {
                    Label("Mark as not done", glyph: .undo)
                } else {
                    Label("Mark as done", glyph: .check)
                }
            }
            if !item.block.isChecked {
                Button { postpone(item) } label: { Label("Postpone", glyph: .arrowRight) }
            }
            Divider()
            Button { open(item) } label: { Label("Open", glyph: .fileText) }
        }
    }

    private func header(_ title: LocalizedStringKey, count: Int, color: Color = Theme.graphite) -> some View {
        HStack(spacing: Theme.Space.xs) {
            Text(title)
            Text(verbatim: "\(count)")
                .monospacedDigit()
                .opacity(0.6)
        }
        .jfText(.sectionLabel)
        .foregroundStyle(color)
    }

    /// Overdue is the one section that needs a look, so only its title is tinted. The next
    /// days are named by weekday and date ("Thursday 17").
    @ViewBuilder
    private func header(for group: DayGroup) -> some View {
        switch group.bucket {
        case .overdue:
            header("Overdue", count: group.items.count, color: Theme.overdue)
        case .day(0):
            header("Today", count: group.items.count)
        case .day(1):
            header("Tomorrow", count: group.items.count)
        case .day(let offset):
            HStack(spacing: Theme.Space.xs) {
                Text(today.adding(days: offset).date(), format: .dateTime.weekday(.wide).day())
                Text(verbatim: "\(group.items.count)")
                    .monospacedDigit()
                    .opacity(0.6)
            }
            .jfText(.sectionLabel)
            .foregroundStyle(Theme.graphite)
        case .later:
            header("Later", count: group.items.count)
        }
    }

    /// Takes the list to a group's tasks, if it has any.
    private func scroll(_ proxy: ScrollViewProxy, to bucket: Bucket, in groups: [DayGroup]) {
        guard groups.contains(where: { $0.bucket == bucket }) else { return }
        withAnimation(Theme.Motion.standard) { proxy.scrollTo(bucket.key, anchor: .top) }
    }

    // MARK: - Actions

    private var repository: PageRepository { PageRepository(context: modelContext) }

    private func readAssigned() {
        guard let me = People.currentID else {
            assigned = []
            return
        }
        withAnimation(Theme.Motion.quick) { assigned = repository.assignedRows(to: me) }
    }

    private func toggle(_ item: Item) {
        let wasOpen = DayProgress.isOpenToday(item.block, today: today)
        withAnimation { repository.toggleDone(item.block, today: today) }
        DayProgress.didToggle(item.block, wasOpenToday: wasOpen, today: today)
        if item.block.reminderTime != nil { ReminderScheduler.shared.refreshSoon() }
    }

    private func open(_ item: Item) {
        appModel.open(item.page)
    }

    /// Moves a task to the day after its due day, or to tomorrow if it is already late.
    private func postpone(_ item: Item) {
        let from = max(item.due, today)
        repository.setDue(item.block, from.adding(days: 1))
        if item.block.reminderTime != nil { ReminderScheduler.shared.refreshSoon() }
    }
}
