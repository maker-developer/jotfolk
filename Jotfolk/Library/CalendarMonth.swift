import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The month: a page of days that turns under the finger, each with its tasks as strokes of its
// project's paint (iPad: with their words), and the chosen day's tasks under it, or beside it.

struct CalendarMonth: View {
    let desk: CalendarDesk
    let index: CalendarIndex
    let width: CGFloat

    private var isWide: Bool { width > 700 }

    private var page: Binding<Int> {
        Binding(get: { CalendarDays.months(from: desk.anchor, to: desk.day) }, set: { new in
            let month = CalendarDays.month(of: desk.anchor, adding: new)
            // Back in this month it's today; elsewhere, the same number.
            desk.go(to: month == CalendarDays.month(of: index.today) ? index.today : CalendarDays.same(desk.day.day, in: month))
        })
    }

    var body: some View {
        let side: CGFloat = isWide ? min(340, width * 0.32) : 0, room = isWide ? width - side - 28 : width
        let layout = isWide ? AnyLayout(HStackLayout(alignment: .top, spacing: 28)) : AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.l))
        let cell: CGFloat = isWide ? 104 : 62
        layout {
            VStack(spacing: 2) {
                WeekdayRow(isWide: isWide)
                DayPager(page: page, height: CGFloat(CalendarDays.weeks(ofMonth: desk.day).count) * cell) { page in
                    MonthPage(month: CalendarDays.month(of: desk.anchor, adding: page), desk: desk, index: index, isWide: isWide, tall: cell)
                }
                .animation(Theme.Motion.standard, value: CalendarDays.month(of: desk.day))
            }
            .frame(width: room)
            DayAgenda(day: desk.day, desk: desk, index: index)
                .frame(width: isWide ? side : nil, alignment: .leading)
        }
    }
}

/// The days of the week, from the person's own first one.
struct WeekdayRow: View {
    let isWide: Bool

    var body: some View {
        let calendar = Calendar.current
        let symbols = isWide ? calendar.shortStandaloneWeekdaySymbols : calendar.veryShortStandaloneWeekdaySymbols
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { place in
                Text(verbatim: symbols[(place + calendar.firstWeekday - 1) % 7].localizedCapitalized)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.graphite.opacity(0.85))
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.bottom, 4)
        .accessibilityHidden(true)
    }
}

private struct MonthPage: View {
    let month: DueDay
    let desk: CalendarDesk
    let index: CalendarIndex
    let isWide: Bool
    let tall: CGFloat
    @Namespace private var chosen
    @Environment(AppModel.self) private var appModel

    var body: some View {
        let weeks = CalendarDays.weeks(ofMonth: month), events = PhoneEvents.shared.days
        let echoes = index.echoes(from: weeks[0][0], through: weeks[weeks.count - 1][6], withDaily: false)
        VStack(spacing: 0) {
            ForEach(weeks, id: \.first) { week in
                HStack(spacing: 0) {
                    ForEach(week, id: \.self) { day in
                        Button {
                            guard !appModel.handsFull else { return }
                            // The chosen one again goes into it.
                            if day == desk.day { desk.see(.week) } else { desk.go(to: day) }
                        } label: {
                            MonthDay(day: day, today: index.today, month: month, isChosen: day == desk.day, isTarget: desk.drop?.day == day, isWide: isWide,
                                     tasks: index.tasks(day), echoes: echoes[day] ?? [], events: events[day] ?? [], desk: desk, chosen: chosen)
                        }
                        .buttonStyle(.pressable)
                        .frame(height: tall)
                        .onDays(.day(day), in: desk, key: "month-\(month.string)-\(day.string)")
                        .agentPlace(.day(day))
                    }
                }
            }
        }
        .id(month)
    }
}

private struct MonthDay: View {
    let day: DueDay
    let today: DueDay
    let month: DueDay
    let isChosen: Bool
    let isTarget: Bool
    let isWide: Bool
    let tasks: [CalendarTask]
    let echoes: [CalendarTask]
    let events: [PhoneEvent]
    let desk: CalendarDesk
    let chosen: Namespace.ID

    /// One stroke: a task, one that will come back, or something of the phone's.
    private enum Stroke: Identifiable {
        case task(CalendarTask), event(PhoneEvent)
        var id: String { switch self { case .task(let task): task.id; case .event(let event): event.id } }
    }

    var body: some View {
        let isIn = day.month == month.month, isToday = day == today
        let strokes = events.map(Stroke.event) + (tasks.filter { !$0.isDone } + tasks.filter(\.isDone) + echoes).map(Stroke.task)
        let room = isWide ? 3 : 3, shown = Array(strokes.prefix(strokes.count > room ? room - (isWide ? 1 : 0) : room))
        VStack(spacing: isWide ? 3 : 2.5) {
            Text(verbatim: "\(day.day)")
                .font(.system(size: isWide ? 16 : 15.5, weight: isToday ? .heavy : .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isToday ? .today : !isIn ? Theme.graphite.opacity(0.45) : day < today ? Theme.graphite : Theme.ink)
                .frame(height: 21)
                .padding(.bottom, isWide ? 3 : 2)
            ForEach(shown) { stroke in
                switch stroke {
                case .task(let task):
                    if isWide { TaskStrip(task: task, today: today).onDays(task, in: desk, key: "strip-\(month.string)-") } else { TaskDab(task: task, today: today) }
                case .event(let event):
                    if isWide { EventStrip(event: event) } else { Capsule().strokeBorder(event.color, lineWidth: 1.4).frame(height: 5.5) }
                }
            }
            if strokes.count > shown.count {
                Text(verbatim: "+\(strokes.count - shown.count)").font(.system(size: isWide ? 11 : 9, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.graphite)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 5)
        .padding(.horizontal, isWide ? 5 : 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .opacity(isIn ? 1 : 0.45)
        .background {
            if isChosen, isIn {
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(day.monthWash.paint.opacity(0.17)).matchedGeometryEffect(id: "chosen", in: chosen).padding(1)
            }
            if isTarget {
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.accentWash).stroke(Theme.accent, lineWidth: 2).padding(1).transition(.opacity)
            }
        }
        .scaleEffect(isTarget ? 1.06 : 1)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(day.date(), format: .written.weekday(.wide).day().month(.wide)))
        .accessibilityValue(strokes.isEmpty ? Text(verbatim: "") : Text("\(strokes.count) tasks"))
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
    }
}

/// A task as one stroke of paint.
struct TaskDab: View {
    let task: CalendarTask
    let today: DueDay

    var body: some View {
        let isLate = task.due < today && !task.isDone
        if task.isEcho {
            Capsule().strokeBorder(task.paint.paint.opacity(0.6), style: StrokeStyle(lineWidth: 1.2, dash: [2.4, 2])).frame(height: 5.5)
        } else {
            Capsule().fill(isLate ? Theme.overdue : task.paint.paint.opacity(task.isDone ? 0.32 : 1)).frame(height: 5.5)
        }
    }
}

/// The same with its words, where there's room.
struct TaskStrip: View {
    let task: CalendarTask
    let today: DueDay

    var body: some View {
        let isLate = task.due < today && !task.isDone, paint = isLate ? Theme.overdue : task.paint.paint
        HStack(spacing: 5) {
            Capsule().fill(paint.opacity(task.isDone || task.isEcho ? 0.45 : 1)).frame(width: 3, height: 12)
            Text(verbatim: (task.time.map { ReminderFormat.label(for: $0) + " " } ?? "") + task.title)
                .font(.caption2.weight(.medium))
                .strikethrough(task.isDone)
                .foregroundStyle(task.isDone || task.isEcho ? Theme.graphite : isLate ? Theme.overdue : Theme.ink)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 5)
        .frame(height: 20)
        .background { if !task.isEcho { RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).fill(paint.opacity(task.isDone ? 0.07 : 0.15)) } }
        .overlay { if task.isEcho { RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).strokeBorder(paint.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [3, 2.4])) } }
    }
}

struct EventStrip: View {
    let event: PhoneEvent

    var body: some View {
        HStack(spacing: 5) {
            Circle().strokeBorder(event.color, lineWidth: 2).frame(width: 8, height: 8)
            Text(verbatim: event.title).font(.caption2.weight(.medium)).foregroundStyle(Theme.ink2).lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 5)
        .frame(height: 20)
    }
}

// MARK: - The chosen day

/// A day's tasks under its name: what the phone has, what's due, and what will come back.
struct DayAgenda: View {
    let day: DueDay
    let desk: CalendarDesk
    let index: CalendarIndex
    @Environment(AppModel.self) private var appModel

    var body: some View {
        let tasks = index.tasks(day), events = PhoneEvents.shared.days[day] ?? [], echoes = index.echoes(from: day, through: day)[day] ?? []
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            HStack {
                DayTitle(day: day, today: index.today, count: tasks.count { !$0.isDone })
                Spacer(minLength: 0)
                Button { if !appModel.handsFull { desk.draft = TaskDraft(day: day) } } label: {
                    GlyphIcon(.plus, size: 18, weight: 2.4).foregroundStyle(day.monthWash.paint).frame(width: 34, height: 34).background(day.monthWash.paint.opacity(0.14), in: .circle).contentShape(.circle.inset(by: -6))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(Text("New Task"))
            }
            if tasks.isEmpty, events.isEmpty, echoes.isEmpty {
                VStack(spacing: Theme.Space.s) {
                    InkSceneDrawIn(scene: day < index.today ? .day : .freeDay, width: 150)
                    Text(day < index.today ? LocalizedStringKey("Nothing was due this day") : LocalizedStringKey("Nothing planned")).font(.jfSecondary).foregroundStyle(Theme.graphite)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Theme.Space.m)
            } else {
                ForEach(events) { EventRow(event: $0) }
                ForEach(tasks + echoes) { task in
                    DayTaskRow(task: task, desk: desk, index: index, key: "day-")
                        .showsItCanBeHeld(on: .calendar, isFirst: task.id == tasks.first?.id, hasShadow: false)
                }
            }
        }
        .id(day)
        .transition(AnyTransition.opacity.combined(with: .offset(y: 8)).jfMotion())
    }
}
