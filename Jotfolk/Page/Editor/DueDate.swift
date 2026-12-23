import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// Due dates, reminders and repeats on to-dos: how each reads, the chip under a dated to-do,
// the quick choices, and the calendar and clock sheets.

/// How a due day reads in the app: "Today", "Tomorrow", a weekday for the coming days, or
/// a short date.
enum DueFormat {
    static func label(for day: DueDay, today: DueDay = .today()) -> String {
        switch today.days(to: day) {
        case 0:
            return String(localized: "Today")
        case 1:
            return String(localized: "Tomorrow")
        case -1:
            return String(localized: "Yesterday")
        case 2...6:
            return day.date().formatted(.dateTime.weekday(.wide)).localizedCapitalized
        default:
            if day.year == today.year {
                return day.date().formatted(.dateTime.day().month(.abbreviated))
            }
            return day.date().formatted(.dateTime.day().month(.abbreviated).year())
        }
    }
}

/// How a reminder time reads: the short local time, "9:00 AM" or "9:00".
enum ReminderFormat {
    static func label(for time: ReminderTime) -> String {
        time.date(on: .today()).formatted(date: .omitted, time: .shortened)
    }

    /// A clock for a reminder that rings as an alarm here, a bell for a notification.
    @MainActor
    static func glyph(for block: Block) -> Glyph {
        block.isAlarm && AlarmRinger.isAvailable ? .alarm : .bellClassic
    }

    /// The same, as an outline Apple symbol: an alarm clock or a bell.
    @MainActor
    static func symbol(for block: Block) -> String {
        block.isAlarm && AlarmRinger.isAvailable ? "alarm" : "bell"
    }
}

/// The quick reminder choices, shared by the editor's More menu and the chip's menu.
struct ReminderMenuItems: View {
    let block: Block
    let editor: PageEditor

    var body: some View {
        ForEach(ReminderTime.quickChoices, id: \.self) { time in
            Button { editor.setReminder(time, for: block) } label: {
                Label { Text(verbatim: ReminderFormat.label(for: time)) } icon: { Glyph.bellClassic.image }
            }
        }
        Button {
            editor.reminderRequest = PageEditor.ReminderRequest(blockID: block.uuid)
        } label: {
            Label("Pick a Time…", glyph: .clock)
        }
        if block.reminderTime != nil {
            if AlarmRinger.isAvailable {
                Divider()
                Button { editor.setAlarm(!block.isAlarm, for: block) } label: {
                    Label("Ring as Alarm", glyph: block.isAlarm ? .check : .clock)
                }
            }
            Divider()
            Button(role: .destructive) { editor.setReminder(nil, for: block) } label: { Label("Remove Reminder", glyph: .minus) }
        }
    }
}

/// How a repeat reads: "Every Day", "Every Weekday", "Every Week", "Every Month".
enum RepeatFormat {
    enum Kind: CaseIterable {
        case daily, weekdays, weekly, monthly

        init(_ rule: RepeatRule) {
            switch rule {
            case .daily: self = .daily
            case .weekdays: self = .weekdays
            case .weekly: self = .weekly
            case .monthly: self = .monthly
            }
        }

        /// The rule for a to-do; weekly and monthly ones are set to its due day by the editor.
        var rule: RepeatRule {
            switch self {
            case .daily: .daily
            case .weekdays: .weekdays
            case .weekly: .weekly(weekday: 1)
            case .monthly: .monthly(day: 1)
            }
        }

        var title: LocalizedStringKey {
            switch self {
            case .daily: "Every Day"
            case .weekdays: "Every Weekday"
            case .weekly: "Every Week"
            case .monthly: "Every Month"
            }
        }
    }

    static func label(for rule: RepeatRule) -> String {
        switch Kind(rule) {
        case .daily: String(localized: "Every Day")
        case .weekdays: String(localized: "Every Weekday")
        case .weekly: String(localized: "Every Week")
        case .monthly: String(localized: "Every Month")
        }
    }
}

/// The repeat choices, shared by the editor's More menu and the chip's menu. The current one
/// shows a check.
struct RepeatMenuItems: View {
    let block: Block
    let editor: PageEditor

    var body: some View {
        let current = block.repeatRule.map { RepeatFormat.Kind($0) }
        ForEach(RepeatFormat.Kind.allCases, id: \.self) { kind in
            Button { editor.setRepeat(kind.rule, for: block) } label: {
                Label(kind.title, glyph: kind == current ? .check : .sync)
            }
        }
        if block.repeatRule != nil {
            Divider()
            Button(role: .destructive) { editor.setRepeat(nil, for: block) } label: { Label("Don't Repeat", glyph: .minus) }
        }
    }
}

/// The quick due-date choices, shared by the editor's More menu and the chip's menu.
struct DueDateMenuItems: View {
    let block: Block
    let editor: PageEditor

    var body: some View {
        let today = DueDay.today()
        Button { editor.setDue(today, for: block) } label: { Label("Today", glyph: .calendar) }
        Button { editor.setDue(today.adding(days: 1), for: block) } label: { Label("Tomorrow", glyph: .calendar) }
        Button { editor.setDue(today.adding(days: 7), for: block) } label: { Label("In a Week", glyph: .calendarDays) }
        Button {
            editor.dueDateRequest = PageEditor.DueDateRequest(blockID: block.uuid)
        } label: {
            Label("Pick a Date…", glyph: .calendarDays)
        }
        if block.dueDay != nil {
            Divider()
            Button(role: .destructive) { editor.setDue(nil, for: block) } label: { Label("Remove Date", glyph: .minus) }
        }
    }
}

/// The small date under a dated to-do, with its reminder time and a repeat mark when it has
/// them. Accent when the task is due today, brick red when it is overdue; tapping it offers the quick choices again.
struct DueChip: View {
    let block: Block
    /// None when all it has is a priority.
    let due: DueDay?
    let editor: PageEditor

    var body: some View {
        let today = DueDay.today()
        let label = due.map { DueFormat.label(for: $0, today: today) }
        let isToday = !block.isChecked && due == today
        let isOverdue = !block.isChecked && due.map { $0 < today } ?? false
        let priority = block.priority.map { String(localized: $0.title) }
        let reminder = block.reminderTime.map { ReminderFormat.label(for: $0) }
        let repeats = block.repeatRule.map { RepeatFormat.label(for: $0) }
        Menu {
            DueDateMenuItems(block: block, editor: editor)
            Divider()
            Menu {
                ReminderMenuItems(block: block, editor: editor)
            } label: {
                Label("Reminder", glyph: .bellClassic)
            }
            Menu {
                RepeatMenuItems(block: block, editor: editor)
            } label: {
                Label("Repeat", glyph: .sync)
            }
            Menu {
                PriorityMenuItems(block: block, editor: editor)
            } label: {
                Label("Priority", glyph: .flag)
            }
        } label: {
            HStack(spacing: Theme.Space.xs) {
                if let label {
                    ChatSymbol("calendar", size: 13.125, weight: .medium)
                    Text(label)
                }
                if let reminder {
                    ChatSymbol(ReminderFormat.symbol(for: block), size: 13.125, weight: .medium)
                        .padding(.leading, Theme.Space.xs)
                    Text(verbatim: reminder)
                }
                if repeats != nil {
                    ChatSymbol("repeat", size: 13.125, weight: .medium)
                        .padding(.leading, Theme.Space.xs)
                }
                if let mark = block.priority {
                    PriorityFlag(priority: mark, isDone: block.isChecked)
                        .padding(.leading, label == nil ? 0 : Theme.Space.xs)
                    if label == nil, let priority { Text(verbatim: priority) }
                }
            }
            .font(.jfLabel)
            .foregroundStyle(isOverdue ? Theme.overdue : isToday ? Theme.accent : Theme.graphite)
            .padding(.vertical, Theme.Space.xxs)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(due == nil ? Text("Priority") : Text("Due Date"))
        .accessibilityValue(Text([label, reminder, repeats, priority].compactMap { $0 }.joined(separator: ", ")))
    }
}

/// Any day, for a task or a mention: a month to look through, where touching a day, today too, picks
/// it and closes. The month's name opens the year, to go far at once; looking around picks nothing.
struct DayPicker: View {
    let title: Text
    let day: DueDay?
    let pick: (DueDay) -> Void
    /// The first of the month looked at.
    @State private var month: DueDay
    @State private var showsYear = false
    @State private var isForward = true
    @Environment(\.calendar) private var calendar
    @Environment(\.dismiss) private var dismiss

    init(title: Text, day: DueDay?, pick: @escaping (DueDay) -> Void) {
        self.title = title
        self.day = day
        self.pick = pick
        let start = day ?? .today()
        _month = State(initialValue: DueDay(year: start.year, month: start.month, day: 1))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            title
                .font(.jfHeading3)
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: Theme.Space.s) {
                Button { withAnimation(Theme.Motion.standard) { showsYear.toggle() } } label: {
                    HStack(spacing: Theme.Space.xs) {
                        Text(month.date(), format: showsYear ? .dateTime.year() : .dateTime.month(.wide).year())
                            .contentTransition(.numericText())
                        GlyphIcon(.chevronDown, size: Theme.Icon.s).rotationEffect(.degrees(showsYear ? 180 : 0))
                    }
                    .font(.jfBody.weight(.medium))
                    .foregroundStyle(Theme.ink)
                    .frame(minHeight: Theme.Control.touch)
                    .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                Spacer(minLength: 0)
                turn(-1, .chevronLeft, showsYear ? "Previous Year" : "Previous Month")
                turn(1, .chevronRight, showsYear ? "Next Year" : "Next Month")
            }
            ZStack(alignment: .top) {
                if showsYear { year.transition(.opacity) } else {
                    days
                        .id(month)
                        .transition(AnyTransition.asymmetric(insertion: .offset(x: isForward ? 40 : -40).combined(with: .opacity), removal: .opacity).jfMotion())
                }
            }
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.top, Theme.Space.xl)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.page)
        .jfFeedback(.jfSelect, trigger: month)
        .presentationDetents([.height(470)])
        .presentationDragIndicator(.visible)
    }

    private var days: some View {
        let today = DueDay.today()
        let first = calendar.component(.weekday, from: month.date())
        let blanks = (first - calendar.firstWeekday + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: month.date())?.count ?? 30
        let letters = calendar.veryShortStandaloneWeekdaySymbols
        return VStack(spacing: 2) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { place in
                    Text(verbatim: letters[(calendar.firstWeekday - 1 + place) % 7])
                        .font(.footnote)
                        .foregroundStyle(Theme.graphite)
                        .frame(maxWidth: .infinity, minHeight: 24)
                }
            }
            .accessibilityHidden(true)
            // Week by week, so no two cells answer to the same number.
            ForEach(0..<(blanks + count + 6) / 7, id: \.self) { week in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { place in
                        let number = week * 7 + place - blanks + 1
                        if (1...count).contains(number) {
                            cell(DueDay(year: month.year, month: month.month, day: number), today: today)
                        } else {
                            Color.clear.frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
                        }
                    }
                }
            }
        }
    }

    private func cell(_ each: DueDay, today: DueDay) -> some View {
        let isPicked = each == day
        return Button { take(each) } label: {
            Text(each.day, format: .number)
                .font(.body.weight(isPicked || each == today ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(isPicked ? Theme.onAccent : each == today ? .today : Theme.ink)
                .frame(width: 40, height: 40)
                .background { if isPicked { Circle().fill(Theme.accent) } }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(each.date(), format: .dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    private var year: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Space.s), count: 3), spacing: Theme.Space.s) {
            ForEach(1...12, id: \.self) { number in
                let each = DueDay(year: month.year, month: number, day: 1)
                Button {
                    withAnimation(Theme.Motion.standard) {
                        month = each
                        showsYear = false
                    }
                } label: {
                    Text(each.date(), format: .dateTime.month(.wide))
                        .font(.jfBody)
                        .foregroundStyle(each == month ? Theme.accent : Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .contentShape(.rect)
                }
                .buttonStyle(.pressable)
            }
        }
    }

    private func turn(_ step: Int, _ glyph: Glyph, _ name: LocalizedStringKey) -> some View {
        Button {
            isForward = step > 0
            let months = month.year * 12 + month.month - 1 + step * (showsYear ? 12 : 1)
            withAnimation(Theme.Motion.standard) { month = DueDay(year: months / 12, month: months % 12 + 1, day: 1) }
        } label: {
            GlyphIcon(glyph, size: Theme.Icon.l)
                .foregroundStyle(Theme.ink)
                .frame(width: Theme.Control.touch, height: Theme.Control.touch)
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(name))
    }

    private func take(_ picked: DueDay) {
        dismiss()
        pick(picked)
    }
}

/// A clock to pick any time for a to-do's reminder.
struct ReminderPicker: View {
    let editor: PageEditor
    let request: PageEditor.ReminderRequest

    @Environment(\.dismiss) private var dismiss
    @State private var date: Date

    init(editor: PageEditor, request: PageEditor.ReminderRequest) {
        self.editor = editor
        self.request = request
        let current = editor.blocks.first { $0.uuid == request.blockID }?.reminderTime
        _date = State(initialValue: (current ?? AccountPreferences.current.reminderTime).date(on: .today()))
    }

    var body: some View {
        NavigationStack {
            DatePicker("Reminder", selection: $date, displayedComponents: .hourAndMinute)
                #if os(iOS)
                .datePickerStyle(.wheel)
                #endif
                .labelsHidden()
                .tint(Theme.accent)
                .padding(.horizontal, Theme.Space.l)
                .frame(maxHeight: .infinity, alignment: .top)
                .navigationTitle("Reminder")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) { dismiss() }
                            .accessibilityLabel(Text("Cancel"))
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            if let block = editor.blocks.first(where: { $0.uuid == request.blockID }) {
                                editor.setReminder(ReminderTime(date), for: block)
                            }
                            dismiss()
                        }
                    }
                }
        }
        .presentationDetents([.height(320), .medium])
    }
}
