import SwiftUI
import SwiftData
import Combine
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Every dated to-do from every page, under the day it is due.
///
/// Under the large title, the date. At the top, the dated rows of databases given to the person
/// ("Assigned to You"); then the tasks: overdue, today, tomorrow, each of the next five days,
/// and later. All as quiet rows on the white page, under plain gray headings, like Pages.
///
/// Today's heading carries the day's progress ("4 of 7 done"), a fine line that fills with the
/// app's watercolors. Tasks done today stay in the list, crossed out, unless Settings say not.
/// Tapping a task opens its page; swiping left postpones it by a day, swiping right checks it
/// off; a long press shows the task larger, with every way to move it. Overdue tasks can all
/// come to today at once.
///
/// The button at the top left turns the list into the month (`CalendarMonthView`): a grid of
/// days with a drop of paint under each day with tasks, and the chosen day's tasks below.
struct CalendarView: View {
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
    /// New Task or New Reminder, from the empty page or the menu: Create, straight at its form.
    @State private var newTask: CreateSheet.Step?
    /// Raised when tasks move, for the tap in the hand.
    @State private var moved = 0
    /// The month's grid, or the days one under another; the button at the top left switches.
    @AppStorage("calendar.showsMonth") private var showsMonth = false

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

    /// How many tasks are due today, and how many of those are done, whether or not the done
    /// ones are shown.
    private var tally: (done: Int, total: Int) {
        var done = 0
        var total = 0
        for block in todos where block.dueDay == today {
            guard let page = block.page, page.trashedAt == nil else { continue }
            total += 1
            if block.isChecked { done += 1 }
        }
        return (done, total)
    }

    private func groups(of items: [Item]) -> [DayGroup] {
        let grouped = Dictionary(grouping: items) { Bucket(due: $0.due, today: today) }
        return grouped.keys.sorted().compactMap { bucket in
            guard let items = grouped[bucket], !items.isEmpty else { return nil }
            return DayGroup(bucket: bucket, items: items)
        }
    }

    var body: some View {
        #if DEBUG
        // Screenshots: the empty page (`-todayEmpty`).
        let all = Self.showsEmpty ? [] : items
        #else
        let all = items
        #endif
        let shown = groups(of: all)
        let order = Dictionary(shown.flatMap(\.items).enumerated().map { ($1.id, $0) }) { first, _ in first }
        let tally = tally
        let overdue = shown.first { $0.bucket == .overdue }?.items ?? []
        Group {
            if showsMonth {
                CalendarMonthView(
                    todos: todos,
                    today: today,
                    toggle: { block in toggle(block) },
                    open: { page in appModel.open(page) }
                )
                .pullToSync()
                .transition(AnyTransition.opacity.combined(with: .scale(scale: 0.98, anchor: .top)).jfMotion())
            } else {
                list(all: all, shown: shown, order: order, tally: tally)
                    .transition(AnyTransition.opacity.combined(with: .scale(scale: 0.98, anchor: .top)).jfMotion())
            }
        }
        .animation(Theme.Motion.standard, value: showsMonth)
        .navigationTitle("Calendar")
        // The title small in the bar, with today's date under it.
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .navigationSubtitle(Text(today.date(), format: .dateTime.weekday(.wide).day().month(.wide)))
        .toolbar {
            ToolbarItem(placement: .navigation) { viewSwitch }
            ToolbarItem(placement: .primaryAction) { menu(overdue: overdue) }
        }
        .sheet(isPresented: isAddingTask) {
            CreateSheet(start: newTask)
        }
        .jfFeedback(.jfSelect, trigger: moved)
        .sensoryFeedback(.selection, trigger: showsMonth)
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

    /// The month or the list: the other one's line drawing, as the tab bar draws its icons.
    private var viewSwitch: some View {
        Button {
            showsMonth.toggle()
        } label: {
            ZStack {
                if showsMonth {
                    GlyphIcon(.list, size: 20, weight: GlyphStroke.control)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                } else {
                    GlyphIcon(.calendarDays, size: 20, weight: GlyphStroke.control)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .foregroundStyle(Theme.ink)
            .animation(Theme.Motion.lively, value: showsMonth)
        }
        .accessibilityLabel(showsMonth ? Text("Show as List") : Text("Show Month"))
    }

    /// The days one under another: assigned rows, then overdue, today, the next days and later.
    private func list(all: [Item], shown: [DayGroup], order: [UUID: Int], tally: (done: Int, total: Int)) -> some View {
        List {
            if !visibleAssigned.isEmpty {
                Section {
                    ForEach(Array(visibleAssigned.enumerated()), id: \.element.id) { index, item in
                        assignedRow(item, arrival: index)
                    }
                } header: {
                    CalendarSectionHeader("Assigned to You", count: assigned.count)
                }
                .listSectionSeparator(.hidden)
            }

            ForEach(shown) { group in
                Section {
                    ForEach(group.items) { item in
                        row(item, in: group.bucket, arrival: assigned.count + (order[item.id] ?? 0))
                    }
                } header: {
                    header(for: group, tally: tally)
                }
                .listSectionSeparator(.hidden)
            }
        }
        // Tasks as quiet rows straight on the white page, like Pages and the assistant's drawer.
        .listStyle(.plain)
        // Rows set their own heights, so the date can sit close under the title.
        .environment(\.defaultMinListRowHeight, 0)
        #if os(iOS)
        .listSectionSpacing(Theme.Space.s)
        #endif
        .scrollContentBackground(.hidden)
        .background(Theme.page)
        .pullToSync()
        .overlay {
            if shown.isEmpty && visibleAssigned.isEmpty {
                CalendarEmptyState { newTask = .todo(withReminder: false) }
            }
        }
        .animation(Theme.Motion.quick, value: all.map(\.id))
    }

    #if DEBUG
    private static let showsEmpty = ProcessInfo.processInfo.arguments.contains("-todayEmpty")
    private var visibleAssigned: [AssignedRow] { Self.showsEmpty ? [] : assigned }
    #else
    private var visibleAssigned: [AssignedRow] { assigned }
    #endif

    private var isAddingTask: Binding<Bool> {
        Binding(get: { newTask != nil }, set: { if !$0 { newTask = nil } })
    }

    // MARK: - Parts

    /// A row given to the person: tapping it opens the row; a long press shows it first.
    private func assignedRow(_ item: AssignedRow, arrival: Int) -> some View {
        AssignedTaskRow(item: item, today: today)
            .onTapGesture { appModel.open(item.row) }
            .jfArrival(arrival)
            .listRowBackground(Color.clear)
            .listRowInsets(CalendarRowMetrics.insets)
            .listRowSeparator(.hidden)
            .contextMenu {
                Button { appModel.open(item.row) } label: { Label("Open", glyph: .fileText) }
            } preview: {
                PagePeek(page: item.row)
            }
    }

    private func row(_ item: Item, in bucket: Bucket, arrival: Int) -> some View {
        let showsDay = bucket == .overdue || bucket == .later
        return CalendarTaskRow(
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
        .listRowInsets(CalendarRowMetrics.insets)
        .listRowSeparator(.hidden)
        .swipeActions(edge: .trailing) {
            if !item.block.isChecked {
                Button { postpone(item, by: 1) } label: { Label("Postpone", glyph: .arrowRight) }
                    .tint(Theme.accent)
            }
        }
        .swipeActions(edge: .leading) {
            Button { toggle(item) } label: { doneLabel(item) }
                .tint(Theme.accent)
        }
        .contextMenu {
            Button { toggle(item) } label: { doneLabel(item) }
            if !item.block.isChecked {
                if bucket == .overdue {
                    Button { moveToToday([item]) } label: { Label("Move to Today", glyph: .sun) }
                }
                Menu {
                    Button { postpone(item, by: 1) } label: { Label("One Day", glyph: .sunrise) }
                    Button { postpone(item, by: 7) } label: { Label("One Week", glyph: .calendar) }
                    Divider()
                    Button { removeDate(item) } label: { Label("Remove Date", glyph: .calendarMinus) }
                } label: {
                    Label("Postpone", glyph: .arrowRight)
                }
            }
            Divider()
            Button { open(item) } label: { Label("Open", glyph: .fileText) }
        } preview: {
            TaskPeek(block: item.block, page: item.page, due: item.due, today: today)
        }
    }

    @ViewBuilder
    private func doneLabel(_ item: Item) -> some View {
        if item.block.isChecked {
            Label("Mark as not done", glyph: .undo)
        } else {
            Label("Mark as done", glyph: .check)
        }
    }

    /// Overdue is the one heading that needs a look, so only it is tinted, with a way to bring
    /// it all to today. Today's carries the day's progress. The next days are named by weekday
    /// and date ("Thursday 17").
    @ViewBuilder
    private func header(for group: DayGroup, tally: (done: Int, total: Int)) -> some View {
        switch group.bucket {
        case .overdue:
            CalendarSectionHeader("Overdue", count: group.items.count, tint: Theme.overdue) {
                Button("Move to Today") { moveToToday(group.items) }
                    .font(.jfSecondary.weight(.medium))
                    .foregroundStyle(Theme.accent)
                    .buttonStyle(.borderless)
            }
        case .day(0):
            CalendarSectionHeader("Today") {
                if tally.total > 0 {
                    DayTally(done: tally.done, total: tally.total)
                }
            }
        case .day(1):
            CalendarSectionHeader("Tomorrow", count: group.items.count)
        case .day(let offset):
            CalendarSectionHeader(Text(today.adding(days: offset).date(), format: .dateTime.weekday(.wide).day()), count: group.items.count)
        case .later:
            CalendarSectionHeader("Later", count: group.items.count)
        }
    }

    /// New tasks, everything late brought to today, and whether done tasks stay in the list.
    private func menu(overdue: [Item]) -> some View {
        // Plain buttons with short words: a toggle would make the menu keep a column for its
        // check mark, pushing every row to the middle, and long words break in two.
        Menu {
            Section("Add") {
                Button { newTask = .todo(withReminder: false) } label: { Label("Task", glyph: .checkCircle) }
                Button { newTask = .todo(withReminder: true) } label: { Label("Reminder", glyph: .bellClassic) }
            }
            if !overdue.isEmpty {
                Section {
                    Button { moveToToday(overdue) } label: { Label("Overdue to Today", glyph: .sun) }
                }
            }
            Section {
                Button {
                    withAnimation(Theme.Motion.standard) { showsDone.toggle() }
                } label: {
                    Label(showsDone ? "Hide Done" : "Show Done", glyph: .eye)
                }
            }
        } label: {
            Label("More", glyph: .moreHorizontal)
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
        toggle(item.block)
    }

    private func toggle(_ block: Block) {
        let wasOpen = DayProgress.isOpenToday(block, today: today)
        withAnimation { repository.toggleDone(block, today: today) }
        DayProgress.didToggle(block, wasOpenToday: wasOpen, today: today)
        if block.reminderTime != nil { ReminderScheduler.shared.refreshSoon() }
    }

    private func open(_ item: Item) {
        appModel.open(item.page)
    }

    /// Moves a task on by a day or a week from its due day, or from today if it is already late.
    private func postpone(_ item: Item, by days: Int) {
        let from = max(item.due, today)
        withAnimation(Theme.Motion.standard) { repository.setDue(item.block, from.adding(days: days)) }
        if item.block.reminderTime != nil { ReminderScheduler.shared.refreshSoon() }
        moved += 1
    }

    /// Brings late tasks to today, keeping their times.
    private func moveToToday(_ items: [Item]) {
        withAnimation(Theme.Motion.standard) {
            for item in items { repository.setDue(item.block, today) }
        }
        if items.contains(where: { $0.block.reminderTime != nil }) { ReminderScheduler.shared.refreshSoon() }
        moved += 1
    }

    /// Takes the date off a task (and with it its time and repeat), so it leaves Today.
    private func removeDate(_ item: Item) {
        let hadReminder = item.block.reminderTime != nil
        withAnimation(Theme.Motion.standard) { repository.setDue(item.block, nil) }
        if hadReminder { ReminderScheduler.shared.refreshSoon() }
        moved += 1
    }
}
