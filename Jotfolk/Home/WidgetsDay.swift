import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The widgets about time: today's tasks, the calendar, the person's rhythm and a countdown.

// MARK: - Today

struct TodayWidget: View {
    let widget: HomeWidget
    let space: WidgetSpace
    let data: HomeData
    let actions: HomeActions
    @Environment(\.widgetInk) private var ink
    @State private var isAdding = false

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
                    HStack(spacing: 2) {
                        WidgetHeading(name)
                        plus(24)
                    }
                    Spacer(minLength: 4)
                    ring(62)
                    Spacer(minLength: 4)
                    Text("\(data.done) of \(data.total) done").font(.caption).foregroundStyle(ink.soft).lineLimit(1).minimumScaleFactor(0.8)
                }
                .frame(width: 84, alignment: .leading)
                .contentShape(.rect)
                .onTapGesture { actions.calendar() }
                list(limit: isAdding ? 2 : 3)
            }
        case .large:
            VStack(alignment: .leading, spacing: 10) {
                heading
                list(limit: Int((space.inner.height - 34) / 42) - (isAdding ? 1 : 0))
            }
        case .extraLarge:
            HStack(alignment: .top, spacing: 28) {
                VStack(alignment: .leading, spacing: 10) {
                    heading
                    list(limit: Int((space.inner.height - 34) / 42) - (isAdding ? 1 : 0))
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
        HStack(spacing: 10) {
            WidgetHeading(name, sign: .listTodo, trailing: data.total > 0 ? Text("\(data.done) of \(data.total) done") : nil)
                .contentShape(.rect)
                .onTapGesture { actions.calendar() }
            plus(28)
        }
    }

    /// Of a project, its name.
    private var name: Text { data.page(widget.target).map { Text($0.displayTitle) } ?? (widget.target.flatMap { Self.title($0) }.map { Text(verbatim: $0) } ?? Text("Today")) }

    private static func title(_ id: UUID) -> String? {
        guard let context = AccountSpaces.shared.current?.container.mainContext else { return nil }
        return PageRepository(context: context).page(with: id)?.displayTitle
    }

    private func plus(_ size: CGFloat) -> some View {
        WidgetButton(glyph: .plus, label: Text("Add a Task"), size: size) { withAnimation(Theme.Motion.quick) { isAdding = true } }
    }

    private func late(_ task: WidgetTask) -> Color? { task.due < data.today && ink.isPaper ? Theme.overdue : nil }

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
            if isAdding {
                WidgetField(prompt: "New task", close: { withAnimation(Theme.Motion.quick) { isAdding = false } }) { actions.addTask($0, widget.target) }
                    .padding(.bottom, 8)
                    .transition(.opacity)
            }
            if data.tasks.isEmpty, !isAdding {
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
                    RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous)
                        .strokeBorder(isDone ? ink.accent : ink.soft, lineWidth: 1.7)
                    RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous)
                        .fill(ink.accent)
                        .scaleEffect(isDone ? 1 : 0.3)
                        .opacity(isDone ? 1 : 0)
                    GlyphIcon(.check, size: 13, weight: 3.4)
                        .foregroundStyle(ink.onAccent)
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
                            .foregroundStyle(task.due < today && ink.isPaper ? Theme.overdue : ink.soft)
                        Text(verbatim: "·")
                    } else if let time = task.block.reminderTime {
                        Text(verbatim: ReminderFormat.label(for: time))
                        Text(verbatim: "·")
                    }
                    Text(task.page.displayTitle)
                    if task.block.priority == .high, !isDone {
                        Image(systemName: "flag.fill").font(.system(size: Theme.Size.micro, weight: .semibold))
                            .foregroundStyle(ink.isPaper ? Theme.overdue : ink.soft)
                            .accessibilityLabel(Text(TaskPriority.high.title))
                    }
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
        .modifier(PutsOff(isOn: !isDone && task.due <= today) { actions.postpone(task.block) })
        .accessibilityElement(children: .contain)
    }
}

/// Slid to the left, a task goes to tomorrow.
struct PutsOff: ViewModifier {
    let isOn: Bool
    let action: () -> Void
    @State private var slide: CGFloat = 0
    @State private var isGone = false
    @Environment(\.widgetInk) private var ink
    @Environment(\.isWidgetStill) private var isStill

    private static let far: CGFloat = 58

    func body(content: Content) -> some View {
        content
            .offset(x: slide)
            .opacity(isGone ? 0 : 1)
            .background(alignment: .trailing) {
                HStack(spacing: 6) {
                    Text("Tomorrow").font(.footnote.weight(.semibold))
                    GlyphIcon(.calendarNext, size: 19, weight: 2)
                }
                .foregroundStyle(slide < -Self.far ? ink.accent : ink.soft)
                .scaleEffect(slide < -Self.far ? 1.06 : 0.94, anchor: .trailing)
                .opacity(isGone ? 0 : min(1, Double(-slide / Self.far)))
                .animation(Theme.Motion.quick, value: slide < -Self.far)
            }
            .gesture(SidePan(isOn: isOn && !isStill) { x, ended in
                if !ended {
                    // It gives less the further it goes.
                    slide = x > 0 ? 0 : x > -Self.far * 1.6 ? x : -Self.far * 1.6 + (x + Self.far * 1.6) * 0.3
                } else if slide < -Self.far {
                    withAnimation(Theme.Motion.standard) { isGone = true; slide = -300 }
                    action()
                } else {
                    withAnimation(Theme.Motion.lively) { slide = 0 }
                }
            })
            .jfFeedback(.jfSelect, trigger: slide < -Self.far)
            .accessibilityAction(named: Text("Move to Tomorrow")) { if isOn { action() } }
            // Taken back, the row is itself again.
            .onChange(of: isOn) { isGone = false; slide = 0 }
            .onAppear { isGone = false; slide = 0 }
    }
}

/// A drag to the side only: up and down stay the page's.
struct SidePan: UIGestureRecognizerRepresentable {
    let isOn: Bool
    let action: (_ x: CGFloat, _ ended: Bool) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: pan.view)
            return speed.x < 0 && abs(speed.x) > abs(speed.y) * 1.4
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        pan.maximumNumberOfTouches = 1
        pan.isEnabled = isOn
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        if pan.isEnabled != isOn { pan.isEnabled = isOn }
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        switch pan.state {
        case .began, .changed: action(pan.translation(in: pan.view).x, false)
        case .ended, .cancelled, .failed: action(pan.translation(in: pan.view).x, true)
        default: break
        }
    }
}

// MARK: - Calendar

struct CalendarWidget: View {
    let space: WidgetSpace
    let data: HomeData
    let actions: HomeActions
    @Environment(\.widgetInk) private var ink
    /// The day looked at, when it isn't today.
    @State private var chosen: DueDay?
    /// Months away from this one.
    @State private var away = 0

    private var looked: DueDay { chosen ?? data.today }

    private var first: DueDay {
        let months = data.today.year * 12 + data.today.month - 1 + away
        return DueDay(year: months / 12, month: months % 12 + 1, day: 1)
    }

    private func grid(compact: Bool) -> some View {
        MonthGrid(first: first, today: data.today, chosen: chosen, perDay: data.perDay, isCompact: compact) { day in
            withAnimation(Theme.Motion.quick) { chosen = day == chosen || day == data.today ? nil : day }
        }
        .jfFeedback(.jfSelect, trigger: chosen)
    }

    private var monthBar: some View {
        HStack(spacing: 4) {
            WidgetHeading(month, sign: .calendar).contentShape(.rect).onTapGesture { actions.calendar() }
            WidgetButton(glyph: .chevronLeft, label: Text("Previous Month"), size: 26) { turn(-1) }
            WidgetButton(glyph: .chevronRight, label: Text("Next Month"), size: 26) { turn(1) }
        }
    }

    private func turn(_ months: Int) {
        withAnimation(Theme.Motion.standard) {
            away += months
            chosen = nil
        }
    }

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
                    grid(compact: true)
                }
            case .large:
                VStack(alignment: .leading, spacing: 12) {
                    monthBar
                    grid(compact: false)
                    upcoming(2)
                }
            case .extraLarge:
                HStack(alignment: .top, spacing: 28) {
                    VStack(alignment: .leading, spacing: 12) {
                        monthBar
                        grid(compact: false)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        WidgetHeading(chosen.map { Text(DueFormat.label(for: $0, today: data.today)) } ?? Text("Coming Up"))
                        upcoming(Int((space.inner.height - 34) / 46))
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .contentShape(.rect)
        .onTapGesture { actions.calendar() }
    }

    private var month: Text { Text(verbatim: (away == 0 ? first.date().formatted(.written.month(.wide)) : first.date().formatted(.written.month(.wide).year())).localizedCapitalized) }

    private func day(big: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: -4) {
            Text(verbatim: looked.date().formatted(.written.weekday(.wide)).localizedCapitalized)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(ink.accent)
                .lineLimit(1)
            Text(verbatim: "\(looked.day)")
                .font(.system(size: big, weight: .medium, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(looked.day)))
        }
    }

    private var coming: [WidgetTask] { chosen.map(data.tasks(on:)) ?? data.tasks(on: data.today) + data.ahead }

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
                    Capsule().fill(ink.isPaper ? task.page.gouache.paint : ink.accent).frame(width: 3.5, height: 30)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(CalendarTaskRow.text(of: task.block)).font(.subheadline.weight(.medium)).lineLimit(1)
                        Text(chosen == nil ? DueFormat.label(for: task.due, today: data.today) : task.page.displayTitle).font(.caption).foregroundStyle(ink.soft).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
                .onTapGesture { actions.open(task.page, nil) }
            }
        }
    }
}

/// The month in small: today on a drop of paint, a dot under the days with something to do.
struct MonthGrid: View {
    let first: DueDay
    let today: DueDay
    var chosen: DueDay?
    let perDay: [DueDay: Int]
    let isCompact: Bool
    let pick: (DueDay) -> Void
    @Environment(\.widgetInk) private var ink

    private var weeks: [[DueDay?]] {
        let calendar = Calendar.current
        let date = first.date()
        let count = calendar.range(of: .day, in: .month, for: date)?.count ?? 30
        let lead = (calendar.component(.weekday, from: date) - calendar.firstWeekday + 7) % 7
        var days: [DueDay?] = Array(repeating: nil, count: lead) + (1...count).map { DueDay(year: first.year, month: first.month, day: $0) }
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
    }

    @ViewBuilder
    private func cell(_ day: DueDay?) -> some View {
        if let day {
            let isToday = day == today
            let size: CGFloat = isCompact ? 18 : 28
            Text(verbatim: "\(day.day)")
                .font(.system(size: isCompact ? 11 : 14, weight: isToday ? .bold : .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isToday ? (ink.onAccent) : day < today ? ink.soft : ink.ink)
                .frame(width: size, height: size)
                .background {
                    if isToday { InkBlob(variant: 2).fill(ink.accent).scaleEffect(1.12) }
                    if day == chosen { InkBlob(variant: 1).stroke(ink.accent, lineWidth: 1.6).scaleEffect(1.16).transition(.scale(scale: 0.4).combined(with: .opacity)) }
                }
                .overlay(alignment: .bottom) {
                    if !isToday, perDay[day] != nil {
                        Circle().fill(day < today && ink.isPaper ? Theme.overdue : ink.accent)
                            .frame(width: isCompact ? 3 : 4.5, height: isCompact ? 3 : 4.5)
                            .offset(y: isCompact ? 1 : 1.5)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
                .onTapGesture { pick(day) }
                .accessibilityLabel(Text(day.date(), format: .written.day().month(.wide)))
                .accessibilityValue(Text("\(perDay[day] ?? 0) tasks"))
                .accessibilityAddTraits(day == chosen ? [.isButton, .isSelected] : .isButton)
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

    /// The day looked at, by its place in the map, and the pages written in then.
    @State private var picked: Int?
    @State private var pages: [String] = []
    @Environment(\.modelContext) private var modelContext

    private var activity: AccountActivity { data.activity }

    private func pick(_ index: Int) {
        guard activity.days.indices.contains(index), index <= activity.todayIndex else { return }
        let new = index == picked ? nil : index
        pages = new.map { activity.pages(on: $0, in: modelContext) } ?? []
        withAnimation(Theme.Motion.quick) { picked = new }
    }

    /// The number of the day looked at, or the streak.
    private var count: Int { picked.map { activity.days[$0] } ?? activity.streak }

    @ViewBuilder
    private func note(lines: Int) -> some View {
        if let picked {
            let day = Text(activity.date(of: picked), format: .written.weekday(.abbreviated).day().month(.abbreviated))
            VStack(alignment: .leading, spacing: 0) {
                Text("changes, \(day)")
                if lines > 1, !pages.isEmpty { Text(verbatim: pages.prefix(lines - 1).joined(separator: ", ")).foregroundStyle(ink.ink) }
            }
            .lineLimit(lines > 1 ? 2 : 1)
            .minimumScaleFactor(0.8)
        } else {
            inARow
        }
    }

    var body: some View {
        switch space.size {
        case .small:
            VStack(alignment: .leading, spacing: 0) {
                WidgetHeading(Text("Your Rhythm"))
                Spacer(minLength: 2)
                number(count, size: 50)
                note(lines: 1).font(.footnote).foregroundStyle(ink.soft)
                Spacer(minLength: 6)
                week
            }
        case .medium:
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 0) {
                    WidgetHeading(Text("Your Rhythm"))
                    Spacer(minLength: 2)
                    number(count, size: 46)
                    note(lines: 3).font(.footnote).foregroundStyle(ink.soft)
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
                if picked != nil {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        number(count, size: 30)
                        note(lines: 3).font(.footnote).foregroundStyle(ink.soft)
                    }
                    .transition(.opacity)
                }
                HStack(alignment: .bottom) {
                    figure(activity.streak, inARow)
                    figure(activity.pages, Text("pages"))
                    figure(activity.doneThisMonth, Text("tasks this month"))
                }
            }
        }
    }

    private var inARow: Text { activity.streak == 1 ? Text("day in a row") : Text("days in a row") }

    private var map: some View { ActivityMap(activity: activity, color: ink.accent, blank: ink.faint, picked: picked, pick: pick) }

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
                    .overlay { if picked == from + index { InkBlob(variant: index).stroke(ink.accent, lineWidth: 1.4).scaleEffect(1.5) } }
                    .contentShape(.rect.inset(by: -6))
                    .onTapGesture { pick(from + index) }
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
                        .font(.system(size: Theme.Size.hero, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    if space.size != .small { label(left).font(.title3.weight(.medium)) }
                }
                if space.size == .small { label(left).font(.subheadline.weight(.medium)) }
                Text(day.date(), format: .written.day().month(.wide)).font(.footnote).foregroundStyle(ink.soft)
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

// MARK: - Habit

/// One thing done day by day: a touch marks today, and the days in a row grow.
struct HabitWidget: View {
    let widget: HomeWidget
    let space: WidgetSpace
    let data: HomeData
    let actions: HomeActions
    @Environment(\.widgetInk) private var ink
    @Environment(\.isWidgetSample) private var isSample

    /// In the gallery, before it has days of its own, it shows how it'll look.
    private var days: Set<DueDay> {
        let days = HabitStore.shared.days[widget.id] ?? []
        return isSample && days.isEmpty ? Set([0, -1, -2, -3, -5, -6, -8, -9, -10, -11, -13, -16, -17, -19].map { data.today.adding(days: $0) }) : days
    }

    var body: some View {
        let days = days, isDone = days.contains(data.today), streak = HabitTrail.streak(days, today: data.today)
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 0) {
                WidgetHeading(Text(verbatim: widget.title ?? String(localized: "A Habit")), sign: space.size == .small ? nil : .sprout)
                Spacer(minLength: 2)
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: -2) {
                        Text(streak, format: .number)
                            .font(.system(size: Theme.Size.figure, weight: .semibold, design: .rounded))
                            .contentTransition(.numericText(value: Double(streak)))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        (streak == 1 ? Text("day in a row") : Text("days in a row")).font(.footnote).foregroundStyle(ink.soft).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 4)
                    mark(isDone)
                }
                Spacer(minLength: 4)
                if space.size == .small { week(days) }
            }
            .frame(width: space.size == .small ? nil : space.inner.width * 0.46)
            if space.size != .small { weeks(days) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(.rect)
        .onTapGesture { if widget.title == nil { actions.configure(widget) } }
        .jfFeedback(.jfSuccess, trigger: isDone) { !$0 && $1 }
    }

    private func toggle(_ day: DueDay) {
        withAnimation(Theme.Motion.lively) { HabitStore.shared.toggle(widget.id, on: day) }
    }

    private func mark(_ isDone: Bool) -> some View {
        Button { toggle(data.today) } label: {
            ZStack {
                InkBlob(variant: 2).fill(isDone ? ink.accent : ink.chip)
                InkBlob(variant: 2).stroke(ink.accent, lineWidth: isDone ? 0 : 1.8)
                GlyphIcon(.check, size: 24, weight: 2.8)
                    .foregroundStyle(isDone ? ink.onAccent : ink.accent.opacity(0.55))
                    .scaleEffect(isDone ? 1 : 0.8)
            }
            .frame(width: 50, height: 50)
            .scaleEffect(isDone ? 1.04 : 1)
            .contentShape(.circle.inset(by: -6))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(isDone ? Text("Mark as not done") : Text("Mark as done"))
    }

    private func week(_ days: Set<DueDay>) -> some View {
        HStack(spacing: 5) {
            ForEach(0..<7, id: \.self) { index in
                let day = data.today.adding(days: index - 6)
                drop(days.contains(day), variant: index).frame(maxWidth: 15).contentShape(.rect.inset(by: -6)).onTapGesture { toggle(day) }
            }
        }
        .accessibilityHidden(true)
    }

    /// The last five weeks; a day forgotten can be marked here.
    private func weeks(_ days: Set<DueDay>) -> some View {
        let calendar = Calendar.current
        let place = (calendar.component(.weekday, from: data.today.date()) - calendar.firstWeekday + 7) % 7
        let start = data.today.adding(days: -place - 28)
        return VStack(spacing: 0) {
            ForEach(0..<5, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { column in
                        let day = start.adding(days: row * 7 + column)
                        drop(days.contains(day), variant: row + column)
                            .frame(width: 14, height: 14)
                            .overlay { if day == data.today { InkBlob(variant: row + column).stroke(ink.accent, lineWidth: 1.3).scaleEffect(1.45) } }
                            .opacity(day > data.today ? 0.35 : 1)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(.rect)
                            .onTapGesture { if day <= data.today { toggle(day) } }
                            .accessibilityLabel(Text(day.date(), format: .written.day().month(.wide)))
                            .accessibilityAddTraits(days.contains(day) ? [.isButton, .isSelected] : .isButton)
                    }
                }
            }
        }
    }

    private func drop(_ isDone: Bool, variant: Int) -> some View {
        InkBlob(variant: variant).fill(isDone ? ink.accent : ink.faint).scaleEffect(isDone ? 1 : 0.6).aspectRatio(1, contentMode: .fit)
    }
}

// MARK: - Focus

/// A stretch without distractions: how long, and how much is left.
struct FocusWidget: View {
    let widget: HomeWidget
    let space: WidgetSpace
    let data: HomeData
    @Environment(\.widgetInk) private var ink
    @State private var minutes: Int?

    private var timer: FocusTimer { .shared }
    private var length: Int { minutes ?? widget.minutes ?? 25 }

    var body: some View {
        let done = timer.minutes(on: data.today)
        Group {
            if space.size == .small {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        WidgetHeading(Text("Focus"))
                        if timer.isOn { WidgetButton(glyph: .close, label: Text("Stop"), size: 24) { stop() } }
                    }
                    .frame(height: 18)
                    Spacer(minLength: 0)
                    ring(min(space.inner.width, space.inner.height - 24)).frame(maxWidth: .infinity)
                }
            } else {
                HStack(spacing: 20) {
                    ring(space.inner.height)
                    VStack(alignment: .leading, spacing: 8) {
                        WidgetHeading(Text("Focus"), sign: .timer)
                        Spacer(minLength: 0)
                        if timer.isOn {
                            Text(timer.isPaused ? "Paused" : "Stay with it").font(.headline)
                            Button { stop() } label: {
                                Text("Stop").font(.subheadline.weight(.semibold)).foregroundStyle(ink.accent).padding(.horizontal, 16).frame(height: 34).background(ink.chip, in: .capsule)
                            }
                            .buttonStyle(.pressable)
                        } else {
                            HStack(spacing: 6) {
                                ForEach([15, 25, 45, 60], id: \.self) { option in
                                    Button { withAnimation(Theme.Motion.quick) { minutes = option } } label: {
                                        Text(option, format: .number)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(option == length ? ink.onAccent : ink.accent)
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 34)
                                            .background(option == length ? ink.accent : ink.chip, in: .capsule)
                                    }
                                    .buttonStyle(.pressable)
                                    .accessibilityLabel(Text("\(option) minutes"))
                                }
                            }
                            Text(done > 0 ? "\(done) minutes today" : "Choose how long").font(.footnote).foregroundStyle(ink.soft)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(Theme.Motion.standard, value: timer.isOn)
        .jfFeedback(.jfSuccess, trigger: timer.completed)
        .jfFeedback(.jfDone, trigger: timer.isRunning)
    }

    private func stop() { timer.stop() }

    private func press() {
        if timer.isRunning { timer.pause() } else if timer.isPaused { timer.resume() } else { timer.start(minutes: length) }
    }

    /// The time left goes round the edge; the middle starts and pauses it.
    private func ring(_ size: CGFloat) -> some View {
        TimelineView(.periodic(from: .now, by: timer.isRunning ? 1 : 60)) { timeline in
            let left = timer.left(at: timeline.date)
            let part = timer.isOn && timer.total > 0 ? left / timer.total : 1
            Button(action: press) {
                ZStack {
                    Circle().stroke(ink.faint, lineWidth: size * 0.075)
                    Circle()
                        .trim(from: 0, to: part)
                        .stroke(ink.accent, style: StrokeStyle(lineWidth: size * 0.075, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: part)
                    VStack(spacing: 2) {
                        Text(verbatim: timer.isOn ? Duration.seconds(left.rounded(.up)).formatted(.time(pattern: left >= 3600 ? .hourMinuteSecond : .minuteSecond)) : "\(length):00")
                            .font(.system(size: size * 0.21, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                        GlyphIcon(timer.isRunning ? .pause : .play, size: size * 0.19, weight: 2.2).foregroundStyle(ink.accent)
                    }
                }
                .padding(size * 0.04)
                .frame(width: size, height: size)
                .contentShape(.circle)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(timer.isRunning ? Text("Pause") : Text("Start"))
        }
    }
}
