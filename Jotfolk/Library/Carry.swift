import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// Pages in hand. Held, a folder or a page lifts with its menu; moved on without letting go, it's
// carried: into a folder, between two others, onto a page to start a folder with both, or out of
// the folder it's in. The page underneath moves along near its edges.

/// What's being carried over a window, and where the finger is.
@MainActor
@Observable
final class Carry {
    var pages: [Page] = []
    var drop: ShelfDrop?
    /// Over the pill that takes things out of this folder.
    var isOut = false
    /// On the screen. Only the layer that draws what's carried reads it.
    var finger = CGPoint.zero
    /// It couldn't go there, or it's there already: it flies back as it fades.
    var isLeaving = false
    @ObservationIgnored var outPlace = CGRect.zero
    /// It has been taken to another menu: the finger is followed from the window, wherever it goes.
    var isTravelling = false
    /// Let go over a shelf it was brought to, counted: the shelf in front takes it.
    var arrivals = 0
    /// What would happen here, said under what's carried.
    var here: String?

    /// Two fingers are changing the size, or just did: neither of them is a tap.
    @ObservationIgnored var isPinched = false

    /// Where a link would be left, inside the page in front.
    var line: CarryLine?
    /// Something from another app is over this one. The system draws it; the places make room for it.
    var hasGuest = false
    /// Where the thread beside the page is (iPad).
    @ObservationIgnored var threadPlace = CGRect.zero

    var isOn: Bool { !pages.isEmpty }
    /// It came from somewhere else, so the place in front follows the finger.
    var isBrought: Bool { isTravelling && !isLeaving && (isOn || hasGuest) }
    func holds(_ page: Page) -> Bool { pages.contains { $0.uuid == page.uuid } }
}

/// Between which blocks of a page something would be left.
struct CarryLine: Equatable {
    var page: UUID
    /// The block it goes under; at the top without one.
    var after: UUID?
    /// On the screen.
    var frame: CGRect
}

/// Where the folders and pages of a shelf are, for a finger to find them. Never observed: it
/// changes with every scroll.
@MainActor
final class ShelfMap {
    var spots: [String: (page: Page, frame: CGRect, takes: Bool)] = [:]
    /// Where something with a menu of its own is.
    var busy: [String: CGRect] = [:]

    func item(at point: CGPoint) -> (page: Page, frame: CGRect)? {
        // The strip of favorites goes over what's behind its edges.
        spots.values.filter { $0.frame.contains(point) }.min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }.map { ($0.page, $0.frame) }
    }
}

/// What's carried, under the finger.
struct CarryLayer: View {
    let carry: Carry

    var body: some View {
        GeometryReader { _ in
            if carry.isOn {
                let pile = Array(carry.pages.prefix(3).enumerated())
                ZStack {
                    ForEach(pile.reversed(), id: \.element.uuid) { index, page in
                        Group {
                            if page.isFolder { FolderStanding(folder: page, width: 116) } else {
                                PaperIcon(paper: FolderPapers.shared.paper(page), width: 78)
                            }
                        }
                        .rotationEffect(.degrees(index == 0 ? 0 : index == 1 ? -5 : 5))
                        .offset(x: CGFloat(index) * 5, y: CGFloat(index) * 4)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if carry.pages.count > 1 {
                        Text(carry.pages.count, format: .number)
                            .font(.footnote.weight(.bold)).monospacedDigit().foregroundStyle(Theme.onAccent)
                            .padding(.horizontal, 8).frame(minWidth: 26, minHeight: 26).background(Theme.accent, in: .capsule)
                            .offset(x: 10, y: -10)
                    }
                }
                .shadow(color: .black.opacity(0.2), radius: 22, y: 12)
                .overlay(alignment: .top) { if let here = carry.here { CarryWords(words: here).offset(y: -40) } }
                .scaleEffect(carry.isLeaving ? 0.4 : isGoingIn ? 0.72 : 1)
                .opacity(carry.isLeaving ? 0 : 1)
                .animation(Theme.Motion.lively, value: isGoingIn)
                .modifier(PickedUp())
                .position(x: carry.finger.x, y: carry.finger.y - 26)
                // It moves from its first instant: a transition cut short by the finger left it unseen.
                .transition(.identity)
            }
        }
        .overlay { CarrySigns(carry: carry) }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var isGoingIn: Bool { if case .into = carry.drop { true } else { carry.isOut } }
}

/// It grows as it's picked up, seen from the start.
private struct PickedUp: ViewModifier {
    @State private var isUp = false

    func body(content: Content) -> some View {
        content.scaleEffect(isUp ? 1 : 0.8).onAppear { withAnimation(Theme.Motion.pop) { isUp = true } }
    }
}

/// What it would do here, said over it.
private struct CarryWords: View {
    let words: String

    var body: some View {
        Text(verbatim: words)
            .font(.footnote.weight(.semibold)).foregroundStyle(Theme.onAccent)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 12).frame(height: 28).background(Theme.accent, in: .capsule)
            .transition(.scale(scale: 0.8).combined(with: .opacity))
    }
}

/// The line between two blocks where it would be left, and the words over what comes from outside,
/// which the system draws itself.
private struct CarrySigns: View {
    let carry: Carry

    var body: some View {
        GeometryReader { room in
            ZStack(alignment: .topLeading) {
                if let line = carry.line {
                    Capsule().fill(Theme.accent).frame(width: line.frame.width, height: 3)
                        .position(x: line.frame.midX, y: line.frame.midY)
                        .transition(.opacity)
                }
                if carry.hasGuest, let here = carry.here {
                    CarryWords(words: here).position(x: min(max(carry.finger.x, 110), max(room.size.width - 110, 110)), y: max(carry.finger.y - 96, 70))
                }
            }
        }
    }
}

// MARK: - The place all of it happens in

/// A place seen as a shelf: it scrolls, and what's on it is held, carried, swept over and pinched.
struct ShelfScroll<Content: View>: View {
    /// The folder shown, or Projects.
    let place: Page?
    let desk: LibraryDesk
    let index: LibraryIndex
    /// Everything on the shelf, in the order it's seen.
    let items: [Page]
    /// Whether things can be put here, and in order; one that fills itself takes nothing.
    var isFixed = false
    /// How far it's scrolled.
    var scrolled: (CGFloat) -> Void = { _ in }
    @ViewBuilder let content: Content

    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel
    @State private var scroll = ScrollPosition()
    @State private var reach = Reach()
    @State private var edge = 0
    @State private var pressed: (point: CGPoint, screen: CGPoint, page: Page?)?
    /// The finger over the shelf, and what was chosen before it swept across.
    @State private var point = CGPoint.zero
    @State private var sweep: (start: UUID, before: Set<UUID>)?
    @State private var hasPinched = false
    @GestureState private var isPinching = false
    @State private var closed: Set<UUID> = []
    /// What's in hand when `closed` was looked at.
    @State private var closedFor: Set<UUID> = []
    @State private var tall: CGFloat = 0
    @State private var isCarrying = false
    /// The folder or page what's in hand rests on: held there a moment, it opens.
    @State private var resting: UUID?

    @MainActor
    private final class Reach { var offset: CGFloat = 0, length: CGFloat = 0, height: CGFloat = 0, inset: CGFloat = 0
        /// What's seen of it, on the screen, between the bars.
        var seen = CGRect.zero
    }

    static var space: String { "shelf" }
    private var carry: Carry { appModel.carry }
    private var view: LibraryView { LibraryStore.shared.view(place?.uuid) }
    private var canPlace: Bool { !isFixed && view.order == .manual }

    var body: some View {
        ScrollView {
            content
                .frame(maxWidth: .infinity, minHeight: tall, alignment: .top)
                .background { Color.clear.contentShape(.rect) }
                .coordinateSpace(.named(Self.space))
                .gesture(ShelfPress(isQuick: desk.isChoosing, space: Self.space, action: hold))
                .gesture(ShelfClick(space: Self.space) { point, screen in
                    guard !desk.isChoosing, !appModel.handsFull else { return }
                    hold(.began, point, screen)
                    hold(.ended, point, screen)
                })
                .gesture(ShelfSweep(isOn: desk.isChoosing, space: Self.space, action: swept))
                .simultaneousGesture(
                    MagnifyGesture(minimumScaleDelta: 0.05)
                        .updating($isPinching) { _, state, _ in state = true }
                        .onChanged { pinch in
                            carry.isPinched = true
                            guard !hasPinched, pinch.magnification > 1.22 || pinch.magnification < 0.82 else { return }
                            hasPinched = true
                            step(pinch.magnification > 1 ? 1 : -1)
                        }
                )
        }
        .task(id: isPinching) {
            guard !isPinching else { return }
            hasPinched = false
            // The buttons under the fingers hear of it a moment later.
            try? await Task.sleep(for: .milliseconds(250))
            if !Task.isCancelled { carry.isPinched = false }
        }
        .accessibilityZoomAction { action in step(action.direction == .zoomIn ? 1 : -1) }
        .scrollPosition($scroll)
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: ScrollGeometry.self) { $0 } action: { _, geometry in
            reach.offset = geometry.contentOffset.y
            reach.length = geometry.contentSize.height + geometry.contentInsets.bottom
            reach.height = geometry.containerSize.height
            reach.inset = geometry.contentInsets.top
            scrolled(geometry.contentOffset.y + geometry.contentInsets.top)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height - $0.safeAreaInsets.top - $0.safeAreaInsets.bottom } action: { tall = max(0, $0) }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { reach.seen = $0 }
        .background { StaysPut(isOn: desk.isChoosing) }
        .overlay(alignment: .top) { way }
        .onChange(of: carry.isBrought ? carry.finger : .zero) { _, screen in brought(screen) }
        .onChange(of: carry.arrivals) { if isInFront { letGo() } }
        // On its way elsewhere: this shelf has nothing in hand any more.
        .onChange(of: carry.isTravelling) { _, isGone in
            edge = 0
            resting = nil
            if isGone { isCarrying = false }
        }
        .task(id: resting) { await openRested() }
        .overlay(alignment: .bottom) { UndoPill(offer: appModel.undo) }
        .jfFeedback(.jfSelect, trigger: carry.drop) { $1 != nil && $0 != $1 }
        .background { SweepFeel(desk: desk, isOn: sweep != nil) }
        .task(id: edge) {
            while edge != 0, !Task.isCancelled {
                let before = reach.offset
                let next = min(max(reach.offset + CGFloat(edge) * 8, -reach.inset), max(reach.length - reach.height, -reach.inset))
                scroll.scrollTo(y: next + reach.inset)
                try? await Task.sleep(for: .milliseconds(16))
                guard edge != 0, !Task.isCancelled else { return }
                // The finger stays where it is; the shelf went by under it.
                point.y += reach.offset - before
                if carry.isOn { settle() } else if sweep != nil { choose() }
            }
        }
        // Gone with something in hand: it stays where it was.
        .onDisappear {
            pressed = nil
            edge = 0
            resting = nil
            carry.isPinched = false
            guard isCarrying else { return }
            isCarrying = false
            // On its way to another menu it's still in the hand.
            guard !carry.isTravelling else { return }
            carry.pages = []
            carry.drop = nil
            carry.isOut = false
            carry.isLeaving = false
        }
    }

    /// The one place on screen, and somewhere things can be put.
    private var isInFront: Bool { !isFixed && appModel.landing(at: carry.finger) == .shelf(place?.uuid) }

    /// Something brought from another place, over this shelf.
    private func brought(_ screen: CGPoint) {
        guard carry.isBrought, isInFront, reach.seen.contains(screen) else {
            if edge != 0 { edge = 0 }
            if resting != nil { resting = nil }
            return
        }
        // It wasn't picked up here: what it can't go into is looked at again.
        if carry.isOn, closedFor != Set(carry.pages.map(\.uuid)) { close(to: carry.pages) }
        point = CGPoint(x: screen.x - reach.seen.minX, y: screen.y - reach.seen.minY + reach.offset + reach.inset)
        let isOut = carry.isOn && place != nil && carry.outPlace.contains(screen)
        if carry.isOut != isOut { carry.isOut = isOut }
        follow(screen)
        settle()
    }

    /// Nothing goes into itself, into a code project or where this account only looks.
    private func close(to pages: [Page]) {
        closedFor = Set(pages.map(\.uuid))
        closed = Set(pages.flatMap { Array($0.subtreeIDs) })
        for page in items where index[page].isProject || !PageRights(page).canEdit || (!index[page].isFolder && !PageRights(page).canMove) { closed.insert(page.uuid) }
    }

    /// Rested on a folder or a page, it opens with the hand still full, to go on inside.
    private func openRested() async {
        guard let id = resting, let page = PageRepository(context: modelContext).page(with: id) else { return }
        let isFolder = index[page].isFolder
        guard isFolder || page.takesThings else { return }
        // A page gives time to leave something on it, which makes a folder with both.
        try? await Task.sleep(for: .milliseconds(isFolder ? 900 : 1200))
        guard !Task.isCancelled, resting == id, carry.isOn || carry.hasGuest, !carry.isLeaving else { return }
        carry.isTravelling = true
        carry.drop = nil
        carry.isOut = false
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if isFolder { appModel.openFolder(page) } else { appModel.open(page) }
    }

    private func step(_ step: Int) {
        let sizes = LibraryView.Size.allCases
        guard let at = sizes.firstIndex(of: view.size), sizes.indices.contains(at + step) else { return }
        withAnimation(Theme.Motion.lively) { LibraryStore.shared.change(place?.uuid) { $0.size = sizes[at + step] } }
    }

    /// The way out of this folder, while something is in hand.
    @ViewBuilder
    private var way: some View {
        if carry.isOn, let place, !isFixed {
            HStack(spacing: 10) {
                GlyphIcon(.arrowUp, size: 18, weight: 2)
                Text("Move out to \(place.parent?.displayTitle ?? String(localized: "Projects"))").font(.subheadline.weight(.medium)).lineLimit(1)
            }
            .foregroundStyle(carry.isOut ? Theme.onAccent : Theme.ink)
            .padding(.horizontal, 20)
            .frame(height: 48)
            .background(carry.isOut ? Theme.accent : .clear, in: .capsule)
            .glassEffect(.regular, in: .capsule)
            .scaleEffect(carry.isOut ? 1.06 : 1)
            .animation(Theme.Motion.quick, value: carry.isOut)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { carry.outPlace = $0.insetBy(dx: -24, dy: -20) }
            .padding(.top, Theme.Space.s)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    // MARK: Held and carried

    private func hold(_ phase: ShelfPress.Phase, _ at: CGPoint, _ screen: CGPoint) {
        // Taken to another menu, it isn't this shelf's any more.
        if carry.isTravelling, phase != .began { return }
        switch phase {
        case .began:
            guard !carry.isPinched else { return }
            let found = desk.map.item(at: at)
            if desk.isChoosing {
                // Held still it's only a slow touch, which chooses.
                if let found { pressed = (at, screen, found.page) }
                return
            }
            if found == nil, desk.map.busy.values.contains(where: { $0.contains(at) }) { return }
            pressed = (at, screen, found?.page)
            if let found {
                let corner = CGPoint(x: screen.x - (at.x - found.frame.minX), y: screen.y - (at.y - found.frame.minY))
                desk.lift(found.page, from: CGRect(origin: corner, size: found.frame.size), index: index, context: modelContext, appModel: appModel)
            } else {
                let menu = ShelfMenuPanel(place: place, desk: desk, isFixed: isFixed)
                appModel.floating.show(UUID(), at: CGRect(origin: screen, size: CGSize(width: 1, height: 1)), lifted: Color.clear.frame(width: 1, height: 1), menu: menu)
            }
        case .moved:
            if let pressed {
                guard hypot(screen.x - pressed.screen.x, screen.y - pressed.screen.y) > 12 else { return }
                self.pressed = nil
                guard let page = pressed.page else { return }
                appModel.floating.drop()
                take(desk.chosen?.contains(page.uuid) == true ? items.filter { desk.chosen?.contains($0.uuid) == true } : [page], at: at, screen: screen)
            }
            guard carry.isOn else { return }
            point = at
            carry.finger = screen
            let isOut = place != nil && !isFixed && carry.outPlace.contains(screen)
            if carry.isOut != isOut { carry.isOut = isOut }
            follow(screen)
            settle()
        case .ended:
            pressed = nil
            guard carry.isOn else { return }
            letGo()
        case .cancelled:
            // Something else took the screen: nothing moves.
            pressed = nil
            guard carry.isOn, !carry.isLeaving else { return }
            carry.drop = nil
            carry.isOut = false
            letGo()
        }
    }

    /// Near the top or the bottom, the shelf moves along.
    private func follow(_ screen: CGPoint) {
        let new = screen.y < reach.seen.minY + 54 ? -1 : screen.y > reach.seen.maxY - 60 ? 1 : 0
        if edge != new { edge = new }
    }

    private func take(_ pages: [Page], at: CGPoint, screen: CGPoint) {
        let pages = PageRepository(context: modelContext).topmost(pages.filter { PageRights($0).canMove })
        guard !pages.isEmpty else {
            appModel.undo.offer("This page can't be moved", button: "OK") {}
            return
        }
        point = at
        carry.finger = screen
        carry.isLeaving = false
        carry.drop = nil
        carry.isOut = false
        close(to: pages)
        isCarrying = true
        withAnimation(Theme.Motion.pop) { carry.pages = pages }
    }

    private func settle() {
        guard !carry.isLeaving else { return }
        guard !carry.isOut else {
            if carry.drop != nil { carry.drop = nil }
            resting = nil
            return
        }
        let spots = desk.map.spots.values.filter(\.takes).map { spot in
            ShelfDrop.Spot(id: spot.page.uuid, kind: index[spot.page].isFolder ? .folder : spot.page.fileType != nil || index[spot.page].isProject ? .file : .page,
                           x: spot.frame.minX, y: spot.frame.minY, width: spot.frame.width, height: spot.frame.height)
        }
        let isFile = carry.pages.contains { $0.fileType != nil }
        var drop = ShelfDrop.resolve(x: point.x, y: point.y, spots: spots, carried: Set(carry.pages.map(\.uuid)), closed: closed,
                                     holdsFolders: carry.pages.contains { index[$0].isFolder }, canPlace: canPlace && !carry.hasGuest)
        // A favorite takes nothing itself, but it's a way in like the others.
        let under = edge == 0 && drop == nil ? desk.map.item(at: point)?.page.uuid : nil
        let opens = under.flatMap { id in closed.contains(id) || carry.pages.contains { $0.uuid == id } ? nil : id }
        let rest: UUID? = switch drop {
        case .into(let id), .join(let id): edge == 0 ? id : nil
        default: opens
        }
        if resting != rest { resting = rest }
        if case .join = drop, isFile || isFixed || carry.hasGuest { drop = nil }
        if carry.drop != drop { withAnimation(Theme.Motion.quick) { carry.drop = drop } }
    }

    private func letGo() {
        edge = 0
        resting = nil
        isCarrying = false
        let pages = carry.pages, drop = carry.drop, isOut = carry.isOut, wasBrought = carry.isTravelling
        let repository = PageRepository(context: modelContext)
        withAnimation(Theme.Motion.standard) { carry.isLeaving = true }
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            if carry.isLeaving { carry.pages = []; carry.isLeaving = false }
        }
        carry.drop = nil
        carry.isOut = false
        if isOut, let place {
            desk.move(pages, to: place.parent, repository, appModel)
            return
        }
        guard let drop else {
            // Brought here and left on nothing in particular: it stays in this place.
            if wasBrought { desk.move(pages, to: place, repository, appModel) }
            return
        }
        switch drop {
        case .into(let id):
            guard let folder = repository.page(with: id) else { return }
            desk.move(pages, to: folder, repository, appModel)
        case .join(let id):
            guard let other = repository.page(with: id) else { return }
            desk.gather([other] + pages, beside: other, repository, appModel)
        case .before(let id), .after(let id):
            // Among all that's in this place, its folders and its pages in one line.
            let carried = Set(pages.map(\.uuid))
            let line = (place?.visibleChildren ?? repository.rootPages()).filter { !carried.contains($0.uuid) }
            guard let at = line.firstIndex(where: { $0.uuid == id }) else { return }
            var next = line.indices.contains(at) ? line[at] : nil
            if case .after = drop { next = line.indices.contains(at + 1) ? line[at + 1] : nil }
            desk.place("Order changed", pages, in: place, before: next, repository, appModel)
        }
    }

    // MARK: Swept over

    private func swept(_ phase: ShelfPress.Phase, _ at: CGPoint, _ screen: CGPoint) {
        point = at
        switch phase {
        case .began:
            guard let page = desk.map.item(at: at)?.page else { return }
            sweep = (page.uuid, desk.chosen ?? [])
            choose()
        case .moved:
            guard sweep != nil else { return }
            follow(screen)
            choose()
        case .ended, .cancelled:
            edge = 0
            sweep = nil
        }
    }

    private func choose() {
        guard let sweep, let page = desk.map.item(at: point)?.page else { return }
        let new = SweepSelection.select(sweep.before, in: items.map(\.uuid), from: sweep.start, to: page.uuid)
        if new != desk.chosen { withAnimation(Theme.Motion.quick) { desk.chosen = new } }
    }
}

/// A tick under the finger for each thing swept over. Apart, so the shelf isn't drawn again.
private struct SweepFeel: View {
    let desk: LibraryDesk
    let isOn: Bool

    var body: some View {
        Color.clear.jfFeedback(.jfSelect, trigger: desk.chosen?.count ?? 0) { isOn && $0 != $1 }
    }
}

extension View {
    /// Says where this page is on its shelf. `takes`: whether something can be dropped by it.
    func onShelf(_ page: Page, in desk: LibraryDesk, key: String = "", takes: Bool = true) -> some View {
        modifier(OnShelf(page: page, desk: desk, key: key + page.uuid.uuidString, takes: takes))
    }
}

/// Keeps its own place in mind: a shelf come back to appears again without moving, and nothing
/// would say where its things are.
private struct OnShelf: ViewModifier {
    let page: Page
    let desk: LibraryDesk
    let key: String
    let takes: Bool

    /// Not a value, so writing in it never draws anything.
    @MainActor
    private final class Place { var frame: CGRect? }
    @State private var place = Place()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("shelf")) } action: { frame in
                place.frame = frame
                desk.map.spots[key] = (page, frame, takes)
            }
            .onAppear { if let frame = place.frame { desk.map.spots[key] = (page, frame, takes) } }
            .onDisappear { desk.map.spots[key] = nil }
    }
}

/// The same for something with a menu of its own.
struct BusyOnShelf: ViewModifier {
    let id: UUID
    let desk: LibraryDesk

    @MainActor
    private final class Place { var frame: CGRect? }
    @State private var place = Place()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("shelf")) } action: { frame in
                place.frame = frame
                desk.map.busy[id.uuidString] = frame
            }
            .onAppear { if let frame = place.frame { desk.map.busy[id.uuidString] = frame } }
            .onDisappear { desk.map.busy[id.uuidString] = nil }
    }
}

extension AppModel {
    /// Something is held or carried: what's under the finger isn't being tapped.
    var handsFull: Bool { floating.shown != nil || carry.isOn || carry.hasGuest || carry.isPinched || dayCarry.isOn }
}

/// A press that opens a menu, or turns into carrying. The system's own recognizer, on the whole
/// shelf and not on each thing, so it goes on when what was held scrolls out of sight.
struct ShelfPress: UIGestureRecognizerRepresentable {
    enum Phase { case began, moved, ended, cancelled }
    let isQuick: Bool
    let space: String
    let action: (Phase, _ point: CGPoint, _ screen: CGPoint) -> Void

    /// It goes along with the button under it, which would keep it from ever beginning; the
    /// button then does nothing (`AppModel.handsFull`). Once held, the shelf doesn't scroll.
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            !(other is UIPanGestureRecognizer) && !(other is UIPinchGestureRecognizer)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let press = UILongPressGestureRecognizer()
        press.delegate = context.coordinator
        press.minimumPressDuration = isQuick ? 0.22 : 0.36
        return press
    }

    func updateUIGestureRecognizer(_ press: UILongPressGestureRecognizer, context: Context) {
        let time = isQuick ? 0.22 : 0.36
        if press.state == .possible, press.minimumPressDuration != time { press.minimumPressDuration = time }
    }

    func handleUIGestureRecognizerAction(_ press: UILongPressGestureRecognizer, context: Context) {
        let point = context.converter.location(in: .named(space)), screen = context.converter.location(in: .global)
        switch press.state {
        case .began: action(.began, point, screen)
        // A second finger lets go.
        case .changed: if press.numberOfTouches > 1 { action(.ended, point, screen); press.isEnabled = false; press.isEnabled = true } else { action(.moved, point, screen) }
        case .ended: action(.ended, point, screen)
        case .cancelled, .failed: action(.cancelled, point, screen)
        default: break
        }
    }
}

/// A click with the other button, for a menu at once.
struct ShelfClick: UIGestureRecognizerRepresentable {
    let space: String
    let action: (_ point: CGPoint, _ screen: CGPoint) -> Void

    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        let tap = UITapGestureRecognizer()
        tap.buttonMaskRequired = .secondary
        tap.allowedTouchTypes = [UITouch.TouchType.indirectPointer.rawValue as NSNumber]
        return tap
    }

    func handleUIGestureRecognizerAction(_ tap: UITapGestureRecognizer, context: Context) {
        if tap.state == .ended { action(context.converter.location(in: .named(space)), context.converter.location(in: .global)) }
    }
}

/// A finger going sideways over the shelf while choosing. Up and down it scrolls, as always.
private struct ShelfSweep: UIGestureRecognizerRepresentable {
    let isOn: Bool
    let space: String
    let action: (ShelfPress.Phase, _ point: CGPoint, _ screen: CGPoint) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) > abs(speed.y) * 1.3
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        pan.maximumNumberOfTouches = 1
        pan.isEnabled = isOn
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        if pan.isEnabled != isOn { pan.isEnabled = isOn }
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let point = context.converter.location(in: .named(space)), screen = context.converter.location(in: .global)
        switch pan.state {
        case .began: action(.began, point, screen)
        case .changed: action(.moved, point, screen)
        case .ended, .cancelled, .failed: action(.ended, point, screen)
        default: break
        }
    }
}

/// While choosing, a stroke to the right chooses and isn't the way back.
private struct StaysPut: UIViewRepresentable {
    let isOn: Bool

    final class Anchor: UIView {
        var isOn = false { didSet { if isOn != oldValue { apply() } } }
        private weak var navigation: UINavigationController?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { navigation?.interactiveContentPopGestureRecognizer?.isEnabled = true } else { apply() }
        }

        private func apply() {
            var next: UIResponder? = self
            while let current = next, !(current is UINavigationController) { next = current.next }
            navigation = next as? UINavigationController ?? navigation
            navigation?.interactiveContentPopGestureRecognizer?.isEnabled = !isOn
        }
    }

    func makeUIView(context: Context) -> Anchor {
        let view = Anchor()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: Anchor, context: Context) { view.isOn = isOn }
}
