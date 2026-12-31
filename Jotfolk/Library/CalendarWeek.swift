import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The hours: a strip with the week and, under it, the chosen day hour by hour; where there's
// room, the seven days side by side. What has an hour stands on it, as tall as it takes; what
// has none waits on top. Carried onto the hours, a task takes that one.

struct CalendarWeek: View {
    let desk: CalendarDesk
    let index: CalendarIndex
    let width: CGFloat

    private var isWide: Bool { width > 600 }
    private static let hour: CGFloat = 58
    private static let gutter: CGFloat = 46

    var body: some View {
        if isWide { wide } else { narrow }
    }

    /// The first hour shown: a little before the first thing there is, and for today never long
    /// before now.
    private func first(_ days: [DueDay]) -> Int {
        guard !desk.showsEarly else { return 0 }
        let events = PhoneEvents.shared.days
        let starts = days.flatMap { day in index.tasks(day).compactMap { $0.time?.hour } + (events[day] ?? []).filter { !$0.isAllDay }.map { $0.start / 60 } }
        let usual = days == [index.today] ? max(8, min(17, ReminderTime(.now).hour - 1)) : 8
        return max(0, min(starts.min() ?? usual, usual))
    }

    // MARK: One day

    private var narrow: some View {
        let first = first([desk.day]), events = PhoneEvents.shared.days[desk.day] ?? []
        let echoes = index.echoes(from: desk.day, through: desk.day)[desk.day] ?? []
        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            WeekStrip(desk: desk, index: index)
            Untimed(day: desk.day, tasks: (index.tasks(desk.day) + echoes).filter { $0.time == nil }, events: events.filter(\.isAllDay), desk: desk, index: index, isWide: false)
                .id(desk.day)
                .transition(.opacity)
            VStack(alignment: .leading, spacing: 0) {
                early(first)
                DayPager(page: Binding(get: { desk.anchor.days(to: desk.day) }, set: { desk.go(to: desk.anchor.adding(days: $0)) }), height: CGFloat(24 - first) * Self.hour + 16) { page in
                    hours([desk.anchor.adding(days: page)], from: first, width: width)
                }
            }
        }
    }

    // MARK: Seven days

    private var wide: some View {
        let days = CalendarDays.weekDays(of: desk.day), first = first(days), events = PhoneEvents.shared.days
        let echoes = index.echoes(from: days[0], through: days[6]), column = (width - Self.gutter) / 7
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                Color.clear.frame(width: Self.gutter, height: 1)
                ForEach(days, id: \.self) { day in
                    VStack(spacing: 6) {
                        WeekDayButton(day: day, desk: desk, index: index, echoes: echoes[day] ?? [])
                        Untimed(day: day, tasks: (index.tasks(day) + (echoes[day] ?? [])).filter { $0.time == nil }, events: (events[day] ?? []).filter(\.isAllDay), desk: desk, index: index, isWide: true)
                    }
                    .padding(.horizontal, 3)
                    .frame(width: column)
                }
            }
            .padding(.bottom, Theme.Space.s)
            early(first)
            hours(days, from: first, width: width)
        }
        .id(days[0])
        .transition(AnyTransition.asymmetric(insertion: .offset(x: desk.isForward ? 60 : -60).combined(with: .opacity), removal: .opacity).jfMotion())
    }

    @ViewBuilder
    private func early(_ first: Int) -> some View {
        if first > 0 || desk.showsEarly {
            Button { withAnimation(Theme.Motion.standard) { desk.showsEarly.toggle() } } label: {
                HStack(spacing: 5) {
                    GlyphIcon(desk.showsEarly ? .chevronDown : .arrowUp, size: 14, weight: 2.2)
                    Text(desk.showsEarly ? "Hide Early Hours" : "Earlier Hours").font(.footnote.weight(.medium))
                }
                .foregroundStyle(Theme.graphite)
                .padding(.leading, Self.gutter)
                .frame(minHeight: 32)
                .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .busyOnDays("early", in: desk)
        }
    }

    private func hours(_ days: [DueDay], from first: Int, width: CGFloat) -> some View {
        let column = (width - Self.gutter) / CGFloat(days.count)
        return ZStack(alignment: .topLeading) {
            HourLines(first: first, tall: Self.hour, gutter: Self.gutter)
            HStack(spacing: 0) {
                ForEach(days, id: \.self) { day in
                    DayHours(day: day, desk: desk, index: index, first: first, tall: Self.hour, width: column)
                        .overlay(alignment: .leading) { if days.count > 1 { Rectangle().fill(Theme.line.opacity(0.7)).frame(width: 0.5) } }
                }
            }
            .padding(.leading, Self.gutter)
            .padding(.top, 8)
            if days.contains(index.today) {
                NowLine(first: first, tall: Self.hour, gutter: Self.gutter, start: Self.gutter + CGFloat(days.firstIndex(of: index.today) ?? 0) * column, width: column)
            }
        }
        .frame(width: width, height: CGFloat(24 - first) * Self.hour + 16, alignment: .topLeading)
    }
}

// MARK: - The strip

/// The week in seven days, turned with the finger.
private struct WeekStrip: View {
    let desk: CalendarDesk
    let index: CalendarIndex

    var body: some View {
        let start = CalendarDays.week(of: desk.anchor)
        DayPager(page: Binding(get: { start.days(to: CalendarDays.week(of: desk.day)) / 7 }, set: { new in
            desk.go(to: desk.day.adding(days: 7 * (new - start.days(to: CalendarDays.week(of: desk.day)) / 7)))
        }), height: 84) { page in
            let days = CalendarDays.weekDays(of: start.adding(days: 7 * page)), echoes = index.echoes(from: days[0], through: days[6])
            HStack(spacing: 0) { ForEach(days, id: \.self) { WeekDayButton(day: $0, desk: desk, index: index, echoes: echoes[$0] ?? []) } }
        }
    }
}

private struct WeekDayButton: View {
    let day: DueDay
    let desk: CalendarDesk
    let index: CalendarIndex
    let echoes: [CalendarTask]
    @Environment(AppModel.self) private var appModel

    var body: some View {
        let isChosen = day == desk.day, isToday = day == index.today, isTarget = desk.drop?.day == day && desk.drop?.time == nil
        let tasks = index.tasks(day), paints = (tasks.filter { !$0.isDone } + echoes).prefix(4)
        Button { if !appModel.handsFull { desk.go(to: day) } } label: {
            VStack(spacing: 3) {
                Text(verbatim: day.date().formatted(.written.weekday(.narrow))).font(.caption.weight(.semibold)).foregroundStyle(Theme.graphite)
                Text(verbatim: "\(day.day)")
                    .font(.system(size: Theme.Size.title, weight: isToday || isChosen ? .bold : .medium, design: .rounded)).monospacedDigit()
                    .foregroundStyle(isChosen ? PageFormat.cream : isToday ? .today : day < index.today ? Theme.graphite : Theme.ink)
                    .frame(width: 38, height: 36)
                    .background { if isChosen { InkBlob(variant: 1).fill(isToday ? Gouache.brick.paint : day.monthPaint.paint).transition(.scale(scale: 0.5).combined(with: .opacity)) } }
                HStack(spacing: 3) {
                    ForEach(Array(paints.enumerated()), id: \.offset) { _, task in Circle().fill(task.due < index.today ? Theme.overdue : task.paint.paint).frame(width: 5.5, height: 5.5) }
                }
                .frame(height: 7)
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
            .background { if isTarget { RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.accentWash).stroke(Theme.accent, lineWidth: 2) } }
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .onDays(.day(day), in: desk, key: "strip-\(day.string)")
        .agentPlace(.day(day))
        .accessibilityLabel(Text(day.date(), format: .written.weekday(.wide).day().month(.wide)))
        .accessibilityValue(Text("\(tasks.count) tasks"))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// What has no hour: all day on the phone's calendar, or tasks still to be put on one.
private struct Untimed: View {
    let day: DueDay
    let tasks: [CalendarTask]
    let events: [PhoneEvent]
    let desk: CalendarDesk
    let index: CalendarIndex
    let isWide: Bool
    @State private var showsAll = false
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        let isTarget = desk.drop?.day == day && desk.drop?.takesTimeOff == true, isCarrying = appModel.dayCarry.isOn || appModel.carry.isBrought
        VStack(alignment: .leading, spacing: isWide ? 3 : 6) {
            if isWide {
                ForEach(events) { EventStrip(event: $0) }
                ForEach(tasks.prefix(5)) { task in
                    TaskStrip(task: task, today: index.today).contentShape(.rect)
                        .onTapGesture { if !appModel.handsFull { appModel.open(task) } }
                        .onDays(task, in: desk, key: "untimed-")
                    .agentPlace(task.isEcho ? nil : .task(task.block.uuid, on: task.due))
                }
                if tasks.count > 5 { Text(verbatim: "+\(tasks.count - 5)").font(.caption2.weight(.semibold)).foregroundStyle(Theme.graphite).padding(.leading, 5) }
            } else {
                if !tasks.isEmpty || !events.isEmpty || isCarrying {
                    Text("No Time").font(.footnote.weight(.semibold)).foregroundStyle(Theme.graphite)
                }
                ForEach(events) { event in
                    HStack(spacing: 9) { Circle().strokeBorder(event.color, lineWidth: 2.5).frame(width: 12, height: 12); Text(verbatim: event.title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(1); Spacer(minLength: 0) }
                        .padding(.horizontal, 12).frame(minHeight: 38).background(event.color.opacity(0.1), in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
                }
                // The hours stay in sight; the rest waits folded.
                let folds = tasks.count > 4
                ForEach(folds && !showsAll ? Array(tasks.prefix(3)) : tasks) { task in
                    HStack(spacing: 10) {
                        PaintedTick(task: task, color: task.paint.paint) { desk.toggle(task.block, today: index.today, modelContext, appModel) }
                        Text(task.title).font(.subheadline.weight(.medium)).strikethrough(task.isDone).foregroundStyle(task.isDone ? Theme.graphite : Theme.ink).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 38)
                    .background(task.paint.paint.opacity(task.isDone || task.isEcho ? 0.06 : 0.13), in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
                    .contentShape(.rect)
                    .onTapGesture { if !appModel.handsFull { appModel.open(task) } }
                    .onDays(task, in: desk, key: "untimed-")
                    .agentPlace(task.isEcho ? nil : .task(task.block.uuid, on: task.due))
                    .opacity(appModel.dayCarry.tasks.contains { $0.id == task.id } ? 0.3 : 1)
                }
                if folds {
                    Button { if !appModel.handsFull { withAnimation(Theme.Motion.standard) { showsAll.toggle() } } } label: {
                        HStack(spacing: 5) {
                            if showsAll { Text("Show Less") } else { Text("\(tasks.count - 3) more") }
                            GlyphIcon(.chevronDown, size: 13, weight: 2.4).rotationEffect(.degrees(showsAll ? 180 : 0))
                        }
                        .font(.footnote.weight(.medium)).foregroundStyle(Theme.graphite).padding(.leading, 12).frame(minHeight: 30).contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: isWide ? 44 : isCarrying ? 52 : 0, alignment: .topLeading)
        .background { if isTarget { RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.accentWash).stroke(Theme.accent, lineWidth: 2).padding(-4) } }
        .contentShape(.rect)
        .onDays(.untimed(day), in: desk, key: "untimed-\(day.string)")
        .animation(Theme.Motion.standard, value: isCarrying)
    }
}

/// A box ticked in the task's own paint.
struct PaintedTick: View {
    let task: CalendarTask
    let color: Color
    var mark: Color = PageFormat.cream
    let toggle: () -> Void
    @Environment(AppModel.self) private var appModel

    var body: some View {
        if task.isEcho {
            GlyphIcon(.sync, size: 15, weight: 2).foregroundStyle(color)
        } else {
            Button { if !appModel.handsFull { toggle() } } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).strokeBorder(color, lineWidth: 1.7)
                    RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).fill(color).scaleEffect(task.isDone ? 1 : 0.3).opacity(task.isDone ? 1 : 0)
                    GlyphIcon(.check, size: 12, weight: 3.6).foregroundStyle(mark).opacity(task.isDone ? 1 : 0)
                }
                .frame(width: 18, height: 18)
                .contentShape(.rect.inset(by: -10))
            }
            .buttonStyle(.pressable)
            .jfFeedback(.jfDone, trigger: task.isDone)
            .accessibilityLabel(task.isDone ? Text("Mark as not done") : Text("Mark as done"))
        }
    }
}

// MARK: - The hours

private struct HourLines: View {
    let first: Int
    let tall: CGFloat
    let gutter: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            ForEach(first..<24, id: \.self) { hour in
                HStack(alignment: .top, spacing: 8) {
                    Text(verbatim: ReminderTime(hour: hour).date(on: .today()).formatted(.written.hour()))
                        .font(.caption2.weight(.medium)).monospacedDigit().foregroundStyle(Theme.graphite).lineLimit(1).minimumScaleFactor(0.6)
                        .frame(width: gutter - 8, alignment: .trailing)
                    Rectangle().fill(Theme.line).frame(height: 0.7).padding(.top, 7.5)
                }
                .frame(height: tall, alignment: .top)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A day's column, from the first hour shown to midnight.
private struct DayHours: View {
    let day: DueDay
    let desk: CalendarDesk
    let index: CalendarIndex
    let first: Int
    let tall: CGFloat
    let width: CGFloat
    @Environment(AppModel.self) private var appModel

    private enum Thing: Identifiable {
        case task(CalendarTask), event(PhoneEvent)
        var id: String { switch self { case .task(let task): task.id; case .event(let event): event.id } }
        var span: (Int, Int) {
            switch self {
            // Two short things in a row don't need to share the width.
            case .task(let task): (task.time?.minutes ?? 0, min(24 * 60, (task.time?.minutes ?? 0) + max(task.length, 25)))
            case .event(let event): (event.start, max(event.end, event.start + 25))
            }
        }
    }

    var body: some View {
        let echoes = index.echoes(from: day, through: day)[day] ?? []
        let things = (index.tasks(day) + echoes).filter { $0.time != nil }.map(Thing.task) + (PhoneEvents.shared.days[day] ?? []).filter { !$0.isAllDay }.map(Thing.event)
        let keys = things.map { ($0, UUID()) }
        let places = HourLanes.layout(keys.map { HourLanes.Span(id: $1, start: $0.span.0, end: $0.span.1) })
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(keys, id: \.0.id) { thing, key in
                let place = places[key] ?? HourLanes.Place(lane: 0, lanes: 1), lane = (width - 6) / CGFloat(place.lanes)
                let top = CGFloat(thing.span.0 - first * 60) / 60 * tall, height = max(25, CGFloat(thing.span.1 - thing.span.0) / 60 * tall - 2)
                Group {
                    switch thing {
                    case .task(let task): HourBlock(task: task, desk: desk, index: index, height: height, tall: tall, isNarrow: lane < 110, isTiny: lane < 66)
                    case .event(let event): HourEvent(event: event, height: height)
                    }
                }
                .frame(width: lane - 3, height: height, alignment: .top)
                .offset(x: 3 + CGFloat(place.lane) * lane, y: top)
            }
            if let drop = desk.drop, drop.day == day, let time = drop.time { landing(time) }
        }
        .frame(width: width, height: CGFloat(24 - first) * tall, alignment: .topLeading)
        .contentShape(.rect)
        .onDays(.hours(day, first: first * 60, tall: tall), in: desk, key: "hours-\(day.string)-\(first)")
    }

    /// Where it would land.
    private func landing(_ time: ReminderTime) -> some View {
        let task = appModel.dayCarry.tasks.first, height = max(25, CGFloat(task?.length ?? 60) / 60 * tall - 2), paint = task?.paint.paint ?? Theme.accent
        return HStack(spacing: 6) {
            if task == nil { GlyphIcon(.plus, size: 14, weight: 2.8) }
            Text(verbatim: ReminderFormat.label(for: time)).font(.footnote.weight(.bold)).monospacedDigit().contentTransition(.numericText(value: Double(time.minutes)))
            Spacer(minLength: 0)
        }
        .foregroundStyle(paint)
        .padding(.horizontal, 9)
        .padding(.top, 4)
        .frame(width: width - 9, height: height, alignment: .topLeading)
        .background(paint.opacity(0.14), in: .rect(cornerRadius: Theme.Radius.control, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(paint, style: StrokeStyle(lineWidth: 1.8, dash: [5, 4])) }
        .offset(x: 3, y: CGFloat(time.minutes - first * 60) / 60 * tall)
        .transition(.opacity)
        .allowsHitTesting(false)
    }
}

/// A task on its hour: painted, as tall as it takes. Its lower edge is pulled to give it longer.
private struct HourBlock: View {
    let task: CalendarTask
    let desk: CalendarDesk
    let index: CalendarIndex
    let height: CGFloat
    let tall: CGFloat
    let isNarrow: Bool
    /// No room for more than its words.
    let isTiny: Bool
    /// How much longer it's being made, in minutes.
    @State private var stretch: Int?
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous), length = stretch ?? task.length
        let shown = stretch.map { max(25, CGFloat($0) / 60 * tall - 2) } ?? height
        let ink = task.isEcho || task.isDone ? task.paint.paint : PageFormat.cream
        HStack(alignment: shown < 40 ? .center : .top, spacing: 8) {
            if !isTiny { PaintedTick(task: task, color: ink, mark: task.isDone ? PageFormat.cream : task.paint.under) { desk.toggle(task.block, today: index.today, modelContext, appModel) } }
            VStack(alignment: .leading, spacing: 1) {
                Text(task.title).font((isTiny ? Font.caption2 : .footnote).weight(.semibold)).strikethrough(task.isDone).lineLimit(shown > 54 ? (isTiny ? 4 : 2) : 1)
                if shown > 40, !isTiny, let time = task.time {
                    Text(verbatim: ReminderFormat.label(for: time) + (task.minutes != nil || stretch != nil ? " · " + CalendarFormat.length(length) : "")).font(.caption2.weight(.medium)).monospacedDigit().opacity(0.88).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(ink)
        .padding(.horizontal, isNarrow ? 6 : 9)
        .padding(.vertical, shown < 40 ? 0 : 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: shown, alignment: shown < 40 ? .center : .top)
        .background {
            if task.isEcho {
                shape.strokeBorder(task.paint.paint.opacity(0.55), style: StrokeStyle(lineWidth: 1.4, dash: [4, 3]))
            } else if task.isDone {
                shape.fill(task.paint.paint.opacity(0.13))
            } else {
                shape.fill(task.paint.under)
                shape.fill(task.paint.paint).padding(.bottom, 2.5)
            }
        }
        .overlay(alignment: .bottom) { if !task.isEcho, !task.isDone, height >= 40 || stretch != nil { handle } }
        .contentShape(.rect)
        .onTapGesture { if !appModel.handsFull { appModel.open(task) } }
        .onDays(task, in: desk, key: "hours-")
        .agentPlace(task.isEcho ? nil : .task(task.block.uuid, on: task.due))
        .opacity(appModel.dayCarry.tasks.contains { $0.id == task.id } ? 0.35 : 1)
        .animation(Theme.Motion.quick, value: stretch)
        .jfFeedback(.jfSelect, trigger: stretch) { $1 != nil }
        .accessibilityElement(children: .contain)
    }

    private var handle: some View {
        Capsule().fill(PageFormat.cream.opacity(stretch == nil ? 0.55 : 1)).frame(width: 24, height: 3.5)
            .padding(.bottom, 5)
            .frame(width: 72, height: 20, alignment: .bottom)
            .contentShape(.rect)
            .highPriorityGesture(DragGesture(minimumDistance: 3, coordinateSpace: .global)
                .onChanged { drag in
                    guard PageRights(task.page).canEdit, !appModel.handsFull else { return }
                    let minutes = Int(((CGFloat(task.length) + drag.translation.height / tall * 60) / 15).rounded()) * 15
                    stretch = min(max(minutes, 15), 24 * 60 - (task.time?.minutes ?? 0))
                }
                .onEnded { _ in
                    if let stretch, stretch != task.length { desk.setMinutes(task, stretch, modelContext, appModel) }
                    stretch = nil
                })
            .busyOnDays("handle-" + task.id, in: desk)
            .accessibilityLabel(Text("How long it takes"))
            .accessibilityValue(Text(verbatim: CalendarFormat.length(task.length)))
            .accessibilityAdjustableAction { desk.setMinutes(task, max(15, task.length + ($0 == .increment ? 15 : -15)), modelContext, appModel) }
    }
}

private struct HourEvent: View {
    let event: PhoneEvent
    let height: CGFloat
    @Environment(AppModel.self) private var appModel

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Capsule().fill(event.color).frame(width: 3.5)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: event.title).font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(height > 54 ? 2 : 1)
                if height > 40 { Text(verbatim: ReminderFormat.label(for: ReminderTime(minutes: event.start))).font(.caption2).monospacedDigit().foregroundStyle(Theme.graphite) }
            }
            Spacer(minLength: 0)
        }
        .padding(5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(event.color.opacity(0.13), in: .rect(cornerRadius: Theme.Radius.control, style: .continuous))
        .contentShape(.rect)
        .onTapGesture { if !appModel.handsFull { PhoneEvents.shared.open(event) } }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Now, crossing today in its red, moving with the minutes.
private struct NowLine: View {
    let first: Int
    let tall: CGFloat
    let gutter: CGFloat
    let start: CGFloat
    let width: CGFloat

    var body: some View {
        TimelineView(.everyMinute) { moment in
            let now = ReminderTime(moment.date), y = CGFloat(now.minutes - first * 60) / 60 * tall + 8
            if y >= 8 {
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.today).frame(width: width, height: 2)
                    InkBlob(variant: 1).fill(Color.today).frame(width: 11, height: 11).offset(x: -5)
                }
                .offset(x: start, y: y - 5.5)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
