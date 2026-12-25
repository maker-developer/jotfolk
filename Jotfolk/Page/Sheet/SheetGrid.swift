import JotfolkCore
import JotfolkDesign
import SwiftUI

/// Where the columns and rows of a sheet fall, at a zoom.
struct SheetLayout: Equatable {
    static let rowHeight: CGFloat = 36
    static let columnWidth: CGFloat = 104
    static let header: CGFloat = 28
    static let gutter: CGFloat = 42

    var scale: CGFloat
    /// Each column's left edge, then the right edge of the last.
    var lefts: [CGFloat]
    var rows: Int
    var rowHeight: CGFloat

    init(sheet: Sheet, columns: Int, rows: Int, scale: CGFloat, resizing: (columns: ClosedRange<Int>, width: CGFloat)? = nil) {
        self.scale = scale
        self.rows = rows
        rowHeight = (Self.rowHeight * scale).rounded()
        var x: CGFloat = 0
        lefts = [0]
        for column in 0..<columns {
            let width = resizing.flatMap { $0.columns.contains(column) ? $0.width : nil }
                ?? sheet.widths[CellAddress.columnName(column)].map { CGFloat($0) } ?? Self.columnWidth
            x += (width * scale).rounded()
            lefts.append(x)
        }
    }

    var columns: Int { lefts.count - 1 }
    var width: CGFloat { lefts.last ?? 0 }
    var height: CGFloat { CGFloat(rows) * rowHeight }

    func column(at x: CGFloat) -> Int {
        var low = 0, high = columns - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if lefts[middle] <= x { low = middle } else { high = middle - 1 }
        }
        return low
    }

    func row(at y: CGFloat) -> Int { min(max(Int(y / rowHeight), 0), rows - 1) }

    func rect(_ range: SheetRange) -> CGRect {
        let left = lefts[min(range.low.column, columns)], right = lefts[min(range.high.column + 1, columns)]
        let top = CGFloat(range.low.row) * rowHeight
        return CGRect(x: left, y: top, width: right - left, height: CGFloat(range.rows.count) * rowHeight)
    }
}

/// The sheet itself. An empty scroll view gives the movement and one canvas draws only the
/// cells in view, so it stays light with thousands of rows. Letters, numbers and frozen cells
/// keep still.
struct SheetGrid: View {
    let model: SheetModel
    var canEdit = true
    /// A picture of its first cells, that takes no touches (a sheet inside a page).
    var isStill = false
    /// How much of its lower part is under the tools, and the keyboard: seen through them, not worked on.
    var foot: CGFloat = 0
    @Binding var scale: CGFloat
    var onChart: (SheetChart) -> Void = { _ in }
    /// Told where the view is, in the sheet's own points.
    var onMove: (CGPoint) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset = CGPoint.zero
    @State private var viewport = CGSize.zero
    @State private var position = ScrollPosition()
    @State private var pinchStart: CGFloat?
    @State private var resizing: (columns: ClosedRange<Int>, width: CGFloat)?
    @State private var widthAtStart: CGFloat = 0
    @State private var fillEnd: CellAddress?
    @State private var drag: Drag?
    /// Which way a drag near an edge pushes the sheet.
    @State private var push = CGVector.zero
    @State private var movingChart: (id: String, by: CGSize)?
    @FocusState private var hasKeys: Bool

    private static let space = "sheet.grid"
    private static let inkOrder: [OptionColor] = [.blue, .orange, .green, .purple, .pink, .brown]

    private struct Drag {
        enum Kind { case from(CellAddress), fill, point(CellAddress) }
        var kind: Kind
        var location: CGPoint
    }

    var body: some View {
        let layout = layout
        ZStack(alignment: .topLeading) {
            if !isStill { scroller(layout) }
            Canvas(rendersAsynchronously: false) { context, size in
                draw(&context, size: size, layout: layout)
            }
            .allowsHitTesting(false)
            .accessibilityChildren { spokenCells(layout) }
            if !isStill {
                charts(layout)
                if canEdit {
                    handles(layout)
                    grip(layout)
                }
            } else {
                charts(layout).allowsHitTesting(false)
            }
        }
        .coordinateSpace(.named(Self.space))
        .clipped()
        .background(Theme.page)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
        .modifier(SheetKeys(model: model, isOn: canEdit && !isStill, focus: $hasKeys))
        .onChange(of: model.isWriting) { _, writing in if !writing, !isStill { hasKeys = true } }
        .onChange(of: model.reveal) { _, cell in
            guard let cell else { return }
            model.reveal = nil
            show(cell, layout)
        }
        // The keyboard coming up can cover the cell being written.
        .onChange(of: viewport.height - foot) { if model.isWriting { show(model.active, layout) } }
        .onChange(of: model.index) { position.scrollTo(point: .zero) }
        .task(id: push) { await keepPushing() }
    }

    private var layout: SheetLayout {
        SheetLayout(sheet: model.sheet, columns: model.columnCount, rows: model.rowCount, scale: scale, resizing: resizing)
    }

    private var frozenRows: Int { isStill ? 0 : model.sheet.frozenRows }
    private var frozenColumns: Int { isStill ? 0 : model.sheet.frozenColumns }

    // MARK: - Moving

    private func scroller(_ layout: SheetLayout) -> some View {
        ScrollView([.horizontal, .vertical]) {
            Color.clear
                .frame(width: layout.width + SheetLayout.gutter + 60, height: layout.height + SheetLayout.header + max(90, foot + Theme.Space.l))
                .contentShape(.rect)
                .gesture(SpatialTapGesture(coordinateSpace: .named(Self.space)).onEnded { tapped($0.location, layout) })
        }
        .scrollPosition($position)
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.never)
        .onScrollGeometryChange(for: CGPoint.self) { geometry in
            CGPoint(x: geometry.contentOffset.x + geometry.contentInsets.leading, y: geometry.contentOffset.y + geometry.contentInsets.top)
        } action: { _, new in
            offset = new
            onMove(CGPoint(x: new.x / scale, y: new.y / scale))
        }
        .simultaneousGesture(
            MagnifyGesture(minimumScaleDelta: 0.03)
                .onChanged { value in
                    let start = pinchStart ?? scale
                    pinchStart = start
                    let new = min(max(start * value.magnification, 0.5), 2)
                    guard abs(new - scale) > 0.004 else { return }
                    // What's under the fingers stays under them.
                    let ratio = new / scale, at = value.startLocation
                    let x = offset.x, y = offset.y
                    scale = new
                    position.scrollTo(point: CGPoint(x: max((x + at.x - SheetLayout.gutter) * ratio - at.x + SheetLayout.gutter, 0),
                                                     y: max((y + at.y - SheetLayout.header) * ratio - at.y + SheetLayout.header, 0)))
                }
                .onEnded { _ in
                    pinchStart = nil
                    if abs(scale - 1) < 0.06 { scale = 1 }
                }
        )
        .accessibilityHidden(true)
    }

    private enum Place { case corner, column(Int), row(Int), cell(CellAddress) }

    private func place(_ point: CGPoint, _ layout: SheetLayout) -> Place {
        func along(_ value: CGFloat, frozen: CGFloat, offset: CGFloat) -> CGFloat { value < frozen ? value : value + offset }
        let x = along(point.x - SheetLayout.gutter, frozen: layout.lefts[min(frozenColumns, layout.columns)], offset: offset.x)
        let y = along(point.y - SheetLayout.header, frozen: CGFloat(frozenRows) * layout.rowHeight, offset: offset.y)
        let isOnTop = point.y < SheetLayout.header, isOnSide = point.x < SheetLayout.gutter
        if isOnTop && isOnSide { return .corner }
        if isOnTop { return .column(layout.column(at: x)) }
        if isOnSide { return .row(layout.row(at: y)) }
        return .cell(CellAddress(column: layout.column(at: x), row: layout.row(at: y)))
    }

    private func cell(at point: CGPoint, _ layout: SheetLayout) -> CellAddress {
        let inside = CGPoint(x: max(point.x, SheetLayout.gutter + 1), y: max(point.y, SheetLayout.header + 1))
        if case .cell(let cell) = place(inside, layout) { return cell }
        return model.active
    }

    private func tapped(_ point: CGPoint, _ layout: SheetLayout) {
        let last = CellAddress(column: model.columnCount - 1, row: model.rowCount - 1)
        switch place(point, layout) {
        case .corner:
            model.select(SheetRange(CellAddress(column: 0, row: 0), model.sheet.usedExtent ?? last))
        case .column(let column):
            let range = SheetRange(CellAddress(column: column, row: 0), CellAddress(column: column, row: last.row))
            if !(model.isWriting && model.point(at: range)) { model.select(range) }
        case .row(let row):
            model.select(SheetRange(CellAddress(column: 0, row: row), CellAddress(column: last.column, row: row)))
        case .cell(let cell):
            model.tap(cell, canEdit: canEdit)
        }
        if !model.isWriting { hasKeys = true }
    }

    /// Scrolls just enough for the cell to show whole.
    private func show(_ cell: CellAddress, _ layout: SheetLayout) {
        let height = viewport.height - foot
        guard height > 0 else { return }
        let rect = layout.rect(SheetRange(cell))
        let left = layout.lefts[min(frozenColumns, layout.columns)], top = CGFloat(frozenRows) * layout.rowHeight
        var to = offset
        if cell.column >= frozenColumns {
            to.x = min(max(offset.x, rect.maxX + SheetLayout.gutter + 16 - viewport.width), rect.minX - left)
        }
        if cell.row >= frozenRows {
            to.y = min(max(offset.y, rect.maxY + SheetLayout.header + 16 - height), rect.minY - top)
        }
        to = CGPoint(x: max(to.x, 0), y: max(to.y, 0))
        guard to != offset else { return }
        withAnimation(reduceMotion ? nil : Theme.Motion.quick) { position.scrollTo(point: to) }
    }

    // MARK: - Handles

    /// Where cells are on screen now, frozen ones included.
    private func seen(_ range: SheetRange, _ layout: SheetLayout) -> CGRect {
        let rect = layout.rect(range)
        let left = range.low.column < frozenColumns ? rect.minX : rect.minX - offset.x
        let right = range.high.column < frozenColumns ? rect.maxX : rect.maxX - offset.x
        let top = range.low.row < frozenRows ? rect.minY : rect.minY - offset.y
        let bottom = range.high.row < frozenRows ? rect.maxY : rect.maxY - offset.y
        return CGRect(x: left + SheetLayout.gutter, y: top + SheetLayout.header, width: max(right - left, 0), height: max(bottom - top, 0))
    }

    private func isInView(_ point: CGPoint) -> Bool {
        point.x >= SheetLayout.gutter - 2 && point.y >= SheetLayout.header - 2 && point.x <= viewport.width + 2 && point.y <= viewport.height + 2
    }

    @ViewBuilder
    private func handles(_ layout: SheetLayout) -> some View {
        if let pointed = model.pointed {
            let rect = seen(pointed.range, layout)
            knob(at: CGPoint(x: rect.maxX, y: rect.maxY), label: "Extend selection", layout) { .point(pointed.range.low) }
        } else if !model.isWriting {
            let range = model.selection, rect = seen(range, layout)
            knob(at: CGPoint(x: rect.minX, y: rect.minY), label: "Extend selection", layout) { .from(range.high) }
            knob(at: CGPoint(x: rect.maxX, y: rect.maxY), label: "Extend selection", layout) { .from(range.low) }
            let middle = CGPoint(x: rect.midX, y: rect.maxY)
            if rect.width > 64, isInView(middle), range.contains(where: { !model.sheet[$0].isBlank }) || fillEnd != nil {
                GlyphIcon(.arrowDown, size: 11, weight: 2.4)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 22, height: 15)
                    .background(Theme.card, in: .capsule)
                    .overlay { Capsule().strokeBorder(Theme.accent, lineWidth: 1.5) }
                    .frame(width: 40, height: 36)
                    .contentShape(.rect)
                    .gesture(tapping(layout))
                    .highPriorityGesture(dragging(layout) { .fill })
                    .position(middle)
                    .accessibilityLabel(Text("Fill"))
                    .accessibilityHint(Text("Drag to carry these cells on"))
            }
        }
    }

    @ViewBuilder
    private func knob(at point: CGPoint, label: LocalizedStringKey, _ layout: SheetLayout, kind: @escaping () -> Drag.Kind) -> some View {
        if isInView(point) {
            Circle()
                .fill(Theme.accent)
                .overlay { Circle().strokeBorder(Theme.page, lineWidth: 2) }
                .frame(width: 15, height: 15)
                .frame(width: 38, height: 38)
                .contentShape(.circle)
                .gesture(tapping(layout))
                .highPriorityGesture(dragging(layout, kind))
                .position(point)
                .accessibilityLabel(Text(label))
        }
    }

    /// A handle only takes drags: a tap on it is for the cell under it.
    private func tapping(_ layout: SheetLayout) -> some Gesture {
        SpatialTapGesture(coordinateSpace: .named(Self.space)).onEnded { tapped($0.location, layout) }
    }

    private func dragging(_ layout: SheetLayout, _ kind: @escaping () -> Drag.Kind) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named(Self.space))
            .onChanged { value in
                var now = drag ?? Drag(kind: kind(), location: value.location)
                now.location = value.location
                drag = now
                follow(now, layout)
                let edge: CGFloat = 34
                let next = CGVector(
                    dx: value.location.x > viewport.width - edge ? 1 : value.location.x < SheetLayout.gutter + edge && offset.x > 0 ? -1 : 0,
                    dy: value.location.y > viewport.height - foot - edge ? 1 : value.location.y < SheetLayout.header + edge && offset.y > 0 ? -1 : 0
                )
                if next != push { push = next }
            }
            .onEnded { _ in
                if case .fill = drag?.kind, let fillEnd { model.fill(to: fillEnd) }
                drag = nil
                fillEnd = nil
                push = .zero
            }
    }

    private func follow(_ drag: Drag, _ layout: SheetLayout) {
        let cell = cell(at: drag.location, layout)
        switch drag.kind {
        case .from(let anchor):
            let range = SheetRange(anchor, cell)
            if range != model.selection {
                model.selection = range
                model.draft = model.cell.input
            }
        case .point(let anchor): model.point(at: SheetRange(anchor, cell))
        case .fill: fillEnd = cell
        }
    }

    /// While a drag rests by an edge, the sheet goes on moving that way.
    private func keepPushing() async {
        while !Task.isCancelled, push != .zero, let drag {
            let layout = layout
            position.scrollTo(point: CGPoint(x: min(max(offset.x + push.dx * 9, 0), layout.width), y: min(max(offset.y + push.dy * 9, 0), max(layout.height + SheetLayout.header + foot + 16 - viewport.height, 0))))
            follow(drag, layout)
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    /// On the letter of the chosen column: drag to widen it, tap twice to fit its words.
    @ViewBuilder
    private func grip(_ layout: SheetLayout) -> some View {
        let columns = isWholeColumns ? model.selection.columns : model.selection.high.column...model.selection.high.column
        let last = CellAddress(column: columns.upperBound, row: 0)
        let x = seen(SheetRange(last), layout).maxX
        if !model.isWriting, x > SheetLayout.gutter + 12, x < viewport.width + 4 {
            HStack(spacing: 2.5) {
                Capsule().frame(width: 2, height: 13)
                Capsule().frame(width: 2, height: 13)
            }
            .foregroundStyle(Theme.accent)
            .frame(width: 36, height: SheetLayout.header + 8)
            .contentShape(.rect)
            .onTapGesture(count: 2) { fit(columns) }
            .highPriorityGesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .named(Self.space))
                    .onChanged { value in
                        if resizing == nil { widthAtStart = (layout.lefts[last.column + 1] - layout.lefts[last.column]) / scale }
                        resizing = (columns, min(max(widthAtStart + value.translation.width / scale, 40), 420).rounded())
                    }
                    .onEnded { _ in
                        if let resizing { model.setWidth(Double(resizing.width), of: resizing.columns) }
                        resizing = nil
                    }
            )
            .position(x: x, y: SheetLayout.header / 2)
            .accessibilityLabel(Text("Column Width"))
            .accessibilityAdjustableAction { direction in
                let width = Double((layout.lefts[last.column + 1] - layout.lefts[last.column]) / scale)
                model.setWidth(min(max(width + (direction == .increment ? 24 : -24), 40), 420), of: columns)
            }
        }
    }

    private var isWholeColumns: Bool { model.selection.low.row == 0 && model.selection.high.row == model.rowCount - 1 }

    private func fit(_ columns: ClosedRange<Int>) {
        for column in columns { model.setWidth(SheetFit.width(of: column, in: model), of: column...column) }
    }

    // MARK: - Charts

    private func charts(_ layout: SheetLayout) -> some View {
        // They slide under the cells that keep still.
        let still = CGSize(width: layout.lefts[min(frozenColumns, layout.columns)], height: CGFloat(frozenRows) * layout.rowHeight)
        return ZStack(alignment: .topLeading) {
            ForEach(model.sheet.charts) { chart in
                let moved = movingChart?.id == chart.id ? movingChart!.by : .zero
                SheetChartCard(chart: chart, data: model.calculator.chartData(sheet: model.index, chart.range))
                    .frame(width: SheetChartCard.size.width, height: SheetChartCard.size.height)
                    .scaleEffect(scale, anchor: .topLeading)
                    .frame(width: SheetChartCard.size.width * scale, height: SheetChartCard.size.height * scale, alignment: .topLeading)
                    .contentShape(.rect)
                    .onTapGesture { if canEdit { onChart(chart) } }
                    .gesture(DragGesture(minimumDistance: 8)
                        .onChanged { movingChart = (chart.id, $0.translation) }
                        .onEnded { value in
                            model.editChart(chart.id) {
                                $0.x = max($0.x + value.translation.width / scale, 0)
                                $0.y = max($0.y + value.translation.height / scale, 0)
                            }
                            movingChart = nil
                        }, isEnabled: canEdit)
                    .offset(x: chart.x * scale - offset.x - still.width + moved.width, y: chart.y * scale - offset.y - still.height + moved.height)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
        .padding(.leading, SheetLayout.gutter + still.width)
        .padding(.top, SheetLayout.header + still.height)
    }

    // MARK: - Drawing

    private func draw(_ context: inout GraphicsContext, size: CGSize, layout: SheetLayout) {
        let gutter = SheetLayout.gutter, header = SheetLayout.header
        let stillWidth = layout.lefts[min(frozenColumns, layout.columns)], stillHeight = CGFloat(frozenRows) * layout.rowHeight
        let area = CGRect(x: gutter + stillWidth, y: header + stillHeight, width: max(size.width - gutter - stillWidth, 0), height: max(size.height - header - stillHeight, 0))
        guard layout.columns > 0, area.width > 0, area.height > 0 else { return }
        let columns = layout.column(at: max(offset.x + stillWidth, 0))...layout.column(at: max(offset.x + stillWidth + area.width, 0))
        let rows = layout.row(at: max(offset.y + stillHeight, 0))...layout.row(at: max(offset.y + stillHeight + area.height, 0))
        let mentions = mentioned

        pane(context, area, rows: rows, columns: columns, shift: CGPoint(x: gutter - offset.x, y: header - offset.y), layout, mentions)
        if frozenRows > 0 {
            pane(context, CGRect(x: area.minX, y: header, width: area.width, height: stillHeight), rows: 0...frozenRows - 1, columns: columns,
                 shift: CGPoint(x: gutter - offset.x, y: header), layout, mentions)
        }
        if frozenColumns > 0 {
            pane(context, CGRect(x: gutter, y: area.minY, width: stillWidth, height: area.height), rows: rows, columns: 0...frozenColumns - 1,
                 shift: CGPoint(x: gutter, y: header - offset.y), layout, mentions)
        }
        if frozenRows > 0, frozenColumns > 0 {
            pane(context, CGRect(x: gutter, y: header, width: stillWidth, height: stillHeight), rows: 0...frozenRows - 1, columns: 0...frozenColumns - 1,
                 shift: CGPoint(x: gutter, y: header), layout, mentions)
        }
        // Where the still cells end, a pencil line and a little shade.
        if frozenRows > 0 {
            context.fill(Path(CGRect(x: gutter, y: area.minY, width: size.width, height: 5)), with: .linearGradient(
                Gradient(colors: [Theme.ink.opacity(offset.y > 1 ? 0.10 : 0), .clear]), startPoint: CGPoint(x: 0, y: area.minY), endPoint: CGPoint(x: 0, y: area.minY + 5)))
            context.fill(Path(CGRect(x: gutter, y: area.minY - 0.5, width: size.width, height: 1)), with: .color(Theme.graphite.opacity(0.55)))
        }
        if frozenColumns > 0 {
            context.fill(Path(CGRect(x: area.minX, y: header, width: 5, height: size.height)), with: .linearGradient(
                Gradient(colors: [Theme.ink.opacity(offset.x > 1 ? 0.10 : 0), .clear]), startPoint: CGPoint(x: area.minX, y: 0), endPoint: CGPoint(x: area.minX + 5, y: 0)))
            context.fill(Path(CGRect(x: area.minX - 0.5, y: header, width: 1, height: size.height)), with: .color(Theme.graphite.opacity(0.55)))
        }
        headers(context, size, area, rows: rows, columns: columns, layout)
    }

    /// The cells the formula being written names, each in a colour.
    private var mentioned: [(range: SheetRange, color: Color)] {
        guard model.isWriting else { return [] }
        return SheetFormula.mentions(in: model.draft).enumerated().compactMap { place, mention in
            if let name = mention.sheet, name.compare(model.sheet.name, options: .caseInsensitive) != .orderedSame { return nil }
            return (mention.range, Self.mentionColor(place))
        }
    }

    static func mentionColor(_ place: Int) -> Color { inkOrder[place % inkOrder.count].chart }

    private func pane(_ outer: GraphicsContext, _ clip: CGRect, rows: ClosedRange<Int>, columns: ClosedRange<Int>, shift: CGPoint,
                      _ layout: SheetLayout, _ mentions: [(range: SheetRange, color: Color)]) {
        var context = outer
        context.clip(to: Path(clip))
        func rect(_ range: SheetRange) -> CGRect { layout.rect(range).offsetBy(dx: shift.x, dy: shift.y) }
        let sheet = model.sheet
        let view = SheetRange(CellAddress(column: columns.lowerBound, row: rows.lowerBound), CellAddress(column: columns.upperBound, row: rows.upperBound))
        let rules = sheet.rules
        let writing = model.isWriting ? model.active : nil

        // Washes and colour by value, under the lines.
        for address in view.cells {
            let cell = sheet[address]
            if let fill = cell.fill { context.fill(Path(rect(SheetRange(address))), with: .color(fill.fill)) }
            for rule in rules where rule.range.contains(address) {
                guard let share = model.share(of: address, in: rule) else { continue }
                let box = rect(SheetRange(address))
                switch rule.kind {
                case .heat:
                    context.fill(Path(box), with: .color(rule.color.chart.opacity(0.06 + 0.46 * share)))
                case .bars:
                    let bar = CGRect(x: box.minX + 3, y: box.minY + 5 * scale, width: max((box.width - 6) * share, 2), height: box.height - 10 * scale)
                    // Paint pools a little where the brush stops.
                    context.fill(Path(roundedRect: bar, cornerRadius: Theme.Radius.small * scale), with: .linearGradient(
                        Gradient(stops: [.init(color: rule.color.chart.opacity(0.18), location: 0), .init(color: rule.color.chart.opacity(0.30), location: 0.8), .init(color: rule.color.chart.opacity(0.48), location: 1)]),
                        startPoint: CGPoint(x: bar.minX, y: 0), endPoint: CGPoint(x: bar.maxX, y: 0)))
                }
            }
        }
        for found in model.isFinding ? model.found : [] where view.contains(found) {
            context.fill(Path(rect(SheetRange(found))), with: .color(OptionColor.yellow.chart.opacity(0.28)))
        }
        let chosen = rect(model.selection)
        if !isStill, !model.selection.isSingle {
            var wash = Path(chosen)
            wash.addPath(Path(rect(SheetRange(model.active))))
            context.fill(wash, with: .color(Theme.accent.opacity(0.10)), style: FillStyle(eoFill: true))
        }

        var lines = Path()
        var words: [(GraphicsContext.ResolvedText, CGRect, TextAlignment, Bool)] = []
        let pad = 7 * scale
        for row in rows {
            let y = CGFloat(row) * layout.rowHeight + shift.y
            lines.move(to: CGPoint(x: clip.minX, y: y + layout.rowHeight))
            lines.addLine(to: CGPoint(x: clip.maxX, y: y + layout.rowHeight))
            // Edges a long text runs over aren't drawn.
            var crossed: Set<Int> = []
            // Words starting a few columns before the view can reach into it.
            for column in max(columns.lowerBound - 3, 0)...columns.upperBound {
                let address = CellAddress(column: column, row: row)
                if address == writing {
                    let text = context.resolve(Text(verbatim: model.draft).font(font(sheet[address])).foregroundStyle(Theme.ink))
                    words.append((text, rect(SheetRange(address)).insetBy(dx: pad, dy: 0), .leading, true))
                    continue
                }
                let face = model.face(address)
                guard !face.text.isEmpty else { continue }
                var box = rect(SheetRange(address)).insetBy(dx: pad, dy: 0)
                var text = context.resolve(self.words(face))
                let needed = text.measure(in: CGSize(width: 4000, height: 100)).width
                if needed > box.width + 0.5 {
                    if face.isNumber {
                        text = context.resolve(Text(verbatim: String(repeating: "#", count: max(Int(box.width / (8 * scale)), 1))).font(font(face.cell)).foregroundStyle(Theme.graphite))
                    } else if face.alignment == .leading {
                        var last = column
                        while layout.lefts[last + 1] - layout.lefts[column] - 2 * pad < needed, last + 1 < layout.columns,
                              sheet[CellAddress(column: last + 1, row: row)].input.isEmpty, CellAddress(column: last + 1, row: row) != writing {
                            crossed.insert(last)
                            last += 1
                        }
                        box.size.width = layout.lefts[last + 1] - layout.lefts[column] - 2 * pad
                    }
                }
                words.append((text, box, face.alignment, needed > box.width + 0.5 && !face.isNumber))
            }
            for column in columns where !crossed.contains(column) {
                let x = layout.lefts[column + 1] + shift.x
                lines.move(to: CGPoint(x: x, y: y))
                lines.addLine(to: CGPoint(x: x, y: y + layout.rowHeight))
            }
        }
        context.stroke(lines, with: .color(Theme.line), lineWidth: 0.5)
        if let writing, view.contains(writing) {
            context.fill(Path(rect(SheetRange(writing))), with: .color(Theme.accentWash))
        }
        for (text, box, alignment, isCut) in words {
            let anchor: UnitPoint = alignment == .leading ? .leading : alignment == .center ? .center : .trailing
            let at = CGPoint(x: alignment == .leading ? box.minX : alignment == .center ? box.midX : box.maxX, y: box.midY)
            if isCut {
                var inner = context
                inner.clip(to: Path(box))
                // What's being written shows its end, where the caret is.
                let isLong = text.measure(in: CGSize(width: 4000, height: 100)).width > box.width && writing != nil && alignment == .leading && box == rect(SheetRange(writing!)).insetBy(dx: pad, dy: 0)
                inner.draw(text, at: isLong ? CGPoint(x: box.maxX, y: box.midY) : at, anchor: isLong ? .trailing : anchor)
            } else {
                context.draw(text, at: at, anchor: anchor)
            }
        }

        for mention in mentions {
            let box = rect(mention.range)
            context.fill(Path(box), with: .color(mention.color.opacity(0.10)))
            context.stroke(Path(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), cornerRadius: Theme.Radius.mark), with: .color(mention.color), style: StrokeStyle(lineWidth: 1.75, dash: [5, 3]))
        }
        if let cut = model.cutRange {
            context.stroke(Path(rect(cut).insetBy(dx: 1, dy: 1)), with: .color(Theme.graphite), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
        }
        guard !isStill else { return }
        if let fillEnd, !model.selection.contains(fillEnd) {
            let from = model.selection
            let down = max(fillEnd.row - from.high.row, from.low.row - fillEnd.row), across = max(fillEnd.column - from.high.column, from.low.column - fillEnd.column)
            let whole = down >= across
                ? SheetRange(CellAddress(column: from.low.column, row: min(from.low.row, fillEnd.row)), CellAddress(column: from.high.column, row: max(from.high.row, fillEnd.row)))
                : SheetRange(CellAddress(column: min(from.low.column, fillEnd.column), row: from.low.row), CellAddress(column: max(from.high.column, fillEnd.column), row: from.high.row))
            context.fill(Path(rect(whole)), with: .color(Theme.accent.opacity(0.07)))
            context.stroke(Path(roundedRect: rect(whole), cornerRadius: Theme.Radius.mark), with: .color(Theme.accent), style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
        }
        context.stroke(Path(roundedRect: chosen, cornerRadius: Theme.Radius.mark), with: .color(Theme.accent), lineWidth: 2)
    }

    private func font(_ cell: SheetCell) -> Font {
        let font = Font.system(size: Theme.Size.label * scale, weight: cell.bold ? .semibold : .regular).monospacedDigit()
        return cell.italic ? font.italic() : font
    }

    private func words(_ face: SheetModel.Face) -> Text {
        let isBelowZero = face.isNumber && face.cell.format == .currency && face.text.contains("-")
        let color = face.isError || isBelowZero ? Theme.overdue : face.cell.ink?.ink ?? Theme.ink
        return Text(verbatim: face.text.replacingOccurrences(of: "\n", with: " "))
            .font(font(face.cell))
            .strikethrough(face.cell.strike)
            .foregroundStyle(color)
    }

    private func headers(_ context: GraphicsContext, _ size: CGSize, _ area: CGRect, rows: ClosedRange<Int>, columns: ClosedRange<Int>, _ layout: SheetLayout) {
        let gutter = SheetLayout.gutter, header = SheetLayout.header
        let range = isStill ? nil : model.selection
        context.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: header)), with: .color(Theme.paper))
        context.fill(Path(CGRect(x: 0, y: 0, width: gutter, height: size.height)), with: .color(Theme.paper))
        func label(_ context: GraphicsContext, _ text: String, _ box: CGRect, isOn: Bool, isWhole: Bool) {
            if isOn { context.fill(Path(box), with: .color(isWhole ? Theme.accent : Theme.accentTint.opacity(0.55))) }
            context.draw(Text(verbatim: text).font(.system(size: Theme.Size.note, weight: isOn ? .bold : .medium, design: .rounded)).monospacedDigit()
                .foregroundStyle(isWhole ? Theme.onAccent : isOn ? Theme.accent : Theme.graphite), at: CGPoint(x: box.midX, y: box.midY))
        }
        let wholeColumns = range.map { $0.low.row == 0 && $0.high.row == model.rowCount - 1 } ?? false
        let wholeRows = range.map { $0.low.column == 0 && $0.high.column == model.columnCount - 1 } ?? false
        func top(_ columns: ClosedRange<Int>, _ clip: CGRect, shift: CGFloat) {
            var inner = context
            inner.clip(to: Path(clip))
            for column in columns {
                let box = CGRect(x: layout.lefts[column] + shift, y: 0, width: layout.lefts[column + 1] - layout.lefts[column], height: header)
                let isOn = range?.columns.contains(column) == true
                label(inner, CellAddress.columnName(column), box, isOn: isOn, isWhole: isOn && wholeColumns)
                inner.fill(Path(CGRect(x: box.maxX - 0.5, y: 7, width: 0.5, height: header - 14)), with: .color(Theme.line))
            }
        }
        func side(_ rows: ClosedRange<Int>, _ clip: CGRect, shift: CGFloat) {
            var inner = context
            inner.clip(to: Path(clip))
            for row in rows {
                let box = CGRect(x: 0, y: CGFloat(row) * layout.rowHeight + shift, width: gutter, height: layout.rowHeight)
                let isOn = range?.rows.contains(row) == true
                label(inner, String(row + 1), box, isOn: isOn, isWhole: isOn && wholeRows)
            }
        }
        top(columns, CGRect(x: area.minX, y: 0, width: area.width, height: header), shift: gutter - offset.x)
        side(rows, CGRect(x: 0, y: area.minY, width: gutter, height: area.height), shift: header - offset.y)
        if frozenColumns > 0 { top(0...frozenColumns - 1, CGRect(x: gutter, y: 0, width: area.minX - gutter, height: header), shift: gutter) }
        if frozenRows > 0 { side(0...frozenRows - 1, CGRect(x: 0, y: header, width: gutter, height: area.minY - header), shift: header) }
        context.fill(Path(CGRect(x: 0, y: 0, width: gutter, height: header)), with: .color(Theme.paper))
        // The corner chooses everything.
        var corner = Path()
        corner.move(to: CGPoint(x: gutter - 7, y: header - 16))
        corner.addLine(to: CGPoint(x: gutter - 7, y: header - 7))
        corner.addLine(to: CGPoint(x: gutter - 16, y: header - 7))
        corner.closeSubpath()
        context.fill(corner, with: .color(Theme.graphite.opacity(0.35)))
        context.fill(Path(CGRect(x: 0, y: header - 0.5, width: size.width, height: 0.5)), with: .color(Theme.line))
        context.fill(Path(CGRect(x: gutter - 0.5, y: 0, width: 0.5, height: size.height)), with: .color(Theme.line))
    }

    // MARK: - Spoken

    /// The cells in view, one by one, for VoiceOver.
    @ViewBuilder
    private func spokenCells(_ layout: SheetLayout) -> some View {
        if viewport.width > 0 {
            let first = cell(at: CGPoint(x: SheetLayout.gutter + 1, y: SheetLayout.header + 1), layout)
            let last = cell(at: CGPoint(x: viewport.width, y: viewport.height), layout)
            ForEach(SheetRange(first, last).cells, id: \.self) { address in
                let rect = seen(SheetRange(address), layout)
                Rectangle()
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
                    .accessibilityElement()
                    .accessibilityLabel(Text(verbatim: "\(address), \(model.face(address).text)"))
                    .accessibilityAddTraits(model.selection.contains(address) ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { model.tap(address, canEdit: canEdit) }
            }
        }
    }
}

private extension SheetRange {
    func contains(where test: (CellAddress) -> Bool) -> Bool {
        count <= 400 && cells.contains(where: test)
    }
}

/// How wide a column must be for all its words.
enum SheetFit {
    static func width(of column: Int, in model: SheetModel) -> Double {
        let rows = model.sheet.usedExtent?.row ?? 0
        let widest = (0...rows).map { row -> CGFloat in
            let face = model.face(CellAddress(column: column, row: row))
            guard !face.text.isEmpty else { return 0 }
            #if os(iOS)
            let font = UIFont.monospacedDigitSystemFont(ofSize: 14.5, weight: face.cell.bold ? .semibold : .regular)
            #else
            let font = NSFont.monospacedDigitSystemFont(ofSize: 14.5, weight: face.cell.bold ? .semibold : .regular)
            #endif
            return (face.text as NSString).size(withAttributes: [.font: font]).width
        }.max() ?? 0
        return widest == 0 ? Double(SheetLayout.columnWidth) : Double(min(max((widest + 20).rounded(.up), 48), 420))
    }
}

/// Arrows, Return, Tab, Delete and typing, from a keyboard.
private struct SheetKeys: ViewModifier {
    let model: SheetModel
    let isOn: Bool
    var focus: FocusState<Bool>.Binding

    func body(content: Content) -> some View {
        if isOn {
            content
                .focusable()
                .focusEffectDisabled()
                .focused(focus)
                .onKeyPress(phases: [.down, .repeat]) { press in
                    guard !model.isWriting else { return .ignored }
                    let extends = press.modifiers.contains(.shift)
                    if press.modifiers.contains(.command) {
                        switch press.characters {
                        case "c": model.copy()
                        case "x": model.copy(cut: true)
                        case "v": model.paste()
                        case "b": let on = model.cell.bold; model.edit { $0.bold = !on }
                        case "i": let on = model.cell.italic; model.edit { $0.italic = !on }
                        default: return .ignored
                        }
                        return .handled
                    }
                    switch press.key {
                    case .upArrow: model.move(columns: 0, rows: -1, extending: extends)
                    case .downArrow: model.move(columns: 0, rows: 1, extending: extends)
                    case .leftArrow: model.move(columns: -1, rows: 0, extending: extends)
                    case .rightArrow: model.move(columns: 1, rows: 0, extending: extends)
                    case .tab: model.move(columns: extends ? -1 : 1, rows: 0)
                    case .return: model.write()
                    case .delete, .deleteForward: model.clear()
                    default:
                        guard let first = press.characters.unicodeScalars.first, first.value >= 32, first.value != 127, first.value < 0xF700 || first.value > 0xF8FF else { return .ignored }
                        model.write(starting: press.characters)
                    }
                    return .handled
                }
        } else {
            content
        }
    }
}
