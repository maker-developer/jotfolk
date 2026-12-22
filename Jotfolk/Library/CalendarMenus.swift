import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// What floats by a task or a day when it's held, and the menu of the calendar itself.

/// A row that becomes a card with all of the task to be read.
struct TaskLift: View {
    let task: CalendarTask
    let start: CGSize
    let today: DueDay
    let floating: FloatingMenu

    var body: some View {
        let isOpen = floating.isOpen, isLate = task.due < today && !task.isDone
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                PageGlyph(page: task.page, size: 21)
                Text(task.page.displayTitle).font(.footnote.weight(.medium)).lineLimit(1)
            }
            .foregroundStyle(PageFormat.cream.opacity(0.92))
            Text(task.title).font(.jfHeading3).foregroundStyle(PageFormat.cream).strikethrough(task.isDone).lineLimit(4).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                mark(.calendar, isLate ? String(localized: "\(DueFormat.label(for: task.due, today: today)), overdue") : DueFormat.label(for: task.due, today: today))
                if let time = task.time { mark(ReminderFormat.glyph(for: task.block), ReminderFormat.label(for: time)) }
                if let minutes = task.minutes { mark(.timer, CalendarFormat.length(minutes)) }
                if let rule = task.rule { mark(.sync, RepeatFormat.label(for: rule)) }
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(PageFormat.cream.opacity(0.92))
        }
        .padding(18)
        .frame(width: 300, alignment: .leading)
        .background { WidgetPaper(paint: task.paint) }
        .scaleEffect(isOpen ? 1 : min(1, max(0.3, start.width / 300)), anchor: .topLeading)
        .opacity(isOpen ? 1 : 0)
        .frame(width: isOpen ? 300 : start.width, height: isOpen ? nil : start.height, alignment: .topLeading)
    }

    private func mark(_ glyph: Glyph, _ text: String) -> some View {
        HStack(spacing: 4) { GlyphIcon(glyph, size: 15, weight: 2); Text(verbatim: text).lineLimit(1) }
    }
}

/// A day held comes off as its own sheet.
struct DayLift: View {
    let day: DueDay
    let start: CGSize
    let floating: FloatingMenu

    var body: some View {
        let isOpen = floating.isOpen
        TearOff(day: day, width: 132)
            .scaleEffect(isOpen ? 1 : 0.3, anchor: .topLeading)
            .opacity(isOpen ? 1 : 0)
            .frame(width: isOpen ? 132 : min(start.width, 132), height: isOpen ? 140 : min(start.height, 140), alignment: .topLeading)
    }
}

/// When it is, every way it can change: the day, the hour, how long and how often.
struct TaskMenuPanel: View {
    let task: CalendarTask
    let desk: CalendarDesk
    let today: DueDay
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel
    @Environment(\.closeFloatingMenu) private var close

    var body: some View {
        let canEdit = PageRights(task.page).canEdit
        VStack(alignment: .leading, spacing: 0) {
            if canEdit, !task.isEcho {
                HStack(spacing: 6) {
                    tile(task.isDone ? "Not Done" : "Done", task.isDone ? .undo : .check) { desk.toggle(task.block, today: today, modelContext, appModel) }
                    if !task.isDone {
                        if task.due != today { tile("Today", .sun) { move(0) } }
                        tile("Tomorrow", .sunrise) { move(1) }
                        tile("A Week On", .calendarNext) { desk.move([task], to: max(task.due, today).adding(days: 7), modelContext, appModel) }
                        if task.due == today { tile("Weekend", .bag) { desk.move([task], to: weekend, modelContext, appModel) } }
                    }
                }
                if !task.isDone {
                    label("Time")
                    HStack(spacing: 5) {
                        ForEach([ReminderTime.morning, .afternoon, .evening], id: \.self) { time in
                            chip(Text(verbatim: ReminderFormat.label(for: time)), isOn: task.time == time) { desk.setTime(task, time, modelContext, appModel) }
                        }
                        chip(Text("No Time"), isOn: task.time == nil) { desk.setTime(task, nil, modelContext, appModel) }
                    }
                    if task.time != nil {
                        label("Takes")
                        HStack(spacing: 5) {
                            ForEach([15, 30, 60, 120], id: \.self) { minutes in
                                chip(Text(verbatim: CalendarFormat.length(minutes)), isOn: task.minutes == minutes) { desk.setMinutes(task, minutes, modelContext, appModel) }
                            }
                        }
                    }
                    label("Repeats")
                    HStack(spacing: 5) {
                        chip(Text("Never"), isOn: task.rule == nil) { desk.setRepeat(task, nil, modelContext, appModel) }
                        chip(Text("Daily"), isOn: task.rule == .daily) { desk.setRepeat(task, .daily, modelContext, appModel) }
                        chip(Text("Weekly"), isOn: { if case .weekly = task.rule { true } else { false } }()) { desk.setRepeat(task, .weekly(weekday: 1), modelContext, appModel) }
                        chip(Text("Monthly"), isOn: { if case .monthly = task.rule { true } else { false } }()) { desk.setRepeat(task, .monthly(day: 1), modelContext, appModel) }
                    }
                    label("Priority")
                    HStack(spacing: 5) {
                        chip(Text(LocalizedStringResource("priority.none", defaultValue: "None")), isOn: task.block.priority == nil) { desk.setPriority(task, nil, modelContext, appModel) }
                        chip(Text("Low"), isOn: task.block.priority == .low) { desk.setPriority(task, .low, modelContext, appModel) }
                        chip(Text(LocalizedStringResource("priority.medium", defaultValue: "Medium")), isOn: task.block.priority == .medium) { desk.setPriority(task, .medium, modelContext, appModel) }
                        chip(Text("High"), isOn: task.block.priority == .high) { desk.setPriority(task, .high, modelContext, appModel) }
                    }
                    .padding(.bottom, 6)
                }
            }
            FloatingMenuRow(title: "Open Page", glyph: .fileText) { appModel.open(task.page) }
            if canEdit, !task.isEcho, !task.isDone {
                FloatingMenuRow(title: "Pick a Day…", glyph: .calendarDays) { desk.picking = task }
                FloatingMenuRow(title: "Remove Date", glyph: .calendarMinus) { desk.removeDate(task, modelContext, appModel) }
            }
        }
        .padding(10)
    }

    /// The next Saturday.
    private var weekend: DueDay {
        let weekday = Calendar.current.component(.weekday, from: today.date())
        return today.adding(days: weekday == 7 ? 7 : 7 - weekday)
    }

    private func move(_ days: Int) { desk.move([task], to: today.adding(days: days), modelContext, appModel) }

    private func tile(_ title: LocalizedStringKey, _ glyph: Glyph, action: @escaping () -> Void) -> some View {
        FloatingMenuTile(title: title, glyph: glyph) { close(action) }
    }

    private func label(_ title: LocalizedStringKey) -> some View {
        Text(title).font(.caption.weight(.medium)).foregroundStyle(Theme.graphite).padding(.leading, 6).padding(.top, 11).padding(.bottom, 5)
    }

    private func chip(_ title: Text, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button { close(isOn ? nil : action) } label: {
            title.font(.footnote.weight(.medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                .foregroundStyle(isOn ? Theme.onAccent : Theme.ink)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(isOn ? Theme.accent : Theme.ink.opacity(0.06), in: .rect(cornerRadius: 13, style: .continuous))
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct DayMenuPanel: View {
    let day: DueDay
    let index: CalendarIndex
    let desk: CalendarDesk
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel

    var body: some View {
        let open = index.tasks(day).filter { !$0.isDone }, today = index.today
        VStack(alignment: .leading, spacing: 0) {
            ForEach(open.prefix(4)) { task in
                HStack(spacing: 10) {
                    Capsule().fill(task.paint.paint).frame(width: 4, height: 24)
                    Text(task.title).font(.subheadline).foregroundStyle(Theme.ink).lineLimit(1)
                    Spacer(minLength: 0)
                    if let time = task.time { Text(verbatim: ReminderFormat.label(for: time)).font(.caption).monospacedDigit().foregroundStyle(Theme.graphite) }
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 34)
            }
            if open.count > 4 { Text("\(open.count - 4) more").font(.caption).foregroundStyle(Theme.graphite).padding(.leading, 28).padding(.bottom, 4) }
            if !open.isEmpty { Rectangle().fill(Theme.line).frame(height: 1).padding(.horizontal, 14).padding(.vertical, 6) }
            FloatingMenuRow(title: "New Task", glyph: .plus) { desk.draft = TaskDraft(day: day) }
            FloatingMenuRow(title: "See Its Hours", glyph: .clock) { desk.go(to: day); desk.see(.week) }
            if !index.late.isEmpty, day >= today { FloatingMenuRow(title: "Bring Overdue Here", glyph: .cornerDownRight) { desk.move(index.late, to: day, modelContext, appModel) } }
            if !open.isEmpty { FloatingMenuRow(title: "Everything One Day On", glyph: .arrowRight) { desk.move(open, to: max(day, today.adding(days: -1)).adding(days: 1), modelContext, appModel) } }
        }
        .padding(10)
    }
}

/// How the calendar is seen: held where there's nothing.
struct CalendarMenuPanel: View {
    let desk: CalendarDesk
    @AppStorage(Preferences.Key.showDoneInToday) private var showsDone = true
    @Environment(\.closeFloatingMenu) private var close

    var body: some View {
        let phone = PhoneEvents.shared
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                ForEach(CalendarMode.allCases, id: \.self) { mode in
                    FloatingMenuTile(title: mode.title, glyph: mode.glyph, isOn: desk.mode == mode) { close { desk.see(mode) } }
                }
            }
            .padding(.bottom, 4)
            FloatingMenuRow(title: "New Task", glyph: .plus) { desk.draft = TaskDraft(day: desk.mode == .agenda ? .today() : desk.day) }
            FloatingMenuRow(title: "Go to Today", glyph: .sun) { desk.go(to: .today()) }
            FloatingMenuRow(title: showsDone ? "Hide Done" : "Show Done", glyph: .eye) { withAnimation(Theme.Motion.standard) { showsDone.toggle() } }
            FloatingMenuRow(title: phone.isOn ? "Hide iPhone Events" : "Show iPhone Events", glyph: .calendarCheck) { Task { await phone.set(!phone.isOn, around: desk.day) } }
        }
        .padding(10)
    }
}

extension CalendarMode {
    var title: LocalizedStringKey {
        switch self {
        case .agenda: "Day by Day"
        case .week: "Week"
        case .month: "Month"
        case .year: "Year"
        }
    }

    var glyph: Glyph {
        switch self {
        case .agenda: .list
        case .week: .clock
        case .month: .calendarDays
        case .year: .grid
        }
    }
}

/// How it's seen, all four in sight.
struct ModeChips: View {
    let desk: CalendarDesk
    let current: CalendarMode
    @Namespace private var chosen
    @Environment(AppModel.self) private var appModel

    var body: some View {
        HStack(spacing: 2) {
            ForEach(CalendarMode.allCases, id: \.self) { mode in
                let isOn = mode == current
                Button { if !appModel.handsFull { desk.see(mode) } } label: {
                    Text(mode.title)
                        .font(.subheadline.weight(isOn ? .semibold : .regular))
                        .foregroundStyle(isOn ? Theme.ink : Theme.graphite)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background { if isOn { Capsule().fill(Color.dynamic(light: 0xFFFFFF, dark: 0x45474D)).shadow(color: .black.opacity(0.1), radius: 4, y: 1).matchedGeometryEffect(id: "mode", in: chosen) } }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Theme.well.opacity(0.7), in: .capsule)
        .frame(maxWidth: 460)
        .jfFeedback(.jfSelect, trigger: current)
    }
}

/// Another day for a task, picked in a calendar.
struct DayPickerSheet: View {
    let task: CalendarTask
    let desk: CalendarDesk
    @State private var date: Date
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    init(task: CalendarTask, desk: CalendarDesk) {
        self.task = task
        self.desk = desk
        _date = State(initialValue: task.due.date())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(task.title).font(.jfHeading3).foregroundStyle(Theme.ink).lineLimit(2).padding(.horizontal, Theme.Space.xs)
            DatePicker("Day", selection: $date, displayedComponents: .date)
                .datePickerStyle(.graphical).labelsHidden().tint(Theme.accent)
        }
        .padding(Theme.Space.l)
        .padding(.top, Theme.Space.s)
        .presentationDetents([.height(480)])
        .presentationDragIndicator(.visible)
        .onChange(of: date) {
            let day = DueDay(date)
            guard day != task.due else { return }
            dismiss()
            desk.move([task], to: day, modelContext, appModel)
        }
    }
}
