import Charts
import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The widgets with something behind them: what an agent brought, a figure out of a spreadsheet
// or a database, and what a function of a note says.

// MARK: - Agent

/// One thing an agent's widget shows at a time.
private enum AgentSlide: Hashable {
    /// What it wrote: its title, figures, words and list.
    case words
    /// One of its figures, in a small widget.
    case figure(Int)
    /// A story, its picture filling the widget.
    case story(Int)

    static func all(_ card: AgentCard, size: HomeWidget.Size) -> [AgentSlide] {
        let stories = card.links.indices.map(AgentSlide.story)
        if size == .small, !card.figures.isEmpty { return card.figures.indices.map(AgentSlide.figure) + stories }
        return (card.figures.isEmpty && card.items.isEmpty && !stories.isEmpty ? [] : [.words]) + stories
    }

    var isStory: Bool { if case .story = self { true } else { false } }
}

extension HomeData {
    /// What an agent's widget shows: the one chosen, else the last that brought something.
    func card(of widget: HomeWidget) -> (card: AgentCard, agent: Agent)? {
        if let target = widget.target { return cards.first { $0.agent.id == target } }
        return cards.max { ($0.card.updatedAt ?? .distantPast) < ($1.card.updatedAt ?? .distantPast) }
    }

    private func slides(of widget: HomeWidget) -> [AgentSlide] {
        widget.kind == .agent ? card(of: widget).map { AgentSlide.all($0.card, size: widget.size) } ?? [] : []
    }

    /// How many stops a widget makes in a place it shares: an agent's, one for each thing it brought.
    func parts(of widget: HomeWidget) -> Int { min(max(slides(of: widget).count, 1), 5) }

    /// Whether that part of it is a picture, so what goes over it is light.
    func isPicture(_ part: Int, of widget: HomeWidget) -> Bool {
        let slides = slides(of: widget)
        guard slides.indices.contains(part), case .story(let index) = slides[part], let links = card(of: widget)?.card.links, links.indices.contains(index) else { return false }
        return LinkPictures.has(links[index])
    }
}

struct AgentWidget: View {
    let widget: HomeWidget
    let space: WidgetSpace
    let data: HomeData
    let actions: HomeActions
    @Environment(\.widgetInk) private var ink
    @Environment(\.widgetPart) private var part
    @State private var front: AgentSlide?

    var body: some View {
        if let shown = data.card(of: widget) {
            let card = shown.card
            let all = AgentSlide.all(card, size: widget.size)
            WidgetPager(items: part.map { Array(all.dropFirst($0).prefix(1)) } ?? all, space: space, front: $front) { slide in
                if case .story(let index) = slide, card.links.indices.contains(index), LinkPictures.has(card.links[index]) { .white } else { ink.ink }
            } one: { slide in
                switch slide {
                case .words: written(shown.agent, card)
                case .figure(let index):
                    if card.figures.indices.contains(index) { figure(card.figures[index], shown.agent, card) }
                case .story(let index):
                    if card.links.indices.contains(index) {
                        WidgetStory(link: card.links[index], agent: shown.agent, space: space) { actions.link(card.links[index].url) } about: { actions.bulletin(card) }
                    }
                }
            }
        } else {
            WidgetNote(sign: .globe, text: data.cards.isEmpty ? Text("Make an agent and what it brings you will be here") : Text("This agent has nothing new yet"), size: space.size)
                .padding(WidgetMetrics.padding)
                .contentShape(.rect)
                .onTapGesture { actions.agents() }
        }
    }

    private func figure(_ figure: AgentCard.Figure, _ agent: Agent, _ card: AgentCard) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            AgentCursor(agent.look, size: 36, hasShadow: false)
            Spacer(minLength: 6)
            Text(verbatim: figure.value).font(.system(size: Theme.Size.figure, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.5)
            Text(verbatim: figure.label).font(.footnote).foregroundStyle(ink.soft).lineLimit(1)
        }
        .modifier(AgentPaper { actions.bulletin(card) })
    }

    private func written(_ agent: Agent, _ card: AgentCard) -> some View {
        VStack(alignment: .leading, spacing: space.size == .medium ? 8 : 10) {
            switch space.size {
            case .small:
                AgentCursor(agent.look, size: 36, hasShadow: false)
                Spacer(minLength: 0)
                Text(verbatim: card.title).font(.subheadline.weight(.semibold)).lineLimit(4).minimumScaleFactor(0.85)
            case .medium:
                heading(agent)
                Text(verbatim: card.title).font(.headline).lineLimit(1)
                if card.figures.isEmpty { words(card, lines: 3) } else { figures(card) }
                Spacer(minLength: 0)
            default:
                heading(agent)
                Text(verbatim: card.title).font(.title3.weight(.semibold)).lineLimit(2)
                if !card.body.isEmpty { words(card, lines: card.items.isEmpty ? 8 : 3) }
                if !card.figures.isEmpty { figures(card) }
                items(card)
                Spacer(minLength: 0)
            }
        }
        .modifier(AgentPaper { actions.bulletin(card) })
    }

    /// Whose it is, as any widget says its name: what the agent is doing belongs to its chat.
    private func heading(_ agent: Agent) -> some View {
        HStack(spacing: 7) {
            AgentCursor(agent.look, size: 22, hasShadow: false)
            Text(verbatim: agent.name).font(.footnote.weight(.medium)).foregroundStyle(ink.soft).lineLimit(1)
        }
        .frame(height: 24)
    }

    private func words(_ card: AgentCard, lines: Int) -> some View {
        Text(AgentHomeCard.markdown(card.body)).font(.subheadline).foregroundStyle(ink.soft).lineLimit(lines)
    }

    private func figures(_ card: AgentCard) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(Array(card.figures.prefix(3).enumerated()), id: \.offset) { _, figure in
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: figure.value).font(.system(.title2, design: .rounded, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                    Text(verbatim: figure.label).font(.caption).foregroundStyle(ink.soft).lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func items(_ card: AgentCard) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(card.items.prefix(4).enumerated()), id: \.offset) { _, item in
                HStack(spacing: 8) {
                    Circle().fill(item.done ? ink.soft : ink.accent).frame(width: 5, height: 5)
                    Text(verbatim: item.text).font(.subheadline).strikethrough(item.done).lineLimit(1)
                    Spacer(minLength: 4)
                    if let detail = item.detail { Text(verbatim: detail).font(.caption).foregroundStyle(ink.soft).lineLimit(1) }
                }
            }
        }
    }
}

/// An agent's words on the widget's own card, with its margin; a touch opens all it left.
private struct AgentPaper: ViewModifier {
    let open: () -> Void

    func body(content: Content) -> some View {
        content
            .padding(WidgetMetrics.padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(.rect)
            .onTapGesture(perform: open)
    }
}

/// A story whole: its picture up to the edges of the widget, and its headline over it at the
/// bottom left; without one, the same words in ink on the widget's own paper, larger. A touch opens
/// it; one on the agent's face, all the agent left.
private struct WidgetStory: View {
    let link: AgentCard.Link
    let agent: Agent
    let space: WidgetSpace
    let open: () -> Void
    let about: () -> Void
    @Environment(\.widgetInk) private var ink

    private var picture: UIImage? { LinkPictures.shelf.known[link.url] }

    var body: some View {
        let picture = picture
        Color.clear
            .overlay { if let picture { Image(uiImage: picture).resizable().scaledToFill().overlay { shade }.transition(.opacity) } }
            .clipped()
            .contentShape(.rect)
            .onTapGesture(perform: open)
            .overlay(alignment: .bottomLeading) { words(over: picture != nil) }
            .animation(Theme.Motion.standard, value: picture == nil)
            .task(id: link.url) { _ = await LinkPictures.picture(for: link) }
    }

    /// Dark where the words begin, whatever the picture is: on a white one too.
    private var shade: some View {
        let start: Double = space.size == .small ? 0.36 : space.size == .medium ? 0.5 : 0.66
        let dark: [Double] = [0.03, 0.05, 0.13, 0.3, 0.54, 0.68, 0.84]
        let places: [Double] = [0, start - 0.36, start - 0.25, start - 0.13, start, start + 0.14, 1]
        let stops: [Gradient.Stop] = zip(dark, places).map { Gradient.Stop(color: .black.opacity($0), location: max(0, $1)) }
        return LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
    }

    private func headline(over isPictured: Bool) -> Font {
        if space.size == .small { return .subheadline.weight(.semibold) }
        return isPictured && space.size == .medium ? .headline : .title3.weight(.semibold)
    }

    /// Whose it is and where it's from: a touch shows all the agent left.
    private func origin(over isPictured: Bool) -> some View {
        let source = link.source ?? link.host
        return HStack(spacing: 6) {
            AgentCursor(agent.look, size: space.size == .small ? 18 : 22, hasShadow: false)
            Text(verbatim: source)
                .font(space.size == .small ? .caption2.weight(.medium) : .footnote.weight(.medium))
                .foregroundStyle(isPictured ? Color.white.opacity(0.92) : ink.soft)
                .lineLimit(1)
        }
        .contentShape(.rect.inset(by: -8))
        .onTapGesture(perform: about)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(agent.name), \(source)"))
        .accessibilityAddTraits(.isButton)
    }

    /// A picture leaves the middle size less room: the headline alone, in two lines.
    private func words(over isPictured: Bool) -> some View {
        let isTight = isPictured && space.size == .medium
        let tint: Color = isPictured ? .white : ink.ink
        let height: CGFloat? = isPictured ? nil : .infinity
        return VStack(alignment: .leading, spacing: space.size == .small ? 3 : 5) {
            origin(over: isPictured)
            // On paper whose it is stays at the top, where every widget says its name.
            if !isPictured { Spacer(minLength: 0) }
            Text(verbatim: link.title)
                .font(headline(over: isPictured))
                .lineLimit(isTight ? 2 : 3)
                .allowsHitTesting(false)
                .accessibilityAddTraits(.isLink)
                .accessibilityAction(.default, open)
            if space.size != .small, !isTight { detail(over: isPictured) }
        }
        .foregroundStyle(tint)
        .padding(WidgetMetrics.padding)
        // Clear of the dots beside it.
        .padding(.trailing, space.turns == .vertical ? 6 : 0)
        .frame(maxWidth: .infinity, maxHeight: height, alignment: .leading)
    }

    @ViewBuilder
    private func detail(over isPictured: Bool) -> some View {
        if let text = link.text, !text.isEmpty {
            Text(verbatim: text)
                .font(.footnote)
                .foregroundStyle(isPictured ? Color.white.opacity(0.85) : ink.soft)
                .lineLimit(2)
                .allowsHitTesting(false)
        }
    }
}

// MARK: - A figure

extension HomeWidget.Measure {
    var title: LocalizedStringResource {
        switch self {
        case .sum: "Total"
        case .average: "Average"
        case .count: "How Many"
        case .highest: "Highest"
        case .lowest: "Lowest"
        case .last: "Last One"
        }
    }
}

/// Reads the data a figure is made from.
@MainActor
enum WidgetTable {
    static func sources(_ context: ModelContext) -> [CodeSource] {
        PageRepository(context: context)
            .codeSources(for: nil, untitled: String(localized: "Untitled"), tableName: "", exampleName: "")
            .filter { $0.kind == .database || $0.kind == .sheet }
    }

    static func read(_ name: String, _ context: ModelContext) -> SheetTable? {
        guard let source = sources(context).first(where: { $0.name == name }) else { return nil }
        return PageRepository(context: context).codeTable(source, titleColumn: String(localized: "Name"), spanish: SheetWords.isSpanish)
    }

    /// A widget's data: by its page when it's known, as two can have one name and names change;
    /// else by name; else the first there is.
    static func read(_ widget: HomeWidget, _ context: ModelContext) -> (name: String, table: SheetTable)? {
        let repository = PageRepository(context: context)
        if let id = widget.target ?? widget.source.flatMap(UUID.init(uuidString:)), let page = repository.page(with: id), !page.isTrashed {
            if let database = page.database { return (page.displayTitle, repository.sheetTable(of: database, titleColumn: String(localized: "Name"))) }
            let sheets = sources(context).filter { $0.page == id }
            if let sheet = sheets.first(where: { $0.name == widget.source }) ?? sheets.first, let table = read(sheet.name, context) { return (sheet.name, table) }
        }
        guard let name = widget.source else { return first(context) }
        return read(name, context).map { (name, $0) }
    }

    /// The first with numbers in it, for a figure nobody has set up yet.
    static func first(_ context: ModelContext) -> (name: String, table: SheetTable)? {
        for source in sources(context).prefix(12) {
            if let table = read(source.name, context), !HomeFigure.columns(table).isEmpty { return (source.name, table) }
        }
        return nil
    }
}

struct DataWidget: View {
    let widget: HomeWidget
    let space: WidgetSpace
    let data: HomeData
    let actions: HomeActions
    @Environment(\.widgetInk) private var ink
    @Environment(\.modelContext) private var modelContext

    private struct Point: Identifiable { let id: Int; let label: String; let value: Double }
    private struct Reading { var name: String; var column: String; var value: Double?; var points: [Point] }
    @State private var reading: Reading?
    @State private var isRead = false
    /// What a touch on the number asked for.
    @State private var asked: HomeWidget.Measure?

    private var measure: HomeWidget.Measure { asked ?? widget.measure ?? .sum }

    private struct Key: Equatable { let widget: HomeWidget; let at: Date?; let measure: HomeWidget.Measure }

    var body: some View {
        Group {
            if let reading {
                VStack(alignment: .leading, spacing: 0) {
                    WidgetHeading(Text(verbatim: reading.name))
                    if space.size == .small { Spacer(minLength: 0) }
                    VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(reading.value ?? 0, format: abs(reading.value ?? 0) >= 100_000 ? .number.notation(.compactName).precision(.fractionLength(0...1)) : .number.precision(.fractionLength(0...(abs(reading.value ?? 0) >= 1000 ? 0 : 2))))
                            .font(.system(size: space.size == .small ? 38 : 34, weight: .semibold, design: .rounded))
                            .contentTransition(.numericText(value: reading.value ?? 0))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        if space.size != .small { caption(reading) }
                    }
                    if space.size == .small { caption(reading) }
                    }
                    .contentShape(.rect)
                    .onTapGesture(perform: next)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint(Text("Shows another figure"))
                    if let goal = widget.goal, goal > 0 { bar(reading.value ?? 0, goal: goal).padding(.top, 6) }
                    if widget.goal == nil || space.size != .small {
                        chart(reading.points)
                            .padding(.top, space.size == .small ? 8 : 6)
                    }
                }
            } else if isRead {
                WidgetNote(sign: .barChart, text: Text("Choose a spreadsheet or a database with numbers"), size: space.size)
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(.rect)
        .onTapGesture { open() }
        .task(id: Key(widget: widget, at: data.pages.first?.updatedAt, measure: measure)) { read() }
        .onChange(of: widget.measure) { asked = nil }
        .jfFeedback(.jfSelect, trigger: asked)
    }

    private func next() {
        let all = HomeWidget.Measure.allCases
        withAnimation(Theme.Motion.quick) { asked = all[((all.firstIndex(of: measure) ?? 0) + 1) % all.count] }
    }

    /// How far along it is.
    private func bar(_ value: Double, goal: Double) -> some View {
        let part = min(1, max(0, value / goal))
        return VStack(alignment: .leading, spacing: 3) {
            Capsule().fill(ink.faint).frame(height: 8)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in Capsule().fill(ink.accent).frame(width: max(8, proxy.size.width * part)) }
                }
            Text("\(value / goal, format: .percent.precision(.fractionLength(0))) of \(goal, format: .number.notation(.compactName))").font(.caption2).foregroundStyle(ink.soft).lineLimit(1)
        }
        .animation(Theme.Motion.gentle, value: part)
    }

    private func caption(_ reading: Reading) -> some View {
        Text(verbatim: measure == .count ? String(localized: HomeWidget.Measure.count.title) : "\(String(localized: measure.title)) · \(reading.column)")
            .font(.footnote)
            .foregroundStyle(ink.soft)
            .lineLimit(1)
    }

    private func chart(_ points: [Point]) -> some View {
        Chart(points) { point in
            BarMark(x: .value("Place", String(point.id)), y: .value("Value", point.value), width: .ratio(0.7))
                .foregroundStyle(point.id == points.last?.id ? ink.accent : ink.accent.opacity(ink.isPaper ? 0.38 : 0.45))
                .cornerRadius(space.size == .small ? 3 : 5)
        }
        .chartYAxis(.hidden)
        .chartXAxis {
            if space.size != .small {
                AxisMarks { mark in
                    AxisValueLabel {
                        if let id = mark.as(String.self).flatMap(Int.init), let point = points.first(where: { $0.id == id }) {
                            Text(verbatim: point.label).font(.system(size: Theme.Size.micro, weight: .medium)).foregroundStyle(ink.soft).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center)
                                .frame(maxWidth: (space.inner.width - 8) / CGFloat(max(points.count, 1)))
                        }
                    }
                }
            }
        }
        .frame(maxHeight: space.size == .small ? 34 : .infinity)
        .accessibilityHidden(true)
    }

    private func read() {
        let found = WidgetTable.read(widget, modelContext)
        withAnimation(Theme.Motion.gentle) {
            isRead = true
            guard let found, let value = HomeFigure.value(found.table, column: widget.column, measure: measure) else {
                reading = nil
                return
            }
            let points = HomeFigure.points(found.table, column: widget.column, limit: space.size == .small ? 9 : 5)
            reading = Reading(name: found.name, column: widget.column ?? HomeFigure.columns(found.table).last ?? "", value: value,
                              points: points.enumerated().map { Point(id: $0.offset, label: $0.element.label, value: $0.element.value) })
        }
    }

    /// The page the numbers live in, or what to choose while there are none.
    private func open() {
        if let page = data.page(widget.target ?? widget.source.flatMap(UUID.init(uuidString:))) {
            actions.open(page, nil)
        } else if let name = reading?.name, let page = data.pages.first(where: { $0.title == name || name.hasPrefix($0.title + " · ") }) {
            actions.open(page, nil)
        } else {
            actions.configure(widget)
        }
    }
}

// MARK: - A function

struct ResultWidget: View {
    let widget: HomeWidget
    let space: WidgetSpace
    let data: HomeData
    let actions: HomeActions
    @Environment(\.widgetInk) private var ink
    @Environment(\.modelContext) private var modelContext
    @Environment(\.isWidgetStill) private var isStill
    @State private var block: Block?
    @State private var runner: CodeRunner?

    /// The first of what it asks, as controls that run it again.
    private func questions(_ inputs: [CodeInput], _ runner: CodeRunner) -> some View {
        VStack(spacing: 2) {
            ForEach(inputs.prefix(space.size == .large ? 2 : 1)) { input in
                InputRow(input: input, isShort: space.size == .medium) { runner.answer(input.name, $0) }
            }
        }
        .padding(.horizontal, ink.isPaper ? 0 : 10)
        .background(ink.isPaper ? .clear : Theme.card.opacity(0.94), in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        .contentShape(.rect)
        .onTapGesture {}
    }

    /// The notes' code that has something to show, the last run first.
    static func blocks(_ context: ModelContext) -> [Block] {
        let code = BlockType.code.rawValue
        let all = (try? context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.typeRaw == code }))) ?? []
        return all.filter { $0.page?.trashedAt == nil && $0.page != nil && $0.codeRun?.result != nil }
            .sorted { ($0.codeRun?.result?.at ?? .distantPast) > ($1.codeRun?.result?.at ?? .distantPast) }
    }

    static func name(_ block: Block) -> Text {
        if let recipe = block.codeRun?.recipe.flatMap(CodeRecipe.init(rawValue:)) { return Text(recipe.name) }
        return Text(verbatim: block.page?.displayTitle ?? "")
    }

    var body: some View {
        Group {
            if let block, let result = block.codeRun?.result {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 4) {
                        WidgetHeading(Self.name(block))
                        if let runner {
                            Button { runner.run() } label: {
                                GlyphIcon(.refresh, size: 16, weight: 2.2)
                                    .foregroundStyle(ink.soft)
                                    .rotationEffect(.degrees(Double(runner.finished) * 360))
                                    .animation(Theme.Motion.gentle, value: runner.finished)
                                    .opacity(runner.isRunning ? 0.4 : 1)
                                    .contentShape(.rect.inset(by: -12))
                            }
                            .buttonStyle(.pressable)
                            .accessibilityLabel(Text("Run Again"))
                        }
                    }
                    shown(result)
                    if let runner, !isStill, space.size != .small { questions(result.inputs, runner) }
                }
                .contentShape(.rect)
                .onTapGesture { if let page = block.page { actions.open(page, nil) } }
            } else {
                WidgetNote(sign: .play, text: Text("Run a function in a note and choose it here"), size: space.size)
                    .contentShape(.rect)
                    .onTapGesture { actions.configure(widget) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: widget.target) {
            let all = Self.blocks(modelContext)
            block = widget.target.flatMap { id in all.first { $0.uuid == id } } ?? (widget.target == nil ? all.first : nil)
            runner = block.flatMap { block in block.page.map { CodeRunner(block: block, editor: PageEditor(page: $0)) } }
        }
    }

    @ViewBuilder
    private func shown(_ result: CodeResult) -> some View {
        let metrics = result.outputs.filter { $0.kind == .metric }
        let chart = result.outputs.first { $0.kind == .chart }
        let words = result.outputs.first { $0.kind == .text || $0.kind == .error }?.text
        if space.size == .small {
            Spacer(minLength: 0)
            if let first = metrics.first {
                metric(first, size: 38)
            } else {
                Text(verbatim: words ?? chart?.title ?? "").font(.subheadline.weight(.semibold)).lineLimit(5)
            }
        } else {
            if !metrics.isEmpty {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(metrics.prefix(3).indices, id: \.self) { index in
                        metric(metrics[index], size: 26).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            if let chart, space.size == .large || (metrics.isEmpty && (isStill || result.inputs.isEmpty)) {
                bars(chart)
            } else if let words {
                Text(verbatim: words).font(.subheadline).foregroundStyle(ink.soft).lineLimit(space.size == .large ? 10 : 3)
            }
            Spacer(minLength: 0)
        }
    }

    private func metric(_ output: CodeOutput, size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: output.value?.shown() ?? "–").font(.system(size: size, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.5)
            Text(verbatim: output.title ?? "").font(.caption).foregroundStyle(ink.soft).lineLimit(2)
        }
    }

    private func bars(_ output: CodeOutput) -> some View {
        let values = output.series?.first?.values ?? []
        let isLine = output.chart == .line || output.chart == .area
        return Chart(values.indices, id: \.self) { index in
            if isLine {
                AreaMark(x: .value("Place", index), y: .value("Value", values[index] ?? 0))
                    .foregroundStyle(LinearGradient(colors: [ink.accent.opacity(0.35), ink.accent.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Place", index), y: .value("Value", values[index] ?? 0))
                    .foregroundStyle(ink.accent)
                    .lineStyle(StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
            } else {
                BarMark(x: .value("Place", String(index)), y: .value("Value", values[index] ?? 0), width: .ratio(0.7))
                    .foregroundStyle(ink.accent.opacity(0.85))
                    .cornerRadius(5)
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .frame(maxHeight: .infinity)
    }
}
