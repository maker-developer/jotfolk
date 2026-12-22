import SwiftUI
import SwiftData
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
                    if view.type == .form {
                        formSections
                    } else {
                        filtersSection
                        sortsSection
                        if [.board, .table, .list, .chart].contains(view.type) { groupSection }
                        if view.type == .chart { chartSection }
                        if view.type == .calendar || view.type == .timeline { dateSection }
                        propertiesSection
                    }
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

    // MARK: Form

    /// How a form asks a question.
    private enum Ask: Hashable { case hidden, optional, required }

    private func ask(_ id: UUID) -> Ask {
        if id != DatabaseField.title, config.hidden.contains(id) { return .hidden }
        return (config.formRequired ?? []).contains(id) ? .required : .optional
    }

    private func setAsk(_ ask: Ask, for id: UUID) {
        update { config in
            config.hidden.removeAll { $0 == id }
            var required = config.formRequired ?? []
            required.removeAll { $0 == id }
            switch ask {
            case .hidden: config.hidden.append(id)
            case .optional: break
            case .required: required.append(id)
            }
            config.formRequired = required.isEmpty ? nil : required
        }
    }

    private func askPicker(_ name: String, id: UUID, canHide: Bool) -> some View {
        Picker(selection: Binding(get: { ask(id) }, set: { setAsk($0, for: id) })) {
            if canHide { Text("Not Asked").tag(Ask.hidden) }
            Text("Optional").tag(Ask.optional)
            Text("Required").tag(Ask.required)
        } label: {
            Text(verbatim: name)
        }
        .pickerStyle(.menu)
    }

    private var formSections: some View {
        Group {
            Section {
                TextField("First Question", text: Binding(
                    get: { config.formTitleQuestion ?? "" },
                    set: { text in update { $0.formTitleQuestion = text.isEmpty ? nil : text } }
                ), prompt: Text("Name"))
                TextField("Description", text: Binding(
                    get: { config.formDescription ?? "" },
                    set: { text in update { $0.formDescription = text.isEmpty ? nil : text } }
                ), prompt: Text("What the form is for"), axis: .vertical)
                .lineLimit(1...4)
            } header: {
                Text("Form")
            } footer: {
                Text("The first question becomes the row's name.")
            }
            Section {
                askPicker(config.formTitleQuestion ?? String(localized: "Name"), id: DatabaseField.title, canHide: false)
                ForEach(database.orderedProperties.filter { DatabaseForm.asks($0.type) }) { property in
                    askPicker(property.name, id: property.uuid, canHide: true)
                }
            } header: {
                Text("Form Questions")
            } footer: {
                Text("Answers land as new rows. Formulas, relations and people are filled in by the team.")
            }
            FormLinkSection(view: view)
        }
        // An open link shows the questions as they are now.
        .onDisappear { AccountSpaces.shared.current?.sync.forms.formChanged(view) }
    }

    // MARK: Filters

    private var filtersSection: some View {
        Group {
            Section {
                if config.filters.count + (config.filterGroups ?? []).count > 1 {
                    Picker("Show Rows That Meet", selection: Binding(
                        get: { config.filterMatch ?? .all },
                        set: { match in update { $0.filterMatch = match == .all ? nil : match } }
                    )) {
                        Text("All").tag(FilterMatch.all)
                        Text("Any").tag(FilterMatch.any)
                    }
                }
                filterRows(config.filters) { edit in update { edit(&$0.filters) } }
                HStack(spacing: Theme.Space.l) {
                    addFilterMenu("Add a Filter") { filter in update { $0.filters.append(filter) } }
                    addFilterMenu("Add a Group") { filter in
                        update { $0.filterGroups = ($0.filterGroups ?? []) + [FilterGroup(match: .any, filters: [filter])] }
                    }
                }
                .buttonStyle(.borderless)
            } header: {
                Text("Filters")
            } footer: {
                if config.filters.count + (config.filterGroups ?? []).count > 1 {
                    Text(config.filterMatch == .any ? "Rows show when they meet at least one." : "Rows show when they meet every filter.")
                }
            }
            ForEach(config.filterGroups ?? []) { group in
                filterGroupSection(group)
            }
        }
    }

    private func filterGroupSection(_ group: FilterGroup) -> some View {
        func edit(_ change: (inout FilterGroup) -> Void) {
            update { config in
                guard var groups = config.filterGroups, let index = groups.firstIndex(where: { $0.id == group.id }) else { return }
                change(&groups[index])
                if groups[index].filters.isEmpty { groups.remove(at: index) }
                config.filterGroups = groups.isEmpty ? nil : groups
            }
        }
        return Section {
            Picker("Meets", selection: Binding(get: { group.match }, set: { match in edit { $0.match = match } })) {
                Text("All").tag(FilterMatch.all)
                Text("Any").tag(FilterMatch.any)
            }
            filterRows(group.filters) { change in edit { change(&$0.filters) } }
            HStack(spacing: Theme.Space.l) {
                addFilterMenu("Add a Filter") { filter in edit { $0.filters.append(filter) } }
                Spacer()
                Button(role: .destructive) { edit { $0.filters = [] } } label: { Text("Delete Group") }
            }
            .buttonStyle(.borderless)
        } header: {
            Text("Group")
        } footer: {
            Text(group.match == .any ? "Counts as one filter: met when any of these is." : "Counts as one filter: met when all of these are.")
        }
    }

    private func filterRows(_ filters: [ViewFilter], edit: @escaping ((inout [ViewFilter]) -> Void) -> Void) -> some View {
        ForEach(filters) { filter in
            FilterRow(
                filter: filter,
                field: field(filter.property),
                property: database.property(filter.property),
                fields: fields,
                onChange: { changed in
                    edit { filters in
                        if let index = filters.firstIndex(where: { $0.id == changed.id }) { filters[index] = changed }
                    }
                }
            )
        }
        .onDelete { offsets in edit { $0.remove(atOffsets: offsets) } }
    }

    private func addFilterMenu(_ title: LocalizedStringKey, add: @escaping (ViewFilter) -> Void) -> some View {
        Menu {
            ForEach(fields, id: \.id) { field in
                Button(field.name) {
                    add(ViewFilter(property: field.id, op: FilterOperator.available(for: field.type).first ?? .isNotEmpty))
                }
            }
        } label: {
            Label(title, glyph: .plus)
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
                view.type == .board ? DatabaseBoard.canGroup(by: $0.type) : DatabaseGrouping.canGroup(by: $0.type)
            }
            Picker(view.type == .board ? "Columns" : "Groups", selection: Binding(get: { config.groupBy }, set: { id in update { $0.groupBy = id } })) {
                Text("None").tag(UUID?.none)
                ForEach(candidates) { property in
                    Text(property.name).tag(UUID?.some(property.uuid))
                }
            }
            if view.type != .board, let property = config.groupBy.flatMap(database.property),
               [.date, .createdTime, .editedTime].contains(property.type) {
                Picker("By", selection: Binding(get: { config.dateGrouping ?? (view.type == .chart ? .month : .week) }, set: { value in update { $0.dateGrouping = value } })) {
                    ForEach(DateGrouping.allCases, id: \.self) { grouping in
                        Text(grouping.title).tag(grouping)
                    }
                }
            }
        }
    }

    // MARK: Chart

    private var chartSection: some View {
        Section {
            Picker("Value", selection: Binding(get: { config.chartValue }, set: { id in update { $0.chartValue = id } })) {
                Text("Count Rows").tag(UUID?.none)
                ForEach(database.orderedProperties.filter { DatabaseChart.canMeasure($0.type) }) { property in
                    Text(property.name).tag(UUID?.some(property.uuid))
                }
            }
        } header: {
            Text("Chart")
        } footer: {
            Text("Each group adds up this property, or counts its rows.")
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
                .tint(Theme.accent)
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
        case .person:
            Picker("Person", selection: Binding(get: { filter.optionID }, set: { id in change { $0.optionID = id } })) {
                Text("Choose…").tag(String?.none)
                Text("Me").tag(String?.some(People.me))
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
