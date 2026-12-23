#if os(iOS)
import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// What's in the hand goes on from one place to another: resting on a button of the bar opens its
// menu, on a folder or a page goes in, on the way back goes out. The finger is followed from the
// window, so nothing is dropped when the place it was picked up in goes away. What comes from
// another app (`CarryGuests.swift`) goes the same way.

/// What's on screen, as somewhere to leave things.
enum Landing: Equatable {
    case home
    /// A folder, or Projects.
    case shelf(UUID?)
    case days
    case thread
    case page(UUID)
}

extension AppModel {
    /// The place in front; on iPad the thread can be beside it, so it's asked by where the finger is.
    func landing(at point: CGPoint) -> Landing? {
        if usesTabs {
            switch tab == .jot ? jotPath.last : path(of: tab).last {
            case .page(let id): return .page(id)
            case .folder(let id): return .shelf(id)
            case .smart, .trash: return nil
            case nil: break
            }
            return switch tab {
            case .home: .home
            case .projects: .shelf(nil)
            case .calendar: .days
            case .jot: isAssistantDrawerOpen ? nil : .thread
            case .create: nil
            }
        }
        if isAssistantPresented, carry.threadPlace.contains(point) { return .thread }
        return switch selection {
        case .home: .home
        case .library: .shelf(nil)
        case .folder(let id): .shelf(id)
        case .calendar: .days
        case .page(let id): .page(id)
        case .smart, .trash, nil: nil
        }
    }

    /// Opens what a task is about: the page it was made from, or the one it's written in.
    func open(_ task: CalendarTask) {
        guard let page = task.block.linkedPage else { return open(task.page) }
        page.isFolder ? openFolder(page) : open(page)
    }
}

extension Block {
    /// The page it's about, while it's there.
    var linkedPage: Page? {
        guard let id = linkedPageID, let context = modelContext else { return nil }
        return PageRepository(context: context).page(with: id).flatMap { $0.trashedAt == nil ? $0 : nil }
    }
}

extension Page {
    /// Written in blocks, one under another, so something can be left between two of them: not a
    /// database, a document on sheets, a presentation, a file of code nor a page that's all sheet or drawing.
    var takesThings: Bool {
        guard kind == .document, fileType == nil, PageRights(self).canEdit else { return false }
        let blocks = orderedBlocks
        if blocks.contains(where: { $0.type == .paper || $0.type == .deck }) { return false }
        let full = blocks.filter { $0.type != .paragraph || !$0.plainText.isEmpty }
        return !(full.count == 1 && (full[0].type == .sheet || full[0].type == .canvas))
    }
}

// MARK: - The way

@MainActor
final class Traveller {
    var appModel: AppModel?
    var context: ModelContext?

    /// Somewhere that opens when it's rested on.
    private enum Door: Equatable { case tab(AppTab), back }
    private var door: Door?
    private var opening: Task<Void, Never>?
    private var crawl = 0
    private var crawling: Task<Void, Never>?
    private var carry: Carry? { appModel?.carry }

    /// Whether it can be left where the finger is.
    @discardableResult
    func move(to point: CGPoint, in window: UIWindow?) -> Bool {
        guard let carry, let window, carry.isOn || carry.hasGuest, !carry.isLeaving else { return false }
        if carry.isTravelling { carry.finger = point }
        rest(on: self.door(at: point, in: window))
        guard carry.isTravelling else { return false }
        return aim(at: point, in: window)
    }

    /// Something from another app came in over this one.
    func welcome(at point: CGPoint) {
        guard let carry, !carry.isOn else { return }
        carry.isLeaving = false
        carry.finger = point
        carry.hasGuest = true
        carry.isTravelling = true
    }

    // MARK: Doors

    private func door(at point: CGPoint, in window: UIWindow) -> Door? {
        guard let appModel, appModel.usesTabs else { return nil }
        if appModel.carry.isTravelling, appModel.canGoBack, point.x < 74, point.y < window.safeAreaInsets.top + 52 { return .back }
        return appModel.hasTabBar ? tab(at: point, in: window).map(Door.tab) : nil
    }

    /// The menus that take something, by where their buttons are.
    private func tab(at point: CGPoint, in window: UIWindow) -> AppTab? {
        guard let bar = Self.bar(in: window) else { return nil }
        let frame = bar.convert(bar.bounds, to: nil)
        guard frame.insetBy(dx: 0, dy: -8).contains(point) else { return nil }
        var places: [CGRect] = []
        func look(_ view: UIView) {
            for one in view.subviews where !one.isHidden {
                if String(describing: type(of: one)).contains("TabButton") {
                    let place = one.convert(one.bounds, to: nil)
                    if place.width > 20, !places.contains(where: { abs($0.midX - place.midX) < 12 }) { places.append(place) }
                } else { look(one) }
            }
        }
        look(bar)
        let menus: [AppTab] = [.home, .projects, .calendar, .jot]
        if places.count >= menus.count {
            let sorted = places.sorted { $0.midX < $1.midX }
            return zip(menus, sorted).first { $1.minX...$1.maxX ~= point.x }?.0
        }
        // The four share the wide part of the bar; the + stands apart at its end.
        let wide = frame.width * 0.78, at = Int((point.x - frame.minX) / (wide / 4))
        return menus.indices.contains(at) ? menus[at] : nil
    }

    private static func bar(in view: UIView) -> UITabBar? {
        if let bar = view as? UITabBar, !bar.isHidden { return bar }
        for one in view.subviews { if let bar = bar(in: one) { return bar } }
        return nil
    }

    private func rest(on new: Door?) {
        guard new != door else { return }
        door = new
        opening?.cancel()
        guard let new, new != .tab(appModel?.tab ?? .create) else { return }
        opening = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(new == .back ? 600 : 420))
            guard !Task.isCancelled, let self, let appModel, let carry, carry.isOn || carry.hasGuest, !carry.isLeaving else { return }
            carry.isTravelling = true
            carry.drop = nil
            carry.isOut = false
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            switch new {
            case .tab(let tab): appModel.tab = tab
            case .back:
                appModel.goBack()
                // The finger is still there: resting on goes back once more.
                door = nil
            }
        }
    }

    // MARK: Where it would go

    private func aim(at point: CGPoint, in window: UIWindow) -> Bool {
        guard let appModel, let context, let carry else { return false }
        let landing = door == nil ? appModel.landing(at: point) : nil
        var line: CarryLine?, words: String?
        switch landing {
        case .home: words = String(localized: "Add to Home")
        case .thread: words = String(localized: "Give it to \(appModel.partner(appModel.openAgentID).name)")
        case .days:
            if let drop = appModel.dayLanding { words = drop.taskWords }
        case .shelf(let id):
            var place = id
            if case .into(let folder) = carry.drop { place = folder }
            // Said when it changes places, not when it's only put in another order.
            if !carry.isOut, carry.hasGuest || carry.pages.contains(where: { $0.parent?.uuid != place }) {
                words = place.flatMap { PageRepository(context: context).page(with: $0)?.displayTitle } ?? String(localized: "Projects")
                words = words.map { String(localized: "Leave it in \($0)") }
            }
        case .page(let id):
            guard let page = PageRepository(context: context).page(with: id), page.takesThings, carry.hasGuest || carry.pages.contains(where: { $0.uuid != id }) else { break }
            line = self.line(in: page, at: point, window)
            words = carry.hasGuest ? String(localized: "Leave it here") : String(localized: "Link it here")
        case nil: break
        }
        // Near the top or the bottom, the page moves along.
        let new = line == nil ? 0 : point.y < window.safeAreaInsets.top + 90 ? -1 : point.y > window.bounds.maxY - 90 ? 1 : 0
        if new != crawl { crawl = new; go(at: point, in: window) }
        if carry.line != line { withAnimation(Theme.Motion.quick) { carry.line = line } }
        if carry.here != words { withAnimation(Theme.Motion.quick) { carry.here = words } }
        return words != nil
    }

    /// Between which two blocks the finger is.
    private func line(in page: Page, at point: CGPoint, _ window: UIWindow) -> CarryLine? {
        guard let anchors = appModel?.stage.anchors else { return nil }
        let seen: [(id: UUID, frame: CGRect)] = anchors.blocks(of: page.uuid, in: window.bounds).compactMap { place in
            guard case .block(let id, _) = place, let frame = anchors.frame(place) else { return nil }
            return (id, frame)
        }
        let blocks = page.orderedBlocks
        func at(_ y: CGFloat, _ frame: CGRect, after: UUID?) -> CarryLine {
            CarryLine(page: page.uuid, after: after, frame: CGRect(x: frame.minX, y: y, width: frame.width, height: 0))
        }
        if let below = seen.first(where: { point.y < $0.frame.midY }), let index = blocks.firstIndex(where: { $0.uuid == below.id }) {
            return at(below.frame.minY - 2, below.frame, after: index > 0 ? blocks[index - 1].uuid : nil)
        }
        if let last = seen.last { return at(last.frame.maxY + 2, last.frame, after: last.id) }
        return at(point.y, window.bounds.insetBy(dx: Theme.Space.xl, dy: 0), after: blocks.last?.uuid)
    }

    private func go(at point: CGPoint, in window: UIWindow) {
        crawling?.cancel()
        guard crawl != 0 else { return }
        var view = window.hitTest(point, with: nil)
        while let one = view, (one as? UIScrollView).map({ !$0.isScrollEnabled || $0.contentSize.height <= $0.bounds.height }) ?? true { view = one.superview }
        guard let scroll = view as? UIScrollView else { return }
        crawling = Task { [weak self, weak scroll, weak window] in
            while let self, let scroll, let window, let carry = self.carry, self.crawl != 0, !Task.isCancelled {
                let top = -scroll.adjustedContentInset.top, bottom = max(scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height, top)
                scroll.contentOffset.y = min(max(scroll.contentOffset.y + CGFloat(self.crawl) * 7, top), bottom)
                _ = self.aim(at: carry.finger, in: window)
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    // MARK: Let go

    /// Where something is let go.
    struct Place {
        var landing: Landing
        /// The folder it's over, on a shelf.
        var folder: UUID?
        var drop: DayDrop?
        var line: CarryLine?
    }

    /// Where it is now, and everything put away for the next time. `nil` where it isn't taken.
    func finish(_ isLet: Bool, in window: UIWindow?) -> Place? {
        opening?.cancel()
        crawl = 0
        crawling?.cancel()
        let isOff = door == nil
        door = nil
        guard let appModel, let carry, carry.isTravelling else { return nil }
        // The page may have opened under a finger that never moved again.
        let isTaken = isLet && isOff && window.map { aim(at: carry.finger, in: $0) } == true
        crawl = 0
        crawling?.cancel()
        var place = isLet && isOff ? appModel.landing(at: carry.finger).map { Place(landing: $0, drop: appModel.dayLanding, line: carry.line) } : nil
        if case .shelf(let id) = place?.landing {
            place?.folder = id
            if case .into(let folder) = carry.drop { place?.folder = folder }
        } else if !isTaken { place = nil }
        withAnimation(Theme.Motion.quick) {
            carry.here = nil
            carry.line = nil
        }
        return place
    }

    func finishCarried(_ isLet: Bool, in window: UIWindow?) {
        guard let place = finish(isLet, in: window), let appModel, let context else { return leave() }
        guard let carry, carry.isOn else { return }
        let pages = carry.pages
        if case .shelf = place.landing {
            // The shelf in front takes it, in its order.
            carry.arrivals += 1
            rest()
            return
        }
        leave()
        appModel.give(pages, at: place, context)
    }

    func finishGuest(_ isLet: Bool, in window: UIWindow?) -> Place? {
        guard let carry, carry.hasGuest else { return nil }
        let place = finish(isLet, in: window)
        carry.hasGuest = false
        carry.isTravelling = false
        carry.drop = nil
        return place
    }

    /// It fades where it is.
    private func leave() {
        guard let carry, carry.isTravelling, carry.isOn else { return }
        withAnimation(Theme.Motion.standard) { carry.isLeaving = true }
        carry.drop = nil
        carry.isOut = false
        rest()
    }

    private func rest() {
        guard let carry else { return }
        let pages = carry.pages.map(\.uuid)
        Task {
            // The place in front reads it first.
            try? await Task.sleep(for: .milliseconds(120))
            carry.isTravelling = false
            try? await Task.sleep(for: .milliseconds(120))
            // Taken or not, the hand is empty.
            if carry.pages.map(\.uuid) == pages { carry.pages = []; carry.isLeaving = false; carry.drop = nil }
        }
    }
}

// MARK: - What each place does with it

extension AppModel {
    /// The day, and the hour, something over the calendar would go to.
    var dayLanding: DayDrop? { calendar.drop ?? (calendar.mode == .agenda ? DayDrop(day: calendar.day) : nil) }

    func give(_ pages: [Page], at place: Traveller.Place, _ context: ModelContext) {
        switch place.landing {
        case .home:
            for page in pages.reversed() where !home.board.widgets.contains(where: { $0.target == page.uuid }) {
                withAnimation(Theme.Motion.lively) { home.add(HomeWidget(kind: page.isFolder ? .folder : .page, size: .small, target: page.uuid)) }
            }
        case .thread: handedPages = pages.map(\.uuid)
        case .days: if let drop = place.drop { calendar.plan(pages, on: drop, context, self) }
        case .page(let id): if let page = PageRepository(context: context).page(with: id) { link(pages, in: page, after: place.line?.after, context) }
        case .shelf: return
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    /// Links to pages between two blocks; on a list, things to do that lead to them.
    private func link(_ pages: [Page], in page: Page, after id: UUID?, _ context: ModelContext) {
        let repository = PageRepository(context: context), isList = stage.editor(of: page.uuid)?.isList == true
        var previous = id.flatMap { id in page.orderedBlocks.first { $0.uuid == id } }, made: [Block] = []
        withAnimation(Theme.Motion.standard) {
            for one in pages where one.uuid != page.uuid {
                let block: Block
                if isList {
                    block = repository.insertBlock(in: page, after: previous, type: .todo, text: one.displayTitle)
                    block.linkedPageID = one.uuid
                } else {
                    block = repository.insertPageLink(in: page, after: previous, to: one)
                }
                made.append(block)
                previous = block
            }
        }
        try? context.save()
        guard !made.isEmpty else { return }
        undo.offer("Linked in \(page.displayTitle)") { for block in made where !block.isDeleted && block.modelContext != nil { repository.deleteBlock(block) } }
    }
}

extension DayDrop {
    /// "Tomorrow", "Thu 25 Dec, 17:00".
    var words: String {
        let name = DueFormat.label(for: day)
        return time.map { "\(name), \(ReminderFormat.label(for: $0))" } ?? name
    }
    /// What leaving a page there does.
    var taskWords: String { String(localized: "Task · \(words)") }
}

extension CalendarDesk {
    /// A task for each page, on that day and at that hour, that leads to it. They're written with
    /// the rest of the loose ones.
    func plan(_ pages: [Page], on drop: DayDrop, _ context: ModelContext, _ appModel: AppModel) {
        let repository = PageRepository(context: context)
        let list = AssistantTools(repository: repository, edits: EditSession()).run("create_page", ["title": "Tareas"]).response
        guard let home = (list["created_page_id"] ?? list["existing_page_id"])?.stringValue.flatMap(UUID.init(uuidString:)).flatMap(repository.page(with:)) else { return }
        // A project looked at by itself would hide what's just been made.
        only = nil
        var made: [Block] = []
        withAnimation(Theme.Motion.lively) {
            for page in pages {
                let block = repository.appendBlock(to: home, type: .todo, text: page.displayTitle)
                block.linkedPageID = page.uuid
                repository.setDue(block, drop.day)
                if let time = drop.time { repository.setReminder(block, time) }
                made.append(block)
            }
        }
        try? context.save()
        if drop.time != nil {
            ReminderScheduler.shared.refreshSoon()
            Task { _ = await ReminderScheduler.shared.ensureAuthorization() }
        }
        appModel.undo.offer("Task · \(drop.words)") {
            for block in made where !block.isDeleted && block.modelContext != nil { repository.deleteBlock(block) }
            ReminderScheduler.shared.refreshSoon()
        }
    }
}

// MARK: - On the window

/// Follows the finger over the whole window while something is in hand, and what other apps bring.
struct CarryWindow: UIViewRepresentable {
    let appModel: AppModel
    let context: ModelContext

    final class Watcher: UIGestureRecognizer, UIGestureRecognizerDelegate {
        let traveller = Traveller()
        private var window: UIWindow? { view as? UIWindow }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let touch = touches.first, traveller.appModel?.carry.isOn == true else { return }
            traveller.move(to: touch.location(in: nil), in: window)
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { end(true) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { end(false) }
        private func end(_ isLet: Bool) {
            state = .failed
            if traveller.appModel?.carry.hasGuest != true { traveller.finishCarried(isLet, in: window) }
        }
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    final class Anchor: UIView {
        let watcher = Watcher()
        lazy var guests = CarryGuests(watcher.traveller)
        lazy var door = UIDropInteraction(delegate: guests)

        override func didMoveToWindow() {
            super.didMoveToWindow()
            watcher.view?.removeGestureRecognizer(watcher)
            door.view?.removeInteraction(door)
            window?.addGestureRecognizer(watcher)
            window?.addInteraction(door)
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

    func updateUIView(_ view: Anchor, context: Context) {
        view.watcher.traveller.appModel = appModel
        view.watcher.traveller.context = self.context
    }
}
#endif
