import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The Calendar tab's month view (`CalendarView` switches between it and the day-by-day list):
// the month as a quiet grid of numbers on the white page, a drop of watercolor under each day
// with tasks, and the chosen day's tasks below, as the list draws them.

/// The month: its name and the arrows to move, the weekdays, and the days. Today is the one
/// number in ink on a round of ink; the chosen day sits on a soft round that glides from day to
/// day. Under each day with tasks, up to three drops of paint (brick red while late, gray once
/// done). Swiping the grid sideways turns the month. Under it, the chosen day's tasks.
struct CalendarMonthView: View {
    let todos: [Block]
    let today: DueDay
    let toggle: (Block) -> Void
    let open: (Page) -> Void

    /// The first day of the month shown.
    @State private var month: DueDay
    @State private var selected: DueDay
    /// Which way the month last turned, for the grid's slide.
    @State private var forward = true
    @Namespace private var selection

    init(todos: [Block], today: DueDay, toggle: @escaping (Block) -> Void, open: @escaping (Page) -> Void) {
        self.todos = todos
        self.today = today
        self.toggle = toggle
        self.open = open
        _month = State(initialValue: DueDay(year: today.year, month: today.month, day: 1))
        _selected = State(initialValue: today)
    }

    private var calendar: Calendar { .current }

    /// The dated tasks outside the trash, by day.
    private var byDay: [DueDay: [Block]] {
        var days: [DueDay: [Block]] = [:]
        for block in todos {
            guard let due = block.dueDay, let page = block.page, page.trashedAt == nil else { continue }
            days[due, default: []].append(block)
        }
        return days
    }

    var body: some View {
        let byDay = byDay
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                header
                    .jfArrival(0)
                VStack(spacing: Theme.Space.xs) {
                    weekdays
                    grid(byDay)
                        .id(month)
                        .transition(.asymmetric(
                            insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                            removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)
                        ))
                }
                .clipped()
                .contentShape(.rect)
                .gesture(swipe)
                .jfArrival(1)

                Rectangle()
                    .fill(Theme.line)
                    .frame(height: 0.5)
                    .padding(.horizontal, Theme.Space.xs)

                CalendarDayAgenda(
                    day: selected,
                    today: today,
                    blocks: byDay[selected] ?? [],
                    toggle: toggle,
                    open: open
                )
                .id(selected)
                .transition(AnyTransition.opacity.combined(with: .offset(y: 8)).jfMotion())
            }
            .padding(.horizontal, Theme.Space.l)
            .padding(.top, Theme.Space.s)
            .padding(.bottom, Theme.Space.xxxl)
            .frame(maxWidth: Theme.readingWidth)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(Theme.page)
        .sensoryFeedback(.selection, trigger: selected)
        .sensoryFeedback(.selection, trigger: month)
        .onChange(of: today) { old, new in
            // Past midnight, the month and the choice follow today if they were on it.
            if selected == old { selected = new }
            if month.year == old.year && month.month == old.month { month = DueDay(year: new.year, month: new.month, day: 1) }
        }
    }

    // MARK: Header

    private var isThisMonth: Bool { month.year == today.year && month.month == today.month }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(month.date(), format: .dateTime.month(.wide))
                    .font(.jfHeading2)
                    .foregroundStyle(Theme.ink)
                if month.year != today.year {
                    Text(month.date(), format: .dateTime.year())
                        .font(.jfHeading2)
                        .foregroundStyle(Theme.graphite)
                }
            }
            .contentTransition(.opacity)
            .animation(Theme.Motion.standard, value: month)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Theme.Space.s)
            if !isThisMonth || selected != today {
                Button {
                    go(to: today)
                } label: {
                    Text("Today")
                        .font(.jfSecondary.weight(.medium))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, Theme.Space.m)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Theme.ink.opacity(0.06)))
                }
                .buttonStyle(.pressable)
                .transition(.opacity.combined(with: .scale(scale: 0.85)))
            }
            HStack(spacing: 2) {
                arrow(.chevronLeft, by: -1, label: "Previous Month")
                arrow(.chevronRight, by: 1, label: "Next Month")
            }
        }
        .animation(Theme.Motion.quick, value: isThisMonth && selected == today)
    }

    private func arrow(_ glyph: Glyph, by months: Int, label: LocalizedStringKey) -> some View {
        Button { turn(by: months) } label: {
            GlyphIcon(glyph, size: 18, weight: GlyphStroke.control)
                .foregroundStyle(Theme.ink2)
                .frame(width: 36, height: 36)
                .contentShape(.circle)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(label))
    }

    // MARK: Grid

    /// The weekdays' first letters, starting on the person's first day of the week.
    private var weekdays: some View {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        let ordered = Array(symbols[first...] + symbols[..<first])
        return HStack(spacing: 0) {
            ForEach(Array(ordered.enumerated()), id: \.offset) { _, symbol in
                Text(verbatim: symbol)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.graphite.opacity(0.8))
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    /// The month's days in weeks, with blanks before the first so it falls on its weekday.
    private var cells: [DueDay?] {
        let start = month.date()
        let weekday = calendar.component(.weekday, from: start)
        let lead = (weekday - calendar.firstWeekday + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: start)?.count ?? 30
        let days = (0..<count).map { Optional(month.adding(days: $0)) }
        let all = Array(repeating: DueDay?.none, count: lead) + days
        // Whole weeks, so the grid keeps its height within the month.
        return all + Array(repeating: nil, count: (7 - all.count % 7) % 7)
    }

    private func grid(_ byDay: [DueDay: [Block]]) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
        return LazyVGrid(columns: columns, spacing: 2) {
            ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                if let day {
                    Button {
                        withAnimation(Theme.Motion.lively) { selected = day }
                    } label: {
                        CalendarDayCell(
                            day: day,
                            today: today,
                            isSelected: day == selected,
                            blocks: byDay[day] ?? [],
                            selection: selection
                        )
                    }
                    .buttonStyle(.pressable)
                } else {
                    Color.clear.frame(height: CalendarDayCell.height)
                }
            }
        }
    }

    // MARK: Moving

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                let dx = value.translation.width
                guard abs(dx) > 50, abs(dx) > abs(value.translation.height) * 1.5 else { return }
                turn(by: dx < 0 ? 1 : -1)
            }
    }

    /// Turns the month, keeping the chosen day's number where the new month has it.
    private func turn(by months: Int) {
        guard let next = calendar.date(byAdding: .month, value: months, to: month.date()) else { return }
        let first = DueDay(next)
        let length = calendar.range(of: .day, in: .month, for: next)?.count ?? 28
        forward = months > 0
        withAnimation(Theme.Motion.standard) {
            month = DueDay(year: first.year, month: first.month, day: 1)
            selected = first.year == today.year && first.month == today.month
                ? today
                : DueDay(year: first.year, month: first.month, day: min(selected.day, length))
        }
    }

    private func go(to day: DueDay) {
        let target = DueDay(year: day.year, month: day.month, day: 1)
        forward = target > month
        withAnimation(Theme.Motion.standard) {
            month = target
            selected = day
        }
    }
}

// MARK: - A day

/// One day of the grid: its number, today in paper on a round of ink, the chosen day on a soft
/// round, and under it a drop of paint for each task (three at most).
struct CalendarDayCell: View {
    let day: DueDay
    let today: DueDay
    let isSelected: Bool
    let blocks: [Block]
    let selection: Namespace.ID

    static let height: CGFloat = 50
    private static let round: CGFloat = 36

    private var isToday: Bool { day == today }

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                if isSelected && !isToday {
                    Circle()
                        .fill(Theme.ink.opacity(0.07))
                        .matchedGeometryEffect(id: "selected", in: selection)
                }
                if isToday {
                    Circle()
                        .fill(Theme.ink)
                        .scaleEffect(isSelected ? 1 : 0.86)
                }
                Text(verbatim: "\(day.day)")
                    .font(.system(size: 17, weight: isToday || isSelected ? .semibold : .regular, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(numberColor)
            }
            .frame(width: Self.round, height: Self.round)
            drops
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(day.date(), format: .dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityValue(blocks.isEmpty ? Text(verbatim: "") : Text("\(blocks.count) tasks"))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var numberColor: Color {
        if isToday { return Theme.page }
        return day < today ? Theme.graphite : Theme.ink
    }

    /// One drop per task: open ones in the app's watercolors (brick red when late), done ones
    /// in a quiet gray, open first.
    private var drops: some View {
        let open = blocks.filter { !$0.isChecked }
        let shown = Array((open + blocks.filter(\.isChecked)).prefix(3))
        return HStack(spacing: 3) {
            ForEach(Array(shown.enumerated()), id: \.offset) { index, block in
                Circle()
                    .fill(color(block, index))
                    .frame(width: 5, height: 5)
            }
        }
        .frame(height: 5)
        .animation(Theme.Motion.standard, value: shown.map(\.isChecked))
    }

    private func color(_ block: Block, _ index: Int) -> Color {
        if block.isChecked { return Theme.graphite.opacity(0.3) }
        if day < today { return Theme.overdue }
        let paints = AssistantRing.paintColors
        return paints[index % paints.count]
    }
}

// MARK: - The chosen day

/// The chosen day's tasks under its name, as the list draws them: tapping one opens its page,
/// its box checks it off. Today's heading carries the day's progress.
struct CalendarDayAgenda: View {
    let day: DueDay
    let today: DueDay
    let blocks: [Block]
    let toggle: (Block) -> Void
    let open: (Page) -> Void

    private var sorted: [Block] {
        blocks.sorted { a, b in
            if a.isChecked != b.isChecked { return !a.isChecked }
            return ((a.page?.displayTitle ?? ""), a.sortKey) < ((b.page?.displayTitle ?? ""), b.sortKey)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            heading
            if blocks.isEmpty {
                HStack(spacing: Theme.Space.s) {
                    GlyphIcon(.calendar, size: 16, weight: GlyphStroke.control)
                    Text(day < today ? LocalizedStringKey("Nothing was due this day") : LocalizedStringKey("Nothing planned"))
                }
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
                .padding(.vertical, Theme.Space.m)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(sorted.enumerated()), id: \.element.uuid) { index, block in
                        if let page = block.page {
                            CalendarTaskRow(block: block, page: page, due: day, today: today, showsDay: false) {
                                toggle(block)
                            }
                            .padding(.vertical, Theme.Space.s)
                            .contentShape(.rect)
                            .onTapGesture { open(page) }
                            .contextMenu {
                                Button { toggle(block) } label: {
                                    if block.isChecked {
                                        Label("Mark as not done", glyph: .undo)
                                    } else {
                                        Label("Mark as done", glyph: .check)
                                    }
                                }
                                Divider()
                                Button { open(page) } label: { Label("Open", glyph: .fileText) }
                            } preview: {
                                TaskPeek(block: block, page: page, due: day, today: today)
                            }
                            .jfArrival(index, rise: 8)
                        }
                    }
                }
                .animation(Theme.Motion.standard, value: sorted.map(\.isChecked))
            }
        }
    }

    @ViewBuilder
    private var heading: some View {
        let done = blocks.filter(\.isChecked).count
        let title = Text(day.date(), format: .dateTime.weekday(.wide).day().month(.wide))
        if day == today {
            CalendarSectionHeader(title: Text("Today"), count: nil) {
                if !blocks.isEmpty { DayTally(done: done, total: blocks.count) }
            }
        } else {
            CalendarSectionHeader(title, count: blocks.isEmpty ? nil : blocks.count,
                                  tint: day < today && done < blocks.count ? Theme.overdue : Theme.graphite)
        }
    }
}
