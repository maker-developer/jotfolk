import SwiftUI
import SwiftData
import Combine
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Every dated to-do from every page, under the day it is due.
///
/// At the top, the dated rows of databases given to the person ("Assigned to You") as small
/// cards; then the tasks: overdue, today, tomorrow, each of the next five days, and later.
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
    // Account › Settings › Tasks and Reminders: today's done tasks stay, crossed out, unless off.
    @AppStorage(Preferences.Key.showDoneInToday) private var showsDone = true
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
                if block.isChecked && (due != today || !showsDone) { return nil }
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

    var body: some View {
        let all = items
        let shown = groups(of: all)
        let order = Dictionary(shown.flatMap(\.items).enumerated().map { ($1.id, $0) }) { first, _ in first }
        List {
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
                        row(item, in: group.bucket, arrival: order[item.id] ?? 0)
                    }
                } header: {
                    header(for: group)
                }
                .listSectionSeparator(.hidden)
            }
        }
        // Tasks as quiet rows straight on the white page, like Jot's conversations.
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.page)
        .pullToSync()
        .overlay {
            if shown.isEmpty && assigned.isEmpty {
                ContentUnavailableView {
                    Label {
                        Text("Nothing due")
                    } icon: {
                        InkGlyph(.calendarCheck, size: Theme.Icon.empty)
                    }
                } description: {
                    Text("Give a to-do a date from the ⋯ menu while you write, and it shows up here.")
                }
                .foregroundStyle(Theme.graphite)
            }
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
        // In line with the headers and tasks; the cards still scroll to the screen's edge.
        .contentMargins(.horizontal, Theme.Space.l, for: .scrollContent)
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
        .listRowBackground(Color.clear)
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
        header(Text(title), count: count, color: color)
    }

    /// A section's name and count over a short stroke of Today's sage, like the sections of
    /// Jot's conversations.
    private func header(_ title: Text, count: Int, color: Color = Theme.graphite) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: Theme.Space.xs) {
                title
                Text(verbatim: "\(count)")
                    .monospacedDigit()
                    .opacity(0.6)
            }
            .font(.jfLabel.weight(.semibold))
            .foregroundStyle(color)
            // As written, not in the capitals a list gives its headers.
            .textCase(nil)
            HeadingStroke(paint: .sage)
        }
        .padding(.top, Theme.Space.s)
        .accessibilityAddTraits(.isHeader)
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
            header(Text(today.adding(days: offset).date(), format: .dateTime.weekday(.wide).day()), count: group.items.count)
        case .later:
            header("Later", count: group.items.count)
        }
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
