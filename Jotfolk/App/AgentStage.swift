import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// Where agents are seen working. An agent is a cursor over the whole window, and it goes to the
// real place of what it's doing: the page it reads, the line it writes, the day it puts a task
// on. If that isn't on screen the app opens it, as the person would; if the person touches the
// screen, it's theirs again and the agent goes on by itself.

// MARK: - Where things are

/// The things on screen an agent can go to. They say who they are and nothing else: where they
/// are is asked only while an agent needs it, so scrolling costs nothing.
@MainActor
final class AnchorMap {
    private var views: [AgentPlace: NSHashTable<UIView>] = [:]

    func add(_ view: UIView, _ place: AgentPlace) {
        let known = views[place] ?? NSHashTable.weakObjects()
        known.add(view)
        views[place] = known
    }

    func remove(_ view: UIView, _ place: AgentPlace) {
        views[place]?.remove(view)
        if views[place]?.allObjects.isEmpty ?? true { views[place] = nil }
    }

    /// Its frame in the window. The same day can be in two months: the one in sight wins.
    func frame(_ place: AgentPlace) -> CGRect? {
        var best: (frame: CGRect, seen: CGFloat)?
        for view in views[place]?.allObjects ?? [] {
            guard let window = view.window else { continue }
            let frame = view.convert(view.bounds, to: nil), part = frame.intersection(window.bounds)
            let seen = part.isNull ? 0 : part.width * part.height + 0.001
            if best == nil || seen > best!.seen { best = (frame, seen) }
        }
        return best?.frame
    }

    /// The blocks of a page in sight, from top to bottom.
    func blocks(of page: UUID, in bounds: CGRect) -> [AgentPlace] {
        views.keys.compactMap { place -> (AgentPlace, CGFloat)? in
            guard case .block(_, page) = place, let frame = frame(place), bounds.contains(CGPoint(x: bounds.midX, y: frame.minY + 6)) else { return nil }
            return (place, frame.minY)
        }
        .sorted { $0.1 < $1.1 }.map(\.0)
    }

    var window: UIWindow? { views.values.lazy.compactMap { $0.allObjects.first { $0.window != nil }?.window }.first }
}

private struct AgentAnchor: UIViewRepresentable {
    let place: AgentPlace
    let anchors: AnchorMap

    final class Spot: UIView { var place: AgentPlace? }

    func makeUIView(context: Context) -> Spot {
        let view = Spot()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: Spot, context: Context) {
        guard view.place != place else { return }
        if let old = view.place { anchors.remove(view, old) }
        view.place = place
        anchors.add(view, place)
    }

    static func dismantleUIView(_ view: Spot, coordinator: ()) { view.removeFromSuperview() }
}

private struct AgentPlaceModifier: ViewModifier {
    let place: AgentPlace?
    @Environment(AppModel.self) private var appModel: AppModel?

    func body(content: Content) -> some View {
        content.background { if let place, let appModel { AgentAnchor(place: place, anchors: appModel.stage.anchors).allowsHitTesting(false).accessibilityHidden(true) } }
    }
}

extension View {
    /// What this is, for an agent that has to go to it.
    func agentPlace(_ place: AgentPlace?) -> some View { modifier(AgentPlaceModifier(place: place)) }
}

// MARK: - An agent out at work

@MainActor
@Observable
final class AgentActor: Identifiable {
    let id: UUID
    let name: String
    let look: CursorLook
    fileprivate(set) var mood = CursorMood.calm
    /// Over the window; else it's only a face in its thread.
    fileprivate(set) var isOut = false
    /// What it's doing, said for a moment beside it.
    fileprivate(set) var tag: String?
    @ObservationIgnored let motion = CursorMotion()
    @ObservationIgnored fileprivate var place: AgentPlace?

    init(id: UUID, name: String, look: CursorLook) {
        self.id = id
        self.name = name
        self.look = look
    }
}

// MARK: - The stage

@MainActor
@Observable
final class AgentStage {
    /// What the strip over the app says while the thread isn't in sight.
    struct Strip: Equatable {
        enum State { case working, asking, done, failed }
        var agent: UUID
        var state: State
        var line: String
    }

    private enum Act {
        /// `makes`: it's going to make something, as the + does.
        case go([AgentPlace], CursorMood, String?, makes: Bool = false)
        case write([UUID], in: UUID)
        case end(Strip.State, String, stays: Bool)
    }

    /// Jot itself, which isn't on the agents' server.
    nonisolated static let jot = UUID(uuid: (0x4A, 0x4F, 0x54, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, 1))

    private(set) var actors: [AgentActor] = []
    private(set) var strip: Strip?
    /// The app goes where the agent goes, until the person touches it.
    private(set) var isFollowing = true
    /// It was at work when the app opened: it doesn't take the person anywhere unless they go to it.
    @ObservationIgnored private var isResumed = false
    @ObservationIgnored let anchors = AnchorMap()
    @ObservationIgnored let buttons = ButtonMap()
    @ObservationIgnored weak var app: AppModel?
    /// Blocks whose words are still to be written by the cursor.
    @ObservationIgnored private(set) var unwritten: Set<UUID> = []
    /// The bars at the foot of what's on screen, for the drop to stand over them.
    var feet: [UUID: CGFloat] = [:]
    /// The project it was asked from: it works there, and the person stays where they are. Its files
    /// change in front of them; whatever else it does, nobody is taken anywhere.
    @ObservationIgnored var base: UUID?
    /// Pages the agent opened by itself: being on screen doesn't make them the person's.
    @ObservationIgnored private(set) var opened: Set<UUID> = []
    @ObservationIgnored var stripFrame = CGRect.zero
    @ObservationIgnored private var editors: [UUID: WeakEditor] = [:]
    @ObservationIgnored private var queues: [UUID: [Act]] = [:]
    @ObservationIgnored private var runners: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var stripFading: Task<Void, Never>?
    /// Waiting for the person to be done with their hands, to lead again.
    @ObservationIgnored private var resting: Task<Void, Never>?
    @ObservationIgnored private var lastTouch = Date.distantPast

    private struct WeakEditor { weak var value: PageEditor? }

    /// Over a web page there's only whoever is on it, and only while it is: not over what the person
    /// has to fill in, nor those that work in the notes behind.
    func isSeen(_ actor: AgentActor) -> Bool {
        let browser = JotBrowser.shared
        // A helper has no place in the app: it's seen on the page it's on.
        if helpers.contains(actor.id) { return browser.size == .whole && !browser.showsTabs && browser.front?.worker == actor.id }
        guard browser.size == .whole else { return true }
        return !browser.showsTabs && browser.line != nil && browser.front.flatMap(browser.hand(on:))?.id == actor.id
    }

    /// Those Jot has called for a job: on their pages, and nowhere else.
    private(set) var helpers: Set<UUID> = []

    func join(_ id: UUID, name: String, look: CursorLook) {
        guard actor(id) == nil else { return }
        let new = AgentActor(id: id, name: name, look: look)
        new.mood = .reading
        new.isOut = true
        helpers.insert(id)
        actors.append(new)
    }

    func part(_ id: UUID) {
        helpers.remove(id)
        actors.removeAll { $0.id == id }
    }

    /// How far down the thread is seen: where its field begins. Below it there's nothing to stand on.
    var threadFloor: CGFloat?

    private func actor(_ id: UUID) -> AgentActor? { actors.first { $0.id == id } }

    /// The thread is on screen: what the agent says is read there.
    var showsThread: Bool {
        guard let app else { return true }
        return app.usesTabs ? app.tab == .jot && app.jotPath.isEmpty : app.isAssistantPresented
    }

    /// Whether the strip has a place: on the phone any thread has its field there.
    func showsStrip(of id: UUID) -> Bool { JotBrowser.shared.size != .whole && !(app?.usesTabs == false ? showsThread(of: id) : showsThread) }

    /// Whose thread it is: an agent never stands in another's.
    func showsThread(of id: UUID) -> Bool {
        showsThread && (app?.openAgentID ?? Self.jot) == id
    }

    private var isStill: Bool { UIAccessibility.isReduceMotionEnabled }
    private var isInFront: Bool { UIApplication.shared.applicationState != .background }
    private var bounds: CGRect { anchors.window?.bounds ?? .zero }

    // MARK: Called by who does the work

    /// Those put to work by another: what they do is seen in the thread they were asked from, and they
    /// take nobody anywhere.
    @ObservationIgnored private var beside: Set<UUID> = []

    /// Someone starts on something for another.
    func beginBeside(_ id: UUID) {
        guard strip?.agent != id || strip?.state != .working else { return }
        queues[id] = []
        beside.insert(id)
    }

    /// Someone starts on something.
    func begin(_ id: UUID, name: String, look: CursorLook, line: String, follows: Bool = true) {
        let actor = actor(id) ?? {
            let new = AgentActor(id: id, name: name, look: look)
            actors.append(new)
            return new
        }()
        queues[id] = []
        beside.remove(id)
        isFollowing = follows
        isResumed = !follows
        resting?.cancel()
        resting = nil
        opened = []
        stripFading?.cancel()
        actor.mood = .thinking
        stand(actor, at: .chat)
        withAnimation(Theme.Motion.lively) {
            actor.isOut = true
            strip = Strip(agent: id, state: .working, line: line)
        }
    }

    /// What it's on now, without going anywhere.
    func say(_ id: UUID, _ line: String, _ mood: CursorMood? = nil) {
        guard strip?.agent == id, strip?.state == .working else { return }
        if strip?.line != line { withAnimation(Theme.Motion.quick) { strip?.line = line } }
        guard let actor = actor(id), queues[id]?.isEmpty ?? true, runners[id] == nil else { return }
        if let mood, actor.mood != mood { actor.mood = mood }
    }

    /// It's about to act there. A change waits for it to be there, so what's seen is what happens;
    /// with more to do behind, or nobody looking, the work doesn't wait.
    func will(_ id: UUID, _ places: [AgentPlace], _ mood: CursorMood, line: String?, waits: Bool, makes: Bool = false) async {
        guard actor(id) != nil, !beside.contains(id), !places.isEmpty else { return }
        // Back in the notes: the web page steps aside, for that to be seen.
        if id == Self.jot { JotBrowser.shared.stepAside() }
        let isFree = queues[id]?.isEmpty ?? true
        add(id, .go(places, mood, line, makes: makes))
        guard waits, isFree, isInFront, !isStill else { return }
        // Bounded: the work never hangs on a movement.
        for _ in 0..<(makes ? 104 : 72) {
            guard !Task.isCancelled, !(queues[id]?.isEmpty ?? true) || runners[id] != nil else { return }
            try? await Task.sleep(for: .milliseconds(25))
        }
    }

    /// It acted: where, and which blocks have new words.
    func did(_ id: UUID, _ places: [AgentPlace], written: [UUID], page: UUID?, _ mood: CursorMood) {
        guard actor(id) != nil, !beside.contains(id) else { return }
        // A to-do put on a day is seen on that day, not in the page that keeps it.
        let isOnDay = if case .task = places.first { true } else { false }
        if !isOnDay, !written.isEmpty, let page {
            // Only when it will be seen being written; else the words are simply there.
            if isInFront, !isStill, isShown(page) || (isFollowing && base == nil) {
                hide(written, in: page)
                add(id, .go([.page(page)], .writing, nil))
                add(id, .write(written, in: page))
            } else {
                add(id, .go(Array(places.prefix(1)), mood, nil))
            }
        } else if !places.isEmpty {
            add(id, .go(places, mood, nil))
        }
    }

    /// It's done, or waits for an answer.
    /// - Parameter stays: it made something, so the person is left with it in front.
    func end(_ id: UUID, _ state: Strip.State, _ line: String, stays: Bool) {
        if beside.contains(id) {
            // It needs the person, and nobody else is saying anything: it does say so.
            if state == .asking { if strip?.state != .working { withAnimation(Theme.Motion.lively) { strip = Strip(agent: id, state: state, line: line) } } } else { beside.remove(id) }
            return
        }
        guard actor(id) != nil else { return }
        add(id, .end(state, line, stays: stays))
    }

    /// Stopped: everything as it is, at once.
    func halt(_ id: UUID) {
        guard beside.remove(id) == nil else { return }
        queues[id] = []
        runners[id]?.cancel()
        runners[id] = nil
        uncoverAll()
        base = nil
        guard let actor = actor(id) else { return }
        actor.mood = .sorry
        withAnimation(Theme.Motion.standard) { strip = nil }
        leave(actor, after: 0.9)
    }

    /// Off the app for good, wherever it was: deleted, or nobody knows of it any more.
    func forget(_ id: UUID) {
        beside.remove(id)
        queues[id] = nil
        runners[id]?.cancel()
        runners[id] = nil
        guard actor(id) != nil else { return }
        if strip?.agent == id { uncoverAll() }
        withAnimation(Theme.Motion.standard) {
            actors.removeAll { $0.id == id }
            if strip?.agent == id { strip = nil }
        }
    }

    /// The person asked to be taken there: it opens even if it's in sight as a card.
    func take(_ id: UUID, to place: AgentPlace) async {
        guard let app, let actor = actor(id) else { return }
        if id == Self.jot { JotBrowser.shared.stepAside() }
        isFollowing = true
        if case .folder(let folder) = place {
            await press(.projects, actor)
            if app.usesTabs { app.projectsPath = [.folder(folder)] } else { app.selection = .folder(folder) }
        } else {
            await show(place, actor)
        }
        opened.remove(place.page ?? UUID())
        stand(actor, at: place)
        await arrive(actor, within: 0.7)
    }

    /// Presses a button by its name, going to it first. False when there's none in sight.
    func press(_ id: UUID, button name: String) async -> Bool {
        func fold(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current).trimmingCharacters(in: CharacterSet(charactersIn: " …")) }
        func find() -> (name: String, frame: CGRect, press: @MainActor () -> Void)? {
            let all = buttons.inSight()
            return all.first { fold($0.name) == fold(name) } ?? all.first { fold($0.name).contains(fold(name)) || fold(name).contains(fold($0.name)) }
        }
        if id == Self.jot { JotBrowser.shared.stepAside() }
        // It may be on a screen that's still arriving.
        for _ in 0..<40 where find() == nil && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
        guard let button = find(), !Task.isCancelled else { return false }
        if let actor = actor(id), isInFront {
            for _ in 0..<60 where !(queues[id]?.isEmpty ?? true) || runners[id] != nil { try? await Task.sleep(for: .milliseconds(25)) }
            actor.place = nil
            actor.mood = .moving
            actor.motion.aim = { CGPoint(x: button.frame.midX, y: button.frame.midY) }
            await arrive(actor, within: 0.8)
            await touch(actor)
            actor.mood = .happy
        }
        guard !Task.isCancelled else { return false }
        button.press()
        try? await Task.sleep(for: .milliseconds(700))
        // Off what it opened, to one side.
        if let actor = actor(id) {
            let bounds = bounds
            actor.motion.aim = { CGPoint(x: bounds.width - 58, y: bounds.height - 170) }
        }
        return true
    }

    /// Puts its finger on something of a web page, where it is on the screen.
    func touch(_ id: UUID, at frame: CGRect, writes: Bool, isQuick: Bool = false) async {
        guard let actor = actor(id), isInFront, frame.width > 0 else { return }
        for _ in 0..<60 where !(queues[id]?.isEmpty ?? true) || runners[id] != nil { try? await Task.sleep(for: .milliseconds(25)) }
        let bounds = bounds
        // On the start of a field, in the middle of a button.
        let at = CGPoint(x: writes ? min(frame.minX + 24, frame.midX) : frame.midX, y: frame.midY)
        guard bounds.contains(at) else { return }
        actor.place = nil
        actor.mood = .moving
        actor.motion.aim = { at }
        // Many in a row: it doesn't stop to show each.
        await arrive(actor, within: isQuick ? 0.3 : 0.7)
        await touch(actor)
        actor.mood = writes ? .writing : .happy
    }

    // MARK: Called by the app

    func editor(of page: UUID) -> PageEditor? { editors[page]?.value }
    func register(_ editor: PageEditor, for page: UUID) { editors[page] = WeakEditor(value: editor) }
    func unregister(_ editor: PageEditor, for page: UUID) { if editors[page]?.value === editor { editors[page] = nil } }

    /// A finger on the app while an agent leads it: it's the person's while they use it, and the
    /// agent works on. Once they let go for a moment it leads again by itself: nobody has to ask it.
    func touched(at point: CGPoint) {
        // Beside the app (iPad) the thread is always there: it's no reason to go on over them.
        guard strip?.state == .working, !(showsThread && app?.usesTabs == true), !stripFrame.insetBy(dx: -8, dy: -8).contains(point) else { return }
        lastTouch = .now
        if isFollowing {
            isFollowing = false
            uncoverAll()
        }
        guard resting == nil, !isResumed else { return }
        resting = Task { [weak self] in
            while let self, self.strip?.state == .working, !self.isFollowing, !Task.isCancelled {
                if Date.now.timeIntervalSince(self.lastTouch) > 2.6, !self.isPersonBusy { self.follow(); break }
                try? await Task.sleep(for: .milliseconds(300))
            }
            self?.resting = nil
        }
    }

    /// Writing, or with something of theirs open over the app.
    private var isPersonBusy: Bool {
        guard let window = anchors.window else { return false }
        if window.rootViewController?.presentedViewController != nil { return true }
        func writes(_ view: UIView) -> Bool { (view.isFirstResponder && view is UITextInput) || view.subviews.contains(where: writes) }
        return writes(window)
    }

    func follow() {
        isFollowing = true
        isResumed = false
        guard let id = strip?.agent, let place = actor(id)?.place else { return }
        add(id, .go([place], actor(id)?.mood ?? .calm, nil))
    }

    /// The person went to its thread: it stays with them there. Once they're elsewhere and using the
    /// app, it leads again as always.
    func stay() {
        resting?.cancel()
        resting = nil
        isFollowing = false
        uncoverAll()
    }

    func dismissStrip() {
        stripFading?.cancel()
        withAnimation(Theme.Motion.standard) { strip = nil }
    }

    // MARK: One thing after another

    private func add(_ id: UUID, _ act: Act) {
        queues[id, default: []].append(act)
        guard runners[id] == nil else { return }
        runners[id] = Task { [weak self] in
            while let self, !Task.isCancelled, let act = self.next(id) { await self.perform(act, id) }
            if !Task.isCancelled { self?.runners[id] = nil }
        }
    }

    private func next(_ id: UUID) -> Act? {
        guard let act = queues[id]?.first else { return nil }
        queues[id]?.removeFirst()
        return act
    }

    private func perform(_ act: Act, _ id: UUID) async {
        guard let actor = actor(id) else { return }
        // The more that waits behind, the faster it goes.
        let haste = 1 + 0.35 * CGFloat(min(queues[id]?.count ?? 0, 5))
        actor.motion.haste = haste
        switch act {
        case .go(let places, let mood, let line, let makes):
            if let line { say(line, by: actor) }
            for place in places.prefix(4) {
                await show(place, actor)
                stand(actor, at: place)
                actor.mood = mood == .reading ? .moving : mood
                await arrive(actor, within: 0.8 / haste)
                guard !Task.isCancelled else { return }
                actor.mood = mood
                if mood == .reading, case .page(let page) = place { await skim(page, actor, haste) }
                if mood != .reading, isTouched(place), haste < 1.6 { await touch(actor) }
            }
            if makes, isFollowing, haste < 1.6, let app, app.usesTabs, let plus = tabSpot(.create) {
                actor.motion.aim = { plus }
                await arrive(actor, within: 0.6)
                guard !Task.isCancelled else { return }
                await touch(actor)
            }
        case .write(let blocks, let page):
            await write(blocks, in: page, actor, haste)
        case .end(let state, let line, let stays):
            uncoverAll()
            await finish(actor, state, line, stays: stays)
        }
    }

    private func say(_ line: String, by actor: AgentActor) {
        if strip?.agent == actor.id, strip?.state == .working { withAnimation(Theme.Motion.quick) { strip?.line = line } }
        // The drop below says it already; beside the thread (iPad) it's said where it happens.
        guard !(strip?.agent == actor.id && showsStrip(of: actor.id)), !showsThread(of: actor.id) || !(app?.usesTabs ?? true) else { return }
        withAnimation(Theme.Motion.lively) { actor.tag = line }
        Task {
            try? await Task.sleep(for: .seconds(2))
            if actor.tag == line { withAnimation(Theme.Motion.standard) { actor.tag = nil } }
        }
    }

    // MARK: Going there

    /// What's pressed when it's used; a page or a block is written on, not pressed.
    private func isTouched(_ place: AgentPlace) -> Bool {
        switch place {
        case .task, .row, .day, .folder: anchors.frame(place) != nil
        default: false
        }
    }

    /// Presses what it's on, and what it presses answers after.
    private func touch(_ actor: AgentActor) async {
        guard !isStill else { return }
        actor.motion.touch()
        try? await Task.sleep(for: .seconds(CursorMotion.down))
        if isFollowing, isInFront { UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.7) }
        try? await Task.sleep(for: .milliseconds(50))
    }

    /// What it has its hands on, softly lit: a line, a row, a day, a folder.
    func lit(_ actor: AgentActor) -> CGRect? {
        guard let place = actor.place, actor.mood == .reading || actor.mood == .writing || actor.mood == .moving, actor.motion.distance < 90 else { return nil }
        switch place {
        case .block, .row, .task, .day, .folder:
            guard let frame = anchors.frame(place), frame.height < 420, bounds.insetBy(dx: 0, dy: 60).intersects(frame) else { return nil }
            return frame.insetBy(dx: -6, dy: -4).intersection(bounds.insetBy(dx: 6, dy: 0))
        default:
            return nil
        }
    }

    /// Its tip goes to a place, and stays on it however the page moves.
    private func stand(_ actor: AgentActor, at place: AgentPlace) {
        actor.place = place
        let id = actor.id
        actor.motion.aim = { [weak self] in self?.point(of: place, for: id) }
        actor.motion.lookAt = { nil }
    }

    private func arrive(_ actor: AgentActor, within seconds: CGFloat) async {
        guard !isStill else { return }
        let steps = Int(seconds / 0.02)
        // The first frames measure how far it is.
        try? await Task.sleep(for: .milliseconds(50))
        for _ in 0..<steps where actor.motion.distance > 10 {
            guard !Task.isCancelled else { return }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    /// Where the tip goes for each thing.
    private func point(of place: AgentPlace, for id: UUID) -> CGPoint? {
        let bounds = bounds
        /// Kept off the edges; what has scrolled away has no point.
        func inside(_ point: CGPoint) -> CGPoint? {
            guard bounds.insetBy(dx: -30, dy: -30).contains(point) else { return nil }
            return CGPoint(x: min(max(point.x, 8), bounds.width - 30), y: min(max(point.y, 56), bounds.height - 90))
        }
        switch place {
        case .chat:
            guard showsThread(of: id), app?.isAssistantDrawerOpen != true else { return nil }
            return anchors.frame(.chat).flatMap { frame in
                // Behind the field, with the thread scrolled up: it isn't over the buttons, it isn't seen.
                if let floor = threadFloor, frame.midY > floor { return nil }
                return inside(CGPoint(x: frame.minX + 4, y: frame.minY + 2))
            }
        case .page(let page):
            // Open, by its title; else by its card, wherever it is.
            return anchors.frame(place).flatMap { inside(CGPoint(x: $0.maxX - 34, y: $0.minY - 26)) } ?? anchors.frame(.folder(page)).flatMap { inside(CGPoint(x: $0.midX, y: $0.midY)) }
        case .folder:
            return anchors.frame(place).flatMap { inside(CGPoint(x: $0.midX, y: $0.midY)) }
        case .block, .row, .task:
            if let frame = anchors.frame(place) { return inside(CGPoint(x: frame.minX + min(frame.width * 0.32, 96), y: frame.minY + min(frame.height / 2, 16))) }
            if case .task(_, let day) = place { return point(of: .day(day), for: id) }
            return place.page.flatMap { anchors.frame(.page($0)) ?? anchors.frame(.folder($0)) }.flatMap { inside(CGPoint(x: $0.minX + 60, y: $0.midY)) }
        case .end(let page):
            return (anchors.frame(place) ?? anchors.frame(.page(page))).flatMap { inside(CGPoint(x: $0.minX + 14, y: $0.minY + 12)) }
        case .day:
            return anchors.frame(place).flatMap { inside(CGPoint(x: $0.midX, y: $0.minY + min($0.height * 0.6, 44))) }
        case .projects, .calendar:
            return anchors.frame(place).flatMap { inside(CGPoint(x: $0.midX, y: $0.minY + min($0.height * 0.4, 220))) }
        case .web: return nil
        }
    }

    private func isShown(_ page: UUID) -> Bool { anchors.frame(.page(page)) != nil }

    /// Opens what has to be open for a place to be seen, as a person would: the tab first.
    private func show(_ place: AgentPlace, _ actor: AgentActor) async {
        guard let app, isFollowing, isInFront, base == nil else { return }
        switch place {
        case .chat, .web: return
        case .page(let id), .block(_, let id), .end(let id), .row(_, let id):
            if !isShown(id) {
                opened.insert(id)
                guard await walk(to: id, .page(id), actor) else { return }
                await wait { self.isShown(id) }
                // The page arrives before it's touched.
                try? await Task.sleep(for: .milliseconds(180))
            }
            if case .block(let block, _) = place { await bring(block, of: id) }
        case .folder(let id):
            guard anchors.frame(place) == nil else { return }
            guard await walk(to: id, .folder(id), actor) else { return }
            await wait { self.anchors.frame(place) != nil }
        case .day(let day), .task(_, let day):
            if anchors.frame(.calendar) == nil {
                await press(.calendar, actor)
                if app.usesTabs { app.calendarPath = [] }
                app.go(to: .calendar)
            }
            app.calendar.go(to: day)
            await wait { self.anchors.frame(place) != nil || self.anchors.frame(.day(day)) != nil }
        case .calendar:
            guard anchors.frame(place) == nil else { return }
            await press(.calendar, actor)
            if app.usesTabs { app.calendarPath = [] }
            app.go(to: .calendar)
            await wait { self.anchors.frame(place) != nil }
        case .projects:
            guard anchors.frame(place) == nil else { return }
            await press(.projects, actor)
            if app.usesTabs { app.projectsPath = [] }
            app.go(to: .library)
            await wait { self.anchors.frame(place) != nil }
        }
    }

    /// Goes in as a hand would: the tab, the folder and the page inside it, pressing each one that's
    /// in sight; what isn't, it opens directly. False when there's nothing to open.
    private func walk(to id: UUID, _ target: Route, _ actor: AgentActor) async -> Bool {
        guard let app, let space = AccountSpaces.shared.current else { return false }
        let repository = PageRepository(context: space.container.mainContext)
        // Made on the server a moment ago, it may still be on its way here.
        if repository.page(with: id) == nil { await space.sync.refresh() }
        guard let page = repository.page(with: id), !page.isTrashed, !Task.isCancelled else { return false }
        guard app.usesTabs else {
            if anchors.frame(.folder(id)).map(bounds.contains) == true {
                stand(actor, at: .folder(id))
                await arrive(actor, within: 0.6)
                await touch(actor)
            }
            app.selection = page.isFolder && target == .folder(id) ? .folder(id) : .page(id)
            return true
        }
        await press(.projects, actor)
        guard !Task.isCancelled else { return false }
        let way = page.ancestors.map { $0.isFolder ? Route.folder($0.uuid) : .page($0.uuid) } + [target]
        var path = app.projectsPath, left = way[...]
        if let last = path.last, let at = way.firstIndex(of: last) {
            left = way[(at + 1)...]
        } else if !path.isEmpty {
            path = []
            app.projectsPath = []
            try? await Task.sleep(for: .milliseconds(320))
        }
        for route in left {
            guard let next = route.page else { break }
            let isHurried = isStill || actor.motion.haste > 1.6
            func inSight() -> Bool { anchors.frame(.folder(next)).map { bounds.insetBy(dx: 0, dy: 100).contains(CGPoint(x: $0.midX, y: $0.midY)) } ?? false }
            if !isHurried { for _ in 0..<14 where !inSight() && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(25)) } }
            guard !isHurried, inSight(), !Task.isCancelled, isFollowing else {
                app.projectsPath = path + left.suffix(from: left.firstIndex(of: route)!)
                return !Task.isCancelled
            }
            stand(actor, at: .folder(next))
            actor.mood = .moving
            await arrive(actor, within: 0.6)
            await touch(actor)
            guard !Task.isCancelled, isFollowing else { return false }
            path.append(route)
            app.projectsPath = path
        }
        return true
    }

    private func wait(until isThere: @escaping () -> Bool) async {
        for _ in 0..<45 where !isThere() && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(25)) }
    }

    /// Goes to a tab before the app changes to it, when the bar is there to be touched.
    private func press(_ tab: AppTab, _ actor: AgentActor) async {
        guard let app, app.usesTabs, app.tab != tab, !isStill, let spot = tabSpot(tab) else {
            if let app, app.usesTabs { app.tab = tab }
            return
        }
        actor.mood = .moving
        actor.motion.aim = { spot }
        await arrive(actor, within: 0.55)
        guard !Task.isCancelled else { return }
        await touch(actor)
        app.tab = tab
    }

    private func tabSpot(_ tab: AppTab) -> CGPoint? {
        let order: [AppTab] = [.projects, .calendar, .jot, .account, .create]
        guard let place = order.firstIndex(of: tab), let window = anchors.window else { return nil }
        func bar(in view: UIView) -> UITabBar? {
            if let bar = view as? UITabBar { return bar }
            for child in view.subviews { if let found = bar(in: child) { return found } }
            return nil
        }
        guard let bar = bar(in: window), !bar.isHidden, bar.alpha > 0.5 else { return nil }
        var items: [CGRect] = []
        func collect(_ view: UIView) {
            if view is UIControl, view.bounds.width > 28, view.bounds.width < 160 { items.append(view.convert(view.bounds, to: nil)); return }
            view.subviews.forEach(collect)
        }
        collect(bar)
        // The same item can be drawn twice, one over the other.
        var spots: [CGPoint] = []
        for frame in items.sorted(by: { $0.midX < $1.midX }) where window.bounds.contains(CGPoint(x: frame.midX, y: frame.midY)) {
            if let last = spots.last, abs(last.x - frame.midX) < 20 { continue }
            spots.append(CGPoint(x: frame.midX, y: frame.midY))
        }
        return spots.count > place ? spots[place] : nil
    }

    // MARK: Reading and writing

    /// Goes down what's in sight of a page, as eyes do.
    private func skim(_ page: UUID, _ actor: AgentActor, _ haste: CGFloat) async {
        let seen = anchors.blocks(of: page, in: bounds.insetBy(dx: 0, dy: 110))
        guard seen.count > 1 else { return }
        let stops = stride(from: 0, to: seen.count, by: max(1, seen.count / 4)).prefix(4)
        for stop in stops {
            guard !Task.isCancelled else { return }
            stand(actor, at: seen[stop])
            try? await Task.sleep(for: .milliseconds(Int(210 / haste)))
        }
    }

    /// Brings a block to where it can be seen, unless the person is writing there.
    private func bring(_ block: UUID, of page: UUID) async {
        guard let editor = editors[page]?.value, !editor.isEditing else { return }
        if let frame = anchors.frame(.block(block, in: page)), frame.minY > 130, frame.minY < bounds.height - 260 { return }
        editor.agentScroll = block
        try? await Task.sleep(for: .milliseconds(260))
    }

    private func hide(_ blocks: [UUID], in page: UUID) {
        unwritten.formUnion(blocks)
        guard let editor = editors[page]?.value else { return }
        for block in blocks { editor.input(block)?.coverWords() }
    }

    private func write(_ blocks: [UUID], in page: UUID, _ actor: AgentActor, _ haste: CGFloat) async {
        actor.mood = .writing
        // However long, it's written in a few seconds.
        let began = Date.now
        var hasWords = false
        for (index, block) in blocks.enumerated() {
            guard !Task.isCancelled, isFollowing || isShown(page), unwritten.contains(block) else { break }
            guard Date.now.timeIntervalSince(began) < 6 else { break }
            await wait { self.editors[page]?.value?.input(block) != nil || self.anchors.frame(.block(block, in: page)) != nil }
            await bring(block, of: page)
            guard let input = editors[page]?.value?.input(block) else {
                // A table, a line, a picture: there it is.
                unwritten.remove(block)
                stand(actor, at: .block(block, in: page))
                await arrive(actor, within: 0.3 / haste)
                continue
            }
            hasWords = true
            let speed = 95 * Double(haste) * (1 + Double(index) * 0.12), length = Double(input.wordCount)
            let time = min(max(length / speed, 0.16), 1.3)
            actor.place = .block(block, in: page)
            // On its way to the first letter.
            var caret = input.uncover(0)
            actor.motion.aim = { caret }
            await arrive(actor, within: index == 0 ? 0.6 / haste : 0.16)
            let start = Date.now
            while !Task.isCancelled {
                let part = min(Date.now.timeIntervalSince(start) / time, 1)
                caret = input.uncover(part) ?? caret
                if part >= 1 { break }
                try? await Task.sleep(for: .milliseconds(16))
            }
            unwritten.remove(block)
        }
        uncoverAll(in: page)
        // Slides, seen one by one: it's left on the first, where they begin.
        if !hasWords, blocks.count > 1, let first = blocks.first, isShown(page), !Task.isCancelled {
            await bring(first, of: page)
            stand(actor, at: .block(first, in: page))
            return
        }
        if let last = blocks.last { stand(actor, at: .block(last, in: page)) }
    }

    private func uncoverAll(in page: UUID? = nil) {
        guard !unwritten.isEmpty else { return }
        for (id, editor) in editors where page == nil || page == id {
            for block in unwritten { editor.value?.input(block)?.showWords() }
        }
        unwritten = []
    }

    // MARK: The end

    private func finish(_ actor: AgentActor, _ state: Strip.State, _ line: String, stays: Bool) async {
        actor.mood = state == .failed ? .sorry : state == .asking ? .asking : .happy
        withAnimation(Theme.Motion.lively) { strip = Strip(agent: actor.id, state: state, line: line) }
        guard let app else { return }
        // On the web it asks there, over the page.
        let stays = stays || base != nil || JotBrowser.shared.size == .whole
        if state != .asking { base = nil }
        // A question is answered in the thread; so is what left nothing to look at.
        if !showsThread(of: actor.id), isFollowing, !stays {
            try? await Task.sleep(for: .milliseconds(state == .asking ? 250 : 500))
            guard !Task.isCancelled, isFollowing else { return }
            await press(.jot, actor)
            actor.id == Self.jot ? app.openJot() : app.openAgent(actor.id)
            await wait { self.anchors.frame(.chat) != nil }
        }
        if showsThread(of: actor.id) {
            stand(actor, at: .chat)
            withAnimation(Theme.Motion.standard) { if strip?.state != .asking { strip = nil } }
            if state == .asking { return }
            await arrive(actor, within: 0.7)
            leave(actor, after: 0.8)
            return
        }
        leave(actor, after: 1.6)
        stripFading?.cancel()
        // A question waits as long as it takes.
        if state == .asking { return }
        stripFading = Task {
            try? await Task.sleep(for: .seconds(9))
            guard !Task.isCancelled else { return }
            withAnimation(Theme.Motion.standard) { strip = nil }
        }
    }

    private func leave(_ actor: AgentActor, after seconds: Double) {
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard queues[actor.id]?.isEmpty ?? true, runners[actor.id] == nil || strip?.agent != actor.id || strip?.state != .working else { return }
            withAnimation(Theme.Motion.standard) { actor.isOut = false }
            actor.mood = .calm
        }
    }
}

// MARK: - Seen

/// The agents over the window, and what they say while their thread isn't in sight.
struct AgentStageLayer: View {
    let stage: AgentStage

    var body: some View {
        ZStack {
            ForEach(stage.actors) { actor in if actor.isOut, stage.isSeen(actor) { ActorView(actor: actor, stage: stage, others: stage.actors.count { $0.isOut && stage.isSeen($0) } > 1).transition(.opacity) } }
        }
        .animation(.easeOut(duration: 0.2), value: JotBrowser.shared.line == nil)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct ActorView: View {
    let actor: AgentActor
    let stage: AgentStage
    /// With more than one out, each says its name.
    let others: Bool
    @State private var lids: CGFloat = 1
    /// Still: looked at a few times a second, only to see whether it has to set off.
    @State private var rests = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let size: CGFloat = 46

    var body: some View {
        TimelineView(.animation(minimumInterval: rests ? 1 / 15 : nil)) { context in
            let pose = actor.motion.step(to: context.date), tip = actor.look.shape.tip
            ZStack(alignment: .topLeading) {
                if pose.isSeen, let lit = stage.lit(actor) {
                    RoundedRectangle(cornerRadius: min(lit.height / 2, 14), style: .continuous)
                        .fill(actor.look.color.body.opacity(0.13))
                        .frame(width: lit.width, height: lit.height)
                        .offset(x: lit.minX, y: lit.minY)
                        .transition(.opacity)
                }
                if let ring = pose.ring, !reduceMotion {
                    let side = 14 + 44 * (1 - pow(1 - ring, 3))
                    Circle().strokeBorder(actor.look.color.body.opacity(0.7 * (1 - ring)), lineWidth: 3 * (1 - ring) + 0.6)
                        .frame(width: side, height: side)
                        .offset(x: pose.point.x - side / 2, y: pose.point.y - side / 2)
                }
                AgentCursor(actor.look, mood: actor.mood, size: Self.size, gaze: pose.gaze.map { CGPoint(x: ($0.x * 40).rounded() / 40, y: ($0.y * 40).rounded() / 40) }, lids: lids)
                    .animation(.spring(duration: 0.34, bounce: 0.3), value: actor.mood)
                    .posed(reduceMotion ? CursorMotion.Pose(point: pose.point, isSeen: pose.isSeen) : pose, size: Self.size, tip: tip)
                if let words = actor.tag ?? (others ? actor.name : nil) {
                    Text(verbatim: words)
                        .font(.caption2.weight(.semibold)).lineLimit(1)
                        .foregroundStyle(actor.look.color.onTag)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(actor.look.color.body, in: .rect(cornerRadius: Theme.Radius.control, style: .continuous))
                        .frame(maxWidth: 190, alignment: .leading)
                        .fixedSize()
                        .alignmentGuide(.leading) { _ in 0 }
                        .offset(x: tagX(pose.point.x), y: pose.point.y + Self.size - 6)
                        .transition(.scale(scale: 0.7, anchor: .topLeading).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .opacity(pose.isSeen ? 1 : 0)
            .animation(.easeOut(duration: 0.22), value: pose.isSeen)
            .onChange(of: pose.isResting) { rests = $1 }
        }
        .transition(.scale(scale: 0.2).combined(with: .opacity))
        .task {
            while !Task.isCancelled, !reduceMotion {
                try? await Task.sleep(for: .milliseconds(Int.random(in: 1900...5200)))
                withAnimation(.easeIn(duration: 0.07)) { lids = 0.08 }
                try? await Task.sleep(for: .milliseconds(90))
                withAnimation(.easeOut(duration: 0.13)) { lids = 1 }
            }
        }
    }

    /// The tag never goes out by the right.
    private func tagX(_ x: CGFloat) -> CGFloat { min(x + 30, (stage.anchors.window?.bounds.width ?? 390) - 150) }
}

// MARK: - The person's hand

/// Notices every touch in the window without taking any.
struct TouchWatcher: UIViewRepresentable {
    let action: (CGPoint) -> Void

    final class Watcher: UIGestureRecognizer, UIGestureRecognizerDelegate {
        var action: (CGPoint) -> Void = { _ in }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            if let touch = touches.first { action(touch.location(in: nil)) }
            state = .failed
        }
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    final class Anchor: UIView {
        let watcher = Watcher()
        override func didMoveToWindow() {
            super.didMoveToWindow()
            watcher.view?.removeGestureRecognizer(watcher)
            window?.addGestureRecognizer(watcher)
        }
    }

    func makeUIView(context: Context) -> Anchor {
        let view = Anchor()
        view.isUserInteractionEnabled = false
        view.watcher.cancelsTouchesInView = false
        view.watcher.delaysTouchesEnded = false
        view.watcher.delegate = view.watcher
        return view
    }

    func updateUIView(_ view: Anchor, context: Context) { view.watcher.action = action }
}
