import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The widgets about time: today's tasks, the calendar, the person's rhythm and a countdown.

// MARK: - Today

struct TodayWidget: View {
    let space: WidgetSpace
    let data: HomeData
    let actions: HomeActions
    @Environment(\.widgetInk) private var ink

    private var fraction: Double { data.total == 0 ? (data.open == 0 ? 1 : 0) : Double(data.done) / Double(data.total) }

    var body: some View {
        switch space.size {
        case .small:
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    ring(44)
                    Spacer()
                    GlyphIcon(.listTodo, size: 17, weight: 2.2).foregroundStyle(ink.accent)
                }
                Spacer(minLength: 6)
                if let next = data.tasks.first(where: { !$0.block.isChecked }) {
                    Text(CalendarTaskRow.text(of: next.block)).font(.subheadline.weight(.semibold)).lineLimit(2)
                    Text(DueFormat.label(for: next.due, today: data.today)).font(.footnote).foregroundStyle(late(next) ?? ink.soft)
                } else {
                    Text("All done for today").font(.subheadline.weight(.semibold)).lineLimit(2)
                }
            }
            .contentShape(.rect)
            .onTapGesture { actions.calendar() }
        case .medium:
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 0) {
                    WidgetHeading(Text("Today"))
                    Spacer(minLength: 4)
                    ring(62)
                    Spacer(minLength: 4)
                    Text("\(data.done) of \(data.total) done").font(.caption).foregroundStyle(ink.soft).lineLimit(1).minimumScaleFactor(0.8)
                }
                .frame(width: 84, alignment: .leading)
                .contentShape(.rect)
                .onTapGesture { actions.calendar() }
                list(limit: 3)
            }
        case .large:
            VStack(alignment: .leading, spacing: 10) {
                heading
                list(limit: Int((space.inner.height - 34) / 42))
            }
        case .extraLarge:
            HStack(alignment: .top, spacing: 28) {
                VStack(alignment: .leading, spacing: 10) {
                    heading
                    list(limit: Int((space.inner.height - 34) / 42))
                }
                VStack(alignment: .leading, spacing: 10) {
                    WidgetHeading(Text("Coming Up"))
                    if data.ahead.isEmpty {
                        Text("Nothing planned").font(.subheadline).foregroundStyle(ink.soft)
                    }
                    ForEach(data.ahead.prefix(max(1, Int((space.inner.height - 34) / 42)))) { WidgetTaskRow(task: $0, today: data.today, actions: actions) }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private var heading: some View {
        WidgetHeading(Text("Today"), sign: .listTodo, trailing: data.total > 0 ? Text("\(data.done) of \(data.total) done") : nil)
            .contentShape(.rect)
            .onTapGesture { actions.calendar() }
    }

    private func late(_ task: WidgetTask) -> Color? { task.due < data.today && ink.paint == nil ? Theme.overdue : nil }

    /// What's left, inside what's done of the day.
    private func ring(_ size: CGFloat) -> some View {
        ZStack {
            Circle().stroke(ink.faint, lineWidth: size * 0.115)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(ink.accent, style: StrokeStyle(lineWidth: size * 0.115, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if data.open == 0 {
                GlyphIcon(.check, size: size * 0.5, weight: 2.6).foregroundStyle(ink.accent)
            } else {
                Text(data.open, format: .number)
                    .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
                    .contentTransition(.numericText(value: Double(data.open)))
            }
        }
        .padding(size * 0.06)
        .frame(width: size, height: size)
        .animation(Theme.Motion.gentle, value: data.done)
        .accessibilityElement()
        .accessibilityLabel(Text("\(data.open) tasks"))
    }

    private func list(limit: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if data.tasks.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("All done for today").font(.subheadline.weight(.semibold))
                    if let next = data.ahead.first {
                        Text("Next: \(CalendarTaskRow.text(of: next.block)), \(DueFormat.label(for: next.due, today: data.today))")
                            .font(.footnote).foregroundStyle(ink.soft).lineLimit(3)
                    }
                }
            }
            ForEach(Array(data.tasks.prefix(limit).enumerated()), id: \.element.id) { index, task in
                if index > 0 { Spacer(minLength: 2).frame(maxHeight: 10) }
                WidgetTaskRow(task: task, today: data.today, actions: actions)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            if data.tasks.count <= limit { Spacer(minLength: 0) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(Theme.Motion.standard, value: data.tasks.map(\.id))
    }
}

/// A task small enough for a widget: ticked on the left, opened by its words.
struct WidgetTaskRow: View {
    let task: WidgetTask
    let today: DueDay
    let actions: HomeActions
    @Environment(\.widgetInk) private var ink

    var body: some View {
        let isDone = task.block.isChecked
        HStack(alignment: .center, spacing: 9) {
            Button { actions.toggle(task.block) } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(isDone ? ink.accent : ink.soft, lineWidth: 1.7)
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(ink.accent)
                        .scaleEffect(isDone ? 1 : 0.3)
                        .opacity(isDone ? 1 : 0)
                    GlyphIcon(.check, size: 13, weight: 3.4)
                        .foregroundStyle(ink.paint?.paint ?? PageFormat.cream)
                        .opacity(isDone ? 1 : 0)
                }
                .frame(width: 20, height: 20)
                .contentShape(.rect.inset(by: -10))
            }
            .buttonStyle(.pressable)
            .jfFeedback(.jfDone, trigger: isDone)
            .accessibilityLabel(isDone ? Text("Mark as not done") : Text("Mark as done"))
            VStack(alignment: .leading, spacing: 0) {
                Text(CalendarTaskRow.text(of: task.block))
                    .font(.subheadline.weight(.medium))
                    .strikethrough(isDone)
                    .foregroundStyle(isDone ? ink.soft : ink.ink)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    if task.due != today {
                        Text(DueFormat.label(for: task.due, today: today))
                            .foregroundStyle(task.due < today && ink.paint == nil ? Theme.overdue : ink.soft)
                        Text(verbatim: "·")
                    } else if let time = task.block.reminderTime {
                        Text(verbatim: ReminderFormat.label(for: time))
                        Text(verbatim: "·")
                    }
                    Text(task.page.displayTitle)
                }
                .font(.caption)
                .foregroundStyle(ink.soft)
                .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .animation(Theme.Motion.quick, value: isDone)
        .contentShape(.rect)
        .onTapGesture { actions.open(task.page, nil) }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Calendar

struct CalendarWidget: View {
    let space: WidgetSpace
    let data: HomeData
    let actions: HomeActions
    @Environment(\.widgetInk) private var ink

    var body: some View {
        Group {
            switch space.size {
            case .small:
                VStack(alignment: .leading, spacing: 0) {
                    day(big: 58)
                    Spacer(minLength: 4)
                    next
                }
            case .medium:
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 0) {
                        day(big: 52)
                        Spacer(minLength: 4)
                        next
                    }
                    .frame(width: space.inner.width * 0.36, alignment: .leading)
                    MonthGrid(today: data.today, perDay: data.perDay, isCompact: true)
                }
            case .large:
                VStack(alignment: .leading, spacing: 12) {
                    WidgetHeading(month, sign: .calendar)
                    MonthGrid(today: data.today, perDay: data.perDay, isCompact: false)
                    upcoming(2)
                }
            case .extraLarge:
                HStack(alignment: .top, spacing: 28) {
                    VStack(alignment: .leading, spacing: 12) {
                        WidgetHeading(month, sign: .calendar)
                        MonthGrid(today: data.today, perDay: data.perDay, isCompact: false)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        WidgetHeading(Text("Coming Up"))
                        upcoming(Int((space.inner.height - 34) / 46))
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .contentShape(.rect)
        .onTapGesture { actions.calendar() }
    }

    private var month: Text { Text(verbatim: data.today.date().formatted(.dateTime.month(.wide)).localizedCapitalized) }

    private func day(big: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: -4) {
            Text(verbatim: data.today.date().formatted(.dateTime.weekday(.wide)).localizedCapitalized)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(ink.accent)
                .lineLimit(1)
            Text(verbatim: "\(data.today.day)")
                .font(.system(size: big, weight: .medium, design: .rounded))
                .monospacedDigit()
        }
    }

    private var coming: [WidgetTask] { data.tasks.filter { !$0.block.isChecked && $0.due == data.today } + data.ahead }

    @ViewBuilder
    private var next: some View {
        if let task = coming.first {
            HStack(spacing: 7) {
                Capsule().fill(ink.accent).frame(width: 3)
                VStack(alignment: .leading, spacing: 0) {
                    Text(CalendarTaskRow.text(of: task.block)).font(.caption.weight(.semibold)).lineLimit(2)
                    Text(DueFormat.label(for: task.due, today: data.today)).font(.caption2).foregroundStyle(ink.soft)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            Text("Nothing planned").font(.caption).foregroundStyle(ink.soft)
        }
    }

    private func upcoming(_ limit: Int) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            if coming.isEmpty { Text("Nothing planned").font(.subheadline).foregroundStyle(ink.soft) }
            ForEach(coming.prefix(limit)) { task in
                HStack(spacing: 9) {
                    Capsule().fill(ink.paint == nil ? task.page.gouache.paint : ink.accent).frame(width: 3.5, height: 30)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(CalendarTaskRow.text(of: task.block)).font(.subheadline.weight(.medium)).lineLimit(1)
                        Text(DueFormat.label(for: task.due, today: data.today)).font(.caption).foregroundStyle(ink.soft)
                    }
                }
            }
        }
    }
}

/// The month in small: today on a drop of paint, a dot under the days with something to do.
private struct MonthGrid: View {
    let today: DueDay
    let perDay: [DueDay: Int]
    let isCompact: Bool
    @Environment(\.widgetInk) private var ink

    private var weeks: [[DueDay?]] {
        let calendar = Calendar.current
        let first = DueDay(year: today.year, month: today.month, day: 1)
        let date = first.date()
        let count = calendar.range(of: .day, in: .month, for: date)?.count ?? 30
        let lead = (calendar.component(.weekday, from: date) - calendar.firstWeekday + 7) % 7
        var days: [DueDay?] = Array(repeating: nil, count: lead) + (1...count).map { DueDay(year: today.year, month: today.month, day: $0) }
        while !days.count.isMultiple(of: 7) { days.append(nil) }
        return stride(from: 0, to: days.count, by: 7).map { Array(days[$0..<$0 + 7]) }
    }

    private var letters: [String] {
        let calendar = Calendar.current
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        return (0..<7).map { symbols[($0 + calendar.firstWeekday - 1) % 7].uppercased() }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(letters.indices, id: \.self) { index in
                    Text(verbatim: letters[index])
                        .font(.system(size: isCompact ? 9 : 11, weight: .semibold))
                        .foregroundStyle(ink.soft)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.bottom, 2)
            ForEach(weeks.indices, id: \.self) { index in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { place in cell(weeks[index][place]) }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func cell(_ day: DueDay?) -> some View {
        if let day {
            let isToday = day == today
            let size: CGFloat = isCompact ? 18 : 28
            Text(verbatim: "\(day.day)")
                .font(.system(size: isCompact ? 11 : 14, weight: isToday ? .bold : .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isToday ? (ink.paint?.under ?? PageFormat.cream) : day < today ? ink.soft : ink.ink)
                .frame(width: size, height: size)
                .background { if isToday { InkBlob(variant: 2).fill(ink.accent).scaleEffect(1.12) } }
                .overlay(alignment: .bottom) {
                    if !isToday, perDay[day] != nil {
                        Circle().fill(day < today && ink.paint == nil ? Theme.overdue : ink.accent)
                            .frame(width: isCompact ? 3 : 4.5, height: isCompact ? 3 : 4.5)
                            .offset(y: isCompact ? 1 : 1.5)
                    }
                }
                .frame(maxWidth: .infinity)
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
        }
    }
}

// MARK: - Rhythm

struct ProgressWidget: View {
    let space: WidgetSpace
    let data: HomeData
    @Environment(\.widgetInk) private var ink

    private var activity: AccountActivity { data.activity }

    var body: some View {
        switch space.size {
        case .small:
            VStack(alignment: .leading, spacing: 0) {
                WidgetHeading(Text("Your Rhythm"))
                Spacer(minLength: 2)
                number(activity.streak, size: 50)
                inARow.font(.footnote).foregroundStyle(ink.soft)
                Spacer(minLength: 6)
                week
            }
        case .medium:
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 0) {
                    WidgetHeading(Text("Your Rhythm"))
                    Spacer(minLength: 2)
                    number(activity.streak, size: 46)
                    inARow.font(.footnote).foregroundStyle(ink.soft)
                    Spacer(minLength: 2)
                }
                .frame(width: 92, alignment: .leading)
                map
            }
        default:
            VStack(alignment: .leading, spacing: 14) {
                WidgetHeading(Text("Your Rhythm"), sign: .sun)
                map
                Spacer(minLength: 0)
                HStack(alignment: .bottom) {
                    figure(activity.streak, inARow)
                    figure(activity.pages, Text("pages"))
                    figure(activity.doneThisMonth, Text("tasks this month"))
                }
            }
        }
    }

    private var inARow: Text { activity.streak == 1 ? Text("day in a row") : Text("days in a row") }

    private var map: some View { ActivityMap(activity: activity, color: ink.accent, blank: ink.faint) }

    private func number(_ value: Int, size: CGFloat) -> some View {
        Text(value, format: .number)
            .font(.system(size: size, weight: .semibold, design: .rounded))
            .contentTransition(.numericText(value: Double(value)))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    private func figure(_ value: Int, _ label: Text) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            number(value, size: 44)
            label.font(.caption).foregroundStyle(ink.soft).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The last seven days, a drop each.
    private var week: some View {
        let from = max(0, activity.todayIndex - 6)
        let days = activity.days.isEmpty ? [] : Array(activity.days[from...min(activity.todayIndex, activity.days.count - 1)])
        return HStack(spacing: 5) {
            ForEach(days.indices, id: \.self) { index in
                InkBlob(variant: index)
                    .fill(days[index] > 0 ? ink.accent : ink.faint)
                    .scaleEffect(days[index] > 0 ? 1 : 0.6)
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: 15)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Countdown

struct CountdownWidget: View {
    let widget: HomeWidget
    let space: WidgetSpace
    let data: HomeData
    let actions: HomeActions
    @Environment(\.widgetInk) private var ink

    var body: some View {
        if let day = widget.day {
            let left = data.today.days(to: day)
            VStack(alignment: .leading, spacing: 0) {
                WidgetHeading(Text(verbatim: widget.title ?? String(localized: "Countdown")), sign: space.size == .small ? nil : .flag)
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(abs(left), format: .number)
                        .font(.system(size: 62, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    if space.size != .small { label(left).font(.title3.weight(.medium)) }
                }
                if space.size == .small { label(left).font(.subheadline.weight(.medium)) }
                Text(day.date(), format: .dateTime.day().month(.wide)).font(.footnote).foregroundStyle(ink.soft)
            }
            .contentShape(.rect)
            .onTapGesture { actions.configure(widget) }
        } else {
            WidgetNote(sign: .flag, text: Text("Choose a day to count down to"), size: space.size)
                .contentShape(.rect)
                .onTapGesture { actions.configure(widget) }
        }
    }

    private func label(_ left: Int) -> Text {
        left == 0 ? Text("It's today") : left > 0 ? (left == 1 ? Text("day left") : Text("days left")) : (left == -1 ? Text("day ago") : Text("days ago"))
    }
}
