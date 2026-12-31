import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI

/// The rows of a database as one big table: it scrolls both ways, with the names and the
/// headings always in sight. Only the rows on screen are drawn.
struct DatabaseGrid: View {
    @Bindable var model: DatabaseModel
    let view: ViewDefinition?
    let rows: [Page]
    let canEdit: Bool
    let onOpen: (Page) -> Void
    let onChoose: (ValueRequest) -> Void
    let onField: (PropertyDefinition) -> Void

    @State private var place = GridPlace()
    @State private var position = ScrollPosition(edge: .top)
    /// A column being widened, as it goes.
    @State private var widening: (id: UUID, width: CGFloat)?

    static let headerHeight: CGFloat = 38
    static let totalsHeight: CGFloat = 38
    static let titleWidth: CGFloat = 154
    static let titleID = DatabaseField.title

    private var config: ViewConfig { view?.settings ?? ViewConfig() }

    var body: some View {
        let config = config
        let hidden = Set(config.hidden)
        let columns = model.database.orderedProperties.filter { !hidden.contains($0.uuid) }.map { DatabaseColumn($0, view: config) }
        let titleWidth = width(Self.titleID, config.widths?[Self.titleID.uuidString].map { CGFloat($0) } ?? Self.titleWidth)
        let total = titleWidth + columns.reduce(0) { $0 + width($1.id, $1.width) } + 56
        let rowHeight: CGFloat = config.isTall == true ? 72 : 44
        let grouping = view?.grouping(in: model.database)
        let tint = tint(config)
        let status = columns.first { $0.type == .status }

        VStack(spacing: 0) {
            header(columns, titleWidth: titleWidth)
            GeometryReader { room in
                ScrollView([.horizontal, .vertical]) {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                        if let grouping {
                            let dates = config.dateGrouping ?? .week
                            ForEach(model.repository.grouped(rows, by: grouping, dates: dates), id: \.key) { group in
                                let id = "\(view?.uuid.uuidString ?? "")|\(group.key.id)"
                                Section {
                                    if !model.folded.contains(id) {
                                        lines(group.rows, columns, titleWidth: titleWidth, height: rowHeight, tint: tint, status: status)
                                        addLine(group.key.value(for: grouping).map { [grouping.uuid: $0] } ?? [:], width: room.size.width)
                                        if config.calculations != nil { totals(columns, titleWidth: titleWidth, rows: group.rows, slides: false) }
                                    }
                                } header: {
                                    GroupHeader(key: group.key, property: grouping, dates: dates, count: group.rows.count, isFolded: model.folded.contains(id)) {
                                        withAnimation(Theme.Motion.quick) { model.folded.formSymmetricDifference([id]) }
                                    }
                                    .padding(.horizontal, Theme.Space.s)
                                    .frame(width: room.size.width, height: 40, alignment: .leading)
                                    .background(Theme.page)
                                    .staysLeft()
                                }
                            }
                        } else {
                            lines(rows, columns, titleWidth: titleWidth, height: rowHeight, tint: tint, status: status)
                            addLine([:], width: room.size.width)
                        }
                    }
                    .frame(width: max(total, room.size.width), alignment: .leading)
                    .frame(minHeight: max(room.size.height - (config.calculations == nil ? 0 : Self.totalsHeight), 0), alignment: .top)
                }
                // What each column comes to stays in sight, on glass of its own over the tools.
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if config.calculations != nil {
                        totals(columns, titleWidth: titleWidth, rows: rows, slides: true)
                            .frame(width: room.size.width, height: Self.totalsHeight)
                            .padding(.horizontal, -Theme.Space.m)
                            .mask {
                                HStack(spacing: 0) {
                                    LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 14)
                                    Color.black
                                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 14)
                                }
                            }
                            .glassEffect(.regular.interactive(), in: .capsule)
                            .padding(.horizontal, Theme.Space.m)
                    }
                }
                .scrollPosition($position)
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .scrollDismissesKeyboard(.never)
                .onScrollGeometryChange(for: CGRect.self) { CGRect(x: $0.contentOffset.x, y: $0.contentOffset.y, width: $0.containerSize.width, height: $0.containerSize.height - $0.contentInsets.bottom) } action: { _, new in place.shown = new }
                // A row just written comes into sight.
                .onChange(of: rows.count) { old, new in
                    guard model.isCapturing, new > old, grouping == nil else { return }
                    Task { withAnimation(Theme.Motion.quick) { position.scrollTo(edge: .bottom) } }
                }
                .onChange(of: model.spot) { _, spot in
                    if let spot { reveal(spot, columns, titleWidth: titleWidth, height: rowHeight, isGrouped: grouping != nil) }
                }
            }
        }
        // The rows are as tall as they are: a tag can't outgrow them.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .jfFeedback(.jfSelect, trigger: model.picked)
    }

    private func width(_ id: UUID, _ usual: CGFloat) -> CGFloat { widening?.id == id ? widening!.width : usual }

    /// The property whose colour each row takes.
    private func tint(_ config: ViewConfig) -> DatabaseColumn? {
        config.tint.flatMap(model.database.property).map { DatabaseColumn($0) }
    }

    /// Brings the cell being written into sight, over the keyboard and past the names.
    private func reveal(_ spot: DatabaseModel.Spot, _ columns: [DatabaseColumn], titleWidth: CGFloat, height: CGFloat, isGrouped: Bool) {
        // The keyboard takes its room first.
        Task {
            try? await Task.sleep(for: .milliseconds(place.shown.height > 420 ? 380 : 30))
            guard model.spot == spot else { return }
            var x = place.shown.minX, y = place.shown.minY
            if let index = columns.firstIndex(where: { $0.id == spot.property }) {
                let start = columns[..<index].reduce(0) { $0 + $1.width }
                let end = start + columns[index].width, room = place.shown.width - titleWidth
                if start < x { x = start } else if end > x + room { x = min(start, end - room) }
            }
            if !isGrouped, let index = rows.firstIndex(where: { $0.uuid == spot.row }) {
                let top = CGFloat(index) * height
                if top < y { y = top } else if top + height * 1.5 > y + place.shown.height { y = top + height * 1.5 - place.shown.height }
            }
            guard x != place.shown.minX || y != place.shown.minY else { return }
            withAnimation(Theme.Motion.quick) { position.scrollTo(point: CGPoint(x: max(x, 0), y: max(y, 0))) }
        }
    }

    // MARK: Headings

    private func header(_ columns: [DatabaseColumn], titleWidth: CGFloat) -> some View {
        HStack(spacing: 0) {
            heading(String(localized: "Name"), .type, id: Self.titleID, width: titleWidth) {
                sortButtons(Self.titleID)
                calculateMenu(Self.titleID, nil)
            }
            .zIndex(1)
            Sliding(place: place) {
                HStack(spacing: 0) {
                    ForEach(columns) { column in
                        heading(column.property.name, column.type.glyph, id: column.id, width: width(column.id, column.width)) { fieldMenu(column) }
                    }
                    if canEdit {
                        AddPropertyMenu(database: model.database) {
                            GlyphIcon(.plus, size: 17, weight: GlyphStroke.control).foregroundStyle(Theme.graphite)
                                .frame(width: 48, height: Self.headerHeight).contentShape(.rect)
                        }
                        .accessibilityLabel(Text("Add Property"))
                    }
                }
            }
        }
        .frame(height: Self.headerHeight)
        .background(Theme.paper)
        .overlay(alignment: .bottom) { Theme.line.frame(height: 0.5) }
    }

    private func heading<Items: View>(_ name: String, _ glyph: Glyph, id: UUID, width: CGFloat, @ViewBuilder menu: () -> Items) -> some View {
        let sort = config.sorts.first { $0.property == id }
        let isFiltered = config.filters.contains { $0.property == id }
        return Menu(content: menu) {
            HStack(spacing: 5) {
                GlyphIcon(glyph, size: 14, weight: GlyphStroke.control)
                Text(verbatim: name).lineLimit(1)
                if let sort { GlyphIcon(sort.ascending ? .arrowUp : .arrowDown, size: 12, weight: 2.2).foregroundStyle(Theme.accent) }
                if isFiltered { Circle().fill(Theme.accent).frame(width: 5, height: 5) }
                Spacer(minLength: 0)
            }
            .font(.system(size: Theme.Size.label, weight: .medium))
            .foregroundStyle(sort != nil ? Theme.ink : Theme.graphite)
            .padding(.horizontal, 10)
            .frame(width: width, height: Self.headerHeight, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!canEdit)
        .background(Theme.paper)
        .overlay(alignment: .trailing) { if canEdit { handle(id, width) } }
    }

    /// The edge of a column: drag it to make it wider, tap it twice for the usual width.
    private func handle(_ id: UUID, _ width: CGFloat) -> some View {
        Capsule().fill(widening?.id == id ? Theme.accent : Theme.line)
            .frame(width: widening?.id == id ? 3 : 1.5, height: 18)
            .frame(width: 22, height: Self.headerHeight)
            .contentShape(.rect)
            .offset(x: 10)
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { drag in
                    let start = config.widths?[id.uuidString].map { CGFloat($0) } ?? (id == Self.titleID ? Self.titleWidth : model.database.property(id).map { DatabaseColumn.usual($0.type) } ?? 150)
                    widening = (id, min(max(start + drag.translation.width, 64), id == Self.titleID ? 260 : 460))
                }
                .onEnded { _ in
                    if let widening { model.update(view) { $0.widths = ($0.widths ?? [:]).merging([id.uuidString: Double(widening.width)]) { _, new in new } } }
                    widening = nil
                })
            .onTapGesture(count: 2) { model.update(view) { $0.widths?[id.uuidString] = nil } }
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func sortButtons(_ id: UUID) -> some View {
        Button { model.update(view) { $0.sorts = [ViewSort(property: id)] } } label: { Label("Sort Ascending", glyph: .arrowUp) }
        Button { model.update(view) { $0.sorts = [ViewSort(property: id, ascending: false)] } } label: { Label("Sort Descending", glyph: .arrowDown) }
        if config.sorts.contains(where: { $0.property == id }) {
            Button { model.update(view) { $0.sorts.removeAll { $0.property == id } } } label: { Label("Remove Sort", glyph: .close) }
        }
    }

    private func calculateMenu(_ id: UUID, _ type: PropertyType?) -> some View {
        Menu {
            Button("None") { model.update(view) { $0.setCalculation(nil, for: id) } }
            ForEach(RollupFunction.calculations(for: type), id: \.self) { function in
                Button { model.update(view) { $0.setCalculation(function, for: id) } } label: {
                    if config.calculation(for: id) == function { Label(function.title, glyph: .check) } else { Text(function.title) }
                }
            }
        } label: { Label("Calculate", glyph: .sigma) }
    }

    @ViewBuilder
    private func fieldMenu(_ column: DatabaseColumn) -> some View {
        let property = column.property
        Button { onField(property) } label: { Label("Edit Property…", glyph: .pencil) }
        Section {
            sortButtons(column.id)
            Button {
                model.update(view) { $0.filters.append(ViewFilter(property: column.id, op: FilterOperator.available(for: column.type).first ?? .isNotEmpty)) }
                onFilter()
            } label: { Label("Filter…", glyph: .filter) }
            if DatabaseGrouping.canGroup(by: column.type) {
                let isOn = config.groupBy == column.id
                Button { model.update(view) { $0.groupBy = isOn ? nil : column.id } } label: { Label(isOn ? "Ungroup" : "Group by This", glyph: .layoutList) }
            }
            calculateMenu(column.id, column.type)
        }
        Section {
            let shown = model.database.orderedProperties.filter { !config.hidden.contains($0.uuid) }
            if let index = shown.firstIndex(where: { $0.uuid == column.id }) {
                if index > 0 { Button { move(property, before: shown[index - 1]) } label: { Label("Move Left", glyph: .chevronLeft) } }
                if index + 1 < shown.count { Button { move(property, before: index + 2 < shown.count ? shown[index + 2] : nil) } label: { Label("Move Right", glyph: .chevronRight) } }
            }
            Button { model.update(view) { $0.hidden.append(column.id) } } label: { Label("Hide in View", glyph: .minus) }
        }
    }

    var onFilter: () -> Void = {}

    private func move(_ property: PropertyDefinition, before next: PropertyDefinition?) {
        withAnimation(Theme.Motion.quick) { model.repository.moveProperty(property, before: next) }
    }

    // MARK: Rows

    private func lines(_ rows: [Page], _ columns: [DatabaseColumn], titleWidth: CGFloat, height: CGFloat, tint: DatabaseColumn?, status: DatabaseColumn?) -> some View {
        ForEach(rows) { row in
            GridLine(
                model: model, row: row, columns: columns, titleWidth: titleWidth, height: height, tint: tint, status: status,
                widening: widening, canEdit: canEdit, onOpen: onOpen, onChoose: onChoose
            )
        }
    }

    @ViewBuilder
    private func addLine(_ values: [UUID: CellValue], width: CGFloat) -> some View {
        if canEdit, !model.isPicking, !model.isFinding {
            Button { model.capture(with: values) } label: {
                HStack(spacing: 6) {
                    GlyphIcon(.plus, size: 16, weight: GlyphStroke.control)
                    Text("New")
                    Spacer(minLength: 0)
                }
                .font(.system(size: Theme.Size.label))
                .foregroundStyle(Theme.graphite)
                .padding(.horizontal, Theme.Space.m)
                .frame(width: width, height: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .staysLeft()
        }
    }

    // MARK: Totals

    private func totals(_ columns: [DatabaseColumn], titleWidth: CGFloat, rows: [Page], slides: Bool) -> some View {
        let cells = HStack(spacing: 0) {
            ForEach(columns) { column in
                CalculationCell(database: model.database, view: view, column: column.id, type: column.type, rows: rows, width: width(column.id, column.width))
            }
        }
        return HStack(spacing: 0) {
            CalculationCell(database: model.database, view: view, column: Self.titleID, type: nil, rows: rows, width: titleWidth)
                .background(slides ? .clear : Theme.page)
                .staysLeft(slides ? false : true)
                .zIndex(1)
            if slides { Sliding(place: place) { cells } } else { cells }
        }
        .frame(height: 34)
        .disabled(!canEdit)
    }
}

/// Where the table is, for what moves along with it from outside.
@Observable
final class GridPlace {
    var shown: CGRect = .zero
}

/// Cells outside the scroll view that follow it sideways: the headings and the totals.
private struct Sliding<Content: View>: View {
    let place: GridPlace
    @ViewBuilder let content: Content

    var body: some View {
        Color.clear
            .overlay(alignment: .leading) { content.fixedSize(horizontal: true, vertical: false).offset(x: -place.shown.minX) }
            .clipped()
            .contentShape(.rect)
    }
}

private extension View {
    /// Keeps a cell at the left edge while its row slides under it.
    @ViewBuilder
    func staysLeft(_ does: Bool = true) -> some View {
        if does {
            visualEffect { content, proxy in
                content.offset(x: max(0, -proxy.frame(in: .scrollView(axis: .horizontal)).minX))
            }
        } else { self }
    }
}

/// One row of the table. It reads its own values, so a change redraws just the row it's in.
private struct GridLine: View {
    let model: DatabaseModel
    let row: Page
    let columns: [DatabaseColumn]
    let titleWidth: CGFloat
    let height: CGFloat
    let tint: DatabaseColumn?
    let status: DatabaseColumn?
    let widening: (id: UUID, width: CGFloat)?
    let canEdit: Bool
    let onOpen: (Page) -> Void
    let onChoose: (ValueRequest) -> Void

    var body: some View {
        let isPicked = model.picked.contains(row.uuid)
        let spot = model.spot?.row == row.uuid ? model.spot : nil
        let color = tint.flatMap { column in column.config.option(model.repository.storedValue(of: column.id, in: row).optionIDs.first)?.color }
        let isDone = status.map { column in column.config.option(model.repository.storedValue(of: column.id, in: row).optionIDs.first)?.group == .done } ?? false
        let ground = isPicked ? Theme.accentWash : Theme.page
        HStack(spacing: 0) {
            title(isPicked: isPicked, isWriting: spot?.property == DatabaseField.title, color: color)
                .frame(width: titleWidth, height: height, alignment: .leading)
                .background(ground)
                .background(Theme.page)
                .overlay(alignment: .trailing) { Theme.line.frame(width: 0.5) }
                .staysLeft()
                .zIndex(1)
            ForEach(columns) { column in
                cell(column, isWriting: spot?.property == column.id, isDone: isDone)
                    .frame(width: widening?.id == column.id ? widening!.width : column.width, height: height, alignment: .leading)
                    .clipped()
                    .overlay(alignment: .trailing) { Theme.line.opacity(0.6).frame(width: 0.5) }
            }
            Spacer(minLength: 0)
        }
        .frame(height: height)
        .background(isPicked ? Theme.accentWash : color?.fill.opacity(0.32) ?? .clear)
        .overlay(alignment: .bottom) { Theme.line.opacity(0.8).frame(height: 0.5) }
    }

    private func title(isPicked: Bool, isWriting: Bool, color: OptionColor?) -> some View {
        HStack(spacing: 7) {
            if model.isPicking {
                ZStack {
                    Circle().strokeBorder(isPicked ? Theme.accent : Theme.graphite.opacity(0.5), lineWidth: 1.5)
                        .background(isPicked ? Theme.accent : .clear, in: .circle)
                    if isPicked { GlyphIcon(.check, size: 12, weight: 2.6).foregroundStyle(Theme.onAccent) }
                }
                .frame(width: 21, height: 21)
                .transition(.scale.combined(with: .opacity))
            } else if row.icon != nil {
                PageIconView(row.icon, size: 16).foregroundStyle(Theme.graphite)
            }
            if isWriting {
                draft
            } else {
                Text(verbatim: row.displayTitle)
                    .font(.system(size: Theme.Size.label, weight: .medium))
                    .foregroundStyle(row.title.isEmpty ? Theme.graphite : Theme.ink)
                    .lineLimit(height > 50 ? 3 : 1)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, color == nil ? 12 : 14)
        .padding(.trailing, 6)
        .frame(maxHeight: .infinity)
        .background(color?.fill.opacity(0.32) ?? .clear)
        .overlay(alignment: .leading) { if let color { color.chart.frame(width: 3.5) } }
        .overlay { if isWriting { ring } }
        .contentShape(.rect)
        .onTapGesture { if model.isPicking { model.togglePicked(row) } else { model.stopWriting(); onOpen(row) } }
        .contextMenu { if !model.isPicking { menu } }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isPicked ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder
    private var menu: some View {
        Button { onOpen(row) } label: { Label("Open", glyph: .fileText) }
        if canEdit {
            Button { model.write(row, DatabaseField.title) } label: { Label("Rename", glyph: .type) }
            Button { model.pick(row) } label: { Label("Select", glyph: .checkCircle) }
            Button { model.duplicate([row]) } label: { Label("Duplicate", glyph: .copy) }
            Button(role: .destructive) { model.delete([row]) } label: { Label("Delete", glyph: .trash) }
        }
    }

    private var ring: some View { Rectangle().strokeBorder(Theme.accent, lineWidth: 2) }

    /// The words as they're written, with a caret: the field itself is over the keyboard.
    private var draft: some View {
        HStack(spacing: 1) {
            Text(verbatim: model.draft).font(.system(size: Theme.Size.label)).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.head)
            Capsule().fill(Theme.accent).frame(width: 2, height: 18)
        }
    }

    @ViewBuilder
    private func cell(_ column: DatabaseColumn, isWriting: Bool, isDone: Bool) -> some View {
        let value = model.repository.value(of: column.property, in: row)
        let opensItself = [PropertyType.person, .relation, .formula, .rollup].contains(column.type)
        let face = Group {
            if isWriting { draft } else {
                CellFace(column: column, row: row, value: value, lines: height > 50 ? 3 : 1, isLate: status != nil && !isDone && Self.isPast(value))
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .overlay { if isWriting { ring } }
        if opensItself {
            face.disabled(!canEdit || model.isPicking)
        } else {
            face
                .contentShape(.rect)
                .onTapGesture { tap(column, value) }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Text(verbatim: column.property.name))
                .accessibilityValue(Text(verbatim: value.display(for: column.type, options: column.config.options)))
                .accessibilityAddTraits(.isButton)
        }
    }

    private static func isPast(_ value: CellValue) -> Bool {
        (value.dateEnd ?? value.date).map { $0 < Calendar.current.startOfDay(for: .now) } ?? false
    }

    private func tap(_ column: DatabaseColumn, _ value: CellValue) {
        if model.isPicking { return model.togglePicked(row) }
        guard canEdit else { return onOpen(row) }
        switch column.type {
        case .text, .number, .url: model.write(row, column.id)
        case .checkbox:
            model.stopWriting()
            model.edit(column.property, in: row) { $0.bool.toggle() }
        case .date, .select, .status, .multiSelect:
            model.stopWriting()
            onChoose(ValueRequest(property: column.property, rows: [row]))
        default: model.stopWriting()
        }
    }
}
