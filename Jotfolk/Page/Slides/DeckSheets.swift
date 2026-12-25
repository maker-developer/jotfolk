#if os(iOS)
import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftData
import SwiftUI

// MARK: - The theme

/// How the whole presentation looks: every theme on the person's own first slides, applied as it's
/// touched and undone like anything else.
struct DeckSetupSheet: View {
    let model: DeckModel
    @State private var footer = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: Theme.Space.l)], spacing: Theme.Space.l) {
                        ForEach(DeckTheme.allCases, id: \.self) { theme in tile(theme) }
                    }
                    part("Accent Color") {
                        SlideAccents(theme: model.setup.theme, chosen: model.setup.accent) { accent in model.setSetup { $0.accent = accent } }
                    }
                    part("Shape") {
                        HStack(spacing: Theme.Space.s) {
                            DeckChip(name: Text("Wide, 16:9"), isOn: model.setup.shape == .wide) { model.setSetup { $0.shape = .wide } }
                            DeckChip(name: Text("Classic, 4:3"), isOn: model.setup.shape == .classic) { model.setSetup { $0.shape = .classic } }
                        }
                    }
                    part("Transition") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: Theme.Space.s)], spacing: Theme.Space.s) {
                            ForEach(SlideChange.allCases, id: \.self) { one in DeckChip(name: Text(one.name), isOn: model.setup.transition == one) { model.setSetup { $0.transition = one } } }
                        }
                        Text(model.setup.transition.purpose).font(.footnote).foregroundStyle(Theme.graphite)
                    }
                    part("On Every Slide") {
                        Toggle(isOn: Binding(get: { model.setup.showsNumbers }, set: { isOn in model.setSetup { $0.showsNumbers = isOn } })) { Text("Slide Numbers").font(.jfBody).foregroundStyle(Theme.ink) }.tint(Theme.accent)
                        TextField("Footer", text: $footer)
                            .font(.jfBody).padding(.horizontal, Theme.Space.m).frame(minHeight: 44).background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.control))
                            .submitLabel(.done).onSubmit(keepFooter)
                    }
                }
                .padding(Theme.Space.l)
            }
            .background(Theme.page)
            .navigationTitle(Text("Theme and Size"))
            .navigationBarTitleDisplayMode(.inline)
            .sheetClose()
        }
        .onAppear { footer = model.setup.footer }
        .onDisappear(perform: keepFooter)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func keepFooter() {
        let words = footer.trimmingCharacters(in: .whitespacesAndNewlines)
        if words != model.setup.footer { model.setSetup { $0.footer = words } }
    }

    private func part<Content: View>(_ name: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
            content()
        }
    }

    private func tile(_ theme: DeckTheme) -> some View {
        let isOn = model.setup.theme == theme
        var setup = model.setup
        setup.theme = theme
        // An accent chosen for one theme isn't dragged to another.
        if !isOn { setup.accent = nil }
        return Button {
            guard !isOn else { return }
            model.setSetup { $0.theme = theme; $0.accent = nil }
            Haptics.tick()
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                GeometryReader { room in
                    let width = (room.size.width - 7 - 6) / 2
                    HStack(spacing: 6) { ForEach(0..<2, id: \.self) { index in thumb(index, setup, width) } }.slideEdge(isOn: isOn, corner: 9)
                }
                .aspectRatio(2 * setup.shape.width / setup.shape.height, contentMode: .fit)
                Text(theme.name).font(.footnote.weight(isOn ? .semibold : .medium)).foregroundStyle(isOn ? Theme.accent : Theme.ink2).padding(.leading, 5)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(theme.name))
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }

    /// The first slide and the next with something on it; without them, the drawing of one.
    @ViewBuilder
    private func thumb(_ index: Int, _ setup: DeckSetup, _ width: CGFloat) -> some View {
        let order = model.state.order, written = order.filter { !model.slide($0).items.allSatisfy(\.isEmpty) }
        let own = index == 0 ? written.first : written.dropFirst().first { !model.slide($0).layout.isCover && model.slide($0).layout != .pictureFull }
        if let own {
            let shot = model.shot(own)
            SlideThumb(shot: SlideShot(slide: shot.slide, setup: setup, pictures: shot.pictures, ink: shot.ink, number: shot.number), width: width)
        } else {
            SlideThumb(shot: SlideShot(slide: Slide(layout: index == 0 ? .title : .content), setup: setup), width: width, isBare: true)
        }
    }
}

extension DeckTheme {
    var name: LocalizedStringKey {
        switch self {
        case .paper: "Cut Paper"
        case .swiss: "Swiss"
        case .night: "Night"
        case .ocean: "Ocean"
        case .chalk: "Chalkboard"
        case .clay: "Clay"
        case .mint: "Mint"
        case .berry: "Berry"
        }
    }
}

/// The accent over the theme's own: a few that go with it, or any.
private struct SlideAccents: View {
    let theme: DeckTheme
    let chosen: UInt32?
    let pick: (UInt32?) -> Void
    @State private var looking: Color?
    @State private var ending: Task<Void, Never>?

    var body: some View {
        let colors = theme.isDark ? [0x6FA6FF, 0x62D3A8, 0xFFD166, 0xFF8E6B, 0xF59AB8, 0xB79CFF] as [UInt32] : [0x2F5FB3, 0x16876A, 0xB0502C, 0xE1251B, 0xA3275B, 0x54428E, 0x0E0E10]
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 4)], alignment: .leading, spacing: 4) {
            dot(theme.palette.accent, isOn: chosen == nil) { pick(nil) }.accessibilityLabel(Text("The Theme's"))
            ForEach(Array(colors.filter { $0 != theme.palette.accent }.enumerated()), id: \.element) { index, color in
                dot(color, isOn: chosen == color) { pick(color) }.accessibilityLabel(Text("Color \(index + 1)"))
            }
            ColorPicker(selection: Binding(get: { looking ?? Color(uiColor: UIColor(slide: chosen ?? theme.palette.accent)) }, set: { color in
                looking = color
                ending?.cancel()
                ending = Task { try? await Task.sleep(for: .milliseconds(500)); if !Task.isCancelled { pick(UIColor(color).slideValue); looking = nil } }
            }), supportsOpacity: false) { Text("Your Own Color") }.labelsHidden().frame(width: 40, height: 40)
        }
    }

    private func dot(_ color: UInt32, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Circle().fill(Color(uiColor: UIColor(slide: color))).frame(width: 30, height: 30).padding(4).overlay { if isOn { Circle().strokeBorder(Theme.accent, lineWidth: 2) } }.frame(width: 40, height: 40).contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - A table

/// A slide's table, in cells big enough for a thumb.
struct SlideTableSheet: View {
    let model: DeckModel
    let id: UUID
    @State private var table = TableContent.empty(rows: 4, columns: 3)
    @FocusState private var focused: Int?

    var body: some View {
        NavigationStack {
            ScrollView([.horizontal, .vertical]) {
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    GridRow {
                        Color.clear.frame(width: 30, height: 1)
                        ForEach(0..<table.columnCount, id: \.self) { column in
                            handle(Text("Column \(column + 1)")) {
                                Button { change { $0.insertColumn(at: column) } } label: { Label("Insert Column Left", glyph: .chevronLeft) }
                                Button { change { $0.insertColumn(at: column + 1) } } label: { Label("Insert Column Right", glyph: .chevronRight) }
                                if table.columnCount > 1 { Button(role: .destructive) { change { $0.removeColumn(at: column) } } label: { Label("Delete Column", glyph: .trash) } }
                            }
                        }
                    }
                    ForEach(0..<table.rowCount, id: \.self) { row in
                        GridRow {
                            handle(Text("Row \(row + 1)")) {
                                Button { change { $0.insertRow(at: row) } } label: { Label("Insert Row Above", glyph: .arrowUp) }
                                Button { change { $0.insertRow(at: row + 1) } } label: { Label("Insert Row Below", glyph: .arrowDown) }
                                if table.rowCount > 1 { Button(role: .destructive) { change { $0.removeRow(at: row) } } label: { Label("Delete Row", glyph: .trash) } }
                            }
                            ForEach(0..<table.columnCount, id: \.self) { column in cell(row, column) }
                        }
                    }
                }
                .padding(Theme.Space.l)
            }
            .safeAreaInset(edge: .bottom) {
                PageFoot {
                    HStack(spacing: Theme.Space.s) {
                        heading("Heading Row", isOn: table.hasHeaderRow) { change { $0.hasHeaderRow.toggle() } }
                        heading("Heading Column", isOn: table.hasHeaderColumn) { change { $0.hasHeaderColumn.toggle() } }
                    }
                }
            }
            .background(Theme.page)
            .navigationTitle(Text("Table"))
            .navigationBarTitleDisplayMode(.inline)
            .sheetClose()
        }
        .onAppear { if let now = model.slide[id]?.table { table = now } }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func heading(_ name: LocalizedStringKey, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(name).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(isOn ? Theme.accent : Theme.ink)
                .padding(.horizontal, Theme.Space.m)
                .frame(maxWidth: .infinity, minHeight: 46)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func change(_ edit: (inout TableContent) -> Void) {
        edit(&table)
        let new = table
        model.live { $0[id]?.table = new }
    }

    private func cell(_ row: Int, _ column: Int) -> some View {
        let isHeading = table.hasHeaderRow && row == 0 || table.hasHeaderColumn && column == 0, place = row * 100 + column
        return TextField(String(), text: Binding(get: { table[row, column] }, set: { text in change { $0[row, column] = text } }), axis: .vertical)
            .font(.callout.weight(isHeading ? .semibold : .regular))
            .foregroundStyle(Theme.ink)
            .focused($focused, equals: place)
            .submitLabel(.next)
            .lineLimit(1...5)
            .fixedSize(horizontal: false, vertical: true)
            .onSubmit { focused = column + 1 < table.columnCount ? place + 1 : row + 1 < table.rowCount ? (row + 1) * 100 : nil }
            .padding(.horizontal, 10).padding(.vertical, 9)
            .frame(minWidth: 116, maxWidth: 200, minHeight: 42, alignment: .leading)
            .background(isHeading ? Theme.accentWash : Theme.paper, in: .rect(cornerRadius: Theme.Radius.control))
            .contentShape(.rect)
            .onTapGesture { focused = place }
            .accessibilityLabel(Text("Row \(row + 1), column \(column + 1)"))
    }

    private func handle<Items: View>(_ name: Text, @ViewBuilder items: () -> Items) -> some View {
        Menu(content: items) { GlyphIcon(.moreHorizontal, size: 19, weight: 2.2).foregroundStyle(Theme.graphite).frame(minWidth: 30, minHeight: 30).contentShape(.rect) }.accessibilityLabel(name)
    }
}

// MARK: - A chart

/// A slide's chart: what it looks like on top, its kind, and its numbers.
struct SlideChartSheet: View {
    let model: DeckModel
    let id: UUID
    @State private var chart = SlideChart()
    @State private var picksPage = false
    @State private var foundNothing = false
    @Environment(\.modelContext) private var modelContext

    private var isRound: Bool { chart.kind == .pie || chart.kind == .donut }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    preview
                    HStack(spacing: Theme.Space.xs) {
                        ForEach(SlideChart.Kind.allCases, id: \.self) { kind in
                            Button { change { $0.kind = kind } } label: {
                                ChartMini(kind: kind, palette: model.painter(density: 1).palette).frame(maxWidth: .infinity, minHeight: 46)
                                    .background(chart.kind == kind ? Theme.accentWash : .clear, in: .rect(cornerRadius: Theme.Radius.control)).contentShape(.rect)
                            }
                            .buttonStyle(.pressable)
                            .accessibilityLabel(Text(kind.name))
                            .accessibilityAddTraits(chart.kind == kind ? .isSelected : [])
                        }
                    }
                    numbers
                    HStack(spacing: Theme.Space.s) {
                        DeckChip(name: Text("Show the Figures"), isOn: chart.showsValues) { change { $0.showsValues.toggle() } }
                        DeckChip(name: Text("From a Spreadsheet…"), isOn: false) { picksPage = true }
                    }
                }
                .padding(Theme.Space.l)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.page)
            .navigationTitle(Text("Chart"))
            .navigationBarTitleDisplayMode(.inline)
            .sheetClose()
        }
        .onAppear { if let now = model.slide[id]?.chart { chart = now } }
        .sheet(isPresented: $picksPage) { JotPagePicker(current: nil) { bring($0) } }
        .alert("There are no numbers to draw", isPresented: $foundNothing) { Button("OK", role: .cancel) {} } message: { Text("Choose a spreadsheet that has a table with numbers.") }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func change(_ edit: (inout SlideChart) -> Void) {
        edit(&chart)
        let new = chart
        model.live { $0[id]?.chart = new }
    }

    private var preview: some View {
        let chart = chart, painter = model.painter(density: 1)
        return Canvas { context, size in
            context.withCGContext { cg in
                // At the slide's scale, so its words keep their proportion.
                let scale = size.height / 330
                cg.scaleBy(x: scale, y: scale)
                var item = SlideItem(.chart)
                item.chart = chart
                painter.paint(item, on: CGRect(x: 26, y: 24, width: size.width / scale - 52, height: 330 - 48), in: cg)
            }
        }
        .frame(height: 210)
        .background(Color(uiColor: UIColor(slide: painter.palette.background)), in: .rect(cornerRadius: Theme.Radius.card))
        .overlay { RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.line, lineWidth: 1) }
        .accessibilityHidden(true)
    }

    private var numbers: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            ScrollView(.horizontal) {
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    if !isRound {
                        GridRow {
                            Color.clear.frame(width: 1, height: 1)
                            ForEach(chart.series.indices, id: \.self) { index in
                                HStack(spacing: 0) {
                                    field("Series \(index + 1)", Binding(get: { chart.series.indices.contains(index) ? chart.series[index].name : "" }, set: { text in change { if $0.series.indices.contains(index) { $0.series[index].name = text } } }), isHeading: true)
                                    if chart.series.count > 1 { remove(Text("Delete Series")) { change { $0.series.remove(at: index) } } }
                                }
                            }
                            if chart.series.count < 6 {
                                Button { change { $0.series.append(.init(name: "", values: Array(repeating: nil, count: $0.labels.count))) } } label: { GlyphIcon(.plus, size: 18, weight: GlyphStroke.control).foregroundStyle(Theme.accent).frame(width: 40, height: 40).contentShape(.rect) }
                                    .buttonStyle(.pressable).accessibilityLabel(Text("Add Series"))
                            }
                        }
                    }
                    ForEach(chart.labels.indices, id: \.self) { row in
                        GridRow {
                            field("Name", Binding(get: { chart.labels.indices.contains(row) ? chart.labels[row] : "" }, set: { text in change { if $0.labels.indices.contains(row) { $0.labels[row] = text } } }), isHeading: true)
                            ForEach(chart.series.indices.prefix(isRound ? 1 : 6), id: \.self) { index in
                                NumberCell(value: chart.series.indices.contains(index) && chart.series[index].values.indices.contains(row) ? chart.series[index].values[row] : nil) { value in
                                    change { chart in
                                        guard chart.series.indices.contains(index) else { return }
                                        while chart.series[index].values.count <= row { chart.series[index].values.append(nil) }
                                        chart.series[index].values[row] = value
                                    }
                                }
                            }
                            if chart.labels.count > 1 {
                                remove(Text("Delete Row")) { change { chart in
                                    chart.labels.remove(at: row)
                                    for index in chart.series.indices where chart.series[index].values.indices.contains(row) { chart.series[index].values.remove(at: row) }
                                } }
                            }
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
            Button {
                change { chart in
                    chart.labels.append("")
                    for index in chart.series.indices { chart.series[index].values.append(nil) }
                }
            } label: { Label("Add Row", glyph: .plus).font(.subheadline.weight(.medium)).foregroundStyle(Theme.accent).frame(minHeight: 40).contentShape(.rect) }
                .buttonStyle(.pressable)
        }
    }

    private func field(_ prompt: LocalizedStringKey, _ text: Binding<String>, isHeading: Bool) -> some View {
        TextField(prompt, text: text)
            .font(.callout.weight(isHeading ? .medium : .regular)).foregroundStyle(Theme.ink)
            .padding(.horizontal, 10).frame(width: 128).frame(minHeight: 40).background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.control))
    }

    private func remove(_ name: Text, action: @escaping () -> Void) -> some View {
        Button(action: action) { GlyphIcon(.close, size: 15, weight: GlyphStroke.control).foregroundStyle(Theme.graphite).frame(width: 34, height: 40).contentShape(.rect) }.buttonStyle(.pressable).accessibilityLabel(name)
    }

    /// The first table with numbers of a spreadsheet of the person's.
    private func bring(_ page: UUID) {
        guard let block = PageRepository(context: modelContext).page(with: page)?.orderedBlocks.first(where: { $0.type == .sheet }) else { foundNothing = true; return }
        let book = block.workbook, calculator = SheetCalculator(book)
        for (index, sheet) in book.sheets.enumerated() {
            guard let first = sheet.cells.keys.compactMap({ CellAddress($0) }).min(by: { ($0.row, $0.column) < ($1.row, $1.column) }) else { continue }
            let data = calculator.chartData(sheet: index, book.region(sheet: index, around: first))
            guard !data.isEmpty else { continue }
            change { chart in
                chart.labels = Array(data.labels.prefix(24))
                chart.series = data.series.prefix(6).map { .init(name: $0.name, values: $0.values.prefix(24).map { $0 }) }
            }
            return
        }
        foundNothing = true
    }
}

/// A number being written: what's typed stays as it was typed while it's in the hand.
private struct NumberCell: View {
    let value: Double?
    let change: (Double?) -> Void
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(String("0"), text: $text)
            .font(.callout).monospacedDigit().foregroundStyle(Theme.ink)
            .keyboardType(.numbersAndPunctuation)
            .multilineTextAlignment(.trailing)
            .focused($isFocused)
            .padding(.horizontal, 10).frame(width: 92).frame(minHeight: 40).background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.control))
            .onAppear { text = say(value) }
            .onChange(of: value) { if !isFocused { text = say(value) } }
            .onChange(of: text) { if isFocused { change(SheetNumber.parse(text)?.value) } }
            .onChange(of: isFocused) { if !isFocused { text = say(value) } }
    }

    private func say(_ value: Double?) -> String { value.map { $0.formatted(.number.grouping(.never).precision(.fractionLength(0...4))) } ?? "" }
}

/// A kind of chart, small, in the theme's colors.
struct ChartMini: View {
    let kind: SlideChart.Kind
    let palette: DeckPalette

    var body: some View {
        Canvas { context, size in
            context.withCGContext { cg in
                let chart = SlideChart(kind: kind, labels: ["", "", "", ""], series: [.init(name: "", values: kind == .pie || kind == .donut ? [5, 3, 2] : [4, 7, 5, 9])], showsValues: false)
                let side: CGFloat = 120, scale = min(size.width, size.height) * 0.62 / side
                cg.translateBy(x: (size.width - side * scale) / 2, y: (size.height - side * scale) / 2)
                cg.scaleBy(x: scale, y: scale)
                UIGraphicsPushContext(cg)
                SlideChartPainter(chart: chart, style: SlideTextStyle(face: .helvetica, size: 30), palette: palette, isBare: true).paint(in: CGRect(x: 0, y: 0, width: side, height: side), cg)
                UIGraphicsPopContext()
            }
        }
        .accessibilityHidden(true)
    }
}

extension SlideChart.Kind {
    var name: LocalizedStringKey {
        switch self {
        case .columns: "Columns"
        case .bars: "Bars"
        case .line: "Lines"
        case .area: "Area"
        case .pie: "Pie"
        case .donut: "Donut"
        }
    }
}
#endif
