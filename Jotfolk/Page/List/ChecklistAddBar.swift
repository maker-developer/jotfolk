#if os(iOS)
import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// What the add line has ready: one thing with its when, or several lines pasted at once.
struct ChecklistDraft {
    var lines: [Checklist.Line]
    var day: DueDay?
    var time: ReminderTime?
    var minutes: Int?
    var rule: RepeatRule?
    var priority: TaskPriority?
}

/// The line at the foot of a list: write, Return, write the next. "Pan mañana" is understood, and
/// what's understood shows above, where a tap leaves it as plain words.
struct ChecklistAddBar: View {
    let section: Block?
    let isFocused: FocusState<Bool>.Binding
    let leaveSection: () -> Void
    let add: (ChecklistDraft) -> Void

    @State private var text = ""
    @State private var read = QuickTask.empty
    /// The words are kept as they are, whatever they seem to say.
    @State private var isLiteral = false
    // Chosen by hand, over what was read.
    @State private var day: DueDay?
    @State private var time: ReminderTime?
    @State private var priority: TaskPriority?
    @State private var isPickingDay = false
    @State private var added = 0

    private var finalDay: DueDay? { day ?? (isLiteral ? nil : read.day) }
    private var finalTime: ReminderTime? { time ?? (isLiteral ? nil : read.time) }
    private var finalRule: RepeatRule? { isLiteral ? nil : read.rule }
    private var finalPriority: TaskPriority? { priority ?? (isLiteral ? nil : read.priority) }
    private var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if section != nil || finalDay != nil || finalTime != nil || finalRule != nil || finalPriority != nil { chips }
            HStack(alignment: .bottom, spacing: 0) {
                GlyphIcon(.plus, size: 20, weight: GlyphStroke.control)
                    .foregroundStyle(Theme.graphite)
                    .frame(width: 44, height: 50)
                    .onTapGesture { isFocused.wrappedValue = true }
                    .accessibilityHidden(true)
                TextField("Add to the list", text: $text, axis: .vertical)
                    .font(.body)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1...4)
                    .focused(isFocused)
                    .submitLabel(.return)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !isEmpty {
                    dayMenu
                    priorityMenu
                    Button { send() } label: {
                        GlyphIcon(.arrowUp, size: 18, weight: 2.2).foregroundStyle(Theme.onAccent).frame(width: 34, height: 34).background(Theme.accent, in: .circle)
                            .frame(width: 46, height: 50).contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(Text("Add"))
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                } else if isFocused.wrappedValue {
                    Button { isFocused.wrappedValue = false } label: {
                        GlyphIcon(.keyboard, size: 21, weight: GlyphStroke.control).foregroundStyle(Theme.ink).frame(width: 50, height: 50).contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(Text("Hide Keyboard"))
                }
            }
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 25))
        }
        .frame(maxWidth: Theme.readingWidth)
        .padding(.horizontal, Theme.Space.m)
        .padding(.bottom, Theme.Space.s)
        .animation(Theme.Motion.quick, value: isEmpty)
        .animation(Theme.Motion.pop, value: finalDay)
        .animation(Theme.Motion.pop, value: finalTime)
        .animation(Theme.Motion.pop, value: finalPriority)
        .animation(Theme.Motion.pop, value: section?.uuid)
        .modifier(HoldsFoot(height: 60))
        .jfFeedback(.jfSelect, trigger: added)
        .onChange(of: text) { typed() }
        .sheet(isPresented: $isPickingDay) { DraftDayPicker(day: finalDay ?? .today()) { day = $0 } }
        #if DEBUG
        .onAppear {
            // Screenshots: -listDraft "Pan_mañana".
            let arguments = ProcessInfo.processInfo.arguments
            if let index = arguments.firstIndex(of: "-listDraft"), index + 1 < arguments.count { text = arguments[index + 1].replacingOccurrences(of: "_", with: " ") }
        }
        #endif
    }

    // MARK: Parts

    private var chips: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    if let section { chip(nil, Text(verbatim: section.plainText), leaveSection) }
                    if finalDay != nil || finalTime != nil {
                        let words = [finalDay.map { DueFormat.label(for: $0) }, finalTime.map { ReminderFormat.label(for: $0) }].compactMap { $0 }.joined(separator: ", ")
                        chip(.calendar, Text(verbatim: words)) {
                            if day == nil, time == nil { isLiteral = true }
                            day = nil
                            time = nil
                        }
                    }
                    if let rule = finalRule { chip(.sync, Text(verbatim: RepeatFormat.label(for: rule))) { isLiteral = true } }
                    if let mark = finalPriority {
                        chip(.flag, Text(mark.title)) {
                            if priority == nil { isLiteral = true }
                            priority = nil
                        }
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .transition(.opacity.combined(with: .offset(y: 8)))
    }

    /// A tap takes it off.
    private func chip(_ glyph: Glyph?, _ words: Text, _ remove: @escaping () -> Void) -> some View {
        Button(action: remove) {
            HStack(spacing: 6) {
                if let glyph { GlyphIcon(glyph, size: 15, weight: 2) }
                words.lineLimit(1)
                ChatSymbol("xmark", size: 12, weight: .semibold).foregroundStyle(Theme.graphite)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 13)
            .frame(minHeight: 36)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityHint(Text("Removes it"))
    }

    private var dayMenu: some View {
        Menu {
            let today = DueDay.today()
            Button { day = today } label: { Label("Today", glyph: .calendar) }
            Button { day = today.adding(days: 1) } label: { Label("Tomorrow", glyph: .calendar) }
            Button { day = today.adding(days: 7) } label: { Label("In a Week", glyph: .calendarDays) }
            Button { isPickingDay = true } label: { Label("Pick a Date…", glyph: .calendarDays) }
            Menu {
                ForEach(ReminderTime.quickChoices, id: \.self) { choice in
                    Button { time = choice; if finalDay == nil { day = today } } label: { Text(verbatim: ReminderFormat.label(for: choice)) }
                }
            } label: { Label("Reminder", glyph: .bellClassic) }
        } label: { icon(.calendar, isOn: finalDay != nil) }
        .accessibilityLabel(Text("Due Date"))
    }

    private var priorityMenu: some View {
        Menu {
            ForEach(TaskPriority.allCases.reversed(), id: \.self) { choice in
                Button { priority = choice } label: { Label { Text(choice.title) } icon: { (finalPriority == choice ? Glyph.check : .flag).image } }
            }
        } label: { icon(.flag, isOn: finalPriority != nil) }
        .accessibilityLabel(Text("Priority"))
    }

    private func icon(_ glyph: Glyph, isOn: Bool) -> some View {
        GlyphIcon(glyph, size: 20, weight: GlyphStroke.control).foregroundStyle(isOn ? Theme.accent : Theme.graphite).frame(width: 38, height: 50).contentShape(.rect)
    }

    // MARK: Writing

    private static let monthFirst = DateFormatter.dateFormat(fromTemplate: "Md", options: 0, locale: .current)?.hasPrefix("M") ?? false

    private func typed() {
        // Return adds it; several lines pasted go in all at once.
        if text.contains(where: \.isNewline) {
            let lines = Checklist.lines(text)
            if lines.count > 1 {
                finish(ChecklistDraft(lines: lines))
            } else {
                text = text.filter { !$0.isNewline }
                send()
            }
            return
        }
        if text.isEmpty { isLiteral = false }
        read = text.hasPrefix("#") ? .empty : QuickTask.read(text, monthFirst: Self.monthFirst)
    }

    private func send() {
        guard !isEmpty else { return }
        var lines = Checklist.lines(text)
        guard !lines.isEmpty else { return }
        let isPlain = isLiteral || read.spans.isEmpty || read.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if !isPlain, !lines[0].isSection { lines[0].text = Checklist.lines(read.title).first?.text ?? read.title }
        finish(ChecklistDraft(lines: lines, day: finalDay, time: finalTime, minutes: finalTime == nil || isLiteral ? nil : read.minutes, rule: finalRule, priority: finalPriority))
    }

    private func finish(_ draft: ChecklistDraft) {
        add(draft)
        added += 1
        text = ""
        read = .empty
        isLiteral = false
        day = nil
        time = nil
        priority = nil
    }
}

private struct DraftDayPicker: View {
    let pick: (DueDay) -> Void
    @State private var date: Date
    @Environment(\.dismiss) private var dismiss

    init(day: DueDay, pick: @escaping (DueDay) -> Void) {
        self.pick = pick
        _date = State(initialValue: day.date())
    }

    var body: some View {
        NavigationStack {
            DatePicker("Due Date", selection: $date, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .tint(Theme.accent)
                .padding(.horizontal, Theme.Space.l)
                .frame(maxHeight: .infinity, alignment: .top)
                .navigationTitle("Due Date")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() }.accessibilityLabel(Text("Cancel")) }
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { pick(DueDay(date)); dismiss() } }
                }
        }
        .presentationDetents([.medium, .large])
    }
}
#endif
