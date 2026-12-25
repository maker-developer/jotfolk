import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// A new task, written as it's said: "Dentista mañana a las 5". What tells when lights up under
/// the words as it's understood (`QuickTask`), and each part can be changed by hand.
struct QuickTaskSheet: View {
    let draft: TaskDraft
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel
    @Query(filter: #Predicate<Page> { $0.trashedAt == nil }, sort: \Page.updatedAt, order: .reverse) private var pages: [Page]

    @State private var text = ""
    @State private var read = QuickTask.empty
    // What was set by hand wins over what was read; the outer nil is "not set".
    @State private var day: DueDay??
    @State private var time: ReminderTime??
    @State private var minutes: Int?
    @State private var rule: RepeatRule??
    @State private var picking: Picking?
    @State private var tall: CGFloat = 230
    @AppStorage("calendar.taskPlace") private var placeID = ""
    @FocusState private var isWriting: Bool

    private enum Picking { case day, time }

    // MARK: What it will be

    private var usual: ReminderTime? {
        guard draft.isReminder else { return draft.time }
        let mine = AccountPreferences.current.reminderTime
        // Today's has gone: the next whole hour.
        return mine.date(on: .today()) > .now ? mine : ReminderTime(minutes: min(23, ReminderTime(.now).hour + 1) * 60)
    }
    private var finalRule: RepeatRule? { rule ?? read.rule }
    private var finalTime: ReminderTime? { time ?? (read.time ?? usual) }
    private var finalDay: DueDay? {
        if let day { return day }
        if let day = read.day {
            // "a las 5" on a day already chosen is at 5 on that day.
            return read.dayIsGuessed ? draft.day ?? day : day
        }
        return draft.day ?? (finalTime != nil || finalRule != nil || draft.isReminder ? .today() : nil)
    }
    private var finalMinutes: Int? { finalTime == nil ? nil : minutes ?? read.minutes }
    private var canCreate: Bool { !read.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var place: Page? { UUID(uuidString: placeID).flatMap { id in pages.first { $0.uuid == id && PageRights($0).canEdit } } }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            TextField("Dentist tomorrow at 5", text: $text, axis: .vertical)
                .font(.system(.title3, weight: .medium))
                .foregroundStyle(Theme.ink)
                .lineLimit(1...4)
                .focused($isWriting)
                .submitLabel(.done)
                .padding(.horizontal, 4)
            ScrollView(.horizontal) {
                HStack(spacing: 8) { dayChip; timeChip; if finalTime != nil { lengthChip }; repeatChip; if let priority = read.priority { chip(.flag, Text(priority.title), isOn: true, paint: .coral) }; placeChip }
                    .padding(.horizontal, Theme.Space.l)
            }
            .scrollIndicators(.hidden)
            .padding(.horizontal, -Theme.Space.l)
            if picking == .day {
                DatePicker("Day", selection: Binding(get: { (finalDay ?? .today()).date() }, set: { day = .some(DueDay($0)) }), displayedComponents: .date)
                    .datePickerStyle(.graphical).labelsHidden().tint(Theme.accent).transition(.opacity)
            } else if picking == .time {
                DatePicker("Time", selection: Binding(get: { (finalTime ?? .morning).date(on: .today()) }, set: { time = .some(ReminderTime($0)) }), displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel).labelsHidden().frame(maxWidth: .infinity).transition(.opacity)
            }
            HStack(alignment: .center) {
                summary
                Spacer(minLength: Theme.Space.s)
                Button(action: create) {
                    Text("Add").font(.body.weight(.semibold)).foregroundStyle(Theme.onAccent).padding(.horizontal, 22).frame(minHeight: 44)
                        .background(Theme.accent.opacity(canCreate ? 1 : 0.35), in: .capsule).contentShape(.capsule)
                }
                .buttonStyle(.pressable)
                .disabled(!canCreate)
            }
        }
        .padding(Theme.Space.l)
        .padding(.top, Theme.Space.l)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { new in withAnimation(Theme.Motion.standard) { tall = new } }
        .frame(maxHeight: .infinity, alignment: .top)
        .animation(Theme.Motion.lively, value: read)
        .animation(Theme.Motion.standard, value: picking)
        .presentationDetents([.height(tall)])
        .presentationDragIndicator(.visible)
        .jfFeedback(.jfSelect, trigger: read.spans.count) { $1 > $0 }
        .onAppear {
            isWriting = true
            #if DEBUG
            if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-quickTask") { text = ProcessInfo.processInfo.arguments[index + 1].replacingOccurrences(of: "_", with: " ") }
            #endif
        }
        .onChange(of: text) {
            // One line: Return makes it.
            if text.contains("\n") {
                text = text.replacingOccurrences(of: "\n", with: "")
                if canCreate { create() }
                return
            }
            read = QuickTask.read(text, monthFirst: Self.monthFirst)
        }
    }

    private static let monthFirst = DateFormatter.dateFormat(fromTemplate: "Md", options: 0, locale: .current)?.hasPrefix("M") ?? false

    /// How it will read once made.
    @ViewBuilder
    private var summary: some View {
        if canCreate, !read.spans.isEmpty {
            HStack(spacing: 7) {
                GlyphIcon(.sparkle, size: 16, weight: 2).foregroundStyle(Gouache.plum.paint)
                Text(read.title).font(.footnote).foregroundStyle(Theme.graphite).lineLimit(2)
            }
            .transition(.opacity.combined(with: .offset(y: 6)))
        } else if !canCreate {
            Text("Say when, and it's understood").font(.footnote).foregroundStyle(Theme.graphite)
        }
    }

    // MARK: Chips

    private func chip(_ glyph: Glyph, _ words: Text, isOn: Bool, paint: Gouache) -> some View {
        HStack(spacing: 7) {
            GlyphIcon(glyph, size: 17, weight: 2)
            words.font(.subheadline.weight(.medium)).lineLimit(1).contentTransition(.numericText())
        }
        .foregroundStyle(isOn ? PageFormat.cream : Theme.ink)
        .padding(.horizontal, 13)
        .frame(minHeight: 38)
        .background(isOn ? paint.paint : Theme.well.opacity(0.7), in: .capsule)
        .contentShape(.capsule)
    }

    private var dayChip: some View {
        Menu {
            let today = DueDay.today()
            Button { set(day: today) } label: { Label("Today", glyph: .sun) }
            Button { set(day: today.adding(days: 1)) } label: { Label("Tomorrow", glyph: .sunrise) }
            Button { set(day: today.adding(days: 7)) } label: { Label("One Week", glyph: .calendarNext) }
            Button { isWriting = false; picking = .day } label: { Label("Pick a Day…", glyph: .calendarDays) }
            if finalDay != nil { Button { set(day: nil); time = .some(nil); rule = .some(nil) } label: { Label("No Date", glyph: .calendarMinus) } }
        } label: { chip(.calendar, finalDay.map { Text(verbatim: DueFormat.label(for: $0)) } ?? Text("Day"), isOn: finalDay != nil, paint: .coral) }
    }

    private var timeChip: some View {
        Menu {
            ForEach(ReminderTime.quickChoices, id: \.self) { choice in Button { time = .some(choice); picking = nil } label: { Text(verbatim: ReminderFormat.label(for: choice)) } }
            Button { isWriting = false; picking = .time } label: { Label("Pick a Time…", glyph: .clock) }
            if finalTime != nil { Button { time = .some(nil); minutes = nil; picking = nil } label: { Label("No Time", glyph: .minus) } }
        } label: { chip(.bellClassic, finalTime.map { Text(verbatim: ReminderFormat.label(for: $0)) } ?? Text("Time"), isOn: finalTime != nil, paint: .sea) }
    }

    private var lengthChip: some View {
        Menu {
            ForEach([15, 30, 45, 60, 90, 120, 180], id: \.self) { choice in Button { minutes = choice } label: { Text(verbatim: CalendarFormat.length(choice)) } }
        } label: { chip(.timer, finalMinutes.map { Text(verbatim: CalendarFormat.length($0)) } ?? Text("Takes"), isOn: finalMinutes != nil, paint: .leaf) }
        .transition(.scale(scale: 0.7).combined(with: .opacity))
    }

    private var repeatChip: some View {
        Menu {
            Button { rule = .some(nil) } label: { Label("Never", glyph: .minus) }
            ForEach(RepeatFormat.Kind.allCases, id: \.self) { kind in Button { rule = .some(kind.rule) } label: { Text(verbatim: RepeatFormat.label(for: kind.rule)) } }
        } label: { chip(.sync, finalRule.map { Text(verbatim: RepeatFormat.label(for: $0)) } ?? Text("Repeats"), isOn: finalRule != nil, paint: .plum) }
    }

    private var placeChip: some View {
        Menu {
            Button { placeID = "" } label: { Label { Text(verbatim: "Tareas") } icon: { (placeID.isEmpty ? Glyph.check : .listTodo).image } }
            ForEach(pages.lazy.filter { $0.kind == .document && $0.fileType == nil && !$0.isTemplate && PageRights($0).canEdit }.prefix(12), id: \.uuid) { page in
                Button { placeID = page.uuid.uuidString } label: { Label { Text(verbatim: page.displayTitle) } icon: { (page.uuid == place?.uuid ? Glyph.check : page.isFolder ? .folder : .fileText).image } }
            }
        } label: { chip(.folder, Text(verbatim: place?.displayTitle ?? "Tareas"), isOn: false, paint: .slate) }
    }

    private func set(day new: DueDay?) {
        day = .some(new)
        picking = nil
    }

    // MARK: Making it

    private func create() {
        guard canCreate else { return }
        let repository = PageRepository(context: modelContext)
        let page: Page
        if let place { page = place } else {
            // Always the "Tareas" page at the top level (made the first time), never a sample.
            let list = AssistantTools(repository: repository, edits: EditSession()).run("create_page", ["title": "Tareas"]).response
            guard let id = (list["created_page_id"] ?? list["existing_page_id"])?.stringValue.flatMap(UUID.init(uuidString:)), let found = repository.page(with: id) else { return }
            page = found
        }
        let due = finalDay, hour = finalTime, long = finalMinutes, often = finalRule
        withAnimation(Theme.Motion.lively) {
            let block = repository.appendBlock(to: page, type: .todo, text: read.title.localizedCapitalizedFirst)
            repository.setDue(block, due)
            if let hour { repository.setReminder(block, hour) }
            if hour != nil, AccountPreferences.current.alarmByDefault, AlarmRinger.isAvailable { block.isAlarm = true }
            if let long { repository.setPlannedMinutes(block, long) }
            if let often { repository.setRepeat(block, often) }
            repository.setPriority(block, read.priority)
            page.updatedAt = .now
            let id = block.uuid
            appModel.undo.offer(due.map { "Added to \(DueFormat.label(for: $0))" } ?? "Added to \(page.displayTitle)") {
                if let block = try? modelContext.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.uuid == id })).first { repository.deleteBlock(block) }
            }
        }
        try? modelContext.save()
        Sounds.play(.create)
        if hour != nil { Task { _ = await ReminderScheduler.shared.ensureAuthorization(); ReminderScheduler.shared.refreshSoon() } }
        dismiss()
        if due != nil {
            appModel.go(to: .calendar)
            if let due { appModel.calendar.go(to: due) }
        }
    }
}
