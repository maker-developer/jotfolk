import Charts
import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The widgets with something behind them: what an agent brought, a figure out of a spreadsheet
// or a database, and what a function of a note says.

// MARK: - Agent

struct AgentWidget: View {
    let widget: HomeWidget
    let space: WidgetSpace
    let data: HomeData
    let actions: HomeActions
    @Environment(\.widgetInk) private var ink
    @Environment(\.isWidgetStill) private var isStill
    @State private var isReplying = false
    @State private var story: Int? = 0
    /// What came of asking it for something.
    @State private var said: LocalizedStringKey?

    private func isWorking(_ agent: Agent) -> Bool { AgentsStore.shared.latest[agent.id]?.status.isActive == true }

    private func tell(_ agent: Agent, _ words: String) {
        withAnimation(Theme.Motion.quick) { isReplying = false }
        Task {
            do {
                try await AgentsStore.shared.start(agent, request: words, fromChat: !words.isEmpty)
                note(words.isEmpty ? "Working on it" : "Sent. The answer will be in its chat")
            } catch { note("It couldn't be reached") }
        }
    }

    private func note(_ words: LocalizedStringKey) {
        withAnimation(Theme.Motion.quick) { said = words }
        Task {
            try? await Task.sleep(for: .seconds(4))
            withAnimation(Theme.Motion.quick) { said = nil }
        }
    }

    private var shown: (card: AgentCard, agent: Agent)? {
        if let target = widget.target { return data.cards.first { $0.agent.id == target } }
        return data.cards.max { ($0.card.updatedAt ?? .distantPast) < ($1.card.updatedAt ?? .distantPast) }
    }

    var body: some View {
        if let shown {
            let card = shown.card
            Group {
                switch space.size {
                case .small:
                    VStack(alignment: .leading, spacing: 0) {
                        AgentCursor(shown.agent.look, size: 36, hasShadow: false)
                        Spacer(minLength: 6)
                        if let figure = card.figures.first {
                            Text(verbatim: figure.value).font(.system(size: 34, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.5)
                            Text(verbatim: figure.label).font(.footnote).foregroundStyle(ink.soft).lineLimit(1)
                        } else {
                            Text(verbatim: card.links.first?.title ?? card.title).font(.subheadline.weight(.semibold)).lineLimit(4).minimumScaleFactor(0.85)
                        }
                    }
                case .medium:
                    if card.links.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            heading(shown.agent, card)
                            Text(verbatim: card.title).font(.headline).lineLimit(1)
                            if card.figures.isEmpty { words(card, lines: 3) } else { figures(card) }
                            Spacer(minLength: 0)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            heading(shown.agent, card)
                            if card.links.count > 1 { pages(card) } else {
                                stories(card, limit: 1, picture: 44)
                                words(card, lines: 3)
                            }
                        }
                    }
                default:
                    VStack(alignment: .leading, spacing: 10) {
                        heading(shown.agent, card)
                        if let lead = card.links.first, card.figures.isEmpty {
                            if card.links.count > 1 {
                                leads(card)
                                stories(card, limit: 2, picture: 46, from: (story ?? 0) + 1).transition(.opacity)
                            } else {
                                WidgetStoryLead(link: lead, height: space.inner.height * 0.42)
                                    .contentShape(.rect)
                                    .onTapGesture { actions.link(lead.url) }
                                words(card, lines: 5)
                            }
                        } else {
                            Text(verbatim: card.title).font(.title3.weight(.semibold)).lineLimit(2)
                            words(card, lines: card.items.isEmpty ? 8 : 3)
                            if !card.figures.isEmpty { figures(card) }
                            items(card)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(.rect)
            .onTapGesture { actions.bulletin(card) }
            .overlay(alignment: .bottom) {
                if isReplying {
                    WidgetField(prompt: "Reply", close: { withAnimation(Theme.Motion.quick) { isReplying = false } }) { tell(shown.agent, $0) }
                        .background(ink.isPaper ? AnyShapeStyle(Theme.card) : AnyShapeStyle(.ultraThinMaterial), in: .capsule)
                        .shadow(color: .black.opacity(0.12), radius: 10, y: 3)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(Theme.Motion.quick, value: story)
        } else {
            WidgetNote(sign: .globe, text: data.cards.isEmpty ? Text("Make an agent and what it brings you will be here") : Text("This agent has nothing new yet"), size: space.size)
                .contentShape(.rect)
                .onTapGesture { actions.agents() }
        }
    }

    private func heading(_ agent: Agent, _ card: AgentCard) -> some View {
        HStack(spacing: 7) {
            HStack(spacing: 7) {
                AgentCursor(agent.look, size: 22, hasShadow: false)
                Text(verbatim: agent.name).font(.footnote.weight(.semibold)).foregroundStyle(ink.accent).lineLimit(1)
            }
            .contentShape(.rect)
            .onTapGesture { actions.openAgent(agent.id) }
            Spacer(minLength: 4)
            if let said {
                Text(said).font(.caption).foregroundStyle(ink.soft).lineLimit(1).transition(.opacity)
            } else if isWorking(agent) {
                Text("Working…").font(.caption).foregroundStyle(ink.soft).lineLimit(1)
            } else if let at = card.updatedAt {
                Text(at, format: .relative(presentation: .named, unitsStyle: .narrow)).font(.caption).foregroundStyle(ink.soft).lineLimit(1)
            }
            if !isStill {
                WidgetButton(glyph: .refresh, label: Text("Work Now"), size: 24) { tell(agent, "") }.disabled(isWorking(agent)).opacity(isWorking(agent) ? 0.4 : 1)
                WidgetButton(glyph: .reply, label: Text("Reply"), size: 24) { withAnimation(Theme.Motion.quick) { isReplying = true } }
            }
        }
        .frame(height: 24)
    }

    /// Its stories one by one, large, a swipe apart.
    private func leads(_ card: AgentCard) -> some View {
        swiped(card.links.count) { index in
            WidgetStoryLead(link: card.links[index], height: space.inner.height * 0.42)
                .contentShape(.rect)
                .onTapGesture { actions.link(card.links[index].url) }
        }
        .frame(height: space.inner.height * 0.42)
        .clipShape(.rect(cornerRadius: 16, style: .continuous))
    }

    /// Its stories by twos.
    private func pages(_ card: AgentCard) -> some View {
        swiped((card.links.count + 1) / 2) { index in
            stories(card, limit: 2, picture: 44, from: index * 2).frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private func swiped(_ count: Int, @ViewBuilder one: @escaping (Int) -> some View) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(0..<count, id: \.self) { one($0).frame(width: space.inner.width).id($0) }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $story)
        .overlay(alignment: .bottom) {
            if count > 1, space.size != .medium { WidgetDots(count: count, index: story ?? 0, color: .white) }
        }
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

    private func stories(_ card: AgentCard, limit: Int, picture: CGFloat, from: Int = 0) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(card.links.dropFirst(from).prefix(limit).enumerated()), id: \.offset) { _, link in
                HStack(spacing: 11) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: link.source ?? link.host).font(.caption2.weight(.medium)).foregroundStyle(ink.soft).lineLimit(1)
                        Text(verbatim: link.title).font(.footnote.weight(.semibold)).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                    WidgetPicture(link: link)
                        .frame(width: picture, height: picture)
                        .clipShape(.rect(cornerRadius: 10, style: .continuous))
                }
                .contentShape(.rect)
                .onTapGesture { actions.link(link.url) }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isLink)
            }
        }
    }
}

/// The first story, large: its picture with its headline over it.
private struct WidgetStoryLead: View {
    let link: AgentCard.Link
    let height: CGFloat

    var body: some View {
        WidgetPicture(link: link)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.3), .init(color: .black.opacity(0.72), location: 1)], startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: link.source ?? link.host).font(.caption.weight(.medium)).opacity(0.85)
                    Text(verbatim: link.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                }
                .foregroundStyle(.white)
                .padding(12)
            }
            .clipShape(.rect(cornerRadius: 16, style: .continuous))
            .accessibilityElement(children: .combine)
    }
}

/// A story's picture; until there is one, a wash of paint of its own.
private struct WidgetPicture: View {
    let link: AgentCard.Link
    @State private var image: UIImage?

    var body: some View {
        let sum = link.host.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        let paint = Gouache.born[sum % Gouache.born.count]
        Color.clear
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
                } else {
                    paint.paint.overlay {
                        Text(verbatim: String(link.host.prefix(1)).uppercased())
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .foregroundStyle(PageFormat.cream.opacity(0.9))
                    }
                }
            }
            .clipped()
            .task(id: link.url) {
                let found = await LinkPictures.picture(for: link)
                withAnimation(Theme.Motion.quick) { image = found }
            }
            .accessibilityHidden(true)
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
                    WidgetHeading(Text(verbatim: reading.name), sign: space.size == .small ? nil : .barChart)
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
                            Text(verbatim: point.label).font(.system(size: 10, weight: .medium)).foregroundStyle(ink.soft).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center)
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
        .background(ink.isPaper ? .clear : Theme.card.opacity(0.94), in: .rect(cornerRadius: 14, style: .continuous))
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
                        WidgetHeading(Self.name(block), sign: space.size == .small ? nil : .play)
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
