import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// What every widget on Home is made of: the card it's painted on, the inks that read on it, the
// live data it shows and what it can do.

// MARK: - Inks

/// The colors a widget writes with: on paper, the app's ink and the kind's own paint; on a coat
/// of gouache, cream.
struct WidgetInk {
    let paint: Gouache?
    var ink: Color
    var soft: Color
    var faint: Color
    var accent: Color

    init(paint: Gouache?, accent: Gouache) {
        self.paint = paint
        if paint == nil {
            ink = Theme.ink
            soft = Theme.graphite
            faint = Theme.line
            self.accent = accent.paint
        } else {
            ink = PageFormat.cream
            soft = PageFormat.cream.opacity(0.82)
            faint = PageFormat.cream.opacity(0.26)
            self.accent = PageFormat.cream
        }
    }
}

extension EnvironmentValues {
    @Entry var widgetInk = WidgetInk(paint: nil, accent: .sky)
    /// A widget seen in the gallery or while Home is being arranged: nothing in it can be used.
    @Entry var isWidgetStill = false
}

extension HomeWidget {
    var gouache: Gouache? { Gouache(named: paint) }
}

extension HomeWidget.Kind {
    /// The paint each kind signs with on paper.
    var accent: Gouache {
        switch self {
        case .smart, .assistant: .plum
        case .today: .sea
        case .calendar, .countdown: .coral
        case .agent, .page: .sky
        case .recent, .result: .slate
        case .folder, .jot: .honey
        case .favorites: .rose
        case .data, .progress: .leaf
        }
    }

    var sign: Glyph {
        switch self {
        case .smart: .sparkle
        case .today: .listTodo
        case .calendar: .calendar
        case .agent: .globe
        case .recent: .history
        case .page: .fileText
        case .folder: .folder
        case .favorites: .star
        case .jot: .pencil
        case .assistant: .bulbLit
        case .data: .barChart
        case .result: .play
        case .progress: .sun
        case .countdown: .flag
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .smart: "Smart"
        case .today: "Today"
        case .calendar: "Calendar"
        case .agent: "Agent"
        case .recent: "Recent"
        case .page: "A Page"
        case .folder: "A Folder"
        case .favorites: "Favorites"
        case .jot: "Quick Note"
        case .assistant: "Assistant"
        case .data: "A Figure"
        case .result: "A Function"
        case .progress: "Your Rhythm"
        case .countdown: "Countdown"
        }
    }

    var detail: LocalizedStringResource {
        switch self {
        case .smart: "Shows what matters at each moment, on its own"
        case .today: "Your tasks, to tick off right here"
        case .calendar: "The month and what's coming"
        case .agent: "The latest your agent has brought you"
        case .recent: "Go on where you left off"
        case .page: "One page, always at hand"
        case .folder: "What a folder holds"
        case .favorites: "Your pages, one touch away"
        case .jot: "Write something down without opening anything"
        case .assistant: "Questions made from what you have"
        case .data: "A number and its chart, from your spreadsheets and databases"
        case .result: "What one of your functions says, ready to run again"
        case .progress: "Days in a row and what you've written"
        case .countdown: "The days left for something"
        }
    }
}

extension HomeWidget.Size {
    var title: LocalizedStringResource {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        case .extraLarge: "Extra Large"
        }
    }
}

// MARK: - Measures

enum WidgetMetrics {
    static let radius: CGFloat = 26
    static let gap: CGFloat = 14
    static let padding: CGFloat = 16

    /// How many squares wide Home is.
    static func columns(_ width: CGFloat) -> Int { width < 600 ? 2 : width < 1120 ? 4 : 6 }

    static func side(_ width: CGFloat) -> CGFloat {
        let columns = CGFloat(columns(width))
        return ((width - (columns - 1) * gap) / columns).rounded(.down)
    }

    /// No square is smaller than this, so what's laid out inside always has some room, even in the
    /// instant before a screen knows its own size.
    static let least: CGFloat = 110

    static func size(_ columns: Int, _ rows: Int, side: CGFloat) -> CGSize {
        let side = max(side, least)
        return CGSize(width: CGFloat(columns) * side + CGFloat(columns - 1) * gap, height: CGFloat(rows) * side + CGFloat(rows - 1) * gap)
    }

    /// A size on a board this many squares wide.
    static func size(_ size: HomeWidget.Size, side: CGFloat, columns: Int) -> CGSize {
        self.size(min(size.columns, columns), size.rows, side: side)
    }
}

/// The room a widget has.
struct WidgetSpace {
    let size: HomeWidget.Size
    /// The whole card.
    let frame: CGSize
    var inner: CGSize { CGSize(width: frame.width - 2 * WidgetMetrics.padding, height: frame.height - 2 * WidgetMetrics.padding) }
}

// MARK: - The card

/// White paper with a soft shadow, or a coat of gouache with the first one showing under it.
struct WidgetPaper: View {
    let paint: Gouache?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: WidgetMetrics.radius, style: .continuous)
        if let paint {
            Canvas { context, size in
                let body = shape.path(in: CGRect(origin: .zero, size: size))
                let streaks: [Path] = [(0.07, 0.1, 0.62), (0.1, 0.2, 0.44), (0.14, 0.08, 0.3), (0.86, 0.6, 0.94), (0.9, 0.72, 0.9)].map { y, from, to in
                    var path = Path()
                    path.move(to: CGPoint(x: from * size.width, y: y * size.height + 1))
                    path.addQuadCurve(to: CGPoint(x: to * size.width, y: y * size.height - 1.5),
                                      control: CGPoint(x: (from + to) / 2 * size.width, y: y * size.height - 2))
                    return path
                }
                HandCut.coat(&context, body: body, paint: paint.paint, under: paint.under, isSmall: false, streaks: streaks, lift: 3)
            }
            .clipShape(shape)
            .shadow(color: paint.under.opacity(0.18), radius: 10, y: 4)
        } else {
            Color.clear.jfCard(radius: WidgetMetrics.radius)
        }
    }
}

/// A widget's heading: its sign and its name, in its paint.
struct WidgetHeading: View {
    let title: Text
    var sign: Glyph?
    var trailing: Text?
    @Environment(\.widgetInk) private var ink

    init(_ title: Text, sign: Glyph? = nil, trailing: Text? = nil) {
        self.title = title
        self.sign = sign
        self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: 5) {
            if let sign { GlyphIcon(sign, size: 15, weight: 2.3) }
            title.lineLimit(1)
            Spacer(minLength: 4)
            if let trailing { trailing.fontWeight(.regular).monospacedDigit().foregroundStyle(ink.soft).lineLimit(1) }
        }
        .font(.system(.footnote, weight: .semibold))
        .foregroundStyle(ink.accent)
    }
}

/// What a widget says when it has nothing to show, and what to do about it.
struct WidgetNote: View {
    let sign: Glyph
    let text: Text
    let size: HomeWidget.Size
    @Environment(\.widgetInk) private var ink

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GlyphIcon(sign, size: 30, weight: 1.8).foregroundStyle(ink.accent)
            Spacer(minLength: 0)
            text
                .font(.system(size == .small ? .footnote : .subheadline, weight: .medium))
                .foregroundStyle(ink.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - What widgets show

/// A task with its page and day.
struct WidgetTask: Identifiable {
    let block: Block
    let page: Page
    let due: DueDay
    var id: UUID { block.uuid }
}

/// Everything live that Home's widgets read, gathered once for all of them.
struct HomeData {
    var today = DueDay.today()
    /// Late and today's, still open (and those just ticked here).
    var tasks: [WidgetTask] = []
    /// What comes after today, the nearest first.
    var ahead: [WidgetTask] = []
    /// Open tasks on each day.
    var perDay: [DueDay: Int] = [:]
    var done = 0
    var total = 0
    var pages: [Page] = []
    var favorites: [Page] = []
    var cards: [(card: AgentCard, agent: Agent)] = []
    var activity = AccountActivity.empty

    var open: Int { tasks.count { !$0.block.isChecked } }

    @MainActor
    static func read(pages all: [Page], todos: [Block], justDone: Set<UUID>, activity: AccountActivity, today: DueDay) -> HomeData {
        var data = HomeData(today: today, activity: activity)
        for block in todos {
            guard let page = block.page, page.trashedAt == nil, let due = block.dueDay else { continue }
            if due == today {
                data.total += 1
                if block.isChecked { data.done += 1 }
            }
            if !block.isChecked { data.perDay[due, default: 0] += 1 }
            guard !block.isChecked || justDone.contains(block.uuid) else { continue }
            let task = WidgetTask(block: block, page: page, due: due)
            if due <= today { data.tasks.append(task) } else { data.ahead.append(task) }
        }
        // Late first, then by page and place on it.
        let order: (WidgetTask, WidgetTask) -> Bool = { a, b in
            (a.due, a.page.displayTitle, a.block.sortKey) < (b.due, b.page.displayTitle, b.block.sortKey)
        }
        data.tasks.sort(by: order)
        data.ahead.sort(by: order)
        data.pages = all.filter { $0.kind != .row }
        data.favorites = data.pages.filter(\.isFavorite).sorted { $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending }
        let store = AgentsStore.shared
        data.cards = store.cards.compactMap { card in store.agents.first { $0.id == card.id }.map { (card, $0) } }
        return data
    }

    /// The pages someone writes in: folders are places, not something to go back to.
    var written: [Page] { pages.filter { !$0.isFolder } }

    /// What's going on now, for a smart widget to choose by.
    var moment: HomeMoment {
        var moment = HomeMoment(hour: Calendar.current.component(.hour, from: .now))
        moment.late = tasks.count { !$0.block.isChecked && $0.due < today }
        moment.dueToday = open - moment.late
        moment.doneToday = done
        moment.ahead = ahead.count { today.days(to: $0.due) <= 7 }
        moment.agentMinutes = cards.compactMap(\.card.updatedAt).max().map { Int(Date.now.timeIntervalSince($0) / 60) }
        moment.pageMinutes = pages.first.map { Int(Date.now.timeIntervalSince($0.updatedAt) / 60) }
        moment.hasWrittenToday = activity.days.indices.contains(activity.todayIndex) && activity.days[activity.todayIndex] > 0
        moment.favorites = favorites.count
        return moment
    }

    func page(_ id: UUID?) -> Page? { id.flatMap { id in pages.first { $0.uuid == id } } }
}

/// What a widget can do from Home.
struct HomeActions {
    var open: (Page, String?) -> Void = { _, _ in }
    var toggle: (Block) -> Void = { _ in }
    var calendar: () -> Void = {}
    /// An agent's whole bulletin.
    var bulletin: (AgentCard) -> Void = { _ in }
    var link: (URL) -> Void = { _ in }
    /// Opens the assistant with these words in its field.
    var ask: (String) -> Void = { _ in }
    var jot: (String) -> Void = { _ in }
    var agents: () -> Void = {}
    var configure: (HomeWidget) -> Void = { _ in }
    var folder: (Page) -> Void = { _ in }
}

// MARK: - A widget

/// A widget whole: its card, and what its kind shows at this size.
struct WidgetView: View {
    let widget: HomeWidget
    let space: WidgetSpace
    let data: HomeData
    var actions = HomeActions()

    var body: some View {
        let ink = WidgetInk(paint: widget.gouache, accent: widget.kind.accent)
        content(widget)
            .environment(\.widgetInk, ink)
            .foregroundStyle(ink.ink)
            .frame(width: space.frame.width, height: space.frame.height)
            .background { WidgetPaper(paint: widget.gouache) }
            .contentShape(.rect(cornerRadius: WidgetMetrics.radius, style: .continuous))
            // Widgets are pictures of a fixed size: their words grow only so far, as the iPhone's do.
            .dynamicTypeSize(.small ... .xLarge)
    }

    private func content(_ widget: HomeWidget) -> AnyView {
        switch widget.kind {
        case .smart: AnyView(SmartWidget(widget: widget, space: space, data: data, actions: actions))
        default: AnyView(WidgetContent(widget: widget, space: space, data: data, actions: actions))
        }
    }
}

/// What a kind shows, on whatever card it's in.
struct WidgetContent: View {
    let widget: HomeWidget
    let space: WidgetSpace
    let data: HomeData
    let actions: HomeActions

    var body: some View {
        Group {
            switch widget.kind {
            case .today: TodayWidget(space: space, data: data, actions: actions)
            case .calendar: CalendarWidget(space: space, data: data, actions: actions)
            case .agent: AgentWidget(widget: widget, space: space, data: data, actions: actions)
            case .recent: RecentWidget(widget: widget, space: space, data: data, actions: actions)
            case .page: PageWidget(widget: widget, space: space, data: data, actions: actions)
            case .folder: FolderWidget(widget: widget, space: space, data: data, actions: actions)
            case .favorites: FavoritesWidget(space: space, data: data, actions: actions)
            case .jot: JotWidget(space: space, actions: actions)
            case .assistant: AssistantWidget(space: space, data: data, actions: actions)
            case .data: DataWidget(widget: widget, space: space, data: data, actions: actions)
            case .result: ResultWidget(widget: widget, space: space, data: data, actions: actions)
            case .progress: ProgressWidget(space: space, data: data)
            case .countdown: CountdownWidget(widget: widget, space: space, data: data, actions: actions)
            case .smart: EmptyView()
            }
        }
        .padding(WidgetMetrics.padding)
        .frame(width: space.frame.width, height: space.frame.height, alignment: .topLeading)
    }
}

/// Several widgets in one, the most useful now in front; a swipe goes through the rest.
private struct SmartWidget: View {
    let widget: HomeWidget
    let space: WidgetSpace
    let data: HomeData
    let actions: HomeActions
    @State private var shown: Int? = 0
    @Environment(\.widgetInk) private var ink

    var body: some View {
        let kinds = Array(data.moment.ranking.filter { $0.sizes.contains(space.size) || space.size == .extraLarge }.prefix(4))
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(Array(kinds.enumerated()), id: \.offset) { index, kind in
                    WidgetContent(widget: HomeWidget(id: widget.id, kind: kind, size: widget.size), space: space, data: data, actions: actions)
                        .environment(\.widgetInk, WidgetInk(paint: widget.gouache, accent: kind.accent))
                        .id(index)
                }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $shown)
        .clipShape(.rect(cornerRadius: WidgetMetrics.radius, style: .continuous))
        .overlay(alignment: .bottom) {
            HStack(spacing: 4) {
                ForEach(kinds.indices, id: \.self) { index in
                    Capsule()
                        .fill(ink.ink.opacity(index == (shown ?? 0) ? 0.75 : 0.22))
                        .frame(width: index == (shown ?? 0) ? 11 : 4.5, height: 4.5)
                }
            }
            .padding(.bottom, 6)
            .animation(Theme.Motion.quick, value: shown)
            .accessibilityHidden(true)
        }
        // Something else matters now: it comes to the front.
        .onChange(of: kinds) { withAnimation(Theme.Motion.gentle) { shown = 0 } }
    }
}
