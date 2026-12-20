import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The Calendar tab's month view (`CalendarView` switches between it and the day-by-day list):
// the month as a grid of fine lines inside one rounded frame, like a wall calendar, a soft
// pill for each task in the color of the project it lives in, and the chosen day's tasks
// below (iPhone) or beside the grid (iPad and Mac).

/// The month: its name and the arrows to move, the weekdays, and the days. Today's number sits
/// on a round of the accent with a drop of watercolor blooming behind it; the chosen day is
/// washed in the accent's lightest tint, the wash gliding from day to day. Each task is a pill
/// tinted with its project's color: on iPhone a short pill with only its dot, on iPad and Mac
/// with its words. Late tasks in brick red, done ones crossed out with a hollow dot. Pills
/// come in one after another when a month appears. Swiping the grid sideways turns the month.
struct CalendarMonthView: View {
    let todos: [Block]
    let today: DueDay
    let toggle: (Block) -> Void
    let open: (Page) -> Void

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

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
    /// iPad and Mac: the tasks written in the pills, and the chosen day beside the grid.
    private var isWide: Bool {
        #if os(iOS)
        sizeClass == .regular
        #else
        true
        #endif
    }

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
            Group {
                if isWide {
                    VStack(alignment: .leading, spacing: Theme.Space.m) {
                        header
                            .jfArrival(0)
                        HStack(alignment: .top, spacing: Theme.Space.l) {
                            monthGrid(byDay)
                                .jfArrival(1)
                            agenda(byDay)
                                .frame(width: 300)
                                .padding(.top, Theme.Space.l)
                        }
                    }
                    .padding(.horizontal, Theme.Space.l)
                    .frame(maxWidth: 1400)
                } else {
                    VStack(alignment: .leading, spacing: Theme.Space.l) {
                        header
                            .jfArrival(0)
                        monthGrid(byDay)
                            .jfArrival(1)
                        agenda(byDay)
                    }
                    .padding(.horizontal, Theme.Space.s)
                    .frame(maxWidth: Theme.readingWidth)
                }
            }
            .padding(.top, Theme.Space.s)
            .padding(.bottom, Theme.Space.xxxl)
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

    private func monthGrid(_ byDay: [DueDay: [Block]]) -> some View {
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
    }

    private func agenda(_ byDay: [DueDay: [Block]]) -> some View {
        CalendarDayAgenda(
            day: selected,
            today: today,
            blocks: byDay[selected] ?? [],
            toggle: toggle,
            open: open
        )
        .padding(.horizontal, isWide ? 0 : Theme.Space.xxs)
        .id(selected)
        .transition(AnyTransition.opacity.combined(with: .offset(y: 8)).jfMotion())
    }

    // MARK: Header

    private var isThisMonth: Bool { month.year == today.year && month.month == today.month }

    private var header: some View {
        HStack(alignment: .center, spacing: Theme.Space.s) {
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

    /// The weekdays, starting on the person's first day of the week: one letter on iPhone, the
    /// short name on iPad and Mac, each over the left edge of its column like the numbers.
    private var weekdays: some View {
        let symbols = isWide ? calendar.shortStandaloneWeekdaySymbols : calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        let ordered = Array(symbols[first...] + symbols[..<first])
        return HStack(spacing: 0) {
            ForEach(Array(ordered.enumerated()), id: \.offset) { _, symbol in
                Text(verbatim: isWide ? symbol.lowercased() : symbol)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.graphite.opacity(0.8))
                    .padding(.leading, isWide ? 8 : 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityHidden(true)
    }

    /// The month's days in whole weeks, with the neighbouring months' days filling the first
    /// and last weeks, as a wall calendar prints them.
    private var cells: [DueDay] {
        let start = month.date()
        let weekday = calendar.component(.weekday, from: start)
        let lead = (weekday - calendar.firstWeekday + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: start)?.count ?? 30
        let total = Int((Double(lead + count) / 7).rounded(.up)) * 7
        return (0..<total).map { month.adding(days: $0 - lead) }
    }

    /// The days in rows of seven, divided by fine lines, inside one rounded frame.
    private func grid(_ byDay: [DueDay: [Block]]) -> some View {
        let cells = cells
        let weeks = cells.count / 7
        let shape = RoundedRectangle(cornerRadius: CalendarDayCell.frameRadius, style: .continuous)
        return VStack(spacing: 0) {
            ForEach(0..<weeks, id: \.self) { week in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { column in
                        dayButton(cells[week * 7 + column], order: week * 7 + column, byDay: byDay)
                            .overlay(alignment: .trailing) {
                                if column < 6 { Rectangle().fill(Theme.line).frame(width: 0.5) }
                            }
                            .overlay(alignment: .bottom) {
                                if week < weeks - 1 { Rectangle().fill(Theme.line).frame(height: 0.5) }
                            }
                    }
                }
            }
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(Theme.line, lineWidth: 1) }
    }

    private func dayButton(_ day: DueDay, order: Int, byDay: [DueDay: [Block]]) -> some View {
        let inMonth = day.month == month.month && day.year == month.year
        return Button {
            if inMonth {
                withAnimation(Theme.Motion.lively) { selected = day }
            } else {
                go(to: day)
            }
        } label: {
            CalendarDayCell(
                day: day,
                today: today,
                isSelected: day == selected,
                isInMonth: inMonth,
                isWeekend: calendar.isDateInWeekend(day.date()),
                isWide: isWide,
                blocks: byDay[day] ?? [],
                order: order,
                selection: selection
            )
        }
        .buttonStyle(.pressable)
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

/// One day of the grid: its number at the top left and, under it, its first tasks as soft
/// pills tinted with their project's color. On iPhone a pill is a short bar with its dot; on
/// iPad and Mac it carries the task's words, with the reminder time first. "+2" for the rest.
/// Today's number sits on a round of the accent over a drop of watercolor; the chosen day is
/// washed in the accent's lightest tint, gliding from day to day. Weekends a shade warmer,
/// days of the months around on paper and faint.
struct CalendarDayCell: View {
    let day: DueDay
    let today: DueDay
    let isSelected: Bool
    let isInMonth: Bool
    let isWeekend: Bool
    let isWide: Bool
    let blocks: [Block]
    /// The cell's place in the month, for the pills' cascade.
    let order: Int
    let selection: Namespace.ID

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrived = false

    static let frameRadius: CGFloat = 14

    private var height: CGFloat { isWide ? 112 : 60 }
    private var lines: Int { isWide ? 3 : 2 }
    private var isToday: Bool { day == today }
    private var isPast: Bool { day < today }

    private var shown: [Block] {
        let open = blocks.filter { !$0.isChecked }
        return Array((open + blocks.filter(\.isChecked)).prefix(lines))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isWide ? 4 : 3) {
            number
                .padding(.bottom, isWide ? 2 : 1)
            ForEach(Array(shown.enumerated()), id: \.element.uuid) { index, block in
                pill(block)
                    .opacity(arrived ? 1 : 0)
                    .offset(y: arrived ? 0 : 4)
                    .animation(
                        reduceMotion ? nil : Animation.easeOut(duration: 0.4).delay(0.06 + Double(order) * 0.012 + Double(index) * 0.04),
                        value: arrived
                    )
            }
            if blocks.count > lines {
                Text(verbatim: "+\(blocks.count - lines)")
                    .font(.system(size: isWide ? 11 : 9, weight: .semibold))
                    .foregroundStyle(Theme.graphite)
                    .padding(.leading, isWide ? 4 : 2)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, isWide ? 6 : 4)
        .padding(.vertical, isWide ? 7 : 5)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: height)
        .background(fill)
        .background {
            if isSelected && !isToday {
                Theme.accentWash
                    .matchedGeometryEffect(id: "selected", in: selection)
            }
        }
        .contentShape(.rect)
        .onAppear { arrived = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(day.date(), format: .dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityValue(blocks.isEmpty ? Text(verbatim: "") : Text("\(blocks.count) tasks"))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    /// Days of the months around on paper; weekends a shade of it; the rest on the white page.
    private var fill: Color {
        if !isInMonth { return Theme.paper }
        return isWeekend ? Theme.paper.opacity(0.45) : .clear
    }

    private var numberColor: Color {
        if isToday { return .white }
        if !isInMonth { return Theme.graphite.opacity(0.6) }
        return isPast ? Theme.graphite : Theme.ink
    }

    private var number: some View {
        let size: CGFloat = isWide ? 26 : 22
        return Text(verbatim: "\(day.day)")
            .font(.system(size: isWide ? 14 : 13, weight: isToday ? .bold : .medium))
            .monospacedDigit()
            .foregroundStyle(numberColor)
            .frame(minWidth: size, minHeight: size, alignment: isToday ? .center : .leading)
            .padding(.leading, isToday ? 0 : 3)
            .background {
                if isToday {
                    ZStack {
                        TodayBloom(reduceMotion: reduceMotion)
                            .frame(width: size + 16, height: size + 16)
                        Circle().fill(Theme.accent)
                    }
                }
            }
    }

    private func pill(_ block: Block) -> some View {
        let tint = block.calendarTint
        let late = isPast && !block.isChecked
        return HStack(spacing: isWide ? 5 : 0) {
            dot(tint: tint, done: block.isChecked, late: late, size: isWide ? 6 : 4)
            if isWide {
                Text(verbatim: label(of: block))
                    .font(.caption2.weight(late ? .medium : .regular))
                    .foregroundStyle(block.isChecked ? Theme.graphite : (late ? Theme.overdue : Theme.ink2))
                    .strikethrough(block.isChecked, color: Theme.graphite)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, isWide ? 6 : 3)
        .frame(height: isWide ? 20 : 9)
        .background(
            tint.background.opacity(isInMonth ? 1 : 0.6),
            in: RoundedRectangle(cornerRadius: isWide ? 6 : 4.5, style: .continuous)
        )
    }

    /// The pill's dot: the project's paint while open, brick red while late, a hollow ring once done.
    @ViewBuilder
    private func dot(tint: TagColor, done: Bool, late: Bool, size: CGFloat) -> some View {
        if done {
            Circle()
                .strokeBorder(tint.ink.rim.opacity(0.7), lineWidth: 1.2)
                .frame(width: size + 1, height: size + 1)
        } else if late {
            Circle().fill(Theme.overdue).frame(width: size, height: size)
        } else {
            Circle().fill(tint.ink.rim).frame(width: size, height: size)
        }
    }

    private func label(of block: Block) -> String {
        let text = CalendarTaskRow.text(of: block)
        guard let time = block.reminderTime else { return text }
        return ReminderFormat.label(for: time) + " " + text
    }
}

/// A drop of the accent's watercolor behind today's number that blooms once when it appears,
/// soft at the edge like wet paint.
private struct TodayBloom: View {
    let reduceMotion: Bool
    @State private var open = false

    var body: some View {
        Circle()
            .fill(RadialGradient(
                colors: [Theme.accentTint.opacity(0.95), Theme.accentTint.opacity(0.45), Theme.accentTint.opacity(0)],
                center: UnitPoint(x: 0.42, y: 0.4),
                startRadius: 0,
                endRadius: 22
            ))
            .blur(radius: 1.5)
            .scaleEffect(open ? 1 : 0.55)
            .opacity(open ? 1 : 0)
            .onAppear {
                if reduceMotion {
                    open = true
                } else {
                    withAnimation(.easeOut(duration: 1.2)) { open = true }
                }
            }
            .accessibilityHidden(true)
    }
}

extension Block {
    /// The soft color of the project a task lives in: the top page above it, painted as its
    /// badge is on Home, so every task of one project shares a color.
    var calendarTint: TagColor {
        var top = page
        var steps = 0
        while let parent = top?.parent, steps < 32 {
            top = parent
            steps += 1
        }
        return top?.homeTint ?? .mist
    }
}

// MARK: - The chosen day

/// The chosen day's tasks under its name, as the list draws them, each on a soft wash of its
/// project's color: tapping one opens its page, its box checks it off. Today's heading carries
/// the day's progress.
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
                VStack(spacing: 6) {
                    ForEach(Array(sorted.enumerated()), id: \.element.uuid) { index, block in
                        if let page = block.page {
                            CalendarTaskRow(block: block, page: page, due: day, today: today, showsDay: false) {
                                toggle(block)
                            }
                            .padding(.vertical, Theme.Space.s)
                            .padding(.horizontal, Theme.Space.s)
                            // The same soft color as the task's pill in the grid.
                            .background(
                                block.calendarTint.background.opacity(block.isChecked ? 0.35 : 0.6),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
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
