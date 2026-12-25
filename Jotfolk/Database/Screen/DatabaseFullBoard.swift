import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI

/// A board the size of the screen: each column scrolls on its own, and cards are dragged to
/// another column or to another place in it. Holding a card over the next column brings it in.
struct DatabaseFullBoard: View {
    @Bindable var model: DatabaseModel
    let view: ViewDefinition
    let rows: [Page]
    let canEdit: Bool
    let onOpen: (Page) -> Void

    @State private var position = ScrollPosition(idType: String.self)
    @State private var over: String?
    /// The card a dragged one would go in front of.
    @State private var before: UUID?
    @State private var editing: PropertyOption?
    @State private var newColumn = ""
    @State private var isNamingColumn = false

    private static let none = "none"

    var body: some View {
        if let property = view.settings.groupBy.flatMap(model.database.property), DatabaseBoard.canGroup(by: property.type) {
            let hidden = Set(view.settings.hidden)
            let columns = model.database.orderedProperties.filter { $0.uuid != property.uuid && !hidden.contains($0.uuid) }.map { DatabaseColumn($0) }
            let groups = model.repository.groups(of: rows, by: property).filter { $0.option != nil || !$0.rows.isEmpty }
            GeometryReader { room in
                let width = min(room.size.width * 0.8, 310)
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: Theme.Space.m) {
                        ForEach(groups, id: \.option?.id) { group in
                            column(group.option, group.rows, property, columns, width: width, height: room.size.height, foot: room.safeAreaInsets.bottom)
                                .id(group.option?.id ?? Self.none)
                        }
                        if canEdit, property.type != .person {
                            Button { newColumn = ""; isNamingColumn = true } label: {
                                Label("New Column", glyph: .plus)
                                    .font(.system(size: Theme.Size.label, weight: .medium))
                                    .foregroundStyle(Theme.graphite)
                                    .frame(width: 150, height: 46)
                                    .overlay { RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [4, 4])) }
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.pressable)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.vertical, Theme.Space.m)
                }
                .contentMargins(.horizontal, Theme.Space.l, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition($position)
                .scrollIndicators(.hidden)
                // The columns go on behind the glass, to the edge of the screen.
                .ignoresSafeArea(.container, edges: .bottom)
            }
            .jfFeedback(.jfSelect, trigger: over)
            // A column held over long enough comes to the middle, so the next ones can be reached.
            .task(id: over) {
                guard let over else { return }
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled else { return }
                withAnimation(Theme.Motion.standard) { position.scrollTo(id: over, anchor: .center) }
            }
            .sheet(item: $editing) { OptionEditor(model: model, property: property, option: $0) }
            .alert("New Column", isPresented: $isNamingColumn) {
                TextField("Name", text: $newColumn)
                Button("Cancel", role: .cancel) {}
                Button("Add") {
                    let name = newColumn.trimmingCharacters(in: .whitespaces)
                    if !name.isEmpty { withAnimation(Theme.Motion.quick) { _ = model.repository.addOption(name, to: property) } }
                }
            }
        } else {
            ScrollView { DatabaseBoard(database: model.database, view: view, rows: rows, onOpen: onOpen).padding(Theme.Space.l) }
        }
    }

    private func column(_ option: PropertyOption?, _ rows: [Page], _ property: PropertyDefinition, _ columns: [DatabaseColumn], width: CGFloat, height: CGFloat, foot: CGFloat) -> some View {
        let id = option?.id ?? Self.none
        let start = option.map { [property.uuid: CellValue(optionIDs: [$0.id])] } ?? [:]
        let paint = option?.color.chart ?? Theme.graphite
        return VStack(spacing: 0) {
            HStack(spacing: 7) {
                if let option, property.type == .person { PersonChip(option: option, compact: true) } else {
                    Circle().fill(paint).frame(width: 8, height: 8)
                    Text(verbatim: option?.name ?? String(localized: "No \(property.name)"))
                        .font(.system(size: Theme.Size.control, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                }
                Text(verbatim: "\(rows.count)").font(.system(size: Theme.Size.label)).monospacedDigit().foregroundStyle(Theme.graphite).contentTransition(.numericText())
                Spacer(minLength: 0)
                total(rows)
                if canEdit { columnMenu(option, property) }
            }
            .padding(.leading, Theme.Space.m)
            .frame(height: 46)
            ScrollView {
                LazyVStack(spacing: Theme.Space.s) {
                    ForEach(rows) { row in
                        card(row, columns, property)
                            .overlay(alignment: .top) {
                                if before == row.uuid { Capsule().fill(Theme.accent).frame(height: 3).offset(y: -5.5) }
                            }
                            .modifier(Drags(id: row.uuid, isOn: canEdit && !model.isPicking))
                            .dropDestination(for: String.self) { items, _ in drop(items, on: option, before: row, property) } isTargeted: { isOver in
                                if isOver { before = row.uuid; over = id } else {
                                    if before == row.uuid { before = nil }
                                    if over == id { over = nil }
                                }
                            }
                    }
                    if canEdit, !model.isPicking {
                        Button { model.capture(with: start) } label: {
                            Label("New", glyph: .plus)
                                .font(.system(size: Theme.Size.label)).foregroundStyle(Theme.graphite)
                                .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                                .padding(.horizontal, Theme.Space.s)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.pressable)
                    }
                }
                .padding(.horizontal, Theme.Space.s)
                .padding(.top, 4)
                .padding(.bottom, Theme.Space.s)
                .frame(minHeight: max(height - 46 - Theme.Space.xl, 0), alignment: .top)
            }
            .contentMargins(.bottom, foot, for: .scrollContent)
            .scrollIndicators(.hidden)
        }
        .frame(width: width, height: max(height + foot - Theme.Space.xl, 0))
        .background(option?.color.fill.opacity(0.42) ?? Theme.paper, in: .rect(cornerRadius: Theme.Radius.card))
        .overlay { RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(over == id ? Theme.accent : .clear, lineWidth: 2) }
        .clipShape(.rect(cornerRadius: Theme.Radius.card))
        .dropDestination(for: String.self) { items, _ in drop(items, on: option, before: nil, property) } isTargeted: { isOver in
            if isOver { over = id } else if over == id { over = nil }
        }
    }

    /// What the column's numbers come to.
    @ViewBuilder
    private func total(_ rows: [Page]) -> some View {
        if let number = view.settings.boardTotal.flatMap(model.database.property), number.type == .number {
            let sum = rows.reduce(0) { $0 + (model.repository.storedValue(of: number.uuid, in: $1).number ?? 0) }
            Text(verbatim: number.settings.text(sum))
                .font(.system(size: Theme.Size.label, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.ink2).lineLimit(1)
                .contentTransition(.numericText())
                .padding(.trailing, canEdit ? 0 : Theme.Space.m)
        }
    }

    private func columnMenu(_ option: PropertyOption?, _ property: PropertyDefinition) -> some View {
        Menu {
            if let option, property.type != .person { Button { editing = option } label: { Label("Edit Column…", glyph: .pencil) } }
            Menu {
                Button("None") { model.update(view) { $0.boardTotal = nil } }
                ForEach(model.database.orderedProperties.filter { $0.type == .number }) { number in
                    Button { model.update(view) { $0.boardTotal = number.uuid } } label: {
                        if view.settings.boardTotal == number.uuid { Label(verbatim: number.name, glyph: .check) } else { Text(verbatim: number.name) }
                    }
                }
            } label: { Label("Add Up", glyph: .sigma) }
        } label: {
            GlyphIcon(.moreHorizontal, size: 18, weight: GlyphStroke.control).foregroundStyle(Theme.graphite).frame(width: 42, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Column Options"))
    }

    private func drop(_ items: [String], on option: PropertyOption?, before next: Page?, _ property: PropertyDefinition) -> Bool {
        before = nil
        over = nil
        guard canEdit, let id = items.first.flatMap(UUID.init(uuidString:)), id != next?.uuid,
              let row = model.database.liveRows.first(where: { $0.uuid == id }) else { return false }
        var value = model.repository.value(of: property, in: row)
        let had = value.optionIDs
        value.optionIDs = option.map { [$0.id] } ?? []
        model.change([row]) {
            if had.first != value.optionIDs.first { model.repository.setValue(value, for: property, in: row) }
            if let next { model.repository.moveRow(row, before: next) }
            return []
        }
        Sounds.play(.drop)
        withAnimation(Theme.Motion.standard) { position.scrollTo(id: option?.id ?? Self.none, anchor: .center) }
        return true
    }

    private func card(_ row: Page, _ columns: [DatabaseColumn], _ grouping: PropertyDefinition) -> some View {
        let isPicked = model.picked.contains(row.uuid)
        let shown = columns.compactMap { column -> (DatabaseColumn, CellValue)? in
            let value = model.repository.value(of: column.property, in: row)
            return value.isEmpty(for: column.type) ? nil : (column, value)
        }.prefix(5)
        return Button { if model.isPicking { model.togglePicked(row) } else { onOpen(row) } } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    if row.icon != nil { PageIconView(row.icon, size: 16).foregroundStyle(Theme.graphite) }
                    Text(verbatim: row.displayTitle)
                        .font(.system(size: Theme.Size.control, weight: .medium))
                        .foregroundStyle(row.title.isEmpty ? Theme.graphite : Theme.ink)
                        .multilineTextAlignment(.leading)
                }
                if !shown.isEmpty {
                    WrapLayout(spacing: 6) {
                        ForEach(shown, id: \.0.id) { column, value in CardValue(property: column.property, value: value).fixedSize(horizontal: column.type != .text, vertical: true) }
                    }
                }
            }
            .padding(Theme.Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isPicked ? Theme.accentWash : Theme.card, in: .rect(cornerRadius: Theme.Radius.card))
            .overlay { RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(isPicked ? Theme.accent : Theme.line, lineWidth: isPicked ? 1.5 : 0.75) }
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .contextMenu {
            if canEdit, !model.isPicking {
                Button { onOpen(row) } label: { Label("Open", glyph: .fileText) }
                Button { model.pick(row) } label: { Label("Select", glyph: .checkCircle) }
                Menu {
                    ForEach(grouping.settings.options) { option in
                        Button { _ = drop([row.uuid.uuidString], on: option, before: nil, grouping) } label: { Text(verbatim: option.name) }
                    }
                } label: { Label("Move To", glyph: .arrowRight) }
                Button { model.duplicate([row]) } label: { Label("Duplicate", glyph: .copy) }
                Button(role: .destructive) { model.delete([row]) } label: { Label("Delete", glyph: .trash) }
            }
        }
    }
}

/// Makes something draggable by its row's id, when it may be moved.
struct Drags: ViewModifier {
    let id: UUID
    let isOn: Bool
    func body(content: Content) -> some View { if isOn { content.draggable(id.uuidString) } else { content } }
}

/// Things one after another that go on in the next line when they don't fit.
struct WrapLayout: Layout {
    var spacing: CGFloat = 6

    private func places(_ subviews: Subviews, width: CGFloat) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        var open: [(index: Int, height: CGFloat)] = []
        // What's in a line sits on its middle.
        func close() {
            for (index, height) in open { points[index].y += (line - height) / 2 }
            open = []
        }
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width { close(); x = 0; y += line + spacing; line = 0 }
            open.append((points.count, size.height))
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        close()
        return (points, CGSize(width: min(widest, width), height: y + line))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        places(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, places(subviews, width: bounds.width).points) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
}
