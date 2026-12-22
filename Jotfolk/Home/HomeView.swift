import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Home: a board of widgets, each with something live to see or do, as big and in the order the
/// person wants. It's all done by hand. Holding one lifts it with its menu beside it; moving on
/// without letting go drags it away. Holding an empty spot sets them all loose: they're dragged
/// about, resized by a pinch or by their corner, dropped on one another to share a place, taken
/// off with −, and + opens the gallery; a touch on the page ends it.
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
    /// How tall the screen is, so there's always page to hold under the widgets.
    @State private var tall: CGFloat = 0
    /// How Home is arranged, said once.
    @AppStorage("home.gesturesSaid") private var hasSaidGestures = false
    @State private var saysGestures = false

    private var repository: PageRepository { PageRepository(context: modelContext) }

    var body: some View {
        let data = HomeData.read(pages: pages, todos: todos, justDone: justDone, activity: activity, today: today)
        ScrollView {
            VStack(spacing: Theme.Space.xl) {
                WidgetBoard(store: store, data: data, actions: actions, floating: appModel.floating, isEditing: $isEditing, reach: reach) { distance in
                    // As far as the page goes, and no more.
                    let next = min(max(reach.offset + distance, -reach.inset), max(reach.length - reach.height, -reach.inset))
                    scroll.scrollTo(y: next + reach.inset)
                }
            }
            .padding(.horizontal, Theme.Space.l)
            .padding(.top, Theme.Space.m)
            .padding(.bottom, Theme.Space.xxxl)
            .frame(maxWidth: 1320)
            .frame(maxWidth: .infinity)
            .frame(minHeight: tall, alignment: .top)
            .background {
                // The page between the widgets, held as on the Home Screen; touched, it's done.
                Color.clear
                    .contentShape(.rect)
                    .onTapGesture { if isEditing { edit(false) } else if store.board.widgets.isEmpty { showsGallery = true } }
                    .gesture(PagePress { edit(true) })
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height - $0.safeAreaInsets.top - $0.safeAreaInsets.bottom } action: { tall = max(0, $0) }
        .overlay(alignment: .bottom) { word }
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
            } start: { store.start(from: $0) }
            .presentationBackground(Theme.page)
        }
        .sheet(item: $configured) { widget in
            WidgetSettings(widget: widget, isPiled: store.board.widgets.contains { $0.under != nil && $0.pile.contains { $0.id == widget.id } }, data: data, actions: actions) { changed in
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
        .task { await sayGestures() }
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

    /// What was just done and can be taken back, or how Home is arranged, the first time.
    @ViewBuilder
    private var word: some View {
        Group {
            if let undoable = store.undoable {
                HStack(spacing: 14) {
                    Text(undoable.words).font(.subheadline)
                    Button { store.takeBack() } label: { Text("Undo").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent).contentShape(.rect.inset(by: -12)) }
                        .buttonStyle(.plain)
                }
                .id(undoable.id)
            } else if saysGestures, !isEditing {
                HStack(spacing: 10) {
                    GlyphIcon(.grid, size: 18, weight: GlyphStroke.control)
                    Text("Hold an empty spot to arrange Home").font(.subheadline)
                }
                .onTapGesture { withAnimation(Theme.Motion.standard) { saysGestures = false } }
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 20)
        .frame(height: 46)
        .glassEffect(.regular.interactive(), in: .capsule)
        .opacity(store.undoable != nil || (saysGestures && !isEditing) ? 1 : 0)
        .padding(.bottom, Theme.Space.l)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func sayGestures() async {
        guard !hasSaidGestures, !store.board.widgets.isEmpty else { return }
        try? await Task.sleep(for: .seconds(1.6))
        guard !Task.isCancelled, !isEditing else { return }
        hasSaidGestures = true
        withAnimation(Theme.Motion.pop) { saysGestures = true }
        try? await Task.sleep(for: .seconds(6))
        withAnimation(Theme.Motion.standard) { saysGestures = false }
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
            send: { question in
                let assistant = appModel.assistant
                appModel.openAgentID = nil
                if assistant.isThinking {
                    appModel.composerDraft = question
                } else {
                    if !assistant.messages.isEmpty { assistant.startNewConversation() }
                    assistant.send(question, openPageID: nil, context: modelContext)
                }
                appModel.openJot()
            },
            jot: { text, place in
                if let page = place.flatMap(repository.page(with:)), page.trashedAt == nil {
                    for line in text.split(separator: "\n") where !line.allSatisfy(\.isWhitespace) { repository.appendBlock(to: page, text: String(line)) }
                    page.updatedAt = .now
                } else {
                    Jot.create(from: text, in: modelContext)
                }
                Sounds.play(.create)
                refresh()
            },
            addTask: addTask,
            postpone: postpone,
            newPage: { folder in appModel.open(repository.createPage(parent: folder)) },
            openAgent: openAgent,
            agents: {
                appModel.openJot()
                if appModel.usesTabs { appModel.isAssistantDrawerOpen = true }
            },
            configure: { configured = store.front(of: $0) },
            front: { store.fronts[$0] = $1 },
            folder: { appModel.openFolder($0) }
        )
    }

    /// A task for today: in the page asked for, else with the rest, where the assistant puts them.
    private func addTask(_ text: String, in place: UUID?) {
        let tools = AssistantTools(repository: repository, edits: EditSession())
        var args: [String: JSONValue] = ["text": .string(text), "due": .string(today.string)]
        if let place {
            args["page"] = .string(place.uuidString)
        } else {
            let list = tools.run("create_page", ["title": "Tareas"]).response
            if let id = (list["created_page_id"] ?? list["existing_page_id"])?.stringValue { args["page"] = .string(id) }
        }
        withAnimation(Theme.Motion.lively) { _ = tools.run("create_task", .object(args)) }
        try? modelContext.save()
        Sounds.play(.create)
    }

    private func postpone(_ block: Block) {
        let before = block.dueDay, rule = block.repeatRule
        func put(_ day: DueDay?) {
            repository.setDue(block, day)
            if let rule { repository.setRepeat(block, rule) }
            ReminderScheduler.shared.refreshSoon()
        }
        withAnimation(Theme.Motion.lively) { put(today.adding(days: 1)) }
        store.offer("Moved to tomorrow") { put(before) }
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
        case "pile":
            let same = store.board.widgets.filter { $0.size == .medium }
            if same.count > 1 { store.board.pile(same[1].id, on: same[0].id) }
        case "photo":
            // A made-up picture behind the first widgets, and each hand of lettering.
            let picture = UIGraphicsImageRenderer(size: CGSize(width: 900, height: 600)).image { context in
                let colors = [UIColor(red: 0.98, green: 0.72, blue: 0.45, alpha: 1).cgColor, UIColor(red: 0.32, green: 0.42, blue: 0.66, alpha: 1).cgColor] as CFArray
                context.cgContext.drawLinearGradient(CGGradient(colorsSpace: nil, colors: colors, locations: [0, 1])!, start: .zero, end: CGPoint(x: 300, y: 600), options: [])
            }
            let hands: [HomeWidget.Lettering?] = [.serif, .rounded, .mono, nil]
            for (index, widget) in store.board.widgets.enumerated() {
                var widget = widget
                if index < 3 { widget.photo = picture.jpegData(compressionQuality: 0.8).flatMap(HomePhotos.keep) }
                widget.lettering = hands[index % 4]
                widget.goal = widget.kind == .data ? 60 : nil
                store.update(widget)
            }
        case "hint": hasSaidGestures = false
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
    let floating: FloatingMenu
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
    /// The widget the held one would share a place with, let go now.
    @State private var joining: UUID?
    /// Where the rest will make room, if it stays there a moment.
    @State private var waiting: (index: Int, task: Task<Void, Never>)?
    /// Where a press that opened a menu began.
    @State private var pressed: CGPoint?
    @State private var hasPinched = false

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
                        .scaleEffect(isHeld ? (joining == nil ? 1.05 : 0.86) : joining == widget.id ? 0.94 : 1)
                        .overlay {
                            if joining == widget.id {
                                RoundedRectangle(cornerRadius: WidgetMetrics.radius + 5, style: .continuous).stroke(Theme.accent, lineWidth: 3).padding(-6).transition(.opacity)
                            }
                        }
                        .animation(Theme.Motion.quick, value: joining)
                        .opacity(floating.shown?.id == widget.id ? 0 : 1)
                        .shadow(color: .black.opacity(isHeld ? 0.2 : 0), radius: 22, y: 12)
                        .offset(isHeld ? CGSize(width: finger.x - grip.width, height: finger.y - grip.height) : CGSize(width: place.x, height: place.y))
                        .zIndex(isHeld ? 2 : resizing == widget.id ? 1 : 0)
                        .modifier(Holding(isQuick: isEditing, space: Self.space) { phase, point, screen in
                            hold(widget, phase: phase, at: point, screen: screen, place: place, size: size, side: side, columns: columns)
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
                    Button { store.remove(store.front(of: widget).id) } label: {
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
                if isEditing, HomeStore.sizes(widget, columns: columns).count > 1 { corner(widget, size: size, side: side, columns: columns) }
            }
            .modifier(Shaking(isOn: isEditing && held != widget.id && resizing != widget.id, phase: index))
            .simultaneousGesture(
                MagnifyGesture(minimumScaleDelta: 0.05)
                    .onChanged { pinch in
                        guard !hasPinched, pinch.magnification > 1.22 || pinch.magnification < 0.82 else { return }
                        hasPinched = true
                        withAnimation(Theme.Motion.lively) { store.step(widget.id, by: pinch.magnification > 1 ? 1 : -1, columns: columns) }
                    }
                    .onEnded { _ in hasPinched = false },
                including: isEditing ? .all : .subviews
            )
            .accessibilityAction(named: Text("Edit Widget")) { actions.configure(widget) }
            .accessibilityAction(named: Text("Edit Home")) { isEditing = true }
            .accessibilityAction(named: Text("Remove Widget")) { store.remove(store.front(of: widget).id) }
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
                        let sizes = HomeStore.sizes(widget, columns: columns)
                        let nearest = sizes.min { distance($0, wanted, side, columns) < distance($1, wanted, side, columns) }
                        if let nearest { store.resize(widget.id, to: nearest) }
                    }
                    .onEnded { _ in resizing = nil }
            )
            .onTapGesture {
                let sizes = HomeStore.sizes(widget, columns: columns)
                store.resize(widget.id, to: sizes[((sizes.firstIndex(of: widget.size) ?? 0) + 1) % sizes.count])
            }
            .accessibilityLabel(Text("Size"))
            .accessibilityAddTraits(.isButton)
    }

    private func distance(_ size: HomeWidget.Size, _ wanted: CGSize, _ side: CGFloat, _ columns: Int) -> CGFloat {
        let real = WidgetMetrics.size(size, side: side, columns: columns)
        return hypot(real.width - wanted.width, real.height - wanted.height)
    }

    /// Held a moment, a widget lifts with its menu beside it; moved on, or while Home is being
    /// arranged, it comes off the page and the rest make room for it. Near the top or the bottom,
    /// the page moves along.
    private func hold(_ widget: HomeWidget, phase: Holding.Phase, at point: CGPoint, screen: CGPoint, place: CGPoint, size: CGSize, side: CGFloat, columns: Int) {
        switch phase {
        case .began:
            guard isEditing else {
                pressed = point
                let corner = CGPoint(x: screen.x - (point.x - place.x), y: screen.y - (point.y - place.y))
                floating.show(widget.id, at: CGRect(origin: corner, size: size),
                              lifted: LiftedWidget(id: widget.id, store: store, data: data, side: side, columns: columns),
                              menu: WidgetMenuPanel(id: widget.id, store: store, columns: columns, actions: actions) {
                                  withAnimation(Theme.Motion.standard) { isEditing = true }
                              })
                return
            }
            take(widget, at: point, place: place, size: size)
        case .moved:
            if let start = pressed {
                guard hypot(point.x - start.x, point.y - start.y) > 12 else { return }
                pressed = nil
                floating.drop()
                withAnimation(Theme.Motion.standard) { isEditing = true }
                take(widget, at: start, place: place, size: size)
            }
            guard held == widget.id else { return }
            finger = point
            let height = finger.y + reach.top - reach.offset
            edge = height < reach.inset + 70 ? -1 : height > reach.height - 130 ? 1 : 0
            settle(widget, side: side, columns: columns)
        case .ended:
            pressed = nil
            guard held == widget.id else { return }
            edge = 0
            waiting?.task.cancel()
            waiting = nil
            let before = store.board
            withAnimation(Theme.Motion.lively) {
                if let joining {
                    store.board.pile(widget.id, on: joining)
                    store.offer("Widgets stacked") { store.board = before }
                }
                joining = nil
                held = nil
            }
        }
    }

    private func take(_ widget: HomeWidget, at point: CGPoint, place: CGPoint, size: CGSize) {
        // Its corner is for its size.
        guard resizing == nil, held == nil, point.x < place.x + size.width - 34 || point.y < place.y + size.height - 34 else { return }
        grip = CGSize(width: point.x - place.x, height: point.y - place.y)
        finger = point
        withAnimation(Theme.Motion.quick) { held = widget.id }
    }

    /// Puts the held widget in the order whose place for it is nearest to where it is, once it has
    /// been there a moment. Right over one of its size, it would share its place instead.
    private func settle(_ widget: HomeWidget, side: CGFloat, columns: Int) {
        let widgets = store.board.widgets
        guard let from = widgets.firstIndex(where: { $0.id == widget.id }) else { return }
        let corner = CGPoint(x: finger.x - grip.width, y: finger.y - grip.height)
        let step = side + WidgetMetrics.gap

        let cells = HomeLayout.place(widgets.map(\.size), columns: columns)
        let near = widgets.indices.filter { widgets[from].canPile(on: widgets[$0]) }
            .map { ($0, hypot(CGFloat(cells[$0].column) * step - corner.x, CGFloat(cells[$0].row) * step - corner.y)) }
            .min { $0.1 < $1.1 }
        if let near, near.1 < side * 0.24 {
            waiting?.task.cancel()
            waiting = nil
            if joining != widgets[near.0].id { joining = widgets[near.0].id }
            return
        }
        if joining != nil { joining = nil }

        var best = from, nearest = CGFloat.infinity
        for index in widgets.indices {
            var board = store.board
            board.move(widget.id, to: index)
            let cell = HomeLayout.place(board.widgets.map(\.size), columns: columns)[index]
            let gap = hypot(CGFloat(cell.column) * step - corner.x, CGFloat(cell.row) * step - corner.y)
            // Staying put wins a tie, so nothing flutters.
            if gap + (index == from ? -12 : 0) < nearest {
                nearest = gap + (index == from ? -12 : 0)
                best = index
            }
        }
        guard best != waiting?.index else { return }
        waiting?.task.cancel()
        waiting = nil
        guard best != from else { return }
        // On its way over one it could join, it's given time to get there.
        let isOnTheWay = near.map { $0.1 < side * 0.95 } ?? false
        waiting = (best, Task {
            try? await Task.sleep(for: .milliseconds(isOnTheWay ? 380 : 110))
            guard !Task.isCancelled, held == widget.id else { return }
            store.board.move(widget.id, to: best)
            waiting = nil
        })
    }
}

/// The page itself held. The system's recognizer again: SwiftUI's own gives way to the touch.
private struct PagePress: UIGestureRecognizerRepresentable {
    let action: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let press = UILongPressGestureRecognizer()
        press.minimumPressDuration = 0.36
        return press
    }

    func handleUIGestureRecognizerAction(_ press: UILongPressGestureRecognizer, context: Context) {
        if press.state == .began { action() }
    }
}

/// A press that can turn into a drag. It's the system's own recognizer, which leaves the page free
/// to scroll until the press is held. `point` is on the board, `screen` on the screen.
private struct Holding: ViewModifier {
    enum Phase { case began, moved, ended }
    /// Home is being arranged: a widget comes off at once.
    let isQuick: Bool
    let space: String
    let action: (Phase, _ point: CGPoint, _ screen: CGPoint) -> Void

    func body(content: Content) -> some View {
        content.gesture(Press(isQuick: isQuick, space: space, action: action))
    }

    private struct Press: UIGestureRecognizerRepresentable {
        let isQuick: Bool
        let space: String
        let action: (Phase, CGPoint, CGPoint) -> Void

        func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
            let press = UILongPressGestureRecognizer()
            press.minimumPressDuration = isQuick ? 0.16 : 0.36
            return press
        }

        func updateUIGestureRecognizer(_ press: UILongPressGestureRecognizer, context: Context) {
            let time = isQuick ? 0.16 : 0.36
            if press.state == .possible, press.minimumPressDuration != time { press.minimumPressDuration = time }
        }

        func handleUIGestureRecognizerAction(_ press: UILongPressGestureRecognizer, context: Context) {
            let point = context.converter.location(in: .named(space)), screen = context.converter.location(in: .global)
            switch press.state {
            case .began: action(.began, point, screen)
            case .changed: action(.moved, point, screen)
            case .ended, .cancelled, .failed: action(.ended, point, screen)
            default: break
            }
        }
    }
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

/// The widget held, off the page, as it changes.
private struct LiftedWidget: View {
    let id: UUID
    let store: HomeStore
    let data: HomeData
    let side: CGFloat
    let columns: Int

    var body: some View {
        if let widget = store.board.widgets.first(where: { $0.id == id }) {
            WidgetView(widget: widget, space: WidgetSpace(size: columns < 4 && widget.size == .extraLarge ? .large : widget.size, frame: WidgetMetrics.size(widget.size, side: side, columns: columns)), data: data)
                .animation(Theme.Motion.lively, value: widget)
        }
    }
}

/// What a widget's menu offers: its size and its paint at a touch, seen on it at once, and the
/// rest in rows.
private struct WidgetMenuPanel: View {
    let id: UUID
    let store: HomeStore
    let columns: Int
    let actions: HomeActions
    let edit: () -> Void

    var body: some View {
        if let place = store.board.widgets.first(where: { $0.id == id }) {
            let widget = store.front(of: place), sizes = HomeStore.sizes(place, columns: columns)
            VStack(alignment: .leading, spacing: 0) {
                if sizes.count > 1 {
                    HStack(spacing: 6) {
                        ForEach(sizes, id: \.self) { size in
                            Button { withAnimation(Theme.Motion.lively) { store.resize(id, to: size) } } label: {
                                SizeMark(size: size)
                                    .foregroundStyle(size == place.size ? Theme.onAccent : Theme.ink)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 50)
                                    .background(size == place.size ? Theme.accent : Theme.ink.opacity(0.06), in: .rect(cornerRadius: 18, style: .continuous))
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.pressable)
                            .accessibilityLabel(Text(size.title))
                            .accessibilityAddTraits(size == place.size ? .isSelected : [])
                        }
                    }
                    .padding(.bottom, 4)
                    .jfFeedback(.jfSelect, trigger: place.size)
                }
                ScrollView(.horizontal) {
                    PaintRow(paint: Binding(get: { widget.photo == nil ? widget.paint : "photo" }, set: { paint in
                        var changed = widget
                        changed.paint = paint
                        changed.photo = nil
                        withAnimation(Theme.Motion.standard) { store.update(changed) }
                    }))
                    .padding(.horizontal, 4)
                }
                .scrollIndicators(.hidden)
                .clipShape(.rect(cornerRadius: 20, style: .continuous))
                .padding(.bottom, 2)
                FloatingMenuRow(title: "Edit Widget", glyph: .customize) { actions.configure(place) }
                if place.under != nil {
                    FloatingMenuRow(title: "Unstack", glyph: .stack) { withAnimation(Theme.Motion.lively) { store.board.spread(id) } }
                }
                FloatingMenuRow(title: "Edit Home", glyph: .grid, action: edit)
                FloatingMenuRow(title: "Remove Widget", glyph: .trash, isDestructive: true) { store.remove(widget.id) }
            }
            .padding(10)
        }
    }
}

/// The shape of a size.
private struct SizeMark: View {
    let size: HomeWidget.Size

    var body: some View {
        let shape: CGSize = switch size {
        case .small: CGSize(width: 14, height: 14)
        case .medium: CGSize(width: 28, height: 14)
        case .large: CGSize(width: 26, height: 26)
        case .extraLarge: CGSize(width: 40, height: 20)
        }
        RoundedRectangle(cornerRadius: 4.5, style: .continuous).strokeBorder(lineWidth: 2).frame(width: shape.width, height: shape.height)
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
