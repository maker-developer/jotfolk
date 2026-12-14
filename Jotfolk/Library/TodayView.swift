import SwiftUI
import SwiftData
import Combine
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Every dated to-do from every page: overdue, today, tomorrow, the next days and later.
///
/// Tasks done today stay in the list, crossed out, so the day's progress shows. Tapping a
/// task opens its page; swiping postpones it by a day.
struct TodayView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    @Query private var todos: [Block]
    @State private var today = DueDay.today()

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
        let due = items.filter { $0.due <= today }
        List {
            if !due.isEmpty {
                DayRing(done: due.filter(\.block.isChecked).count, total: due.count)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .jfArrival(0)
            }
            ForEach(sections) { group in
                Section {
                    ForEach(group.items) { item in
                        TaskRow(item: item, section: group.section, today: today, toggle: toggle, open: open)
                            .jfArrival(order[item.id] ?? 0)
                            .listRowBackground(Color.clear)
                            .swipeActions(edge: .trailing) {
                                if !item.block.isChecked {
                                    Button { postpone(item) } label: { Label("Postpone", glyph: .arrowRight) }
                                        .tint(Theme.accent)
                                }
                            }
                    }
                } header: {
                    SectionLabel(title(of: group.section))
                }
            }
        }
        .pullToSync()
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.page)
        .overlay {
            if sections.isEmpty {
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
        .onAppear { today = .today() }
        .onChange(of: scenePhase) {
            if scenePhase == .active { today = .today() }
        }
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
                    PageIconView(item.page.icon, size: 13)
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
                        GlyphIcon(.bellClassic, size: Theme.Icon.s)
                        Text(verbatim: ReminderFormat.label(for: time))
                            .lineLimit(1)
                    }
                    if let rule = item.block.repeatRule {
                        GlyphIcon(.sync, size: Theme.Icon.s)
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

/// How much of today is done: a ring that fills with the accent as tasks are checked off, and
/// draws a check in its middle when the day is complete.
private struct DayRing: View {
    let done: Int
    let total: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var progress: Double { total == 0 ? 0 : Double(done) / Double(total) }
    private var isComplete: Bool { total > 0 && done == total }

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            ZStack {
                Circle()
                    .stroke(Theme.well, lineWidth: 3.5)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if isComplete {
                    InkGlyph(.check, size: 16, weight: 2.4, delay: 0.25)
                        .foregroundStyle(Theme.accent)
                        .transition(.opacity)
                }
            }
            .frame(width: Theme.Control.regular, height: Theme.Control.regular)
            .scaleEffect(isComplete && !reduceMotion ? 1.06 : 1)
            VStack(alignment: .leading, spacing: 1) {
                Group {
                    if isComplete {
                        Text("Day complete")
                    } else {
                        Text("\(total - done) left")
                    }
                }
                .font(.jfBody.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .contentTransition(.numericText(value: Double(total - done)))
                Text("\(done) of \(total) done")
                    .font(.jfLabel)
                    .monospacedDigit()
                    .foregroundStyle(Theme.graphite)
                    .contentTransition(.numericText(value: Double(done)))
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, Theme.Space.xs)
        .animation(reduceMotion ? .default : Theme.Motion.lively, value: done)
        .animation(Theme.Motion.pop, value: isComplete)
        .accessibilityElement(children: .combine)
    }
}
