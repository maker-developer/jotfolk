import SwiftUI
import SwiftData
import Combine
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Every dated to-do of every page, on its day.
///
/// On top, a field of the month's paint, up to the edge of the screen, with a tear-off calendar. Under it, one of four ways of
/// seeing the same days, from the closest to the furthest: what's coming one day after another
/// (`CalendarAgenda`), the hours of a week (`CalendarWeek`), the month (`CalendarMonth`) and the
/// year in drops of paint. Two fingers go from one to the next. Everything is held and carried
/// as in Projects (`DaysScroll`), and can be put back.
struct CalendarView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Query private var todos: [Block]
    /// Person properties: when one changes (someone is added to a row), the rows are read again.
    @Query(filter: #Predicate<PropertyDefinition> { $0.typeRaw == "person" }) private var personProperties: [PropertyDefinition]
    @State private var today = DueDay.today()
    // Account › Settings › Tasks and Reminders: done tasks stay, crossed out, unless off.
    @AppStorage(Preferences.Key.showDoneInToday) private var showsDone = true
    @AppStorage("calendar.hasSaidGestures") private var hasSaidGestures = false
    @State private var assigned: [AssignedRow] = []
    @State private var width: CGFloat = 0
    /// How tall the painted top is, and whether it has gone under the bar.
    @State private var top: CGFloat = 0
    @State private var isPassed = false
    @State private var side: CGFloat = 0

    init() {
        let todo = BlockType.todo.rawValue
        _todos = Query(filter: #Predicate<Block> { $0.typeRaw == todo })
    }

    private var desk: CalendarDesk { appModel.calendar }

    var body: some View {
        @Bindable var desk = desk
        let index = desk.reader.read(todos: shownTodos, only: desk.only, showsDone: showsDone, today: today)
        let margin: CGFloat = width > 640 ? 32 : Theme.Space.l, room = min(width, 1240) - 2 * margin
        DaysScroll(desk: desk, index: index, scrolled: { y in
            let passed = top > 0 && y > top - 30
            if passed != isPassed { isPassed = passed }
        }) {
            VStack(spacing: Theme.Space.l) {
            if width > 0 {
                banner(index, isWide: room > 640, margin: margin)
                    .busyOnDays("banner", in: desk)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { top = $0 }
            }
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                if width > 0 {
                    ModeChips(desk: desk, current: desk.mode)
                        .frame(maxWidth: .infinity)
                        .busyOnDays("modes", in: desk)
                        .jfArrival(1, blur: false)
                    if let only = index.projects.first(where: { $0.page.uuid == desk.only })?.page { filterChip(only) }
                    if !hasSaidGestures, !index.days.isEmpty { hint }
                    // The view arrives once; after that, changing it is its own movement.
                    VStack(alignment: .leading, spacing: 0) {
                    Group {
                        switch desk.mode {
                        case .agenda: CalendarAgenda(desk: desk, index: index, assigned: shownAssigned, width: room)
                        case .week: CalendarWeek(desk: desk, index: index, width: room)
                        case .month: CalendarMonth(desk: desk, index: index, width: room)
                        case .year: CalendarYear(desk: desk, index: index, width: room)
                        }
                    }
                    .transition(turning)
                    }
                    .jfArrival(2, blur: false)
                }
            }
            .padding(.horizontal, margin)
            .padding(.bottom, Theme.Space.xxxl)
            .frame(maxWidth: 1240)
            }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .agentPlace(.calendar)
        }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.trailing } action: { side = $0 }
        .background(Theme.page)
        .pullToSync(overPaint: true)
        .navigationTitle("Calendar")
        .navigationBarTitleDisplayMode(.inline)
        // Nothing is veiled while the paint is behind the bar.
        .scrollEdgeEffectHidden(!isPassed, for: .top)
        // Light over the paint, like the clock.
        .toolbarColorScheme(isPassed ? nil : .dark, for: .navigationBar)
        .animation(Theme.Motion.quick, value: isPassed)
        .navigationSubtitle(Text("\(index.days.values.joined().count { !$0.isDone }) to do"))
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { desk.draft = TaskDraft(day: desk.mode == .agenda ? today : desk.day) } label: { Label("New Task", glyph: .plus) }
                    .agentButton("New Task") { desk.draft = TaskDraft(day: desk.mode == .agenda ? today : desk.day) }
                menu(index)
            }
        }
        .sheet(item: $desk.draft) { QuickTaskSheet(draft: $0) }
        .sheet(item: $desk.picking) { task in
            DayPicker(title: Text(verbatim: task.title), day: task.due) { day in
                if day != task.due { desk.move([task], to: day, modelContext, appModel) }
            }
        }
        .alert("Jotfolk can't see your calendar", isPresented: Binding(get: { PhoneEvents.shared.isDenied && asked }, set: { if !$0 { asked = false } })) {
            Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }
            Button("Not Now", role: .cancel) {}
        } message: { Text("Allow it in Settings › Privacy › Calendars to see your events here.") }
        .onAppear {
            today = .today()
            readAssigned()
            PhoneEvents.shared.read(around: desk.day)
            #if DEBUG
            openForScreenshots()
            #endif
        }
        .onChange(of: scenePhase) {
            guard scenePhase == .active else { return }
            newDay()
            readAssigned()
            PhoneEvents.shared.read(around: desk.day, again: true)
        }
        // The project it was kept to has nothing dated any more.
        .onChange(of: index.projects.map(\.page.uuid), initial: true) { _, found in if let only = desk.only, !found.contains(only) { desk.only = nil } }
        .onChange(of: CalendarDays.month(of: desk.day)) { PhoneEvents.shared.read(around: desk.day) }
        .onChange(of: personProperties.map(\.config)) { readAssigned() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in newDay() }
    }

    /// Asked for the phone's events from here, so a no can be explained.
    @State private var asked = false

    /// Past midnight the day looked at follows today, if it was today.
    private func newDay() {
        let new = DueDay.today()
        guard new != today else { return }
        if desk.day == today { desk.go(to: new) }
        today = new
    }

    /// Going closer, what's seen comes forward; further, it goes away.
    private var turning: AnyTransition {
        let closer = desk.isCloser
        return AnyTransition.asymmetric(insertion: .scale(scale: closer ? 0.88 : 1.1, anchor: .top).combined(with: .opacity),
                                        removal: .scale(scale: closer ? 1.1 : 0.88, anchor: .top).combined(with: .opacity)).jfMotion()
    }

    // MARK: The top

    private func banner(_ index: CalendarIndex, isWide: Bool, margin: CGFloat) -> some View {
        let day = desk.mode == .agenda ? today : desk.day
        let days: [DueDay] = switch desk.mode {
        case .agenda: [today]
        case .week: CalendarDays.weekDays(of: day)
        case .month: CalendarDays.weeks(ofMonth: day).joined().filter { $0.month == day.month }
        case .year: index.days.keys.filter { $0.year == day.year }
        }
        let title: String = switch desk.mode {
        case .agenda: String(localized: "Today")
        case .week: CalendarFormat.week(days)
        case .month: day.date().formatted(.dateTime.month(.wide)).localizedCapitalizedFirst + (day.year == today.year ? "" : " \(day.year)")
        case .year: String(day.year)
        }
        let progress = index.progress(days), mine = index.progress([day])
        let line = desk.mode == .agenda ? Text(verbatim: day.date().formatted(.dateTime.weekday(.wide).day().month(.wide)).localizedCapitalizedFirst)
            : progress.total == 0 ? Text("Nothing planned") : Text("\(progress.done) of \(progress.total) done")
        return CalendarBanner(title: title, line: line, day: day, today: today, isForward: desk.isForward, isDone: mine.total > 0 && mine.done == mine.total, isWide: isWide, margin: margin, side: side) {
            if !appModel.handsFull { desk.go(to: today) }
        } foot: {
            if desk.mode == .agenda {
                if progress.total > 0 { BannerBar(done: progress.done, total: progress.total) } else { Text("Nothing due today").font(.footnote).foregroundStyle(PageFormat.cream.opacity(0.9)) }
            } else {
                HStack(spacing: 7) {
                    BannerChip(glyph: .chevronLeft, label: "Previous") { if !appModel.handsFull { desk.turn(-1, today: today) } }
                    BannerChip(glyph: .chevronRight, label: "Next") { if !appModel.handsFull { desk.turn(1, today: today) } }
                    if day != today { BannerChip(title: "Today", label: "Go to Today") { if !appModel.handsFull { desk.go(to: today) } }.transition(.scale(scale: 0.7).combined(with: .opacity)) }
                }
            }
        }
    }

    private func filterChip(_ project: Page) -> some View {
        Button { if !appModel.handsFull { withAnimation(Theme.Motion.standard) { desk.only = nil } } } label: {
            HStack(spacing: 8) {
                PageGlyph(page: project, size: 21)
                Text("Only \(project.displayTitle)").font(.subheadline.weight(.medium)).lineLimit(1)
                GlyphIcon(.close, size: 12, weight: 3)
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 14)
            .frame(minHeight: 38)
            .background(project.gouache.paint.opacity(0.15), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.pressable)
        .transition(.scale(scale: 0.9).combined(with: .opacity))
        .accessibilityHint(Text("Shows everything again"))
    }

    /// How it's all done here, said until it's put away.
    private var hint: some View {
        HStack(spacing: Theme.Space.m) {
            GlyphIcon(.resize, size: 22, weight: GlyphStroke.control)
            Text("Hold a task to change it, keep moving to carry it to another day, pinch to see more days").font(.subheadline).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button { if !appModel.handsFull { withAnimation(Theme.Motion.standard) { hasSaidGestures = true } } } label: { GlyphIcon(.close, size: 18, weight: 2).frame(width: 36, height: 36).contentShape(.rect) }
                .buttonStyle(.pressable)
                .accessibilityLabel(Text("Close"))
        }
        .foregroundStyle(Theme.ink)
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .padding(.vertical, 10)
        .background(Theme.accentWash, in: .rect(cornerRadius: 20, style: .continuous))
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }

    private func menu(_ index: CalendarIndex) -> some View {
        Menu {
            if !index.projects.isEmpty {
                Menu {
                    Button { withAnimation(Theme.Motion.standard) { desk.only = nil } } label: { Label("Everything", glyph: desk.only == nil ? .check : .grid) }
                    ForEach(index.projects.prefix(12), id: \.page.uuid) { project in
                        Button { withAnimation(Theme.Motion.standard) { desk.only = project.page.uuid } } label: { Label { Text(verbatim: "\(project.page.displayTitle) (\(project.count))") } icon: { (desk.only == project.page.uuid ? Glyph.check : .folder).image } }
                    }
                } label: { Label("Only One Project", glyph: .filter) }
            }
            Button {
                asked = true
                Task { await PhoneEvents.shared.set(!PhoneEvents.shared.isOn, around: desk.day) }
            } label: { Label(PhoneEvents.shared.isOn ? "Hide iPhone Events" : "Show iPhone Events", glyph: .calendarCheck) }
            Button { withAnimation(Theme.Motion.standard) { showsDone.toggle() } } label: { Label(showsDone ? "Hide Done" : "Show Done", glyph: .eye) }
            if !index.late.isEmpty {
                Section {
                    Button { desk.move(index.late, to: today, modelContext, appModel) } label: { Label("Overdue to Today", glyph: .sun) }
                    Button { desk.spread(index.late, index, modelContext, appModel) } label: { Label("Spread Overdue", glyph: .calendarDays) }
                }
            }
        } label: { Label("More", glyph: .moreHorizontal) }
    }

    private func readAssigned() {
        guard let me = People.currentID else { assigned = []; return }
        withAnimation(Theme.Motion.quick) { assigned = PageRepository(context: modelContext).assignedRows(to: me) }
    }

    // MARK: Screenshots

    #if DEBUG
    private static let showsEmpty = ProcessInfo.processInfo.arguments.contains("-todayEmpty")
    private var shownTodos: [Block] { Self.showsEmpty ? [] : todos }
    private var shownAssigned: [AssignedRow] { Self.showsEmpty ? [] : assigned }

    /// `-calendarMode week`, `-calendarEvents`, `-calendarSheet new|menu|day|pick|blocks`.
    private func openForScreenshots() {
        let arguments = ProcessInfo.processInfo.arguments
        func value(_ name: String) -> String? { arguments.firstIndex(of: name).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } }
        if let mode = value("-calendarMode").flatMap(CalendarMode.init) { desk.see(mode) }
        // `-calendarMonth 6`: that month of this year.
        if let month = value("-calendarMonth").flatMap(Int.init) { desk.go(to: DueDay(year: today.year, month: month, day: 12)) }
        if arguments.contains("-calendarEvents") { PhoneEvents.shared.pretend(today: today) }
        guard let sheet = value("-calendarSheet") else { return }
        let repository = PageRepository(context: modelContext)
        if sheet == "blocks" {
            for (block, hour) in zip(todos.filter { $0.dueDay == today && !$0.isChecked }, [(10, 90), (11, 60), (16, 45), (18, 120)]) {
                repository.setReminder(block, ReminderTime(hour: hour.0, minute: 0))
                repository.setPlannedMinutes(block, hour.1)
            }
        }
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            let index = desk.reader.read(todos: todos, only: nil, showsDone: true, today: today)
            guard let task = index.tasks(today).first(where: { !$0.isDone }) else { return }
            switch sheet {
            case "new": desk.draft = TaskDraft(day: today)
            case "menu": appModel.floating.show(UUID(), at: CGRect(x: 16, y: 420, width: 360, height: 60), lifted: TaskLift(task: task, start: CGSize(width: 360, height: 60), today: today, floating: appModel.floating), menu: TaskMenuPanel(task: task, desk: desk, today: today))
            case "day": appModel.floating.show(UUID(), at: CGRect(x: 160, y: 420, width: 50, height: 60), lifted: DayLift(day: today, start: CGSize(width: 50, height: 60), floating: appModel.floating), menu: DayMenuPanel(day: today, index: index, desk: desk))
            case "pick": desk.picking = task
            default: break
            }
        }
    }
    #else
    private var shownTodos: [Block] { todos }
    private var shownAssigned: [AssignedRow] { assigned }
    #endif
}

extension String {
    /// "Lunes, 21 de diciembre", not every word.
    var localizedCapitalizedFirst: String { prefix(1).localizedUppercase + dropFirst() }
}

// MARK: - What's coming

/// Late, today, the next days one by one, and later.
struct CalendarAgenda: View {
    let desk: CalendarDesk
    let index: CalendarIndex
    let assigned: [AssignedRow]
    let width: CGFloat
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel

    var body: some View {
        let today = index.today, events = PhoneEvents.shared.days, week = today.adding(days: 6)
        let echoes = index.echoes(from: today, through: week, withDaily: false)
        let later = index.days.keys.filter { $0 > week }.sorted().flatMap { index.tasks($0) }.filter { !$0.isDone }
        let next = (1...6).map { today.adding(days: $0) }.filter { !index.tasks($0).isEmpty || events[$0] != nil || echoes[$0] != nil }
        let hasToday = !index.tasks(today).isEmpty || events[today] != nil || echoes[today] != nil
        if index.late.isEmpty, later.isEmpty, next.isEmpty, assigned.isEmpty, !hasToday {
            CalendarEmptyState { desk.draft = TaskDraft(day: today) }
        } else if width > 760 {
            HStack(alignment: .top, spacing: 40) {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    if !index.late.isEmpty { late }
                    day(today, echoes, events)
                    if !assigned.isEmpty { given }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    ForEach(next, id: \.self) { day($0, echoes, events) }
                    if !later.isEmpty { rest(later) }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        } else {
            LazyVStack(alignment: .leading, spacing: Theme.Space.xl) {
                if !index.late.isEmpty { late }
                day(today, echoes, events)
                if !assigned.isEmpty { given }
                ForEach(next, id: \.self) { day($0, echoes, events) }
                if !later.isEmpty { rest(later) }
            }
        }
    }

    /// The late ones on a card of their own, with the two ways of putting them in order.
    private var late: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text("Overdue").font(.jfHeading3).foregroundStyle(Theme.overdue)
                Text(index.late.count, format: .number).font(.subheadline).monospacedDigit().foregroundStyle(Theme.overdue.opacity(0.7)).contentTransition(.numericText(value: Double(index.late.count)))
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(index.late.prefix(12)) { DayTaskRow(task: $0, desk: desk, index: index, key: "late-", showsDay: true) }
            if index.late.count > 12 { Text("\(index.late.count - 12) more").font(.footnote).foregroundStyle(Theme.graphite) }
            HStack(spacing: 8) {
                put("Bring to Today", .sun) { desk.move(index.late, to: index.today, modelContext, appModel) }
                if index.late.count > 1 { put("Spread Them Out", .calendarDays) { desk.spread(index.late, index, modelContext, appModel) } }
            }
            .padding(.top, 8)
        }
        .padding(16)
        .background(Theme.overdue.opacity(0.07), in: .rect(cornerRadius: WidgetMetrics.radius, style: .continuous))
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }

    private func put(_ title: LocalizedStringKey, _ glyph: Glyph, action: @escaping () -> Void) -> some View {
        Button { if !appModel.handsFull { action() } } label: {
            HStack(spacing: 7) { GlyphIcon(glyph, size: 17, weight: 2.1); Text(title).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.75) }
                .foregroundStyle(Theme.overdue)
                .padding(.horizontal, 13)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(Theme.overdue.opacity(0.11), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.pressable)
    }

    private func day(_ day: DueDay, _ echoes: [DueDay: [CalendarTask]], _ events: [DueDay: [PhoneEvent]]) -> some View {
        let tasks = index.tasks(day), isTarget = desk.drop?.day == day
        return VStack(alignment: .leading, spacing: 2) {
            DayTitle(day: day, today: index.today, count: tasks.count { !$0.isDone })
            ForEach(events[day] ?? []) { EventRow(event: $0) }
            ForEach(tasks + (echoes[day] ?? [])) { DayTaskRow(task: $0, desk: desk, index: index, key: "agenda-") }
            if tasks.isEmpty, events[day] == nil, echoes[day] == nil {
                Text("A free day. Hold here to add something").font(.subheadline).foregroundStyle(Theme.graphite).padding(.vertical, 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(isTarget ? 0 : 0)
        .background { if isTarget { RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.accentWash).padding(-9).transition(.opacity) } }
        .contentShape(.rect)
        .onDays(.day(day), in: desk, key: "agenda-\(day.string)")
        .agentPlace(.day(day))
    }

    private var given: some View {
        VStack(alignment: .leading, spacing: 2) {
            ShelfTitle("Assigned to You", count: assigned.count)
            ForEach(assigned) { item in
                Button { if !appModel.handsFull { appModel.open(item.row) } } label: { AssignedTaskRow(item: item, today: index.today).padding(.vertical, 8) }
                    .buttonStyle(.pressableRow)
            }
        }
    }

    private func rest(_ later: [CalendarTask]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ShelfTitle("Later", count: later.count)
            ForEach(later.prefix(60)) { DayTaskRow(task: $0, desk: desk, index: index, key: "later-", showsDay: true) }
        }
    }
}

/// "Today", "Tomorrow", "Thursday 24", and how much is left.
struct DayTitle: View {
    let day: DueDay
    let today: DueDay
    let count: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Group {
                switch today.days(to: day) {
                case 0: Text("Today")
                case 1: Text("Tomorrow")
                default: Text(verbatim: day.date().formatted(.dateTime.weekday(.wide).day()).localizedCapitalizedFirst)
                }
            }
            .font(.jfHeading3).foregroundStyle(Theme.ink)
            if count > 0 { Text(count, format: .number).font(.subheadline).monospacedDigit().foregroundStyle(Theme.graphite).contentTransition(.numericText(value: Double(count))) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A task on its day: ticked, opened, slid to tomorrow, held or carried.
struct DayTaskRow: View {
    let task: CalendarTask
    let desk: CalendarDesk
    let index: CalendarIndex
    let key: String
    var showsDay = false
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel

    var body: some View {
        let isHeld = appModel.dayCarry.tasks.contains { $0.id == task.id }
        CalendarTaskRow(block: task.block, page: task.page, due: task.due, today: index.today, showsDay: showsDay, isEcho: task.isEcho) {
            if !appModel.handsFull { desk.toggle(task.block, today: index.today, modelContext, appModel) }
        }
        .padding(.vertical, 8)
        .contentShape(.rect)
        .modifier(PutsOff(isOn: !task.isDone && !task.isEcho && task.due <= index.today) { desk.move([task], to: index.today.adding(days: 1), modelContext, appModel) })
        .onTapGesture { if !appModel.handsFull { appModel.open(task) } }
        .onDays(task, in: desk, key: key)
        .agentPlace(task.isEcho ? nil : .task(task.block.uuid, on: task.due))
        .opacity(isHeld ? 0.3 : task.isEcho ? 0.6 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityActions {
            if !task.isEcho, !task.isDone {
                if task.due != index.today { Button("Move to Today") { desk.move([task], to: index.today, modelContext, appModel) } }
                Button("Move to Tomorrow") { desk.move([task], to: index.today.adding(days: 1), modelContext, appModel) }
                Button("Pick a Day…") { desk.picking = task }
                Button("Remove Date") { desk.removeDate(task, modelContext, appModel) }
            }
            Button("Open Page") { appModel.open(task) }
        }
    }
}

/// Something of the phone's calendar: only looked at, and opened there.
struct EventRow: View {
    let event: PhoneEvent
    @Environment(AppModel.self) private var appModel

    var body: some View {
        Button { if !appModel.handsFull { PhoneEvents.shared.open(event) } } label: {
            HStack(spacing: Theme.Space.m) {
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(event.color).frame(width: 5, height: 32).frame(width: CalendarRowMetrics.lead)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: event.title).font(.jfBody).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.leading)
                    Text(verbatim: event.place ?? event.calendar).font(.jfSecondary).foregroundStyle(Theme.graphite).lineLimit(1)
                }
                Spacer(minLength: Theme.Space.s)
                Text(event.isAllDay ? String(localized: "All day") : ReminderFormat.label(for: ReminderTime(minutes: event.start))).font(.jfSecondary).monospacedDigit().foregroundStyle(Theme.ink)
            }
            .padding(.vertical, 8)
            .contentShape(.rect)
        }
        .buttonStyle(.pressableRow)
        .accessibilityHint(Text("Opens Calendar"))
    }
}

// MARK: - The year

struct CalendarYear: View {
    let desk: CalendarDesk
    let index: CalendarIndex
    let width: CGFloat
    @Environment(AppModel.self) private var appModel

    var body: some View {
        let year = desk.day.year, columns = width > 900 ? 6 : width > 560 ? 4 : 3, gap: CGFloat = width > 560 ? 28 : 18, side: CGFloat = width > 560 ? 28 : 14
        let item = ((width - CGFloat(columns - 1) * side) / CGFloat(columns)).rounded(.down)
        let echoes = index.echoes(from: DueDay(year: year, month: 1, day: 1), through: DueDay(year: year, month: 12, day: 31), withDaily: false)
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(item), spacing: side, alignment: .top), count: columns), spacing: gap) {
            ForEach(1...12, id: \.self) { number in
                let month = DueDay(year: year, month: number, day: 1)
                Button {
                    guard !appModel.handsFull else { return }
                    desk.go(to: number == index.today.month && year == index.today.year ? index.today : month)
                    desk.see(.month)
                } label: { MonthInDrops(month: month, index: index, echoes: echoes, width: item).contentShape(.rect) }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(Text(month.date(), format: .dateTime.month(.wide).year()))
            }
        }
        .id(year)
        .transition(.opacity)
    }
}
