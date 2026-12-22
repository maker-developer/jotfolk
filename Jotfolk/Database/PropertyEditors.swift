import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

extension DatabaseNames {
    /// The names a new database starts with, in the app's language.
    static var localized: DatabaseNames {
        DatabaseNames(
            status: String(localized: "Status"),
            notStarted: String(localized: "Not started"),
            inProgress: String(localized: "In progress"),
            done: String(localized: "Done"),
            date: String(localized: "Date"),
            table: String(localized: "Table"),
            board: String(localized: "Board"),
            title: String(localized: "Name")
        )
    }
}

extension PropertyType {
    /// The types offered when adding a property.
    static let offered: [PropertyType] = [.text, .number, .status, .select, .multiSelect, .person, .date, .checkbox, .url]
    /// Types worked out by the app, offered in their own section.
    static let advanced: [PropertyType] = [.relation, .formula, .rollup, .createdTime, .editedTime, .uniqueID]

    /// Types with settings of their own (a formula, a target, a prefix).
    var hasSettings: Bool { [.formula, .rollup, .relation, .uniqueID].contains(self) }

    var title: LocalizedStringKey {
        switch self {
        case .text: "Text"
        case .number: "Number"
        case .date: "Date"
        case .status: "Status"
        case .select: "Select"
        case .multiSelect: "Multi-select"
        case .checkbox: "Checkbox"
        case .relation: "Relation"
        case .url: "URL"
        case .person: "Person"
        case .formula: "Formula"
        case .rollup: "Rollup"
        case .createdTime: "Created Time"
        case .editedTime: "Last Edited"
        case .uniqueID: "ID"
        }
    }

    var defaultName: String {
        switch self {
        case .text: String(localized: "Text")
        case .number: String(localized: "Number")
        case .date: String(localized: "Date")
        case .status: String(localized: "Status")
        case .select: String(localized: "Select")
        case .multiSelect: String(localized: "Tags")
        case .checkbox: String(localized: "Checkbox")
        case .relation: String(localized: "Relation")
        case .url: String(localized: "URL")
        case .person: String(localized: "Assignee")
        case .formula: String(localized: "Formula")
        case .rollup: String(localized: "Rollup")
        case .createdTime: String(localized: "Created")
        case .editedTime: String(localized: "Last Edited")
        case .uniqueID: String(localized: "ID")
        }
    }

    var glyph: Glyph {
        switch self {
        case .text: .type
        case .number: .listOrdered
        case .date: .calendar
        case .status: .target
        case .select: .tag
        case .multiSelect: .list
        case .checkbox: .checkSquare
        case .relation: .arrowRight
        case .url: .link
        case .person: .user
        case .formula: .function
        case .rollup: .sigma
        case .createdTime: .clock
        case .editedTime: .history
        case .uniqueID: .hash
        }
    }

    /// Column width in table views.
    var columnWidth: CGFloat {
        switch self {
        case .checkbox: 96
        case .number, .uniqueID: 110
        case .relation, .formula: 190
        case .text, .url, .multiSelect: 190
        case .person: 170
        default: 150
        }
    }
}

extension OptionColor {
    var fill: Color {
        switch self {
        case .gray: .dynamic(light: 0xECEAE6, dark: 0x34332F)
        case .brown: .dynamic(light: 0xF0E5DC, dark: 0x40322A)
        case .orange: .dynamic(light: 0xFBE3CF, dark: 0x4A3220)
        case .yellow: .dynamic(light: 0xF8EDC3, dark: 0x463C1C)
        case .green: .dynamic(light: 0xDCEEDF, dark: 0x203B28)
        case .blue: .dynamic(light: 0xDCE7FA, dark: 0x1F2F4C)
        case .purple: .dynamic(light: 0xEADFF7, dark: 0x352646)
        case .pink: .dynamic(light: 0xF8DDEA, dark: 0x452438)
        case .red: .dynamic(light: 0xF9DCD8, dark: 0x4B2522)
        }
    }

    var text: Color {
        switch self {
        case .gray: .dynamic(light: 0x55524C, dark: 0xCFCBC2)
        case .brown: .dynamic(light: 0x6E4E39, dark: 0xE2C7B3)
        case .orange: .dynamic(light: 0x8A4A15, dark: 0xF4C29A)
        case .yellow: .dynamic(light: 0x7A6010, dark: 0xEBD58A)
        case .green: .dynamic(light: 0x2C6A3B, dark: 0xA9DDB4)
        case .blue: .dynamic(light: 0x24519E, dark: 0xA9C3F2)
        case .purple: .dynamic(light: 0x5F3A8E, dark: 0xD1B8F0)
        case .pink: .dynamic(light: 0x8E2F5E, dark: 0xF0B5D2)
        case .red: .dynamic(light: 0x9A302A, dark: 0xF2B1AA)
        }
    }

    /// The colour for text written in this colour on the page: the chip text, a step stronger
    /// so it reads at body size.
    var ink: Color {
        switch self {
        case .gray: .dynamic(light: 0x7A766E, dark: 0xA8A49B)
        case .yellow: .dynamic(light: 0x9A7A0C, dark: 0xEBD58A)
        default: text
        }
    }

    var name: LocalizedStringKey {
        switch self {
        case .gray: "Gray"
        case .brown: "Brown"
        case .orange: "Orange"
        case .yellow: "Yellow"
        case .green: "Green"
        case .blue: "Blue"
        case .purple: "Purple"
        case .pink: "Pink"
        case .red: "Red"
        }
    }
}

/// An option as a coloured chip; status options get a small dot.
struct OptionChip: View {
    let option: PropertyOption
    var isStatus = false
    /// A person: their avatar and name instead of a coloured tag.
    var isPerson = false

    var body: some View {
        if isPerson {
            PersonChip(option: option, compact: true)
        } else {
            tag
        }
    }

    private var tag: some View {
        HStack(spacing: 5) {
            if isStatus {
                Circle()
                    .fill(option.color.text)
                    .frame(width: 6, height: 6)
            }
            Text(option.name)
                .lineLimit(1)
        }
        .font(.jfLabel)
        .foregroundStyle(option.color.text)
        .jfTagPadding()
        .background(option.color.fill, in: .capsule)
    }
}

/// Edits one property of one row. `compact` is for table cells and board cards.
struct PropertyValueEditor: View {
    let property: PropertyDefinition
    let row: Page
    var compact = false
    @Environment(\.modelContext) private var modelContext
    @State private var isPickingDate = false
    @State private var isAddingOption = false
    @State private var newOption = ""
    @State private var draft = ""
    @FocusState private var isFocused: Bool
    @ScaledMetric(relativeTo: .body) private var firstBaseline: CGFloat = 16

    private var repository: PageRepository { PageRepository(context: modelContext) }
    private var value: CellValue { repository.value(of: property.uuid, in: row) }

    private func set(_ change: (inout CellValue) -> Void) {
        var next = value
        change(&next)
        repository.setValue(next, for: property, in: row)
    }

    var body: some View {
        Group {
            switch property.type {
            case .text: textField
            case .url: urlField
            case .number: numberField
            case .date: dateButton
            case .checkbox: checkbox
            case .status, .select: singleSelect
            case .multiSelect: multiSelect
            case .person: PersonCell(property: property, row: row, compact: compact)
            case .relation: RelationCell(property: property, row: row, compact: compact)
            case .formula, .rollup: ComputedCell(property: property, value: value, compact: compact)
            case .createdTime, .editedTime:
                if let date = value.date {
                    Text(date, format: .dateTime.day().month(.abbreviated).hour().minute())
                        .font(compact ? .jfSecondary : .jfBody)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(1)
                } else {
                    empty
                }
            case .uniqueID:
                Text(value.text.isEmpty ? "—" : value.text)
                    .font((compact ? Font.jfSecondary : Font.jfBody).monospacedDigit())
                    .foregroundStyle(Theme.graphite)
                    .lineLimit(1)
            }
        }
        .alert("New Option", isPresented: $isAddingOption) {
            TextField("Name", text: $newOption)
            Button("Cancel", role: .cancel) {}
            Button("Add") {
                let name = newOption.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else { return }
                let option = repository.addOption(name, to: property)
                set { value in
                    value.optionIDs = property.type == .multiSelect ? value.optionIDs + [option.id] : [option.id]
                }
            }
        }
    }

    private var empty: some View {
        Text("Empty")
            .font(compact ? .jfSecondary : .jfBody)
            .foregroundStyle(Theme.graphite.opacity(0.6))
    }

    // MARK: Text

    private var textField: some View {
        TextField("Empty", text: Binding(get: { value.text }, set: { text in set { $0.text = text } }), axis: compact ? .horizontal : .vertical)
            .font(compact ? .jfSecondary : .jfBody)
            .foregroundStyle(Theme.ink)
            .textFieldStyle(.plain)
            // An empty field of several lines says its words are lower than they are.
            .alignmentGuide(.firstTextBaseline) { $0[.top] + firstBaseline }
    }

    private var urlField: some View {
        HStack(spacing: Theme.Space.xs) {
            TextField("Empty", text: Binding(get: { value.url }, set: { url in set { $0.url = url } }))
                .font(compact ? .jfSecondary : .jfBody)
                .foregroundStyle(Theme.accent)
                .textFieldStyle(.plain)
                #if os(iOS)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
            if let url = Self.link(value.url) {
                Link(destination: url) { GlyphIcon(.arrowRight, size: Theme.Icon.s) }
                    .foregroundStyle(Theme.graphite)
                    .accessibilityLabel(Text("Open Link"))
            }
        }
    }

    static func link(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        let full = trimmed.contains("://") ? trimmed : "https://" + trimmed
        return URL(string: full)
    }

    /// The number as its property draws it, until it's being written.
    private var numberField: some View {
        let look = isFocused ? nil : property.settings.number
        return numberEntry
            .opacity(look != nil && value.number != nil ? 0.02 : 1)
            .overlay(alignment: .leading) {
                if let look, let number = value.number {
                    NumberFace(value: number, look: look, size: compact ? 14 : 17).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
    }

    private var numberEntry: some View {
        TextField("Empty", text: $draft)
            .font(compact ? .jfSecondary : .jfBody)
            .monospacedDigit()
            .foregroundStyle(Theme.ink)
            .textFieldStyle(.plain)
            #if os(iOS)
            .keyboardType(.decimalPad)
            #endif
            .focused($isFocused)
            .onAppear { draft = Self.format(value.number) }
            .onChange(of: value.number) { if !isFocused { draft = Self.format(value.number) } }
            .onChange(of: draft) {
                let cleaned = draft.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
                let number = cleaned.isEmpty ? nil : Double(cleaned)
                if cleaned.isEmpty || number != nil, number != value.number { set { $0.number = number } }
            }
    }

    private static func format(_ number: Double?) -> String {
        guard let number else { return "" }
        return number.formatted(.number.grouping(.never))
    }

    // MARK: Date

    private var dateButton: some View {
        Button {
            isPickingDate = true
        } label: {
            if let date = value.date {
                HStack(spacing: 4) {
                    Text(date, format: .dateTime.day().month(.abbreviated).year())
                    if let end = value.dateEnd {
                        Text(verbatim: "→").foregroundStyle(Theme.graphite)
                        Text(end, format: .dateTime.day().month(.abbreviated).year())
                    }
                }
                .font(compact ? .jfSecondary : .jfBody)
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
            } else {
                empty
            }
        }
        .buttonStyle(.pressable)
        .popover(isPresented: $isPickingDate) {
            VStack(spacing: Theme.Space.s) {
                DatePicker("Date", selection: Binding(get: { value.date ?? .now }, set: { date in set { $0.date = date } }), displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                Toggle(isOn: Binding(
                    get: { value.dateEnd != nil },
                    set: { on in
                        set { next in
                            let start = next.date ?? Calendar.current.startOfDay(for: .now)
                            next.date = start
                            next.dateEnd = on ? Calendar.current.date(byAdding: .day, value: 1, to: start) : nil
                        }
                    }
                )) {
                    Text("End Date")
                }
                .font(.jfSecondary)
                .tint(Theme.accent)
                if let end = value.dateEnd {
                    DatePicker(
                        "Ends",
                        selection: Binding(get: { end }, set: { date in set { $0.dateEnd = date } }),
                        in: (value.date ?? .distantPast)...,
                        displayedComponents: .date
                    )
                    .font(.jfSecondary)
                }
                HStack {
                    Button("Today") { set { $0.date = Calendar.current.startOfDay(for: .now) } }
                    Spacer()
                    if value.date != nil {
                        Button("Clear", role: .destructive) {
                            set { $0.date = nil; $0.dateEnd = nil }
                            isPickingDate = false
                        }
                    }
                }
                .font(.jfSecondary)
            }
            .padding()
            .frame(minWidth: 300)
            .presentationCompactAdaptation(.popover)
        }
    }

    // MARK: Checkbox

    private var checkbox: some View {
        Button {
            set { $0.bool.toggle() }
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: Theme.Radius.small)
                    .strokeBorder(value.bool ? Theme.accent : Theme.graphite.opacity(0.6), lineWidth: 1.5)
                    .background(value.bool ? Theme.accent : .clear, in: .rect(cornerRadius: Theme.Radius.small))
                if value.bool {
                    GlyphIcon(.check, size: Theme.Icon.xs).foregroundStyle(Theme.onAccent)
                }
            }
            .frame(width: 20, height: 20)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .jfFeedback(.jfSelect, trigger: value.bool)
        .accessibilityLabel(Text(property.name))
        .accessibilityValue(Text(value.bool ? "Checked" : "Unchecked"))
    }

    // MARK: Options

    private var options: [PropertyOption] { property.settings.options }

    private var singleSelect: some View {
        Menu {
            if property.type == .status {
                ForEach(StatusGroup.allCases, id: \.self) { group in
                    Section(group.title) {
                        ForEach(options.filter { ($0.group ?? .toDo) == group }) { option in
                            optionButton(option)
                        }
                    }
                }
            } else {
                ForEach(options) { option in optionButton(option) }
            }
            Section {
                if !value.optionIDs.isEmpty {
                    Button { set { $0.optionIDs = [] } } label: { Label("Clear", glyph: .eraser) }
                }
                Button { newOption = ""; isAddingOption = true } label: { Label("New Option…", glyph: .plus) }
            }
        } label: {
            if let option = property.settings.option(value.optionIDs.first) {
                OptionChip(option: option, isStatus: property.type == .status)
            } else {
                empty
            }
        }
        .menuStyle(.button)
        .buttonStyle(.pressable)
        .fixedSize()
    }

    private func optionButton(_ option: PropertyOption) -> some View {
        Button {
            set { value in
                if property.type == .multiSelect {
                    if value.optionIDs.contains(option.id) {
                        value.optionIDs.removeAll { $0 == option.id }
                    } else {
                        value.optionIDs.append(option.id)
                    }
                } else {
                    value.optionIDs = [option.id]
                }
            }
        } label: {
            if value.optionIDs.contains(option.id) {
                Label(verbatim: option.name, glyph: .check)
            } else {
                Text(option.name)
            }
        }
    }

    private var multiSelect: some View {
        Menu {
            ForEach(options) { option in optionButton(option) }
            Section {
                Button { newOption = ""; isAddingOption = true } label: { Label("New Option…", glyph: .plus) }
            }
        } label: {
            let chosen = value.optionIDs.compactMap { property.settings.option($0) }
            if chosen.isEmpty {
                empty
            } else {
                HStack(spacing: 4) {
                    ForEach(chosen) { OptionChip(option: $0) }
                }
            }
        }
        .menuStyle(.button)
        .buttonStyle(.pressable)
        .fixedSize()
    }
}

extension StatusGroup {
    var title: LocalizedStringKey {
        switch self {
        case .toDo: "To-do"
        case .inProgress: "In progress"
        case .done: "Complete"
        }
    }
}

/// The + menu that adds a property of any type. A relation asks which database it points
/// to; a formula, a rollup and an ID open their settings once added.
struct AddPropertyMenu<Label: View>: View {
    let database: Database
    var onAdd: ((PropertyDefinition) -> Void)?
    @ViewBuilder let label: () -> Label
    @Environment(\.modelContext) private var modelContext
    @State private var editing: PropertyDefinition?

    private var repository: PageRepository { PageRepository(context: modelContext) }

    var body: some View {
        Menu {
            ForEach(PropertyType.offered, id: \.self) { type in
                Button { add(type) } label: { SwiftUI.Label(type.title, glyph: type.glyph) }
            }
            Section("Advanced") {
                let targets = repository.databasePages()
                Menu {
                    ForEach(targets) { target in
                        Button {
                            let property = withAnimation(Theme.Motion.quick) {
                                repository.addRelation(uniqueName(target.displayTitle), to: database, target: target)
                            }
                            onAdd?(property)
                        } label: {
                            SwiftUI.Label {
                                Text(verbatim: target.uuid == database.hostPage?.uuid
                                     ? String(localized: "\(target.displayTitle) (this database)") : target.displayTitle)
                            } icon: {
                                Glyph.layoutList.image
                            }
                        }
                    }
                } label: {
                    SwiftUI.Label(PropertyType.relation.title, glyph: PropertyType.relation.glyph)
                }
                ForEach(PropertyType.advanced.filter { $0 != .relation }, id: \.self) { type in
                    Button { add(type) } label: { SwiftUI.Label(type.title, glyph: type.glyph) }
                }
            }
        } label: {
            label()
        }
        .sheet(item: $editing) { property in
            PropertySettingsSheet(property: property)
        }
    }

    private func add(_ type: PropertyType) {
        let name = uniqueName(type.defaultName)
        let property = withAnimation(Theme.Motion.quick) {
            repository.addProperty(name, type: type, to: database, names: .localized)
        }
        onAdd?(property)
        if type == .formula || type == .rollup { editing = property }
    }

    private func uniqueName(_ base: String) -> String {
        let taken = Set(database.orderedProperties.map(\.name))
        guard taken.contains(base) else { return base }
        var n = 2
        while taken.contains("\(base) \(n)") { n += 1 }
        return "\(base) \(n)"
    }
}
