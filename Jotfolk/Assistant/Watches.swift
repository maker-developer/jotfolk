import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// What the agents see to by themselves: each time something happens in the pages, the one they told
/// does what they said, with the app open (`WatchNote`). Here it's noticed, it waits until the person has
/// finished with it, and it goes. Its thread says why it went.
@MainActor
final class Watches {
    static let shared = Watches()

    let kept = NoteKeeper<WatchNote>(key: "agents.watches")
    /// What has happened and hasn't been seen to. On the device: closing the app doesn't lose it.
    private var desk = WatchDesk()
    private var defaults: UserDefaults?
    private var observers: [NSObjectProtocol] = []
    private var round: Task<Void, Never>?
    private var isHushed = false
    /// Those that couldn't go, by their agent: not again until then.
    private var rests: [UUID: Date] = [:]

    private static let deskKey = "agents.watches.desk"
    /// How long a page that's open on the screen has to be left alone for, and how long the other
    /// devices are given to say they've seen the same.
    private static let onScreen: TimeInterval = 90, others = Duration.seconds(8)

    private var all: [WatchNote.Watch] { kept.note.watches }
    private var space: AccountSpace? { AccountSpaces.shared.current }

    /// An account opens, or closes.
    func use(userID: String?, defaults: UserDefaults?, context: ModelContext?) {
        observers.forEach(NotificationCenter.default.removeObserver)
        round?.cancel()
        round = nil
        rests = [:]
        kept.use(userID: userID, defaults: defaults)
        self.defaults = defaults
        desk = defaults?.data(forKey: Self.deskKey).flatMap { try? JSONDecoder().decode(WatchDesk.self, from: $0) } ?? WatchDesk()
        guard let context else { return observers = [] }
        observers = [
            NotificationCenter.default.addObserver(forName: ModelContext.willSave, object: context, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.saw() }
            },
            NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.wake() }
            },
        ]
    }

    // MARK: Noticing

    /// What the person was writing is saved as theirs before an agent writes anything.
    func settle(_ context: ModelContext) {
        guard !isHushed, context.hasChanges, all.contains(where: { $0.cause != .late }) else { return }
        try? context.save()
    }

    /// What an agent has done is saved without any of them being told of it: they'd never end.
    func hushed(_ save: () -> Void) {
        let was = isHushed
        isHushed = true
        save()
        isHushed = was
    }

    /// Something of the person's is being saved.
    private func saw() {
        guard !isHushed, !all.isEmpty, let context = space?.container.mainContext else { return }
        let seen = WatchEyes.look(at: context, for: all)
        guard !seen.isEmpty else { return }
        for one in seen { desk.notice(one.thing, for: one.watch, at: .now) }
        keep()
        stir()
    }

    /// The app is in front, or it's another day: the to-dos that are late by now, once it's known what
    /// was done on the other devices.
    func wake() {
        guard !all.isEmpty, let space else { return }
        stir()
        Task {
            await space.sync.refresh()
            for one in WatchEyes.late(in: space.container.mainContext, for: all) where one.key.map(kept.note.isClaimed) == false { desk.notice(one.thing, for: one.watch, key: one.key, at: .now) }
            keep()
            stir()
        }
    }

    /// Those that are late already when it's asked for aren't news: it's for the ones to come.
    func set(_ new: WatchNote.Watch) -> Bool {
        var isIn = false
        kept.change { note in
            isIn = note.add(new)
            guard isIn, new.cause == .late, let context = space?.container.mainContext else { return }
            note.claim(WatchEyes.late(in: context, for: [new]).compactMap(\.key), by: AppSense.device)
        }
        return isIn
    }

    private func keep() { defaults?.set(try? JSONEncoder().encode(desk), forKey: Self.deskKey) }

    // MARK: Going

    /// Looks now and then while there's something waiting.
    private func stir() {
        guard round == nil, !desk.items.isEmpty else { return }
        round = Task { [weak self] in
            while let self, !Task.isCancelled, !self.desk.items.isEmpty {
                let isFresh = self.desk.items.contains { $0.touched.timeIntervalSinceNow > -120 }
                try? await Task.sleep(for: .seconds(isFresh ? 4 : 30))
                guard !Task.isCancelled else { return }
                await self.turn()
            }
            if !Task.isCancelled { self?.round = nil }
        }
    }

    private func turn() async {
        guard let next = next(isAway: false) else { return }
        // Seen on every device: the first to say so does it.
        let keys = next.items.compactMap(\.key)
        var items = next.items
        if !keys.isEmpty {
            kept.change { $0.claim(keys, by: AppSense.device) }
            try? await Task.sleep(for: Self.others)
            items = items.filter { $0.key.map { kept.note.isClaimed($0, by: AppSense.device) } ?? true }
            desk.drop(next.items.filter { !items.contains($0) })
            keep()
            guard !items.isEmpty, isFree(next.watch.agent) else { return }
        }
        await go(next.watch, items, isAway: false)
    }

    /// The app leaves the front: whatever they were at, they've left it. The agents that work on the server
    /// go now; Jot, who works here, when it's back.
    func leave() {
        round?.cancel()
        round = nil
        #if os(iOS)
        guard desk.items.contains(where: { item in item.key == nil && all.contains { $0.id == item.watch && $0.agent != nil } }) else { return }
        let app = UIApplication.shared
        var time = UIBackgroundTaskIdentifier.invalid
        func end() { app.endBackgroundTask(time); time = .invalid }
        time = app.beginBackgroundTask { MainActor.assumeIsolated { end() } }
        Task {
            while time != .invalid, let next = next(isAway: true) { await go(next.watch, next.items, isAway: true) }
            if time != .invalid { end() }
        }
        #endif
    }

    private func next(isAway: Bool) -> (watch: WatchNote.Watch, items: [WatchDesk.Item])? {
        guard let space else { return nil }
        let repository = PageRepository(context: space.container.mainContext), open = Set(space.allAppModels.compactMap(\.visiblePageID))
        defer { keep() }
        return desk.next(all, at: .now, isAway: isAway, isFree: { isAway && $0 == nil ? false : isFree($0) }) { watch, item in
            // They may still be at it.
            if !isAway, open.contains(item.thing), item.touched.timeIntervalSinceNow > -Self.onScreen { return .notYet }
            return WatchEyes.state(of: item.thing, for: watch, in: repository)
        }
    }

    /// It's at nothing else, it waits for nothing from them, and they aren't talking with it.
    private func isFree(_ agent: UUID?) -> Bool {
        guard let app = space?.appModel, !JotCall.shared.isOn, rests[agent ?? AgentStage.jot].map({ $0 < .now }) ?? true else { return false }
        let partner = app.partner(agent), last: Date?
        if let agent {
            guard partner.agent != nil else { return false }
            last = AgentsStore.shared.latest[agent]?.finishedAt
        } else {
            guard Crew.shared.hasJot, Crew.shared.jotLimit.map({ app.assistant.usageLedger.total(on: .today()).total < $0 }) ?? true else { return false }
            last = app.assistant.messages.last?.finishedAt
        }
        if app.stage.showsThread(of: partner.id), let last, last.timeIntervalSinceNow > -30 { return false }
        return !partner.isWorking && partner.request == nil && partner.question == nil
    }

    private func go(_ watch: WatchNote.Watch, _ items: [WatchDesk.Item], isAway: Bool) async {
        guard let space else { return }
        let context = space.container.mainContext, repository = PageRepository(context: context), things = items.map(\.thing)
        let news = WatchEyes.news(watch, things, in: repository), told = WatchEyes.told(watch, things, in: repository)
        desk.take(items, by: watch.agent, at: .now)
        keep()
        #if DEBUG
        if JotScript.isOn { print("WATCH \(watch.cause.rawValue) → \(news.words) | \(told)") }
        #endif
        guard let id = watch.agent else { return space.appModel.assistant.send(watch.order, openPageID: nil, aside: told, news: news, context: context) }
        guard let agent = AgentsStore.shared.agents.first(where: { $0.id == id }) else { return }
        do {
            // What it goes for has to be there for it.
            await space.sync.refresh()
            try await AgentsStore.shared.goByItself(agent, told + "\n" + watch.order, news, isAway: isAway)
        } catch {
            // Without a network it tries again in a while; with its day used up, much later.
            desk.putBack(items, of: id)
            rests[id] = .now.addingTimeInterval(error is AgentsStore.Spent ? 3_600 : 300)
            keep()
            stir()
        }
    }
}

#if DEBUG
extension Watches {
    /// `-watchPlay`: does what the person would, without saving it, to see it noticed.
    func play() {
        guard let space = AccountSpaces.shared.current else { return }
        let repository = PageRepository(context: space.container.mainContext)
        Task {
            for _ in 0..<200 where kept.note.watches.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
            try? await Task.sleep(for: .seconds(6))
            let home = repository.livePages().first { $0.title == "Reuniones" }
            let page = repository.createPage(title: "Reunión con Marta", parent: home)
            print("PLAYED a page in \(home?.title ?? "?")")
            try? await Task.sleep(for: .seconds(45))
            repository.setDue(repository.appendBlock(to: page, type: .todo, text: "Enviar el acta"), DueDay.today().adding(days: -1))
            try? repository.context.save()
            print("PLAYED a late to-do")
            wake()
            try? await Task.sleep(for: .seconds(30))
            _ = repository.createPage(title: "Otra", parent: home)
            print("PLAYED another page")
        }
    }
}
#endif

// MARK: - In words

extension WatchNote.Watch {
    /// When it goes: “When there's a new row in “Gastos””.
    @MainActor
    var when: String {
        let page = place.flatMap { id in AccountSpaces.shared.current.flatMap { PageRepository(context: $0.container.mainContext).page(with: id) } }
        let name = page?.displayTitle ?? name
        return switch cause {
        case .late: place == nil ? String(localized: "When a to-do is late") : String(localized: "When a to-do in “\(name)” is late")
        case .done: place == nil ? String(localized: "When you finish a to-do") : String(localized: "When you finish a to-do in “\(name)”")
        case .row: String(localized: "When there's a new row in “\(name)”")
        case .page: String(localized: "When there's a new page in “\(name)”")
        case .change: String(localized: "When “\(name)” changes")
        }
    }
}

extension WatchNews {
    /// Why it went, in a line of its thread.
    var words: String {
        let place = place ?? ""
        if count == 1, let thing = things.first {
            return switch cause {
            case .late: String(localized: "“\(thing)” is late")
            case .done: String(localized: "You finished “\(thing)”")
            case .row, .page: String(localized: "New in “\(place)”: \(thing)")
            case .change: String(localized: "“\(thing)” has changed in “\(place)”")
            }
        }
        return switch cause {
        case .late: String(localized: "\(count) to-dos are late")
        case .done: String(localized: "You finished \(count) to-dos")
        case .row: String(localized: "\(count) new rows in “\(place)”")
        case .page: String(localized: "\(count) new pages in “\(place)”")
        case .change: count == 1 ? String(localized: "“\(place)” has changed") : String(localized: "\(count) changes in “\(place)”")
        }
    }
}

/// Why an agent went to work by itself, where the person's words would be.
struct NewsLine: View {
    let news: WatchNews
    let onOpen: (UUID) -> Void

    var body: some View {
        Button { news.page.map(onOpen) } label: {
            Text(verbatim: news.words).font(.jfLabel).foregroundStyle(Theme.graphite)
                .lineLimit(2).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, Theme.Space.xs)
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .disabled(news.page == nil)
    }
}

/// What an agent does by itself, in its details: when, and what. It goes with a touch.
struct WatchCard: View {
    let agent: UUID?

    private var watches: [WatchNote.Watch] { Watches.shared.kept.note.watches(of: agent) }

    var body: some View {
        if !watches.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("By Itself").font(.jfLabel).foregroundStyle(Theme.graphite).padding(.horizontal, Theme.Space.l).padding(.top, Theme.Space.m).accessibilityAddTraits(.isHeader)
                ForEach(watches) { watch in
                    HStack(alignment: .top, spacing: Theme.Space.s) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: watch.when).font(.jfBody).foregroundStyle(Theme.ink)
                            Text(verbatim: watch.order).font(.jfLabel).foregroundStyle(Theme.graphite)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                        Button { Watches.shared.kept.change { $0.erase(watch.id) } } label: {
                            GlyphIcon(.close, size: 14, weight: 2).foregroundStyle(Theme.graphite)
                                .frame(width: Theme.Control.touch, height: Theme.Control.touch)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.pressable)
                        .padding(.vertical, -Theme.Space.s)
                        .accessibilityLabel(Text("Don't do this any more"))
                    }
                    .padding(.leading, Theme.Space.l)
                    .padding(.trailing, Theme.Space.xs)
                    .padding(.vertical, Theme.Space.m)
                    .transition(.opacity)
                }
            }
            .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
            .animation(Theme.Motion.standard, value: watches)
        }
    }
}
