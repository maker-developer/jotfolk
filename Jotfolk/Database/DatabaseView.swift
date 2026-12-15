import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// A database: its views as tabs, Filter, Sort and New, and the chosen view as a table or a
/// board. `compact` is the copy inside another page, which caps how many rows it shows.
struct DatabaseView: View {
    let page: Page
    var compact = false
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel
    @State private var selectedViewID: UUID?
    @State private var isShowingSettings = false
    @State private var renamingView: ViewDefinition?
    @State private var viewName = ""

    private var repository: PageRepository { PageRepository(context: modelContext) }
    private static let compactLimit = 8

    var body: some View {
        if let database = page.database {
            let views = database.orderedViews
            let view = views.first { $0.uuid == selectedViewID } ?? views.first
            let rows = repository.rows(of: database, in: view)
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                header(database: database, views: views, current: view)
                if let view, view.type == .form {
                    DatabaseFormView(database: database, view: view, onOpen: open)
                } else if let view, view.type == .board {
                    DatabaseBoard(database: database, view: view, rows: rows, onOpen: open)
                } else if let view, view.type == .calendar {
                    DatabaseCalendar(database: database, view: view, rows: rows, onOpen: open)
                } else if let view, view.type == .chart {
                    DatabaseChart(database: database, view: view, rows: rows, onOpen: open)
                } else if let view, view.type == .timeline {
                    DatabaseTimeline(database: database, view: view, rows: rows, onOpen: open)
                } else if let view, view.type == .gallery {
                    DatabaseGallery(database: database, view: view, rows: compact ? Array(rows.prefix(Self.compactLimit)) : rows, onOpen: open)
                } else if let view, view.type == .list {
                    DatabaseList(database: database, view: view, rows: compact ? Array(rows.prefix(Self.compactLimit)) : rows, onOpen: open)
                } else {
                    DatabaseTable(
                        database: database,
                        view: view,
                        rows: compact ? Array(rows.prefix(Self.compactLimit)) : rows,
                        onOpen: open
                    )
                    if compact, rows.count > Self.compactLimit {
                        Button { appModel.open(page) } label: {
                            Text("Show all \(rows.count)")
                                .font(.jfSecondary)
                                .foregroundStyle(Theme.graphite)
                        }
                        .buttonStyle(.pressable)
                    }
                }
            }
            #if DEBUG
            // Screenshots: `-dbView board` picks the first view of that type on full pages,
            // and `-dbSettings` opens its Filter and Sort sheet.
            .onAppear {
                guard !compact else { return }
                let arguments = ProcessInfo.processInfo.arguments
                if let index = arguments.firstIndex(of: "-dbView"), index + 1 < arguments.count,
                   let type = DatabaseViewType(rawValue: arguments[index + 1]),
                   let match = views.first(where: { $0.type == type }) {
                    selectedViewID = match.uuid
                }
                if arguments.contains("-dbSettings") { isShowingSettings = true }
            }
            #endif
            // Answers sent through a form's link become rows when its database is opened.
            .task(id: page.uuid) {
                guard database.orderedViews.contains(where: { $0.type == .form }) else { return }
                await AccountSpaces.shared.current?.sync.forms.importAnswers()
            }
            .sheet(isPresented: $isShowingSettings) {
                if let view {
                    ViewSettingsSheet(database: database, view: view)
                }
            }
            .alert("Rename View", isPresented: Binding(get: { renamingView != nil }, set: { if !$0 { renamingView = nil } })) {
                TextField("Name", text: $viewName)
                Button("Cancel", role: .cancel) {}
                Button("Rename") {
                    if let renamingView, !viewName.trimmingCharacters(in: .whitespaces).isEmpty {
                        repository.renameView(renamingView, to: viewName)
                    }
                }
            }
        }
    }

    private func open(_ row: Page) {
        appModel.open(row)
    }

    // MARK: Header

    private func header(database: Database, views: [ViewDefinition], current: ViewDefinition?) -> some View {
        HStack(spacing: Theme.Space.s) {
            ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(views) { view in
                        viewTab(view, isSelected: view.uuid == current?.uuid, canDelete: views.count > 1)
                            .id(view.uuid)
                    }
                    Menu {
                        ForEach(DatabaseViewType.allCases, id: \.self) { type in
                            Button { addView(type, to: database) } label: { Label(type.title, glyph: type.glyph) }
                        }
                    } label: {
                        GlyphIcon(.plus, size: Theme.Icon.s)
                            .foregroundStyle(Theme.graphite)
                            .frame(width: Theme.Control.compact, height: Theme.Control.compact)
                            .contentShape(.rect)
                    }
                    .accessibilityLabel(Text("Add View"))
                }
            }
            // Views that don't fit fade out under the buttons instead of being cut mid-word.
            .contentMargins(.trailing, Theme.Space.l, for: .scrollContent)
            .mask {
                HStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: Theme.Space.l)
                }
            }
            // The chosen view is always in sight, even when it's the last of many.
            .onAppear { if let id = current?.uuid { proxy.scrollTo(id) } }
            .onChange(of: current?.uuid) { _, id in
                guard let id else { return }
                withAnimation(Theme.Motion.quick) { proxy.scrollTo(id) }
            }
            }
            if let current {
                let config = current.settings
                let active = config.filterCount + config.sorts.count
                Button {
                    isShowingSettings = true
                } label: {
                    HStack(spacing: Theme.Space.xs) {
                        GlyphIcon(current.type == .form ? .settings : .filter, size: Theme.Icon.s)
                        if active > 0, current.type != .form {
                            Text("\(active)").font(.jfLabel).monospacedDigit()
                        }
                    }
                    .foregroundStyle(active > 0 ? Theme.accent : Theme.graphite)
                    .frame(minWidth: Theme.Control.compact, minHeight: Theme.Control.compact)
                    .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(Text(current.type == .form ? "Form Settings" : "Filter and Sort"))
            }
            // A form adds rows by being answered.
            if current?.type != .form {
                NewRowButton(
                    database: database,
                    view: current,
                    create: { template in newRow(in: database, view: current, template: .some(template)) },
                    createDefault: { newRow(in: database, view: current) }
                )
            }
        }
        .padding(.bottom, Theme.Space.xxs)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.line).frame(height: 1)
        }
    }

    private func viewTab(_ view: ViewDefinition, isSelected: Bool, canDelete: Bool) -> some View {
        Button {
            withAnimation(Theme.Motion.quick) { selectedViewID = view.uuid }
        } label: {
            HStack(spacing: Theme.Space.rowCompact) {
                GlyphIcon(view.type.glyph, size: Theme.Icon.s)
                Text(view.name.isEmpty ? String(localized: "Untitled") : view.name)
                    .font(.jfSecondary.weight(isSelected ? .semibold : .regular))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? Theme.ink : Theme.graphite)
            .jfChipPadding()
            .overlay(alignment: .bottom) {
                if isSelected {
                    Rectangle().fill(Theme.ink).frame(height: 2).offset(y: 4)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .contextMenu {
            Button { viewName = view.name; renamingView = view } label: { Label("Rename", glyph: .pencil) }
            if canDelete {
                Button(role: .destructive) {
                    if selectedViewID == view.uuid { selectedViewID = nil }
                    Sounds.delete()
                    repository.deleteView(view)
                } label: { Label("Delete View", glyph: .trash) }
            }
        }
    }

    private func addView(_ type: DatabaseViewType, to database: Database) {
        let name = type.defaultName
        let view = repository.addView(name, type: type, to: database)
        withAnimation(Theme.Motion.quick) { selectedViewID = view.uuid }
    }

    /// A new row that meets the view's filters where it can, so it doesn't vanish on creation.
    /// Makes a row that the view shows and opens it. `template`: `nil` = the view's default,
    /// `.some(nil)` = an empty row.
    private func newRow(in database: Database, view: ViewDefinition?, template: Page?? = nil) {
        var values: [UUID: CellValue] = [:]
        // With "any", one filter is enough, so none of them says what a new row must be.
        let filters = view?.settings.filterMatch == .any ? [] : view?.settings.filters ?? []
        for filter in filters {
            guard let property = database.property(filter.property) else { continue }
            switch (property.type, filter.op) {
            case (.select, .equals), (.status, .equals), (.multiSelect, .contains):
                if let id = filter.optionID { values[property.uuid] = CellValue(optionIDs: [id]) }
            case (.person, .contains):
                // "Me": the new row is the person's own, and they become one of its people.
                if filter.optionID == People.me, let me = PeopleDirectory.shared.me {
                    repository.addPeople([(me.id, me.name)], to: property)
                    values[property.uuid] = CellValue(optionIDs: [me.id])
                } else if let id = filter.optionID {
                    values[property.uuid] = CellValue(optionIDs: [id])
                }
            case (.checkbox, .checked):
                values[property.uuid] = CellValue(bool: true)
            default:
                break
            }
        }
        let row = withAnimation(Theme.Motion.quick) {
            switch template {
            case .none: repository.newRow(in: database, view: view, values: values)
            case .some(.some(let template)): repository.addRow(from: template, to: database, values: values)
            case .some(.none): repository.addRow(to: database, values: values)
            }
        }
        appModel.open(row)
    }
}

// MARK: - Table

/// Rows as a spreadsheet: the title, then one column per visible property. Scrolls sideways
/// when it doesn't fit.
struct DatabaseTable: View {
    let database: Database
    let view: ViewDefinition?
    let rows: [Page]
    let onOpen: (Page) -> Void
    @Environment(\.modelContext) private var modelContext
    @State private var renaming: PropertyDefinition?
    @State private var propertyName = ""
    @State private var confirmingDelete: PropertyDefinition?
    @State private var editing: PropertyDefinition?
    @State private var folded: Set<String> = []

    private var repository: PageRepository { PageRepository(context: modelContext) }
    private static let titleWidth: CGFloat = 220

    var body: some View {
        let hidden = Set(view?.settings.hidden ?? [])
        let properties = database.orderedProperties.filter { !hidden.contains($0.uuid) }
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                headerRow(properties)
                if let view, let grouping = view.grouping(in: database) {
                    let dates = view.settings.dateGrouping ?? .week
                    ForEach(repository.grouped(rows, by: grouping, dates: dates), id: \.key) { group in
                        GroupHeader(
                            key: group.key, property: grouping, dates: dates, count: group.rows.count,
                            isFolded: folded.contains(group.key.id)
                        ) {
                            withAnimation(Theme.Motion.quick) { folded.formSymmetricDifference([group.key.id]) }
                        }
                        .padding(.top, Theme.Space.s)
                        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line.opacity(0.7)).frame(height: 1) }
                        if !folded.contains(group.key.id) {
                            ForEach(group.rows) { row in
                                dataRow(row, properties: properties)
                            }
                            newButton(values: group.key.value(for: grouping).map { [grouping.uuid: $0] } ?? [:])
                            if view.settings.calculations != nil { footerRow(properties, rows: group.rows) }
                        }
                    }
                    // The whole table's totals.
                    footerRow(properties, rows: rows)
                        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
                        .padding(.top, Theme.Space.s)
                } else {
                    ForEach(rows) { row in
                        dataRow(row, properties: properties)
                    }
                    newButton(values: [:])
                    footerRow(properties, rows: rows)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .alert("Rename Property", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $propertyName)
            Button("Cancel", role: .cancel) {}
            Button("Rename") {
                if let renaming, !propertyName.trimmingCharacters(in: .whitespaces).isEmpty {
                    repository.renameProperty(renaming, to: propertyName)
                }
            }
        }
        .confirmationDialog(
            "Delete this property?",
            isPresented: Binding(get: { confirmingDelete != nil }, set: { if !$0 { confirmingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete Property", role: .destructive) {
                if let confirmingDelete { Sounds.delete(); withAnimation(Theme.Motion.quick) { repository.deleteProperty(confirmingDelete) } }
            }
        } message: {
            Text("Its values in every row are deleted too.")
        }
        .sheet(item: $editing) { property in
            PropertySettingsSheet(property: property)
        }
    }

    private func headerRow(_ properties: [PropertyDefinition]) -> some View {
        HStack(spacing: 0) {
            headerCell(title: String(localized: "Name"), glyph: .type, width: Self.titleWidth)
            ForEach(properties) { property in
                Menu {
                    propertyMenu(property)
                } label: {
                    headerCell(title: property.name, glyph: property.type.glyph, width: property.type.columnWidth)
                }
                .buttonStyle(.pressable)
            }
            AddPropertyMenu(database: database) {
                GlyphIcon(.plus, size: Theme.Icon.s)
                    .foregroundStyle(Theme.graphite)
                    .frame(width: Theme.Control.touch, height: Theme.Control.compact)
                    .contentShape(.rect)
            }
            .accessibilityLabel(Text("Add Property"))
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    private func newButton(values: [UUID: CellValue]) -> some View {
        Button {
            withAnimation(Theme.Motion.quick) { _ = repository.newRow(in: database, view: view, values: values) }
        } label: {
            Label("New", glyph: .plus)
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
                .padding(.vertical, Theme.Space.row)
                .padding(.horizontal, Theme.Space.xs)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
    }

    /// Calculations under each column, worked out over `rows`.
    private func footerRow(_ properties: [PropertyDefinition], rows: [Page]) -> some View {
        HStack(spacing: 0) {
            CalculationCell(database: database, view: view, column: DatabaseField.title, type: nil, rows: rows, width: Self.titleWidth)
            ForEach(properties) { property in
                CalculationCell(database: database, view: view, column: property.uuid, type: property.type, rows: rows, width: property.type.columnWidth)
            }
            Color.clear.frame(width: 44)
        }
    }

    private func headerCell(title: String, glyph: Glyph, width: CGFloat) -> some View {
        HStack(spacing: 6) {
            GlyphIcon(glyph, size: Theme.Icon.s)
            Text(title).lineLimit(1)
            Spacer(minLength: 0)
        }
        .font(.jfLabel)
        .foregroundStyle(Theme.graphite)
        .padding(.horizontal, Theme.Space.s)
        .frame(width: width, height: 34, alignment: .leading)
        .contentShape(.rect)
    }

    @ViewBuilder
    private func propertyMenu(_ property: PropertyDefinition) -> some View {
        Button { propertyName = property.name; renaming = property } label: { Label("Rename", glyph: .pencil) }
        if property.type.hasSettings {
            Button { editing = property } label: {
                Label(property.type == .formula ? "Edit Formula…" : "Edit Property…", glyph: property.type.glyph)
            }
        }
        if let view {
            Button {
                sort(by: property, ascending: true, in: view)
            } label: { Label("Sort Ascending", glyph: .arrowUp) }
            Button {
                sort(by: property, ascending: false, in: view)
            } label: { Label("Sort Descending", glyph: .arrowDown) }
            Button {
                var config = view.settings
                config.hidden.append(property.uuid)
                withAnimation(Theme.Motion.quick) { repository.setSettings(config, of: view) }
            } label: { Label("Hide in View", glyph: .minus) }
        }
        Button(role: .destructive) { confirmingDelete = property } label: { Label("Delete Property", glyph: .trash) }
    }

    private func sort(by property: PropertyDefinition, ascending: Bool, in view: ViewDefinition) {
        var config = view.settings
        config.sorts = [ViewSort(property: property.uuid, ascending: ascending)]
        withAnimation(Theme.Motion.quick) { repository.setSettings(config, of: view) }
    }

    private func dataRow(_ row: Page, properties: [PropertyDefinition]) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: Theme.Space.xs) {
                Button { onOpen(row) } label: {
                    GlyphIcon(.fileText, size: Theme.Icon.s)
                        .foregroundStyle(Theme.graphite)
                        .frame(width: 26, height: 30)
                        .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(Text("Open"))
                TextField("Untitled", text: Binding(
                    get: { row.title },
                    set: { repository.rename(row, to: $0.replacingOccurrences(of: "\n", with: "")) }
                ))
                .font(.jfSecondary.weight(.medium))
                .foregroundStyle(Theme.ink)
                .textFieldStyle(.plain)
            }
            .padding(.horizontal, Theme.Space.xs)
            .frame(width: Self.titleWidth, alignment: .leading)
            ForEach(properties) { property in
                PropertyValueEditor(property: property, row: row, compact: true)
                    .padding(.horizontal, Theme.Space.s)
                    .frame(width: property.type.columnWidth, alignment: .leading)
                    .clipped()
            }
            Color.clear.frame(width: 44)
        }
        .frame(minHeight: 40)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line.opacity(0.7)).frame(height: 1) }
        .contentShape(.rect)
        .contextMenu {
            Button { onOpen(row) } label: { Label("Open", glyph: .fileText) }
            Button(role: .destructive) {
                Sounds.delete()
                withAnimation(Theme.Motion.quick) { repository.deleteRow(row) }
            } label: { Label("Delete", glyph: .trash) }
        }
    }
}

// MARK: - Board

/// Rows as cards in columns, one per option of the view's select or status property. Drag a
/// card to another column to change it.
struct DatabaseBoard: View {
    let database: Database
    let view: ViewDefinition
    let rows: [Page]
    let onOpen: (Page) -> Void
    @Environment(\.modelContext) private var modelContext
    @State private var targetedColumn: String?

    private var repository: PageRepository { PageRepository(context: modelContext) }
    private static let noneID = "none"

    var body: some View {
        if let property = view.settings.groupBy.flatMap(database.property), DatabaseBoard.canGroup(by: property.type) {
            let groups = repository.groups(of: rows, by: property)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: Theme.Space.m) {
                    ForEach(groups, id: \.option?.id) { group in
                        // An empty "No status" column only adds noise.
                        if group.option != nil || !group.rows.isEmpty {
                            column(group.option, rows: group.rows, property: property)
                        }
                    }
                }
                .padding(.vertical, Theme.Space.xs)
            }
        } else {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text("A board groups rows by a status, select or person property.")
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                let candidates = database.orderedProperties.filter { DatabaseBoard.canGroup(by: $0.type) }
                if candidates.isEmpty {
                    Button {
                        let status = repository.addProperty(String(localized: "Status"), type: .status, to: database, names: .localized)
                        group(by: status)
                    } label: { Label("Add a Status Property", glyph: .plus) }
                } else {
                    ForEach(candidates) { candidate in
                        Button { group(by: candidate) } label: { Text("Group by \(candidate.name)") }
                    }
                }
            }
            .padding(Theme.Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card))
        }
    }

    /// The properties whose options can be a board's columns.
    static func canGroup(by type: PropertyType) -> Bool {
        type == .status || type == .select || type == .person
    }

    private func group(by property: PropertyDefinition) {
        var config = view.settings
        config.groupBy = property.uuid
        repository.setSettings(config, of: view)
    }

    private func column(_ option: PropertyOption?, rows: [Page], property: PropertyDefinition) -> some View {
        let id = option?.id ?? Self.noneID
        return VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(spacing: Theme.Space.xs) {
                if let option {
                    OptionChip(option: option, isStatus: property.type == .status, isPerson: property.type == .person)
                } else {
                    Text("No \(property.name)")
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                }
                Text("\(rows.count)")
                    .font(.jfLabel)
                    .monospacedDigit()
                    .foregroundStyle(Theme.graphite)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.Space.xxs)
            ForEach(rows) { row in
                card(row, grouping: property)
                    .draggable(row.uuid.uuidString) {
                        card(row, grouping: property).frame(width: 240)
                    }
            }
            Button {
                let values = option.map { [property.uuid: CellValue(optionIDs: [$0.id])] } ?? [:]
                let row = withAnimation(Theme.Motion.quick) { repository.newRow(in: database, view: view, values: values) }
                onOpen(row)
            } label: {
                Label("New", glyph: .plus)
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .padding(.vertical, Theme.Space.rowCompact)
                    .padding(.horizontal, Theme.Space.xxs)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.pressable)
        }
        .padding(Theme.Space.s)
        .frame(width: 260, alignment: .topLeading)
        .background(
            (option?.color.fill.opacity(0.35) ?? Theme.paper),
            in: .rect(cornerRadius: Theme.Radius.card)
        )
        .overlay {
            if targetedColumn == id {
                RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.accent, lineWidth: 2)
            }
        }
        .dropDestination(for: String.self) { items, _ in
            guard let text = items.first, let uuid = UUID(uuidString: text),
                  let row = database.liveRows.first(where: { $0.uuid == uuid }) else { return false }
            var value = repository.value(of: property.uuid, in: row)
            let before = value.optionIDs
            value.optionIDs = option.map { [$0.id] } ?? []
            withAnimation(Theme.Motion.quick) { repository.setValue(value, for: property, in: row) }
            if property.type == .person {
                Assignments.tell(value.optionIDs.filter { !before.contains($0) }, row: row, in: property)
            }
            return true
        } isTargeted: { isTargeted in
            if isTargeted { targetedColumn = id } else if targetedColumn == id { targetedColumn = nil }
        }
        .sensoryFeedback(.jfSelect, trigger: targetedColumn)
    }

    private func card(_ row: Page, grouping: PropertyDefinition) -> some View {
        let hidden = Set(view.settings.hidden)
        let shown = database.orderedProperties.filter {
            $0.uuid != grouping.uuid && !hidden.contains($0.uuid)
                && !repository.value(of: $0.uuid, in: row).isEmpty(for: $0.type)
        }
        return Button { onOpen(row) } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(row.displayTitle)
                    .font(.jfSecondary.weight(.medium))
                    .foregroundStyle(row.title.isEmpty ? Theme.graphite : Theme.ink)
                    .multilineTextAlignment(.leading)
                ForEach(shown.prefix(4)) { property in
                    CardValue(property: property, value: repository.value(of: property.uuid, in: row))
                }
            }
            .padding(Theme.Space.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .jfCard(radius: Theme.Radius.control)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .contextMenu {
            Button { onOpen(row) } label: { Label("Open", glyph: .fileText) }
            Button(role: .destructive) {
                Sounds.delete()
                withAnimation(Theme.Motion.quick) { repository.deleteRow(row) }
            } label: { Label("Delete", glyph: .trash) }
        }
    }
}

/// A property's value on a board card, read-only.
struct CardValue: View {
    let property: PropertyDefinition
    let value: CellValue

    var body: some View {
        switch property.type {
        case .select, .status, .multiSelect:
            let options = value.optionIDs.compactMap { property.settings.option($0) }
            HStack(spacing: 4) {
                ForEach(options) { OptionChip(option: $0, isStatus: property.type == .status) }
            }
        case .person:
            let people = value.optionIDs.compactMap { property.settings.option($0) }
            if !people.isEmpty { PeopleStack(people: people) }
        case .formula, .rollup:
            if case .bool(let yes)? = value.result {
                if yes {
                    Label(verbatim: property.name, glyph: .checkSquare)
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                }
            } else {
                ComputedCell(property: property, value: value, compact: true)
            }
        case .relation:
            HStack(spacing: 4) {
                if case .list(let items)? = value.result {
                    ForEach(Array(items.prefix(3).enumerated()), id: \.offset) { _, item in
                        RelatedChip(title: item.display())
                    }
                }
            }
        case .checkbox:
            Label(verbatim: property.name, glyph: .checkSquare)
                .font(.jfLabel)
                .foregroundStyle(Theme.graphite)
        case .date:
            if let date = value.date {
                Label {
                    Text(date, format: .dateTime.day().month(.abbreviated))
                } icon: {
                    Glyph.calendar.image
                }
                .font(.jfLabel)
                .foregroundStyle(Theme.graphite)
            }
        default:
            Text(value.display(for: property.type))
                .font(.jfLabel)
                .foregroundStyle(Theme.ink2)
                .lineLimit(2)
        }
    }
}
