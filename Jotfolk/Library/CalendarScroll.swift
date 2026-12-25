import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The place all of the calendar happens in, with the same hands as Projects: something held rises
// with its menu; moved on without letting go, it's carried to another day or another hour; two
// fingers go closer or further. An empty hour held starts a task there.

struct DaysScroll<Content: View>: View {
    let desk: CalendarDesk
    let index: CalendarIndex
    /// How far it's scrolled.
    var scrolled: (CGFloat) -> Void = { _ in }
    @ViewBuilder let content: Content

    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel
    @State private var scroll = ScrollPosition()
    @State private var reach = Reach()
    /// Up or down, while something is held near an edge.
    @State private var edge = 0
    /// Back or forward, held at a side.
    @State private var side = 0
    @State private var pressed: (screen: CGPoint, tasks: [CalendarTask])?
    /// An empty hour held: a task will start there.
    @State private var isAiming = false
    @State private var isCarrying = false
    /// A page, or something from another app, is over the days: let go it's a task on one.
    @State private var isReceiving = false
    @State private var point = CGPoint.zero
    @State private var hasPinched = false
    @GestureState private var isPinching = false
    @State private var tall: CGFloat = 0

    @MainActor
    private final class Reach { var offset: CGFloat = 0, length: CGFloat = 0, height: CGFloat = 0, inset: CGFloat = 0
        var seen = CGRect.zero
    }

    private var carry: DayCarry { appModel.dayCarry }
    private static var space: String { "days" }

    var body: some View {
        ScrollViewReader { reader in
            days
                // Another way of seeing starts from its top; the year, from the month looked at.
                .onChange(of: desk.mode) { settleTop(reader) }
                .onAppear { if desk.mode == .year { settleTop(reader) } }
        }
    }

    private func settleTop(_ reader: ScrollViewProxy) {
        guard desk.mode == .year else { return scroll.scrollTo(edge: .top) }
        Task { @MainActor in
            // Once the months are there.
            try? await Task.sleep(for: .milliseconds(60))
            reader.scrollTo(CalendarYear.place(of: desk.day.month), anchor: .center)
        }
    }

    private var days: some View {
        ScrollView {
            content
                .frame(maxWidth: .infinity, minHeight: tall, alignment: .top)
                .background { Color.clear.contentShape(.rect) }
                .coordinateSpace(.named(Self.space))
                .gesture(ShelfPress(isQuick: false, space: Self.space, action: hold))
                .gesture(ShelfClick(space: Self.space) { point, screen in
                    guard !appModel.handsFull else { return }
                    hold(.began, point, screen)
                    if isAiming { isAiming = false; desk.drop = nil }
                    hold(.ended, point, screen)
                })
                .simultaneousGesture(
                    MagnifyGesture(minimumScaleDelta: 0.05)
                        .updating($isPinching) { _, state, _ in state = true }
                        .onChanged { pinch in
                            appModel.carry.isPinched = true
                            guard !hasPinched, pinch.magnification > 1.25 || pinch.magnification < 0.8 else { return }
                            hasPinched = true
                            if let mode = desk.mode.stepped(pinch.magnification > 1 ? -1 : 1) { desk.see(mode) }
                        }
                )
        }
        .task(id: isPinching) {
            guard !isPinching else { return }
            hasPinched = false
            // The buttons under the fingers hear of it a moment later.
            try? await Task.sleep(for: .milliseconds(250))
            if !Task.isCancelled { appModel.carry.isPinched = false }
        }
        .accessibilityZoomAction { action in if let mode = desk.mode.stepped(action.direction == .zoomIn ? -1 : 1) { desk.see(mode) } }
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
        .onChange(of: appModel.carry.isBrought ? appModel.carry.finger : .zero) { _, screen in brought(screen) }
        // The finger was heard before the place under it was found: the words say the one that was.
        .onChange(of: desk.drop) {
            guard isReceiving, appModel.carry.isBrought, appModel.carry.here != nil, let drop = appModel.dayLanding else { return }
            appModel.carry.here = drop.taskWords
        }
        .overlay(alignment: .bottom) { UndoPill(offer: appModel.undo) }
        .jfFeedback(.jfSelect, trigger: desk.drop) { $1 != nil && $0 != $1 }
        .task(id: edge) {
            while edge != 0, !Task.isCancelled {
                let before = reach.offset
                scroll.scrollTo(y: min(max(reach.offset + CGFloat(edge) * 8, -reach.inset), max(reach.length - reach.height, -reach.inset)) + reach.inset)
                try? await Task.sleep(for: .milliseconds(16))
                guard edge != 0, !Task.isCancelled else { return }
                // The finger stays where it is; the days went by under it.
                point.y += reach.offset - before
                settle()
            }
        }
        // Held at a side, the pages turn one after another.
        .task(id: side) {
            while side != 0, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(650))
                guard side != 0, !Task.isCancelled else { return }
                desk.turn(side, today: index.today)
                try? await Task.sleep(for: .milliseconds(420))
                guard side != 0, !Task.isCancelled else { return }
                settle()
            }
        }
        .onDisappear {
            pressed = nil
            edge = 0
            side = 0
            isAiming = false
            isReceiving = false
            desk.drop = nil
            appModel.carry.isPinched = false
            guard isCarrying else { return }
            isCarrying = false
            carry.tasks = []
            carry.isLeaving = false
        }
    }

    /// Something brought from another menu.
    private func brought(_ screen: CGPoint) {
        guard appModel.carry.isBrought, appModel.landing(at: screen) == .days, reach.seen.contains(screen) else {
            if isReceiving { isReceiving = false; rest() }
            return
        }
        isReceiving = true
        point = CGPoint(x: screen.x - reach.seen.minX, y: screen.y - reach.seen.minY + reach.offset + reach.inset)
        follow(screen, sides: true)
        settle()
    }

    // MARK: Held

    private func hold(_ phase: ShelfPress.Phase, _ at: CGPoint, _ screen: CGPoint) {
        switch phase {
        case .began:
            guard !appModel.carry.isPinched else { return }
            point = at
            func onScreen(_ frame: CGRect) -> CGRect { CGRect(origin: CGPoint(x: screen.x - (at.x - frame.minX), y: screen.y - (at.y - frame.minY)), size: frame.size) }
            if let found = desk.map.task(at: at) {
                pressed = (screen, found.task.isEcho ? [] : [found.task])
                lift(found.task, from: onScreen(found.frame))
                return
            }
            if desk.map.busy.values.contains(where: { $0.contains(at) }) { return }
            switch desk.map.place(at: at)?.place {
            case .day(let day):
                pressed = (screen, index.tasks(day).filter { !$0.isDone })
                lift(day, from: onScreen(desk.map.place(at: at)?.frame ?? .zero))
            case .hours, .untimed:
                isAiming = true
                settle()
            case nil:
                pressed = (screen, [])
                appModel.floating.show(UUID(), at: CGRect(origin: screen, size: CGSize(width: 1, height: 1)), lifted: Color.clear.frame(width: 1, height: 1), menu: CalendarMenuPanel(desk: desk))
            }
        case .moved:
            point = at
            if isAiming {
                follow(screen, sides: false)
                settle()
                return
            }
            if let pressed {
                guard hypot(screen.x - pressed.screen.x, screen.y - pressed.screen.y) > 12 else { return }
                self.pressed = nil
                guard !pressed.tasks.isEmpty else { return }
                appModel.floating.drop()
                take(pressed.tasks, screen)
            }
            guard carry.isOn, !carry.isLeaving else { return }
            carry.finger = screen
            follow(screen, sides: true)
            settle()
        case .ended:
            pressed = nil
            if isAiming {
                let drop = desk.drop
                rest()
                if let drop { desk.draft = TaskDraft(day: drop.day, time: drop.time) }
            } else if carry.isOn {
                letGo()
            }
        case .cancelled:
            pressed = nil
            if carry.isOn { desk.drop = nil; letGo() }
            rest()
        }
    }

    private func rest() {
        isAiming = false
        edge = 0
        side = 0
        if desk.drop != nil { withAnimation(Theme.Motion.quick) { desk.drop = nil } }
    }

    private func lift(_ task: CalendarTask, from frame: CGRect) {
        let floating = appModel.floating
        floating.show(UUID(), at: frame, lifted: TaskLift(task: task, start: frame.size, today: index.today, floating: floating), menu: TaskMenuPanel(task: task, desk: desk, today: index.today))
    }

    private func lift(_ day: DueDay, from frame: CGRect) {
        let floating = appModel.floating
        floating.show(UUID(), at: frame, lifted: DayLift(day: day, start: frame.size, floating: floating), menu: DayMenuPanel(day: day, index: index, desk: desk))
    }

    /// Near the top or the bottom the days move along; at a side, the page turns.
    private func follow(_ screen: CGPoint, sides: Bool) {
        let new = screen.y < reach.seen.minY + 60 ? -1 : screen.y > reach.seen.maxY - 46 ? 1 : 0
        if edge != new { edge = new }
        let turn = !sides || desk.mode == .agenda ? 0 : screen.x < reach.seen.minX + 22 ? -1 : screen.x > reach.seen.maxX - 22 ? 1 : 0
        if side != turn { side = turn }
    }

    private func take(_ tasks: [CalendarTask], _ screen: CGPoint) {
        let tasks = tasks.filter { PageRights($0.page).canEdit }
        guard !tasks.isEmpty else {
            appModel.undo.offer("You can only look at this page", button: "OK") {}
            return
        }
        carry.finger = screen
        carry.isLeaving = false
        isCarrying = true
        withAnimation(Theme.Motion.lively) { carry.tasks = tasks }
    }

    private func settle() {
        guard isAiming || isReceiving || (carry.isOn && !carry.isLeaving) else { return }
        let drop = desk.map.drop(at: point)
        if desk.drop != drop { withAnimation(Theme.Motion.quick) { desk.drop = drop } }
    }

    private func letGo() {
        let tasks = carry.tasks, drop = desk.drop
        isCarrying = false
        rest()
        withAnimation(Theme.Motion.standard) { carry.isLeaving = true }
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            if carry.isLeaving { carry.tasks = []; carry.isLeaving = false }
        }
        if let drop { desk.move(tasks, to: drop, modelContext, appModel) }
    }
}

// MARK: - In the hand

/// The tasks carried, under the finger.
struct DayCarryLayer: View {
    let carry: DayCarry

    var body: some View {
        GeometryReader { _ in
            if let first = carry.tasks.first {
                TaskSlip(task: first)
                    .background {
                        if carry.tasks.count > 1 { RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.card).rotationEffect(.degrees(4)).offset(x: 4, y: 5).jfShadow(.resting) }
                    }
                    .overlay(alignment: .topTrailing) {
                        if carry.tasks.count > 1 {
                            Text(carry.tasks.count, format: .number)
                                .font(.footnote.weight(.bold)).monospacedDigit().foregroundStyle(Theme.onAccent)
                                .padding(.horizontal, 8).frame(minWidth: 26, minHeight: 26).background(Theme.accent, in: .capsule)
                                .offset(x: 10, y: -10)
                        }
                    }
                    .rotationEffect(.degrees(-2.5))
                    .jfShadow(.lifted)
                    .scaleEffect(carry.isLeaving ? 0.4 : 1)
                    .opacity(carry.isLeaving ? 0 : 1)
                    .position(x: carry.finger.x, y: carry.finger.y - 44)
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A task as a slip of paper with its project's paint along its side.
struct TaskSlip: View {
    let task: CalendarTask

    var body: some View {
        HStack(spacing: 10) {
            Capsule().fill(task.paint.paint).frame(width: 5)
            VStack(alignment: .leading, spacing: 1) {
                Text(task.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                Text(task.time.map { ReminderFormat.label(for: $0) } ?? task.page.displayTitle).font(.caption).foregroundStyle(Theme.graphite).lineLimit(1)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 11)
        .padding(.leading, 11)
        .padding(.trailing, 16)
        .frame(maxWidth: 220, alignment: .leading)
        .fixedSize()
        .background(Theme.card, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
    }
}

// MARK: - Pages side by side

/// Days, weeks or months one beside another, turned with the finger as pages are.
struct DayPager<Content: View>: View {
    @Binding var page: Int
    let height: CGFloat
    @ViewBuilder let content: (Int) -> Content
    @State private var at: Int?

    init(page: Binding<Int>, height: CGFloat, @ViewBuilder content: @escaping (Int) -> Content) {
        _page = page
        self.height = height
        self.content = content
        _at = State(initialValue: page.wrappedValue)
    }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 0) {
                ForEach(-3700...3700, id: \.self) { content($0).containerRelativeFrame(.horizontal, alignment: .top) }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $at)
        .scrollIndicators(.hidden)
        .frame(height: height, alignment: .top)
        .onChange(of: at) { if let at, at != page { page = at } }
        .onChange(of: page) {
            guard at != page else { return }
            // Far away it's there at once; next door it slides.
            if let at, abs(at - page) == 1 { withAnimation(Theme.Motion.standard) { self.at = page } } else { at = page }
        }
        .accessibilityAdjustableAction { page += $0 == .increment ? 1 : -1 }
    }
}
