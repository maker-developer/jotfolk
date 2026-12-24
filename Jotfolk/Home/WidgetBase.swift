import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// What every widget on Home is made of: the card it's painted on, the inks that read on it, the
// live data it shows and what it can do.

// MARK: - Inks

/// The colors a widget writes with: on paper, the app's ink and the kind's own paint; on a coat
/// of gouache or over a picture, cream.
struct WidgetInk {
    let paint: Gouache?
    let isPaper: Bool
    var ink: Color
    var soft: Color
    var faint: Color
    var accent: Color
    /// What reads on a spot of the accent.
    var onAccent: Color

    init(paint: Gouache?, accent: Gouache, hasPhoto: Bool = false) {
        self.paint = paint
        isPaper = paint == nil && !hasPhoto
        if isPaper {
            ink = Theme.ink
            soft = Theme.graphite
            faint = Theme.line
            self.accent = accent.paint
            onAccent = PageFormat.cream
        } else {
            ink = PageFormat.cream
            soft = PageFormat.cream.opacity(0.82)
            faint = PageFormat.cream.opacity(0.26)
            self.accent = PageFormat.cream
            onAccent = hasPhoto ? Color.black.opacity(0.8) : paint?.under ?? .black
        }
    }

    /// Behind something to press or write in, on the widget's own card.
    var chip: Color { isPaper ? accent.opacity(0.11) : faint.opacity(0.75) }
}

extension EnvironmentValues {
    @Entry var widgetInk = WidgetInk(paint: nil, accent: .sky)
    /// A widget seen in the gallery or while Home is being arranged: nothing in it can be used.
    @Entry var isWidgetStill = false
    @Entry var widgetHidesTitle = false
    /// Seen in the gallery, before it's anyone's.
    @Entry var isWidgetSample = false
    /// Which of its things a widget shows when it shares its place, as the place itself goes through
    /// all of them; none when it's alone.
    @Entry var widgetPart: Int?
}

extension HomeWidget {
    var gouache: Gouache? { photo == nil ? Gouache(named: paint) : nil }
    @MainActor var picture: UIImage? { photo.flatMap(HomePhotos.image) }

    var fontDesign: Font.Design? {
        switch lettering {
        case .rounded: .rounded
        case .serif: .serif
        case .mono: .monospaced
        case nil: nil
        }
    }
}

extension HomeWidget.Kind {
    /// The paint each kind signs with on paper.
    var accent: Gouache {
        switch self {
        case .smart, .assistant: .plum
        case .today: .sea
        case .calendar, .countdown, .focus: .coral
        case .agent, .page: .sky
        case .recent, .result: .slate
        case .folder, .jot: .honey
        case .favorites: .rose
        case .data, .progress, .habit: .leaf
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
        case .habit: .sprout
        case .focus: .timer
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
        case .assistant: "Jot"
        case .data: "A Figure"
        case .result: "A Function"
        case .progress: "Your Rhythm"
        case .countdown: "Countdown"
        case .habit: "A Habit"
        case .focus: "Focus"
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
        case .habit: "Mark each day you do it and watch your streak grow"
        case .focus: "A timer to study or work without distractions"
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
    /// How what's in it is gone through: sideways in a wide one, up and down in a square one.
    var turns: Axis { frame.width > frame.height * 1.3 ? .horizontal : .vertical }
    var inner: CGSize { CGSize(width: frame.width - 2 * WidgetMetrics.padding, height: frame.height - 2 * WidgetMetrics.padding) }
}

// MARK: - The card

/// White paper with a soft shadow, or a coat of gouache with the first one showing under it.
struct WidgetPaper: View {
    let paint: Gouache?
    var picture: UIImage?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: WidgetMetrics.radius, style: .continuous)
        if let picture {
            Color.clear
                .overlay { Image(uiImage: picture).resizable().scaledToFill() }
                // Dark enough for cream words on any picture.
                .overlay(LinearGradient(colors: [.black.opacity(0.34), .black.opacity(0.24), .black.opacity(0.58)], startPoint: .top, endPoint: .bottom))
                .clipShape(shape)
                .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
        } else if let paint {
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
    @Environment(\.widgetHidesTitle) private var isHidden

    init(_ title: Text, sign: Glyph? = nil, trailing: Text? = nil) {
        self.title = title
        self.sign = sign
        self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: 5) {
            if !isHidden {
                if let sign { GlyphIcon(sign, size: 15, weight: 2.3) }
                title.lineLimit(1)
            }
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
    /// The page of each task done today.
    var doneToday: [Page] = []
    var total = 0
    var pages: [Page] = []
    var favorites: [Page] = []
    var cards: [(card: AgentCard, agent: Agent)] = []
    var activity = AccountActivity.empty

    var open: Int { tasks.count { !$0.block.isChecked } }

    /// Only what's in one project (a page with all that's under it).
    func only(in place: UUID?) -> HomeData {
        guard let place else { return self }
        func isIn(_ page: Page) -> Bool { page.uuid == place || page.ancestors.contains { $0.uuid == place } }
        var data = self
        data.tasks = tasks.filter { isIn($0.page) }
        data.ahead = ahead.filter { isIn($0.page) }
        data.pages = pages.filter { isIn($0) && $0.uuid != place }
        data.perDay = [:]
        for task in data.tasks + data.ahead where !task.block.isChecked { data.perDay[task.due, default: 0] += 1 }
        data.done = doneToday.count(where: isIn)
        data.total = data.done + data.tasks.count { $0.due == today && !$0.block.isChecked }
        return data
    }

    /// What's still to do on a day.
    func tasks(on day: DueDay) -> [WidgetTask] { (tasks + ahead).filter { $0.due == day && !$0.block.isChecked } }

    @MainActor
    static func read(pages all: [Page], todos: [Block], justDone: Set<UUID>, activity: AccountActivity, today: DueDay) -> HomeData {
        var data = HomeData(today: today, activity: activity)
        for block in todos {
            guard let page = block.page, page.trashedAt == nil, let due = block.dueDay else { continue }
            if due == today {
                data.total += 1
                if block.isChecked {
                    data.done += 1
                    data.doneToday.append(page)
                }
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
    /// Asks the assistant at once, and shows its answer.
    var send: (String) -> Void = { _ in }
    /// Keeps a quick note: on a page, or as one of its own.
    var jot: (String, UUID?) -> Void = { _, _ in }
    /// A task for today, in a page or with the rest.
    var addTask: (String, UUID?) -> Void = { _, _ in }
    /// Puts a task off till tomorrow.
    var postpone: (Block) -> Void = { _ in }
    /// A new page inside a folder.
    var newPage: (Page) -> Void = { _ in }
    var agents: () -> Void = {}
    var configure: (HomeWidget) -> Void = { _ in }
    /// Tells which of those sharing a place is in front.
    var front: (_ place: UUID, _ shown: UUID) -> Void = { _, _ in }
    /// A folder, and the picture it was touched on, which it grows out of.
    var folder: (Page, String?) -> Void = { _, _ in }
}

// MARK: - A widget

/// A widget whole: its card, and what its kind shows at this size; or several sharing a place.
struct WidgetView: View {
    let widget: HomeWidget
    let space: WidgetSpace
    let data: HomeData
    var actions = HomeActions()

    var body: some View {
        if widget.under?.isEmpty == false {
            WidgetPile(widget: widget, space: space, data: data, actions: actions)
        } else {
            WidgetCard(widget: widget, space: space, data: data, actions: actions)
        }
    }
}

private struct WidgetCard: View {
    let widget: HomeWidget
    let space: WidgetSpace
    let data: HomeData
    let actions: HomeActions

    var body: some View {
        let picture = widget.picture
        let ink = WidgetInk(paint: widget.gouache, accent: widget.kind.accent, hasPhoto: picture != nil)
        content
            .environment(\.widgetInk, ink)
            .environment(\.widgetHidesTitle, widget.hidesTitle == true)
            .fontDesign(widget.fontDesign)
            .foregroundStyle(ink.ink)
            .frame(width: space.frame.width, height: space.frame.height)
            .background { WidgetPaper(paint: widget.gouache, picture: picture) }
            .contentShape(.rect(cornerRadius: WidgetMetrics.radius, style: .continuous))
            // Widgets are pictures of a fixed size: their words grow only so far, as the iPhone's do.
            .dynamicTypeSize(.small ... .xLarge)
    }

    private var content: AnyView {
        switch widget.kind {
        case .smart: AnyView(SmartWidget(widget: widget, space: space, data: data, actions: actions))
        default: AnyView(WidgetContent(widget: widget, space: space, data: data, actions: actions))
        }
    }
}

/// Several things in one widget, a swipe apart: each takes all of it, up to its edges. One alone
/// leaves Home's own scrolling be.
struct WidgetPager<Item: Hashable, One: View>: View {
    let items: [Item]
    let space: WidgetSpace
    @Binding var front: Item?
    /// The color of the dots, by which one is in front.
    let dots: (Item) -> Color
    @ViewBuilder let one: (Item) -> One

    var body: some View {
        let axis = space.turns
        if items.count > 1 {
            let index = front.flatMap(items.firstIndex) ?? 0
            let line = axis == .horizontal ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            ScrollView(axis == .horizontal ? .horizontal : .vertical) {
                line {
                    ForEach(items, id: \.self) { item in
                        one(item).frame(width: space.frame.width, height: space.frame.height)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $front)
            .id(axis)
            .frame(width: space.frame.width, height: space.frame.height)
            .clipShape(.rect(cornerRadius: WidgetMetrics.radius, style: .continuous))
            .overlay(alignment: axis == .horizontal ? .bottom : .trailing) {
                WidgetDots(count: items.count, index: index, color: dots(items[index]), axis: axis)
            }
        } else if let item = items.first {
            one(item)
                .frame(width: space.frame.width, height: space.frame.height)
                .clipShape(.rect(cornerRadius: WidgetMetrics.radius, style: .continuous))
        }
    }
}

/// A stop in a place several share: one of them and, in an agent's, one of the things it brought.
private struct WidgetStop<ID: Hashable>: Hashable {
    let id: ID
    let part: Int

    @MainActor static func all(_ widget: HomeWidget, as id: ID, in data: HomeData) -> [WidgetStop] {
        (0..<data.parts(of: widget)).map { WidgetStop(id: id, part: $0) }
    }
}

/// Several widgets in one place, a swipe apart.
private struct WidgetPile: View {
    let widget: HomeWidget
    let space: WidgetSpace
    let data: HomeData
    let actions: HomeActions
    @State private var shown: WidgetStop<UUID>?

    var body: some View {
        let pile = widget.pile
        let index = pile.firstIndex { $0.id == shown?.id } ?? 0
        WidgetPager(items: pile.flatMap { WidgetStop.all($0, as: $0.id, in: data) }, space: space, front: $shown) { stop in
            guard let one = pile.first(where: { $0.id == stop.id }) else { return Theme.ink }
            if data.isPicture(stop.part, of: one) { return .white }
            return WidgetInk(paint: one.gouache, accent: one.kind.accent, hasPhoto: one.photo != nil).ink
        } one: { stop in
            if let one = pile.first(where: { $0.id == stop.id }) {
                WidgetCard(widget: one, space: space, data: data, actions: actions).environment(\.widgetPart, stop.part)
            }
        }
        .background { WidgetPaper(paint: nil) }
        .jfFeedback(.jfSelect, trigger: index)
        .onChange(of: index, initial: true) { actions.front(widget.id, pile[index].id) }
    }
}

/// Which of several is in front: under a wide widget, beside a square one.
struct WidgetDots: View {
    let count: Int
    let index: Int
    let color: Color
    var axis: Axis = .horizontal

    var body: some View {
        let line = axis == .horizontal ? AnyLayout(HStackLayout(spacing: 4)) : AnyLayout(VStackLayout(spacing: 4))
        line {
            ForEach(0..<count, id: \.self) { place in
                let long: CGFloat = place == index ? 11 : 4.5
                Capsule()
                    .fill(color.opacity(place == index ? 0.75 : 0.28))
                    .frame(width: axis == .horizontal ? long : 4.5, height: axis == .horizontal ? 4.5 : long)
            }
        }
        // Light ones are over a picture, which can be light too.
        .shadow(color: .black.opacity(color == .white ? 0.5 : 0), radius: 2)
        .padding(axis == .horizontal ? .bottom : .trailing, 6)
        .animation(Theme.Motion.quick, value: index)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// A round button in a widget's own ink.
struct WidgetButton: View {
    let glyph: Glyph
    let label: Text
    var isFilled = false
    var size: CGFloat = 30
    let action: () -> Void
    @Environment(\.widgetInk) private var ink

    var body: some View {
        Button(action: action) {
            GlyphIcon(glyph, size: size * 0.56, weight: 2.2)
                .foregroundStyle(isFilled ? ink.onAccent : ink.accent)
                .frame(width: size, height: size)
                .background(isFilled ? ink.accent : ink.chip, in: .circle)
                .contentShape(.circle.inset(by: -7))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(label)
    }
}

/// A line to write in, on a widget's card.
struct WidgetField: View {
    let prompt: LocalizedStringKey
    var send: Glyph = .arrowUp
    /// Starts with the keyboard up, and goes away when it's left empty.
    var close: (() -> Void)?
    let submit: (String) -> Void
    @State private var text = ""
    @FocusState private var isFocused: Bool
    @Environment(\.widgetInk) private var ink
    @Environment(\.isWidgetStill) private var isStill

    private var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        HStack(spacing: 6) {
            ZStack(alignment: .leading) {
                if text.isEmpty { Text(prompt).foregroundStyle(ink.soft).lineLimit(1).allowsHitTesting(false) }
                if !isStill {
                    TextField("", text: $text)
                        .textFieldStyle(.plain)
                        .focused($isFocused)
                        .tint(ink.accent)
                        .submitLabel(.send)
                        .onSubmit(done)
                        // As tall as the line it's in, so the keyboard leaves all of it in sight.
                        .frame(height: 44)
                        .accessibilityLabel(Text(prompt))
                }
            }
            .font(.subheadline.weight(.medium))
            if !words.isEmpty {
                WidgetButton(glyph: send, label: Text("Send"), isFilled: true, size: 26, action: done).transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.leading, 13)
        .padding(.trailing, 5)
        .frame(height: 36)
        .clipped()
        .background(ink.chip, in: .capsule)
        .contentShape(.capsule)
        .onTapGesture { isFocused = true }
        .animation(Theme.Motion.quick, value: words.isEmpty)
        .onAppear { if close != nil { isFocused = true } }
        .onChange(of: isFocused) { if !isFocused, words.isEmpty { close?() } }
    }

    private func done() {
        let words = words
        text = ""
        if !words.isEmpty { submit(words) }
        if close == nil || words.isEmpty { isFocused = false } else { isFocused = true }
    }
}

/// What a kind shows, on whatever card it's in.
struct WidgetContent: View {
    let widget: HomeWidget
    let space: WidgetSpace
    let data: HomeData
    let actions: HomeActions

    /// Those that turn, or that are a picture, take all of the card and leave their own margin.
    private var goesToEdges: Bool { widget.kind == .agent || (widget.kind == .recent && space.size == .small) }

    var body: some View {
        Group {
            switch widget.kind {
            case .today: TodayWidget(widget: widget, space: space, data: data.only(in: widget.target), actions: actions)
            case .calendar: CalendarWidget(space: space, data: data.only(in: widget.target), actions: actions)
            case .agent: AgentWidget(widget: widget, space: space, data: data, actions: actions)
            case .recent: RecentWidget(widget: widget, space: space, data: data.only(in: widget.target), actions: actions)
            case .page: PageWidget(widget: widget, space: space, data: data, actions: actions)
            case .folder: FolderWidget(widget: widget, space: space, data: data, actions: actions)
            case .favorites: FavoritesWidget(widget: widget, space: space, data: data, actions: actions)
            case .jot: JotWidget(widget: widget, space: space, actions: actions)
            case .assistant: AssistantWidget(space: space, data: data, actions: actions)
            case .data: DataWidget(widget: widget, space: space, data: data, actions: actions)
            case .result: ResultWidget(widget: widget, space: space, data: data, actions: actions)
            case .progress: ProgressWidget(space: space, data: data)
            case .countdown: CountdownWidget(widget: widget, space: space, data: data, actions: actions)
            case .habit: HabitWidget(widget: widget, space: space, data: data, actions: actions)
            case .focus: FocusWidget(widget: widget, space: space, data: data)
            case .smart: EmptyView()
            }
        }
        .padding(goesToEdges ? 0 : WidgetMetrics.padding)
        .frame(width: space.frame.width, height: space.frame.height, alignment: .topLeading)
    }
}

/// Several widgets in one, the most useful now in front; a swipe goes through the rest.
private struct SmartWidget: View {
    let widget: HomeWidget
    let space: WidgetSpace
    let data: HomeData
    let actions: HomeActions
    @State private var shown: WidgetStop<HomeWidget.Kind>?
    @Environment(\.widgetInk) private var ink

    private func inner(_ kind: HomeWidget.Kind) -> HomeWidget { HomeWidget(id: widget.id, kind: kind, size: widget.size) }

    var body: some View {
        let kinds = Array(data.moment.ranking.filter { $0.sizes.contains(space.size) || space.size == .extraLarge }.prefix(4))
        let stops = kinds.flatMap { WidgetStop.all(inner($0), as: $0, in: data) }
        WidgetPager(items: stops, space: space, front: $shown) { stop in
            data.isPicture(stop.part, of: inner(stop.id)) ? .white : ink.ink
        } one: { stop in
            WidgetContent(widget: inner(stop.id), space: space, data: data, actions: actions)
                .environment(\.widgetInk, WidgetInk(paint: widget.gouache, accent: stop.id.accent, hasPhoto: widget.photo != nil))
                .environment(\.widgetPart, stop.part)
        }
        // Something else matters now: it comes to the front.
        .onChange(of: kinds) { withAnimation(Theme.Motion.gentle) { shown = stops.first } }
    }
}
