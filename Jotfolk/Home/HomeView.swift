import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Home: a board of widgets, each with something live to see or do, as big and in the order the
/// person wants. A long press on one offers its sizes and settings; "Edit Home", or a long press
/// on the page, sets them all loose: they're dragged about, resized by their corner, taken off
/// with −, and + opens the gallery. The greeting stays under the title, with the account and the
/// bell in the bar.
struct HomeView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    @Query(filter: #Predicate<Page> { $0.trashedAt == nil }, sort: \Page.updatedAt, order: .reverse)
    private var pages: [Page]
    @Query(filter: #Predicate<Block> { $0.typeRaw == "todo" })
    private var todos: [Block]
    @AppStorage("account.name") private var accountName = ""

    @State private var store = HomeStore()
    @State private var today = DueDay.today()
    @State private var activity = AccountActivity.empty
    /// Tasks checked here, which stay crossed out until Home is left, so the check is seen.
    @State private var justDone: Set<UUID> = []

    @State private var isEditing = false
    @State private var scroll = ScrollPosition()
    @State private var reach = BoardReach()
    @State private var showsGallery = false
    @State private var configured: HomeWidget?
    @State private var bulletin: AgentCard?
    @State private var showsNotifications = false
    @State private var showsAccount = false
    @State private var openedAgent: OpenedAgent?

    private var repository: PageRepository { PageRepository(context: modelContext) }

    var body: some View {
        let data = HomeData.read(pages: pages, todos: todos, justDone: justDone, activity: activity, today: today)
        ScrollView {
            VStack(spacing: Theme.Space.xl) {
                WidgetBoard(store: store, data: data, actions: actions, isEditing: $isEditing, reach: reach) { distance in
                    // As far as the page goes, and no more.
                    let next = min(max(reach.offset + distance, -reach.inset), max(reach.length - reach.height, -reach.inset))
                    scroll.scrollTo(y: next + reach.inset)
                }
                editButton
            }
            .padding(.horizontal, Theme.Space.l)
            .padding(.top, Theme.Space.m)
            .padding(.bottom, Theme.Space.xxxl)
            .frame(maxWidth: 1320)
            .frame(maxWidth: .infinity)
            .background {
                // The page between the widgets, for a long press as on the Home Screen.
                Color.clear.contentShape(.rect).onLongPressGesture { edit(true) }
            }
        }
        .scrollPosition($scroll)
        .onScrollGeometryChange(for: ScrollGeometry.self) { $0 } action: { _, geometry in
            reach.offset = geometry.contentOffset.y
            reach.length = geometry.contentSize.height + geometry.contentInsets.bottom
            reach.height = geometry.containerSize.height
            reach.inset = geometry.contentInsets.top
        }
        .pullToSync()
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.page)
        .navigationTitle("Home")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .navigationSubtitle(Text(verbatim: HomeGreeting.line(name: accountName)))
        .toolbar { toolbar }
        .jfFeedback(.jfSelect, trigger: isEditing)
        .sheet(isPresented: $showsGallery) {
            WidgetGallery(data: data) { widget in
                withAnimation(Theme.Motion.lively) { store.add(widget) }
            }
            .presentationBackground(Theme.page)
        }
        .sheet(item: $configured) { widget in
            WidgetSettings(widget: widget, data: data, actions: actions) { changed in
                withAnimation(Theme.Motion.lively) { store.update(changed) }
            }
            .presentationBackground(Theme.page)
        }
        .sheet(item: $bulletin) { card in BulletinSheet(card: card, openPage: openPage, openChat: openAgent).presentationBackground(Theme.page) }
        .sheet(isPresented: $showsNotifications) { NotificationsView().presentationBackground(Theme.page) }
        .sheet(isPresented: $showsAccount) { AccountView().presentationBackground(Theme.page) }
        .fullScreenCover(item: $openedAgent) { open in
            NavigationStack { AgentDetailView(id: open.id, isCover: true) }
        }
        .task { await AgentsStore.shared.refresh() }
        // Each agent that keeps a card gets its own widget, the first time.
        .onChange(of: AgentsStore.shared.cards.map(\.id), initial: true) { _, agents in store.board.place(agents: agents) }
        .onAppear { refresh() }
        .onDisappear {
            justDone = []
            edit(false)
        }
        .onChange(of: scenePhase) { if scenePhase == .active { refresh() } }
        // Opening a page from a sheet closes it, so the page is in front.
        .onChange(of: appModel.homePath) { closeSheets() }
        .onChange(of: appModel.selection) { closeSheets() }
        #if DEBUG
        .onAppear { openForScreenshots() }
        #endif
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if isEditing {
            ToolbarItem(placement: .navigation) {
                Button { showsGallery = true } label: { Image(systemName: "plus") }
                    .tint(Theme.ink)
                    .accessibilityLabel(Text("Add Widget"))
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { edit(false) }
            }
        } else {
            // iPhone: the account at the top left. iPad and Mac keep it at the foot of the sidebar.
            if appModel.usesTabs {
                ToolbarItem(placement: .navigation) {
                    Button { showsAccount = true } label: { AccountAvatar(name: accountName, size: 28) }
                        .accessibilityLabel(Text("Account"))
                }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                let news = NotificationBadge.count(todos: todos.filter { !$0.isChecked })
                // The bell swings when tapped; something new lays a drop of paint beside it.
                InkBellButton(hasNews: news > 0) { showsNotifications = true }
                    .accessibilityLabel(Text("Notifications"))
                    .accessibilityValue(Text("\(news)"))
                // On iPhone the + lives in the tab bar; iPad and Mac keep it here.
                if !appModel.usesTabs {
                    InkPlusButton(title: "New Project") { appModel.newPageRequest += 1 }
                }
            }
        }
    }

    private var editButton: some View {
        Button { isEditing ? (showsGallery = true) : edit(true) } label: {
            HStack(spacing: Theme.Space.s) {
                GlyphIcon(isEditing ? .plus : .grid, size: 17, weight: GlyphStroke.control)
                Text(isEditing ? "Add Widget" : "Edit Home").font(.subheadline.weight(.medium))
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, Theme.Space.xs)
            .frame(height: 30)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
    }

    private func edit(_ on: Bool) {
        guard isEditing != on else { return }
        withAnimation(Theme.Motion.standard) { isEditing = on }
    }

    private func closeSheets() {
        showsNotifications = false
        showsAccount = false
        bulletin = nil
    }

    private func refresh() {
        today = .today()
        activity = .read(in: modelContext)
    }

    // MARK: - What widgets do

    private var actions: HomeActions {
        HomeActions(
            open: { page, source in
                if let source { appModel.zoomSource = PageZoomSource(id: source, page: page.uuid) }
                appModel.open(page)
            },
            toggle: toggle,
            calendar: { appModel.go(to: .calendar) },
            bulletin: { bulletin = $0 },
            link: { openURL($0) },
            ask: { question in
                appModel.composerDraft = question.isEmpty ? nil : question
                appModel.openJot()
                appModel.openAgentID = nil
                appModel.composerFocusRequest += 1
            },
            jot: { text in
                Jot.create(from: text, in: modelContext)
                Sounds.play(.create)
                refresh()
            },
            agents: {
                appModel.openJot()
                if appModel.usesTabs { appModel.isAssistantDrawerOpen = true }
            },
            configure: { configured = $0 },
            folder: { appModel.openFolder($0) }
        )
    }

    private func toggle(_ block: Block) {
        let wasOpen = DayProgress.isOpenToday(block, today: today)
        if !block.isChecked { justDone.insert(block.uuid) }
        withAnimation { repository.toggleDone(block, today: today) }
        DayProgress.didToggle(block, wasOpenToday: wasOpen, today: today)
        if block.reminderTime != nil { ReminderScheduler.shared.refreshSoon() }
    }

    /// Opens a page an agent's bulletin points to, when this device has it.
    private func openPage(_ id: UUID) {
        guard let page = pages.first(where: { $0.uuid == id }) else { return }
        bulletin = nil
        appModel.open(page)
    }

    /// On the phone the agent's chat takes the Assistant tab, as from the drawer; elsewhere it
    /// opens over everything.
    private func openAgent(_ id: UUID) {
        bulletin = nil
        if appModel.usesTabs {
            appModel.openAgentID = id
            appModel.isAssistantDrawerOpen = false
            appModel.tab = .jot
        } else {
            Task {
                try? await Task.sleep(for: .milliseconds(350))
                openedAgent = OpenedAgent(id: id)
            }
        }
    }

    #if DEBUG
    /// Screenshots: `-homeSheet account|notifications|gallery|edit|settings|bulletin`, and
    /// `-homeBoard kind:size:paint,…` for a board of its own.
    private func openForScreenshots() {
        let arguments = ProcessInfo.processInfo.arguments
        func value(_ name: String) -> String? {
            arguments.firstIndex(of: name).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
        }
        if let board = value("-homeBoard") {
            store.board.widgets = board.split(separator: ",").compactMap { entry in
                let parts = entry.split(separator: ":").map(String.init)
                guard let kind = HomeWidget.Kind(rawValue: parts[0]) else { return nil }
                var widget = HomeWidget(kind: kind, size: parts.count > 1 ? HomeWidget.Size(rawValue: parts[1]) ?? .small : .small, paint: parts.count > 2 ? parts[2] : nil)
                if kind == .countdown { widget.title = "Examen de Fisiología"; widget.day = today.adding(days: 12) }
                return widget
            }
        }
        switch value("-homeSheet") {
        case "account": showsAccount = true
        case "notifications": showsNotifications = true
        case "gallery": showsGallery = true
        case "edit": isEditing = true
        case "settings": configured = store.board.widgets.first
        case "bulletin": Task { try? await Task.sleep(for: .seconds(1)); bulletin = AgentsStore.shared.cards.first }
        default: break
        }
    }
    #endif
}

// MARK: - The board

/// Where the page is scrolled to, kept out of what redraws it.
@MainActor
private final class BoardReach {
    var offset: CGFloat = 0, length: CGFloat = 0, height: CGFloat = 0, inset: CGFloat = 0
    /// The board's own top, in the page.
    var top: CGFloat = Theme.Space.m
}

/// The widgets in their places. While Home is edited they shake, and each is dragged by itself.
private struct WidgetBoard: View {
    let store: HomeStore
    let data: HomeData
    let actions: HomeActions
    @Binding var isEditing: Bool
    let reach: BoardReach
    /// Scrolls the page by this much.
    let scroll: (CGFloat) -> Void

    /// Toward which edge the page moves while a widget is held near it.
    @State private var edge = 0
    @State private var width: CGFloat = 0
    /// The widget held, where the finger is and where on the widget it took hold.
    @State private var held: UUID?
    @State private var finger = CGPoint.zero
    @State private var grip = CGSize.zero
    @State private var resizing: UUID?

    private static let space = "homeBoard"

    var body: some View {
        let columns = WidgetMetrics.columns(width), side = WidgetMetrics.side(width)
        let widgets = store.board.widgets
        let cells = HomeLayout.place(widgets.map(\.size), columns: columns)
        let rows = cells.map { $0.row + $0.rows }.max() ?? 0
        ZStack(alignment: .topLeading) {
            if width > 0 {
                if widgets.isEmpty { empty }
                ForEach(Array(zip(widgets, cells).enumerated()), id: \.element.0.id) { index, pair in
                    let (widget, cell) = pair
                    let size = WidgetMetrics.size(cell.columns, cell.rows, side: side)
                    let place = CGPoint(x: CGFloat(cell.column) * (side + WidgetMetrics.gap), y: CGFloat(cell.row) * (side + WidgetMetrics.gap))
                    let isHeld = held == widget.id
                    item(widget, size: size, index: index, side: side, columns: columns)
                        .scaleEffect(isHeld ? 1.05 : 1)
                        .shadow(color: .black.opacity(isHeld ? 0.2 : 0), radius: 22, y: 12)
                        .offset(isHeld ? CGSize(width: finger.x - grip.width, height: finger.y - grip.height) : CGSize(width: place.x, height: place.y))
                        .zIndex(isHeld ? 2 : resizing == widget.id ? 1 : 0)
                        .modifier(Holding(isOn: isEditing, space: Self.space) { phase, point in
                            hold(widget, phase: phase, at: point, place: place, size: size, side: side, columns: columns)
                        })
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: rows == 0 ? 240 : WidgetMetrics.size(1, rows, side: side).height, alignment: .topLeading)
        .coordinateSpace(.named(Self.space))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .animation(Theme.Motion.lively, value: store.board)
        .jfFeedback(.jfSelect, trigger: held == nil ? [] : widgets.map(\.id))
        .task(id: edge) {
            while edge != 0, !Task.isCancelled, let held, let widget = store.board.widgets.first(where: { $0.id == held }) {
                let before = reach.offset
                scroll(CGFloat(edge) * 8)
                try? await Task.sleep(for: .milliseconds(16))
                // The finger stays where it is; the page went by under it.
                finger.y += reach.offset - before
                settle(widget, side: side, columns: columns)
            }
        }
    }

    private var empty: some View {
        VStack(spacing: Theme.Space.s) {
            GlyphIcon(.grid, size: 40, weight: 1.4).foregroundStyle(Theme.graphite)
            Text("Your Home is empty").font(.jfBody.weight(.semibold))
            Text("Add the widgets you want to see here.").font(.jfSecondary).foregroundStyle(Theme.graphite)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 70)
    }

    private func item(_ widget: HomeWidget, size: CGSize, index: Int, side: CGFloat, columns: Int) -> some View {
        WidgetView(widget: widget, space: WidgetSpace(size: columns < 4 && widget.size == .extraLarge ? .large : widget.size, frame: size), data: data, actions: actions)
            .environment(\.isWidgetStill, isEditing)
            .allowsHitTesting(!isEditing)
            .overlay {
                if isEditing {
                    Color.clear
                        .contentShape(.rect)
                        .onTapGesture { actions.configure(widget) }
                        .accessibilityElement()
                        .accessibilityLabel(Text(widget.kind.title))
                        .accessibilityHint(Text("Edit Widget"))
                        .accessibilityAddTraits(.isButton)
                }
            }
            .overlay(alignment: .topLeading) {
                if isEditing {
                    Button { withAnimation(Theme.Motion.lively) { store.remove(widget.id) } } label: {
                        GlyphIcon(.minus, size: 15, weight: 3)
                            .foregroundStyle(Theme.ink)
                            .frame(width: 28, height: 28)
                            .glassEffect(.regular.interactive(), in: .circle)
                            .contentShape(.rect.inset(by: -8))
                    }
                    .buttonStyle(.plain)
                    .offset(x: -8, y: -8)
                    .accessibilityLabel(Text("Remove Widget"))
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if isEditing, widget.kind.sizes.count > 1 { corner(widget, size: size, side: side, columns: columns) }
            }
            .modifier(Shaking(isOn: isEditing && held != widget.id && resizing != widget.id, phase: index))
            .contentShape(.contextMenuPreview, .rect(cornerRadius: WidgetMetrics.radius, style: .continuous))
            .modifier(WidgetMenu(widget: widget, isOn: !isEditing, columns: columns, store: store, actions: actions) {
                withAnimation(Theme.Motion.standard) { isEditing = true }
            })
            .jfArrival(index, rise: 14)
    }

    /// The bracket at the corner, as on the iPhone: pulled, the widget takes the nearest size.
    private func corner(_ widget: HomeWidget, size: CGSize, side: CGFloat, columns: Int) -> some View {
        CornerMark()
            .stroke(Theme.graphite.opacity(0.75), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            .frame(width: 24, height: 24)
            .offset(x: 3, y: 3)
            .padding(12)
            .contentShape(.rect)
            .offset(x: 12, y: 12)
            .highPriorityGesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .named(Self.space))
                    .onChanged { value in
                        resizing = widget.id
                        let cells = HomeLayout.place(store.board.widgets.map(\.size), columns: columns)
                        guard let index = store.board.widgets.firstIndex(where: { $0.id == widget.id }) else { return }
                        let origin = CGPoint(x: CGFloat(cells[index].column) * (side + WidgetMetrics.gap), y: CGFloat(cells[index].row) * (side + WidgetMetrics.gap))
                        let wanted = CGSize(width: value.location.x - origin.x, height: value.location.y - origin.y)
                        let sizes = widget.kind.sizes.filter { $0 != .extraLarge || columns >= 4 }
                        let nearest = sizes.min { distance($0, wanted, side, columns) < distance($1, wanted, side, columns) }
                        if let nearest { store.resize(widget.id, to: nearest) }
                    }
                    .onEnded { _ in resizing = nil }
            )
            .onTapGesture {
                let sizes = HomeWidget.Size.allCases.filter { widget.kind.sizes.contains($0) && ($0 != .extraLarge || columns >= 4) }
                store.resize(widget.id, to: sizes[((sizes.firstIndex(of: widget.size) ?? 0) + 1) % sizes.count])
            }
            .accessibilityLabel(Text("Size"))
            .accessibilityAddTraits(.isButton)
    }

    private func distance(_ size: HomeWidget.Size, _ wanted: CGSize, _ side: CGFloat, _ columns: Int) -> CGFloat {
        let real = WidgetMetrics.size(size, side: side, columns: columns)
        return hypot(real.width - wanted.width, real.height - wanted.height)
    }

    /// Held a moment, a widget comes off the page and the rest make room for it. Near the top or
    /// the bottom, the page moves along.
    private func hold(_ widget: HomeWidget, phase: Holding.Phase, at point: CGPoint, place: CGPoint, size: CGSize, side: CGFloat, columns: Int) {
        switch phase {
        case .began:
            // Its corner is for its size.
            guard resizing == nil, held == nil, point.x < place.x + size.width - 34 || point.y < place.y + size.height - 34 else { return }
            grip = CGSize(width: point.x - place.x, height: point.y - place.y)
            finger = point
            withAnimation(Theme.Motion.quick) { held = widget.id }
        case .moved:
            guard held == widget.id else { return }
            finger = point
            let height = finger.y + reach.top - reach.offset
            edge = height < reach.inset + 70 ? -1 : height > reach.height - 130 ? 1 : 0
            settle(widget, side: side, columns: columns)
        case .ended:
            guard held == widget.id else { return }
            edge = 0
            withAnimation(Theme.Motion.lively) { held = nil }
        }
    }

    /// Puts the held widget in the order whose place for it is nearest to where it is.
    private func settle(_ widget: HomeWidget, side: CGFloat, columns: Int) {
        let widgets = store.board.widgets
        guard let from = widgets.firstIndex(where: { $0.id == widget.id }) else { return }
        let corner = CGPoint(x: finger.x - grip.width, y: finger.y - grip.height)
        var best = from, nearest = CGFloat.infinity
        for index in widgets.indices {
            var board = store.board
            board.move(widget.id, to: index)
            let cell = HomeLayout.place(board.widgets.map(\.size), columns: columns)[index]
            let gap = hypot(CGFloat(cell.column) * (side + WidgetMetrics.gap) - corner.x, CGFloat(cell.row) * (side + WidgetMetrics.gap) - corner.y)
            // Staying put wins a tie, so nothing flutters.
            if gap + (index == from ? -12 : 0) < nearest {
                nearest = gap + (index == from ? -12 : 0)
                best = index
            }
        }
        if best != from { store.board.move(widget.id, to: best) }
    }
}

/// A press that turns into a drag. On iPhone and iPad it's the system's own recognizer, which
/// leaves the page free to scroll until the press is held.
private struct Holding: ViewModifier {
    enum Phase { case began, moved, ended }
    let isOn: Bool
    let space: String
    let action: (Phase, CGPoint) -> Void

    func body(content: Content) -> some View {
        #if os(iOS)
        content.gesture(Press(isOn: isOn, space: space, action: action))
        #else
        content.gesture(
            LongPressGesture(minimumDuration: 0.14)
                .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named(space)))
                .onChanged { value in
                    guard case .second(true, let drag?) = value else { return }
                    action(.began, drag.startLocation)
                    action(.moved, drag.location)
                }
                .onEnded { _ in action(.ended, .zero) },
            including: isOn ? .all : .subviews
        )
        #endif
    }

    #if os(iOS)
    private struct Press: UIGestureRecognizerRepresentable {
        let isOn: Bool
        let space: String
        let action: (Phase, CGPoint) -> Void

        func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
            let press = UILongPressGestureRecognizer()
            press.minimumPressDuration = 0.16
            press.isEnabled = isOn
            return press
        }

        func updateUIGestureRecognizer(_ press: UILongPressGestureRecognizer, context: Context) {
            if press.isEnabled != isOn { press.isEnabled = isOn }
        }

        func handleUIGestureRecognizerAction(_ press: UILongPressGestureRecognizer, context: Context) {
            let point = context.converter.location(in: .named(space))
            switch press.state {
            case .began: action(.began, point)
            case .changed: action(.moved, point)
            case .ended, .cancelled, .failed: action(.ended, point)
            default: break
            }
        }
    }
    #endif
}

private struct CornerMark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        return path
    }
}

/// The small shake of things that can be moved.
private struct Shaking: ViewModifier {
    let isOn: Bool
    let phase: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !isOn || reduceMotion)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            let turn = isOn && !reduceMotion ? sin(time * 17 + Double(phase) * 1.9) * 0.62 : 0
            content.rotationEffect(.degrees(turn))
        }
    }
}

/// A long press on a widget: its settings, its sizes, and Home's own editing.
private struct WidgetMenu: ViewModifier {
    let widget: HomeWidget
    let isOn: Bool
    let columns: Int
    let store: HomeStore
    let actions: HomeActions
    let edit: () -> Void

    func body(content: Content) -> some View {
        if isOn {
            content.contextMenu {
                Button { actions.configure(widget) } label: { Label("Edit Widget", glyph: .settings) }
                Picker("Size", selection: Binding(get: { widget.size }, set: { store.resize(widget.id, to: $0) })) {
                    ForEach(HomeWidget.Size.allCases.filter { widget.kind.sizes.contains($0) && ($0 != .extraLarge || columns >= 4) }, id: \.self) {
                        Text($0.title).tag($0)
                    }
                }
                .pickerStyle(.inline)
                Button(action: edit) { Label("Edit Home", glyph: .grid) }
                Divider()
                Button(role: .destructive) { withAnimation(Theme.Motion.lively) { store.remove(widget.id) } } label: { Label("Remove Widget", glyph: .minus) }
            }
        } else {
            content
        }
    }
}

// MARK: - An agent's bulletin

/// All of what an agent left, from its widget, with the way to its chat.
private struct BulletinSheet: View {
    let card: AgentCard
    let openPage: (UUID) -> Void
    let openChat: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let store = AgentsStore.shared
        ScrollView {
            if let agent = store.agents.first(where: { $0.id == card.id }) {
                VStack(spacing: Theme.Space.l) {
                    AgentHomeCard(card: card, agent: agent, isWorking: store.latest[agent.id]?.status.isActive == true) { openChat(agent.id) }
                    HStack(spacing: Theme.Space.m) {
                        Button { openChat(agent.id) } label: { Label("Open Chat", glyph: .message) }
                        if let page = card.page { Button { openPage(page) } label: { Label("Open Page", glyph: .fileText) } }
                    }
                    .buttonStyle(.glass)
                    .tint(Theme.ink)
                }
                .padding(Theme.Space.l)
                .padding(.top, Theme.Space.s)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}
