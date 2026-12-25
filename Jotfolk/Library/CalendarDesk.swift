import EventKit
import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// What the calendar works with: the day looked at and how, everything that falls on each day,
// where it all is on the screen for a finger to find it, and what can be done with it. Whatever
// is moved can be put back for a few seconds.

// MARK: - What's on each day

struct CalendarTask: Identifiable {
    let block: Block
    let page: Page
    let due: DueDay
    let time: ReminderTime?
    /// How long it takes, when someone said so.
    let minutes: Int?
    let rule: RepeatRule?
    let isDone: Bool
    /// The project it lives in and its paint, as it wears it in Projects.
    let project: Page
    let paint: Gouache
    /// A day it will come back on, not the one it's on.
    var isEcho = false

    var id: String { block.uuid.uuidString + (isEcho ? due.string : "") }
    var title: String { CalendarTaskRow.text(of: block) }
    /// On the hours, what has no length of its own takes half an hour.
    var length: Int { minutes ?? 30 }

    func echo(on day: DueDay) -> CalendarTask {
        CalendarTask(block: block, page: page, due: day, time: time, minutes: minutes, rule: rule, isDone: false, project: project, paint: paint, isEcho: true)
    }
}

struct CalendarIndex {
    var today = DueDay.today()
    var days: [DueDay: [CalendarTask]] = [:]
    /// Still open from days gone, the oldest first.
    var late: [CalendarTask] = []
    /// The projects with something dated, the busiest first.
    var projects: [(page: Page, count: Int)] = []
    private var repeating: [CalendarTask] = []

    func tasks(_ day: DueDay) -> [CalendarTask] { days[day] ?? [] }

    func progress(_ days: some Sequence<DueDay>) -> (done: Int, total: Int) {
        var done = 0, total = 0
        for day in days { for task in tasks(day) { total += 1; if task.isDone { done += 1 } } }
        return (done, total)
    }

    /// The days what repeats comes back on, between two days.
    /// - Parameter withDaily: seen from far, what comes back every day would be everywhere.
    func echoes(from first: DueDay, through last: DueDay, withDaily: Bool = true) -> [DueDay: [CalendarTask]] {
        var found: [DueDay: [CalendarTask]] = [:]
        for task in repeating {
            guard let rule = task.rule, withDaily || (rule != .daily && rule != .weekdays) else { continue }
            for day in rule.days(after: max(task.due, today), from: first, through: last) { found[day, default: []].append(task.echo(on: day)) }
        }
        return found
    }

    @MainActor
    static func make(todos: [Block], only: UUID?, showsDone: Bool, today: DueDay) -> CalendarIndex {
        var index = CalendarIndex(today: today)
        var tops: [UUID: Page] = [:], counts: [UUID: (page: Page, count: Int)] = [:]
        for block in todos {
            guard let page = block.page, page.trashedAt == nil, !page.isTemplate, let due = block.dueDay else { continue }
            let top = tops[page.uuid] ?? page.top
            tops[page.uuid] = top
            counts[top.uuid, default: (top, 0)].count += block.isChecked ? 0 : 1
            guard only == nil || only == top.uuid, showsDone || !block.isChecked else { continue }
            let task = CalendarTask(block: block, page: page, due: due, time: block.reminderTime, minutes: block.plannedMinutes, rule: block.repeatRule,
                                    isDone: block.isChecked, project: top, paint: top.gouache)
            index.days[due, default: []].append(task)
            if !task.isDone, due < today { index.late.append(task) }
            if !task.isDone, task.rule != nil { index.repeating.append(task) }
        }
        // By the hour, then what has none; done tasks keep their place, so ticking moves nothing.
        func order(_ a: CalendarTask, _ b: CalendarTask) -> Bool {
            (a.time?.minutes ?? 9999, a.page.displayTitle, a.block.sortKey) < (b.time?.minutes ?? 9999, b.page.displayTitle, b.block.sortKey)
        }
        for day in index.days.keys { index.days[day]?.sort(by: order) }
        index.late.sort { $0.due == $1.due ? order($0, $1) : $0.due < $1.due }
        index.projects = counts.values.sorted { ($1.count, $0.page.displayTitle) < ($0.count, $1.page.displayTitle) }
        return index
    }
}

extension Page {
    /// The project it lives in: the page at the top of all those above it.
    fileprivate var top: Page {
        var top = self, steps = 0
        while let parent = top.parent, steps < 32 { top = parent; steps += 1 }
        return top
    }
}

/// Works it out again only when something changed.
@MainActor
final class CalendarReader {
    private var signature = 0
    private var index = CalendarIndex()

    func read(todos: [Block], only: UUID?, showsDone: Bool, today: DueDay) -> CalendarIndex {
        var hasher = Hasher()
        hasher.combine(today)
        hasher.combine(only)
        hasher.combine(showsDone)
        for block in todos {
            hasher.combine(block.uuid)
            hasher.combine(block.isChecked)
            hasher.combine(block.updatedAt)
            guard let page = block.page else { continue }
            hasher.combine(page.title)
            hasher.combine(page.trashedAt)
            hasher.combine(page.parent?.uuid)
            hasher.combine(page.top.icon)
        }
        let new = hasher.finalize()
        if new != signature {
            signature = new
            index = .make(todos: todos, only: only, showsDone: showsDone, today: today)
        }
        return index
    }
}

// MARK: - The phone's own events

/// Something in the phone's calendar. The app only shows it. Its agents look at the days they're asked
/// about, once the person has let them, and put one there only when they're told to.
struct PhoneEvent: Identifiable, Equatable {
    let id: String
    let title: String
    let place: String?
    let calendar: String
    let color: Color
    let date: Date
    let isAllDay: Bool
    /// Minutes since midnight, on the day it's shown on.
    let start: Int
    let end: Int
}

@MainActor
@Observable
final class PhoneEvents {
    static let shared = PhoneEvents()

    /// Asked for, and allowed by the phone.
    private(set) var isOn = false
    private(set) var isDenied = false
    private(set) var days: [DueDay: [PhoneEvent]] = [:]
    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private var middle: DueDay?
    @ObservationIgnored private var observer: (any NSObjectProtocol)?
    /// Goes up when what's in it may be another: the phone's own store can't be observed.
    private var changed = 0
    private static let key = "calendar.showsPhoneEvents"

    private init() {
        isOn = UserDefaults.standard.bool(forKey: Self.key) && EKEventStore.authorizationStatus(for: .event) == .fullAccess
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in
            MainActor.assumeIsolated {
                PhoneEvents.shared.changed += 1
                PhoneEvents.shared.read(again: true)
            }
        }
    }

    func set(_ on: Bool, around day: DueDay) async {
        if on {
            guard (try? await store.requestFullAccessToEvents()) == true else { isDenied = true; return }
            store.reset()
        }
        UserDefaults.standard.set(on, forKey: Self.key)
        isDenied = false
        withAnimation(Theme.Motion.standard) {
            isOn = on
            if on { read(around: day, again: true) } else { days = [:] }
        }
    }

    /// The two months around a day.
    func read(around day: DueDay? = nil, again: Bool = false) {
        guard isOn, let day = day ?? middle else { return }
        if !again, let middle, abs(CalendarDays.months(from: middle, to: day)) < 1 { return }
        middle = day
        let found = events(from: CalendarDays.month(of: day, adding: -1), before: CalendarDays.month(of: day, adding: 3))
        if found != days { days = found }
    }

    /// What's on each day from one to another, that one apart.
    private func events(from first: DueDay, before last: DueDay) -> [DueDay: [PhoneEvent]] {
        let calendar = Calendar.current, from = calendar.startOfDay(for: first.date()), to = calendar.startOfDay(for: last.date())
        var found: [DueDay: [PhoneEvent]] = [:]
        for event in store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: nil)) {
            guard let start = event.startDate, let finish = event.endDate else { continue }
            // One that lasts several days is on each of them.
            var on = DueDay(max(start, from))
            let last = DueDay(max(start, finish.addingTimeInterval(-1)))
            var steps = 0
            while on <= last, on.date() < to, steps < 62 {
                let midnight = calendar.startOfDay(for: on.date())
                let from = max(0, Int(start.timeIntervalSince(midnight) / 60)), to = min(24 * 60, Int(finish.timeIntervalSince(midnight) / 60))
                found[on, default: []].append(PhoneEvent(
                    id: (event.eventIdentifier ?? event.title ?? "") + on.string + String(from), title: event.title ?? String(localized: "Event"), place: event.location.flatMap { $0.isEmpty ? nil : $0 },
                    calendar: event.calendar?.title ?? "", color: (event.calendar?.cgColor).map { Color(cgColor: $0) } ?? Theme.graphite, date: start,
                    isAllDay: event.isAllDay || to - from >= 24 * 60, start: from, end: max(to, from + 15)))
                on = on.adding(days: 1)
                steps += 1
            }
        }
        for day in found.keys { found[day]?.sort { ($0.isAllDay ? 0 : 1, $0.start, $0.title) < ($1.isAllDay ? 0 : 1, $1.start, $1.title) } }
        return found
    }

    // MARK: For the agents

    /// Whether the person lets their agents look at it, which takes what's on those days to the AI.
    var agentsMayLook: Bool {
        get { UserDefaults.standard.bool(forKey: Preferences.Key.agentsSeeCalendar) }
        set { UserDefaults.standard.set(newValue, forKey: Preferences.Key.agentsSeeCalendar) }
    }

    /// The phone's own leave, asked for the first time.
    private func isLetIn() async -> Bool {
        #if DEBUG
        if isPretend { return true }
        #endif
        if EKEventStore.authorizationStatus(for: .event) == .fullAccess { return true }
        guard (try? await store.requestFullAccessToEvents()) == true else { return false }
        store.reset()
        return true
    }

    /// What there is from one day to another, both of them in; `nil` when the phone doesn't let it.
    func look(from: DueDay, to: DueDay) async -> [DueDay: [PhoneEvent]]? {
        guard await isLetIn() else { return nil }
        #if DEBUG
        if isPretend { return days.filter { $0.key >= from && $0.key <= to } }
        #endif
        return events(from: from, before: to.adding(days: 1))
    }

    /// Something to put there.
    struct New {
        var title: String
        var start: Date
        var end: Date
        var isAllDay = false
        var place: String?
        var notes: String?
        var repeats: EKRecurrenceFrequency?
        /// Minutes before it to be told.
        var alert: Int?
    }

    /// Puts it where the phone puts new ones, and answers the name it has there; `nil` when the phone
    /// doesn't let it.
    func add(_ new: New) async throws -> String? {
        guard await isLetIn() else { return nil }
        #if DEBUG
        if isPretend { pretended.insert(new.title); return new.title }
        #endif
        let event = EKEvent(eventStore: store)
        event.calendar = store.defaultCalendarForNewEvents
        event.title = new.title
        event.startDate = new.start
        event.endDate = new.end
        event.isAllDay = new.isAllDay
        event.location = new.place
        event.notes = new.notes
        if let every = new.repeats { event.recurrenceRules = [EKRecurrenceRule(recurrenceWith: every, interval: 1, end: nil)] }
        if let alert = new.alert { event.alarms = [EKAlarm(relativeOffset: -Double(alert) * 60)] }
        try store.save(event, span: .thisEvent, commit: true)
        changed += 1
        read(again: true)
        return event.eventIdentifier
    }

    /// Whether one put there is still there.
    func has(_ id: String) -> Bool {
        #if DEBUG
        if isPretend { return pretended.contains(id) }
        #endif
        return changed >= 0 && EKEventStore.authorizationStatus(for: .event) == .fullAccess && store.event(withIdentifier: id) != nil
    }

    /// Takes away one the agents put, with those it repeats as.
    func remove(_ id: String) {
        #if DEBUG
        if isPretend { pretended.remove(id); return }
        #endif
        guard let event = store.event(withIdentifier: id) else { return }
        try? store.remove(event, span: .futureEvents, commit: true)
        changed += 1
        read(again: true)
    }

    /// The phone's own Calendar, at a moment.
    func open(at date: Date) {
        if let url = URL(string: "calshow:\(Int(date.timeIntervalSinceReferenceDate))") { UIApplication.shared.open(url) }
    }

    /// In the phone's own Calendar, on its day.
    func open(_ event: PhoneEvent) { open(at: event.date) }

    #if DEBUG
    @ObservationIgnored private var isPretend = false
    private var pretended: Set<String> = []

    /// Screenshots: a few events nobody has.
    func pretend(today: DueDay) {
        func event(_ title: String, _ color: Color, _ start: Int, _ end: Int, allDay: Bool = false) -> PhoneEvent {
            PhoneEvent(id: title, title: title, place: nil, calendar: "Personal", color: color, date: .now, isAllDay: allDay, start: start, end: end)
        }
        isOn = true
        isPretend = true
        days = [today: [event("Cumpleaños de Marta", .orange, 0, 1440, allDay: true), event("Comida con Luis", .blue, 14 * 60, 15 * 60 + 30)],
                today.adding(days: 2): [event("Vuelo a Madrid", .purple, 9 * 60 + 20, 11 * 60)], today.adding(days: 4): [event("Navidad", .red, 0, 1440, allDay: true)]]
        middle = today
    }
    #endif
}

// MARK: - The desk

/// Where something would go if it were let go.
struct DayDrop: Equatable {
    var day: DueDay
    /// On the hours; without it, it keeps the one it has.
    var time: ReminderTime?
    /// Among what has no hour.
    var takesTimeOff = false
}

/// Where the days, the hours and the tasks are, for a finger to find them. Never observed.
@MainActor
final class DayMap {
    enum Place {
        case day(DueDay)
        /// From this minute on, this tall each hour.
        case hours(DueDay, first: Int, tall: CGFloat)
        case untimed(DueDay)
    }

    var places: [String: (place: Place, frame: CGRect)] = [:]
    var tasks: [String: (task: CalendarTask, frame: CGRect)] = [:]
    var busy: [String: CGRect] = [:]

    private func size(_ frame: CGRect) -> CGFloat { frame.width * frame.height }

    func task(at point: CGPoint) -> (task: CalendarTask, frame: CGRect)? {
        tasks.values.filter { $0.frame.contains(point) }.min { size($0.frame) < size($1.frame) }
    }

    func place(at point: CGPoint) -> (place: Place, frame: CGRect)? {
        places.values.filter { $0.frame.contains(point) }.min { size($0.frame) < size($1.frame) }
    }

    func drop(at point: CGPoint) -> DayDrop? {
        guard let found = place(at: point) else { return nil }
        switch found.place {
        case .day(let day): return DayDrop(day: day)
        case .untimed(let day): return DayDrop(day: day, takesTimeOff: true)
        case .hours(let day, let first, let tall): return DayDrop(day: day, time: .snapped(minutes: Double(first) + Double((point.y - found.frame.minY) / tall) * 60))
        }
    }
}

/// A task about to be written.
struct TaskDraft: Identifiable {
    let id = UUID()
    var day: DueDay?
    var time: ReminderTime?
    /// It's a reminder: it needs its hour.
    var isReminder = false
}

/// What's in the hand over the calendar.
@MainActor
@Observable
final class DayCarry {
    var tasks: [CalendarTask] = []
    /// On the screen. Only the layer that draws what's carried reads it.
    var finger = CGPoint.zero
    var isLeaving = false
    var isOn: Bool { !tasks.isEmpty }
}

@MainActor
@Observable
final class CalendarDesk {
    /// How it's seen, kept for the next time.
    private(set) var mode: CalendarMode
    /// The day looked at.
    private(set) var day = DueDay.today()
    /// Which way it last went: closer or further, and forward or back.
    private(set) var isCloser = true
    private(set) var isForward = true
    /// Only what's in this project.
    var only: UUID?
    var draft: TaskDraft?
    /// The task whose day is being picked in a calendar.
    var picking: CalendarTask?
    /// Where what's carried would go.
    var drop: DayDrop?
    /// The hours before the first thing of the day.
    var showsEarly = false
    @ObservationIgnored let map = DayMap()
    @ObservationIgnored let reader = CalendarReader()
    /// The pages of days, weeks and months are counted from here.
    @ObservationIgnored let anchor = DueDay.today()
    private static let key = "calendar.mode"

    init() {
        // Whoever had the month before has it still.
        mode = UserDefaults.standard.string(forKey: Self.key).flatMap(CalendarMode.init) ?? (UserDefaults.standard.bool(forKey: "calendar.showsMonth") ? .month : .agenda)
    }

    func see(_ new: CalendarMode) {
        guard new != mode else { return }
        let all = CalendarMode.allCases
        isCloser = all.firstIndex(of: new)! < all.firstIndex(of: mode)!
        withAnimation(Theme.Motion.lively) { mode = new }
        UserDefaults.standard.set(new.rawValue, forKey: Self.key)
    }

    func go(to new: DueDay) {
        guard new != day else { return }
        isForward = new > day
        withAnimation(Theme.Motion.lively) { day = new }
    }

    /// The next or the previous week, month or year.
    func turn(_ step: Int, today: DueDay) {
        switch mode {
        case .agenda: go(to: day.adding(days: step))
        case .week: go(to: day.adding(days: 7 * step))
        case .month, .year:
            let month = CalendarDays.month(of: day, adding: step * (mode == .month ? 1 : 12))
            go(to: month == CalendarDays.month(of: today) ? today : CalendarDays.same(day.day, in: month))
        }
    }

    // MARK: Doing

    private func settle(_ tasks: [CalendarTask]) {
        if tasks.contains(where: { $0.block.reminderTime != nil || $0.time != nil }) { ReminderScheduler.shared.refreshSoon() }
    }

    /// Does something to when tasks are, with a way back.
    private func change(_ words: LocalizedStringResource, _ tasks: [CalendarTask], _ context: ModelContext, _ appModel: AppModel, _ body: (PageRepository, CalendarTask) -> Void) {
        let repository = PageRepository(context: context), tasks = tasks.filter { PageRights($0.page).canEdit }
        guard !tasks.isEmpty else {
            appModel.undo.offer("You can only look at this page", button: "OK") {}
            return
        }
        let before = repository.rememberWhen(tasks.map(\.block))
        withAnimation(Theme.Motion.lively) { for task in tasks { body(repository, task) } }
        settle(tasks)
        appModel.undo.offer(words) { [weak self] in
            repository.putBack(when: before)
            self?.settle(tasks)
        }
    }

    private func name(_ day: DueDay) -> String { DueFormat.label(for: day) }

    func move(_ tasks: [CalendarTask], to drop: DayDrop, _ context: ModelContext, _ appModel: AppModel) {
        let moved = tasks.filter { $0.due != drop.day || (drop.time != nil && $0.time != drop.time) || (drop.takesTimeOff && $0.time != nil) }
        guard !moved.isEmpty else { return }
        let when = drop.time.map { "\(name(drop.day)), \(ReminderFormat.label(for: $0))" } ?? name(drop.day)
        change("\(moved.count) tasks moved to \(when)", moved, context, appModel) { repository, task in
            repository.setDue(task.block, drop.day)
            if let time = drop.time { repository.setReminder(task.block, time) }
            if drop.takesTimeOff { repository.setReminder(task.block, nil) }
        }
        if drop.time != nil { Task { _ = await ReminderScheduler.shared.ensureAuthorization() } }
    }

    func move(_ tasks: [CalendarTask], to day: DueDay, _ context: ModelContext, _ appModel: AppModel) {
        move(tasks, to: DayDrop(day: day), context, appModel)
    }

    /// The late ones over the next days, each on the one with least to do.
    func spread(_ tasks: [CalendarTask], _ index: CalendarIndex, _ context: ModelContext, _ appModel: AppModel) {
        let days = LateSpread.days(for: tasks.count, load: index.days.mapValues { $0.count { !$0.isDone } }, today: index.today)
        let places = Dictionary(zip(tasks.map(\.block.uuid), days)) { first, _ in first }
        change("\(tasks.count) tasks spread over the next days", tasks, context, appModel) { repository, task in
            if let day = places[task.block.uuid] { repository.setDue(task.block, day) }
        }
    }

    func setTime(_ task: CalendarTask, _ time: ReminderTime?, _ context: ModelContext, _ appModel: AppModel) {
        change(time.map { "Set for \(ReminderFormat.label(for: $0))" } ?? "Time removed", [task], context, appModel) { $0.setReminder($1.block, time) }
        if time != nil { Task { _ = await ReminderScheduler.shared.ensureAuthorization() } }
    }

    func setMinutes(_ task: CalendarTask, _ minutes: Int, _ context: ModelContext, _ appModel: AppModel) {
        change("Takes \(CalendarFormat.length(minutes))", [task], context, appModel) { $0.setPlannedMinutes($1.block, minutes) }
    }

    func setRepeat(_ task: CalendarTask, _ rule: RepeatRule?, _ context: ModelContext, _ appModel: AppModel) {
        change(rule.map { "\(RepeatFormat.label(for: $0))" } ?? "Doesn't repeat", [task], context, appModel) { $0.setRepeat($1.block, rule) }
    }

    func setPriority(_ task: CalendarTask, _ priority: TaskPriority?, _ context: ModelContext, _ appModel: AppModel) {
        change(priority?.title ?? "No Priority", [task], context, appModel) { $0.setPriority($1.block, priority) }
    }

    func removeDate(_ task: CalendarTask, _ context: ModelContext, _ appModel: AppModel) {
        change("Date removed", [task], context, appModel) { $0.setDue($1.block, nil) }
    }

    func toggle(_ block: Block, today: DueDay, _ context: ModelContext, _ appModel: AppModel) {
        let repository = PageRepository(context: context), wasOpen = DayProgress.isOpenToday(block, today: today)
        let before = repository.rememberWhen([block]), comesBack = !block.isChecked && block.repeatRule != nil
        withAnimation(Theme.Motion.lively) { repository.toggleDone(block, today: today) }
        DayProgress.didToggle(block, wasOpenToday: wasOpen, today: today)
        if block.reminderTime != nil { ReminderScheduler.shared.refreshSoon() }
        // It isn't crossed out but gone to its next day, which says nothing by itself.
        if comesBack, let next = block.dueDay { appModel.undo.offer("Done. It comes back: \(name(next))") { repository.putBack(when: before) } }
    }
}

enum CalendarFormat {
    /// "45 min", "1 h", "1 h 30 min".
    static func length(_ minutes: Int) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }

    /// "21 – 27 Dec".
    static func week(_ days: [DueDay]) -> String {
        guard let first = days.first?.date(), let last = days.last?.date() else { return "" }
        return (first..<last).formatted(.interval.day().month(.abbreviated))
    }
}

// MARK: - Where things are

extension View {
    /// Says where a day, or its hours, are.
    func onDays(_ place: DayMap.Place, in desk: CalendarDesk, key: String) -> some View {
        modifier(DaySpot(desk: desk, key: key) { desk.map.places[key] = ($0 == .null ? nil : (place, $0)) })
    }

    /// Says where a task is.
    func onDays(_ task: CalendarTask, in desk: CalendarDesk, key: String) -> some View {
        modifier(DaySpot(desk: desk, key: key + task.id) { desk.map.tasks[key + task.id] = ($0 == .null ? nil : (task, $0)) })
    }

    /// Has gestures of its own.
    func busyOnDays(_ key: String, in desk: CalendarDesk) -> some View {
        modifier(DaySpot(desk: desk, key: key) { desk.map.busy[key] = $0 == .null ? nil : $0 })
    }
}

private struct DaySpot: ViewModifier {
    let desk: CalendarDesk
    let key: String
    let say: (CGRect) -> Void

    /// Not a value, so writing in it never draws anything.
    @MainActor
    private final class Place { var frame: CGRect? }
    @State private var place = Place()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("days")) } action: { frame in
                place.frame = frame
                say(frame)
            }
            .onAppear { if let frame = place.frame { say(frame) } }
            .onDisappear { say(.null) }
            // The same place, about another task or day.
            .onChange(of: key) { if let frame = place.frame { say(frame) } }
    }
}
