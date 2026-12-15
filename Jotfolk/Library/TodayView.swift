import SwiftUI
import SwiftData
import Combine
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Every dated to-do from every page: overdue, today, tomorrow, the next days and later.
/// Above them, the dated rows of databases given to the person ("Assigned to You").
///
/// Tasks done today stay in the list, crossed out, so the day's progress shows. Tapping a
/// task opens its page; swiping postpones it by a day.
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

    struct DaySection: Identifiable {
        let section: DueSection
        let items: [Item]
        var id: DueSection { section }
    }

    private var sections: [DaySection] {
        let grouped = Dictionary(grouping: items) { DueSection(due: $0.due, today: today) }
        return DueSection.allCases.compactMap { section in
            guard let items = grouped[section], !items.isEmpty else { return nil }
            return DaySection(section: section, items: items)
        }
    }

    var body: some View {
        let sections = sections
        let order = Dictionary(sections.flatMap(\.items).enumerated().map { ($1.id, $0) }) { first, _ in first }
        List {
            if !assigned.isEmpty {
                Section {
                    ForEach(assigned) { item in
                        AssignedRowView(item: item, today: today)
                            .listRowBackground(Theme.paper)
                            .listRowInsets(EdgeInsets(top: Theme.Space.s, leading: Theme.Space.s, bottom: Theme.Space.s, trailing: Theme.Space.l))
                            .alignmentGuide(.listRowSeparatorLeading) { _ in Theme.Control.compact + Theme.Space.l }
                            .onTapGesture { appModel.open(item.row) }
                    }
                } header: {
                    HStack(spacing: Theme.Space.xs) {
                        Text("Assigned to You")
                        Text(verbatim: "\(assigned.count)")
                            .monospacedDigit()
                            .opacity(0.6)
                    }
                    .jfText(.sectionLabel)
                    .foregroundStyle(Theme.graphite)
                }
            }
            ForEach(sections) { group in
                Section {
                    ForEach(group.items) { item in
                        TaskRow(item: item, section: group.section, today: today, toggle: toggle, open: open)
                            .jfArrival(order[item.id] ?? 0)
                            .listRowBackground(Theme.paper)
                            .listRowInsets(EdgeInsets(top: Theme.Space.s, leading: Theme.Space.s, bottom: Theme.Space.s, trailing: Theme.Space.l))
                            .alignmentGuide(.listRowSeparatorLeading) { _ in Theme.Control.compact + Theme.Space.l }
                            .swipeActions(edge: .trailing) {
                                if !item.block.isChecked {
                                    Button { postpone(item) } label: { Label("Postpone", glyph: .arrowRight) }
                                        .tint(Theme.accent)
                                }
                            }
                    }
                } header: {
                    // Overdue is the one section that needs a look, so only its title is tinted.
                    HStack(spacing: Theme.Space.xs) {
                        Text(title(of: group.section))
                        Text(verbatim: "\(group.items.count)")
                            .monospacedDigit()
                            .opacity(0.6)
                    }
                    .jfText(.sectionLabel)
                    .foregroundStyle(group.section == .overdue ? Theme.overdue : Theme.graphite)
                }
            }
        }
        .pullToSync()
        // Each day is one card, like a paper list: calmer than lines from edge to edge.
        .jfCardList()
        .overlay {
            if sections.isEmpty && assigned.isEmpty {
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
        .animation(Theme.Motion.quick, value: items.map(\.id))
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

    private func title(of section: DueSection) -> LocalizedStringKey {
        switch section {
        case .overdue: "Overdue"
        case .today: "Today"
        case .tomorrow: "Tomorrow"
        case .nextDays: "Next 7 Days"
        case .later: "Later"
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

/// One task: its checkbox, its text, and the page it lives in (with its day when that is
/// not already the section's, its reminder time and a repeat mark).
private struct TaskRow: View {
    let item: TodayView.Item
    let section: DueSection
    let today: DueDay
    let toggle: (TodayView.Item) -> Void
    let open: (TodayView.Item) -> Void

    private var isDone: Bool { item.block.isChecked }

    private var showsDay: Bool {
        section == .overdue || section == .nextDays || section == .later
    }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.s) {
            Button {
                toggle(item)
            } label: {
                Checkbox(isChecked: isDone)
                    .frame(width: Theme.Control.compact, height: Theme.Control.compact)
                    .contentShape(.rect)
            }
            .buttonStyle(.pressable)

            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(taskText)
                    .font(.jfBody)
                    .foregroundStyle(isDone ? Theme.graphite : Theme.ink)
                    .animatedStrikethrough(isDone)
                    .lineLimit(3)
                HStack(spacing: Theme.Space.xs) {
                    PageIconView(item.page.icon, size: Theme.Icon.xs)
                    Text(item.page.displayTitle)
                        .lineLimit(1)
                    if showsDay {
                        Text(verbatim: "·")
                        Text(DueFormat.label(for: item.due, today: today))
                            .foregroundStyle(section == .overdue && !isDone ? Theme.overdue : Theme.graphite)
                            .lineLimit(1)
                    }
                    if let time = item.block.reminderTime {
                        Text(verbatim: "·")
                        GlyphIcon(ReminderFormat.glyph(for: item.block), size: Theme.Icon.xs)
                        Text(verbatim: ReminderFormat.label(for: time))
                            .lineLimit(1)
                    }
                    if let rule = item.block.repeatRule {
                        GlyphIcon(.sync, size: Theme.Icon.xs)
                            .accessibilityLabel(Text(verbatim: RepeatFormat.label(for: rule)))
                    }
                }
                .font(.jfLabel)
                .foregroundStyle(Theme.graphite)
            }
            .padding(.top, 5)

            Spacer(minLength: 0)
        }
        .contentShape(.rect)
        .onTapGesture { open(item) }
    }

    private var taskText: String {
        let text = item.block.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? String(localized: "Untitled task") : text
    }
}

/// A database row given to the person: its title, and its database and day below.
private struct AssignedRowView: View {
    let item: AssignedRow
    let today: DueDay

    private var due: DueDay { DueDay(item.date) }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.s) {
            GlyphIcon(.user, size: Theme.Icon.m)
                .foregroundStyle(Theme.accent)
                .frame(width: Theme.Control.compact, height: Theme.Control.compact)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(item.row.displayTitle)
                    .font(.jfBody)
                    .foregroundStyle(item.row.title.isEmpty ? Theme.graphite : Theme.ink)
                    .lineLimit(2)
                HStack(spacing: Theme.Space.xs) {
                    PageIconView(item.database.icon, size: Theme.Icon.xs)
                    Text(item.database.displayTitle)
                        .lineLimit(1)
                    Text(verbatim: "·")
                    Text(DueFormat.label(for: due, today: today))
                        .foregroundStyle(due < today ? Theme.overdue : Theme.graphite)
                        .lineLimit(1)
                }
                .font(.jfLabel)
                .foregroundStyle(Theme.graphite)
            }
            .padding(.top, 5)
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }
}
