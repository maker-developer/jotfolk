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

/// A calendar to pick any day for a to-do.
struct DueDatePicker: View {
    let editor: PageEditor
    let request: PageEditor.DueDateRequest

    @Environment(\.dismiss) private var dismiss
    @State private var date: Date

    init(editor: PageEditor, request: PageEditor.DueDateRequest) {
        self.editor = editor
        self.request = request
        let current = editor.blocks.first { $0.uuid == request.blockID }?.dueDay
        _date = State(initialValue: (current ?? DueDay.today()).date())
    }

    var body: some View {
        NavigationStack {
            DatePicker("Due Date", selection: $date, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .tint(Theme.accent)
                .padding(.horizontal, Theme.Space.l)
                .frame(maxHeight: .infinity, alignment: .top)
                .navigationTitle("Due Date")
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
                                editor.setDue(DueDay(date), for: block)
                            }
                            dismiss()
                        }
                    }
                }
        }
        .presentationDetents([.medium, .large])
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
