import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// A view's filters, sorts, grouping and visible properties.
struct ViewSettingsSheet: View {
    let database: Database
    let view: ViewDefinition
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    private var repository: PageRepository { PageRepository(context: modelContext) }
    private var config: ViewConfig { view.settings }

    private func update(_ change: (inout ViewConfig) -> Void) {
        var next = config
        change(&next)
        repository.setSettings(next, of: view)
    }

    /// The title, then every property, as things a filter or sort can use.
    private var fields: [(id: UUID, name: String, type: PropertyType?)] {
        [(DatabaseField.title, String(localized: "Name"), nil)]
            + database.orderedProperties.map { ($0.uuid, $0.name, $0.type) }
    }

    private func field(_ id: UUID) -> (id: UUID, name: String, type: PropertyType?)? {
        fields.first { $0.id == id }
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    filtersSection
                    sortsSection
                    if [.board, .table, .list].contains(view.type) { groupSection }
                    if view.type == .calendar || view.type == .timeline { dateSection }
                    propertiesSection
                }
                .listRowBackground(Theme.paper)
            }
            .jfGroupedBackground()
            .navigationTitle(Text(view.name.isEmpty ? String(localized: "View") : view.name))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: Filters

    private var filtersSection: some View {
        Section {
            ForEach(config.filters) { filter in
                FilterRow(
                    filter: filter,
                    field: field(filter.property),
                    property: database.property(filter.property),
                    fields: fields,
                    onChange: { changed in
                        update { config in
                            if let index = config.filters.firstIndex(where: { $0.id == changed.id }) {
                                config.filters[index] = changed
                            }
                        }
                    }
                )
            }
            .onDelete { offsets in update { $0.filters.remove(atOffsets: offsets) } }
            Menu {
                ForEach(fields, id: \.id) { field in
                    Button(field.name) {
                        let op = FilterOperator.available(for: field.type).first ?? .isNotEmpty
                        update { $0.filters.append(ViewFilter(property: field.id, op: op)) }
                    }
                }
            } label: {
                Label("Add a Filter", glyph: .plus)
            }
        } header: {
            Text("Filters")
        } footer: {
            if config.filters.count > 1 { Text("Rows show when they meet every filter.") }
        }
    }

    // MARK: Sorts

    private var sortsSection: some View {
        Section("Sort") {
            ForEach(config.sorts) { sort in
                HStack {
                    Text(field(sort.property)?.name ?? "")
                    Spacer()
                    Picker("Order", selection: Binding(
                        get: { sort.ascending },
                        set: { ascending in
                            update { config in
                                if let index = config.sorts.firstIndex(where: { $0.id == sort.id }) {
                                    config.sorts[index].ascending = ascending
                                }
                            }
                        }
                    )) {
                        Text("Ascending").tag(true)
                        Text("Descending").tag(false)
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
            .onDelete { offsets in update { $0.sorts.remove(atOffsets: offsets) } }
            .onMove { from, to in update { $0.sorts.move(fromOffsets: from, toOffset: to) } }
            let unused = fields.filter { field in !config.sorts.contains { $0.property == field.id } }
            if !unused.isEmpty {
                Menu {
                    ForEach(unused, id: \.id) { field in
                        Button(field.name) { update { $0.sorts.append(ViewSort(property: field.id)) } }
                    }
                } label: {
                    Label("Add a Sort", glyph: .plus)
                }
            }
        }
    }

    // MARK: Group

    private var groupSection: some View {
        Section("Group By") {
            let candidates = database.orderedProperties.filter {
                view.type == .board ? ($0.type == .status || $0.type == .select) : DatabaseGrouping.canGroup(by: $0.type)
            }
            Picker(view.type == .board ? "Columns" : "Groups", selection: Binding(get: { config.groupBy }, set: { id in update { $0.groupBy = id } })) {
                Text("None").tag(UUID?.none)
                ForEach(candidates) { property in
                    Text(property.name).tag(UUID?.some(property.uuid))
                }
            }
            if view.type != .board, let property = config.groupBy.flatMap(database.property),
               [.date, .createdTime, .editedTime].contains(property.type) {
                Picker("By", selection: Binding(get: { config.dateGrouping ?? .week }, set: { value in update { $0.dateGrouping = value } })) {
                    ForEach(DateGrouping.allCases, id: \.self) { grouping in
                        Text(grouping.title).tag(grouping)
                    }
                }
            }
        }
    }

    // MARK: Date

    private var dateSection: some View {
        Section("Show By") {
            let dates = database.orderedProperties.filter { $0.type == .date }
            let start = config.dateProperty ?? dates.first?.uuid
            Picker(view.type == .timeline ? "Start" : "Date", selection: Binding(
                get: { start },
                set: { id in update { $0.dateProperty = id } }
            )) {
                ForEach(dates) { property in
                    Text(property.name).tag(UUID?.some(property.uuid))
                }
            }
            if view.type == .timeline {
                Picker("End", selection: Binding(get: { config.endProperty }, set: { id in update { $0.endProperty = id } })) {
                    Text("Same Date’s End").tag(UUID?.none)
                    ForEach(dates.filter { $0.uuid != start }) { property in
                        Text(property.name).tag(UUID?.some(property.uuid))
                    }
                }
            }
        }
    }

    // MARK: Properties

    private var propertiesSection: some View {
        Section {
            ForEach(database.orderedProperties) { property in
                Toggle(isOn: Binding(
                    get: { !config.hidden.contains(property.uuid) },
                    set: { shown in
                        update { config in
                            config.hidden.removeAll { $0 == property.uuid }
                            if !shown { config.hidden.append(property.uuid) }
                        }
                    }
                )) {
                    Label(verbatim: property.name, glyph: property.type.glyph)
                }
            }
            AddPropertyMenu(database: database) {
                Label("Add a Property", glyph: .plus)
            }
        } header: {
            Text("Properties")
        } footer: {
            Text("Hidden properties stay on every row; this view just doesn't show them.")
        }
    }
}

/// One filter: what it checks and the value to compare with.
private struct FilterRow: View {
    let filter: ViewFilter
    let field: (id: UUID, name: String, type: PropertyType?)?
    let property: PropertyDefinition?
    let fields: [(id: UUID, name: String, type: PropertyType?)]
    let onChange: (ViewFilter) -> Void

    private func change(_ edit: (inout ViewFilter) -> Void) {
        var next = filter
        edit(&next)
        onChange(next)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack {
                Text(field?.name ?? "")
                    .font(.jfBody.weight(.medium))
                Spacer()
                Picker("Condition", selection: Binding(get: { filter.op }, set: { op in change { $0.op = op } })) {
                    ForEach(FilterOperator.available(for: field?.type), id: \.self) { op in
                        Text(op.title(for: field?.type)).tag(op)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
            if filter.op.needsValue { valueEditor }
        }
    }

    @ViewBuilder
    private var valueEditor: some View {
        switch field?.type {
        case nil, .text, .url:
            TextField("Value", text: Binding(get: { filter.text }, set: { text in change { $0.text = text } }))
        case .number:
            TextField("Value", value: Binding(get: { filter.number }, set: { number in change { $0.number = number } }), format: .number)
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
        case .date:
            DatePicker("Date", selection: Binding(get: { filter.date ?? .now }, set: { date in change { $0.date = date } }), displayedComponents: .date)
        case .select, .status, .multiSelect:
            Picker("Option", selection: Binding(get: { filter.optionID }, set: { id in change { $0.optionID = id } })) {
                Text("Choose…").tag(String?.none)
                ForEach(property?.settings.options ?? []) { option in
                    Text(option.name).tag(String?.some(option.id))
                }
            }
        case .checkbox, .relation:
            EmptyView()
        case .createdTime, .editedTime:
            DatePicker("Date", selection: Binding(get: { filter.date ?? .now }, set: { date in change { $0.date = date } }), displayedComponents: .date)
        case .uniqueID:
            TextField("Value", value: Binding(get: { filter.number }, set: { number in change { $0.number = number } }), format: .number)
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
        case .formula, .rollup:
            if filter.op == .greaterThan || filter.op == .lessThan {
                TextField("Value", value: Binding(get: { filter.number }, set: { number in change { $0.number = number } }), format: .number)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
            } else {
                // Words, or a number when it reads as one ("is 7").
                TextField("Value", text: Binding(get: { filter.text }, set: { text in
                    change {
                        $0.text = text
                        $0.number = filter.op == .equals ? Double(text.replacingOccurrences(of: ",", with: ".")) : nil
                    }
                }))
            }
        }
    }
}

extension FilterOperator {
    func title(for type: PropertyType?) -> LocalizedStringKey {
        switch self {
        case .contains: "contains"
        case .doesNotContain: "does not contain"
        case .equals: type == .date ? "is on" : "is"
        case .notEquals: "is not"
        case .greaterThan: "is greater than"
        case .lessThan: "is less than"
        case .before: "is before"
        case .after: "is after"
        case .isEmpty: "is empty"
        case .isNotEmpty: "is not empty"
        case .checked: "is checked"
        case .unchecked: "is not checked"
        }
    }
}

extension DateGrouping {
    var title: LocalizedStringKey {
        switch self {
        case .day: "Day"
        case .week: "Week"
        case .month: "Month"
        case .year: "Year"
        }
    }
}
