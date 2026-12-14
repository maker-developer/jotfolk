import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// Relations, formulas, rollups and IDs: their cells, the row picker of a relation and the
// settings of each.

// MARK: - Cells

/// A relation's cell: the related rows as chips; tap to pick them.
struct RelationCell: View {
    let property: PropertyDefinition
    let row: Page
    var compact = false
    @Environment(\.modelContext) private var modelContext
    @State private var isPicking = false
    @State private var isSetting = false

    private var repository: PageRepository { PageRepository(context: modelContext) }

    var body: some View {
        let value = repository.value(of: property.uuid, in: row)
        let titles: [String] = {
            if case .list(let items)? = value.result {
                return items.map { if case .text(let title) = $0 { title } else { $0.display() } }
            }
            return []
        }()
        Button {
            if repository.relationTarget(of: property) == nil { isSetting = true } else { isPicking = true }
        } label: {
            if titles.isEmpty {
                Text("Empty")
                    .font(compact ? .jfSecondary : .jfBody)
                    .foregroundStyle(Theme.graphite.opacity(0.6))
            } else {
                HStack(spacing: 4) {
                    ForEach(Array(titles.prefix(compact ? 2 : 6).enumerated()), id: \.offset) { _, title in
                        RelatedChip(title: title)
                    }
                    if titles.count > (compact ? 2 : 6) {
                        Text("+\(titles.count - (compact ? 2 : 6))")
                            .font(.jfLabel)
                            .foregroundStyle(Theme.graphite)
                    }
                }
            }
        }
        .buttonStyle(.pressable)
        .sheet(isPresented: $isPicking) {
            RelationPicker(property: property, row: row)
        }
        .sheet(isPresented: $isSetting) {
            PropertySettingsSheet(property: property)
        }
    }
}

/// A related row's title as a quiet chip.
struct RelatedChip: View {
    let title: String

    var body: some View {
        HStack(spacing: 4) {
            GlyphIcon(.fileText, size: 11)
            Text(title.isEmpty ? String(localized: "Untitled") : title)
                .lineLimit(1)
        }
        .font(.jfLabel)
        .foregroundStyle(Theme.ink2)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Theme.paper, in: .capsule)
        .overlay(Capsule().strokeBorder(Theme.line))
    }
}

/// What a formula or rollup works out to: words, a yes/no mark, a bar for shares, or a short
/// note when the formula has a mistake.
struct ComputedCell: View {
    let property: PropertyDefinition
    let value: CellValue
    var compact = false

    var body: some View {
        let font: Font = compact ? .jfSecondary : .jfBody
        switch value.result {
        case .error(let error)?:
            Label { Text(compact ? "Error" : error.message) } icon: { GlyphIcon(.function, size: Theme.Icon.xs) }
                .font(.jfLabel)
                .foregroundStyle(Theme.overdue)
                .lineLimit(compact ? 1 : 3)
                .help(Text(error.message))
        case .bool(let yes)?:
            GlyphIcon(yes ? .checkSquare : .minus, size: Theme.Icon.s)
                .foregroundStyle(yes ? Theme.accent : Theme.graphite.opacity(0.5))
                .accessibilityLabel(Text(yes ? "Yes" : "No"))
        case .number(let number)? where property.settings.rollup?.function.isPercent == true:
            HStack(spacing: Theme.Space.s) {
                ProgressBar(fraction: number / 100)
                    .frame(width: compact ? 48 : 90, height: 5)
                Text(value.text)
                    .font(font.monospacedDigit())
                    .foregroundStyle(Theme.ink2)
            }
        case nil, .empty?:
            Text(verbatim: "—")
                .font(font)
                .foregroundStyle(Theme.graphite.opacity(0.5))
        default:
            Text(value.text)
                .font(value.number != nil ? font.monospacedDigit() : font)
                .foregroundStyle(Theme.ink)
                .lineLimit(compact ? 1 : 4)
        }
    }
}

/// A thin bar filled with the accent up to a share.
private struct ProgressBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.line)
                Capsule().fill(Theme.accent)
                    .frame(width: geometry.size.width * min(max(fraction, 0), 1))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Relation picker

/// Picks the rows of the other database a relation points to.
struct RelationPicker: View {
    let property: PropertyDefinition
    let row: Page
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var repository: PageRepository { PageRepository(context: modelContext) }

    var body: some View {
        NavigationStack {
            let target = repository.relationTarget(of: property)
            let chosen = repository.value(of: property.uuid, in: row).related
            let rows = (target?.liveRows ?? []).filter { $0.uuid != row.uuid || target !== row.rowOf }
            let shown = query.isEmpty ? rows : rows.filter { $0.title.localizedStandardContains(query) }
            List {
                if !chosen.isEmpty, query.isEmpty {
                    Section("Linked") {
                        ForEach(chosen.compactMap { id in rows.first { $0.uuid == id } }) { other in
                            pickRow(other, isOn: true, chosen: chosen)
                        }
                    }
                }
                Section {
                    ForEach(shown.filter { query.isEmpty ? !chosen.contains($0.uuid) : true }) { other in
                        pickRow(other, isOn: chosen.contains(other.uuid), chosen: chosen)
                    }
                    let name = query.trimmingCharacters(in: .whitespaces)
                    if !name.isEmpty, let target, !rows.contains(where: { $0.title.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
                        Button {
                            let created = repository.addRow(to: target, title: name)
                            set(chosen + [created.uuid])
                            query = ""
                        } label: {
                            Label { Text("New “\(name)”") } icon: { GlyphIcon(.plus, size: Theme.Icon.m) }
                        }
                    }
                } header: {
                    if let host = target?.hostPage { Text(host.displayTitle) }
                }
            }
            .searchable(text: $query, prompt: Text("Search or Add"))
            .navigationTitle(property.name)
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

    private func pickRow(_ other: Page, isOn: Bool, chosen: [UUID]) -> some View {
        Button {
            set(isOn ? chosen.filter { $0 != other.uuid } : chosen + [other.uuid])
        } label: {
            HStack(spacing: Theme.Space.m) {
                PageIconView(other.icon ?? "file-text", size: 18)
                    .foregroundStyle(Theme.graphite)
                Text(other.displayTitle)
                    .foregroundStyle(other.title.isEmpty ? Theme.graphite : Theme.ink)
                Spacer()
                if isOn {
                    GlyphIcon(.check, size: Theme.Icon.m)
                        .foregroundStyle(Theme.accent)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .sensoryFeedback(.selection, trigger: isOn)
    }

    private func set(_ ids: [UUID]) {
        var value = repository.value(of: property.uuid, in: row)
        value.related = ids
        withAnimation(Theme.Motion.quick) { repository.setValue(value, for: property, in: row) }
    }
}

// MARK: - Settings

/// The settings of a relation, formula, rollup or ID property.
struct PropertySettingsSheet: View {
    let property: PropertyDefinition
    /// The row a formula is tried on (the first one otherwise).
    var row: Page?
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    private var repository: PageRepository { PageRepository(context: modelContext) }

    var body: some View {
        NavigationStack {
            Group {
                switch property.type {
                case .formula:
                    FormulaEditor(property: property, row: row ?? property.database?.liveRows.first)
                case .rollup:
                    RollupSettings(property: property)
                case .relation:
                    RelationSettings(property: property)
                case .uniqueID:
                    IDSettings(property: property)
                default:
                    EmptyView()
                }
            }
            .navigationTitle(property.name)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
        .presentationDetents(property.type == .formula ? [.large] : [.medium, .large])
    }
}

/// Writes a formula, with the result for one row as you type, the properties to read and the
/// functions there are.
private struct FormulaEditor: View {
    let property: PropertyDefinition
    let row: Page?
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var source = ""
    @State private var selection: TextSelection?
    @FocusState private var isFocused: Bool

    private var repository: PageRepository { PageRepository(context: modelContext) }

    var body: some View {
        Form {
            Section {
                TextEditor(text: $source, selection: $selection)
                    .font(.system(.body, design: .monospaced))
                    .frame(minHeight: 96)
                    .focused($isFocused)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.asciiCapable)
                    #endif
            } footer: {
                preview
            }
            Section("Properties") {
                let others = (property.database?.orderedProperties ?? []).filter { $0.uuid != property.uuid }
                insertRow(String(localized: "Name"), glyph: .type, insert: "prop(\"\(String(localized: "Name"))\")")
                ForEach(others) { other in
                    insertRow(other.name, glyph: other.type.glyph, insert: "prop(\"\(other.name)\")")
                }
            }
            Section {
                ForEach(FormulaHelp.all) { help in
                    Button { insert(help.insert) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: help.signature)
                                .font(.system(.subheadline, design: .monospaced).weight(.medium))
                                .foregroundStyle(Theme.ink)
                            Text(help.summary)
                                .font(.jfSecondary)
                                .foregroundStyle(Theme.graphite)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                }
            } header: {
                Text("Functions")
            } footer: {
                Text("Operators: + - * / ^, comparisons like >= and ==, and, or, not.")
            }
        }
        .jfGroupedBackground()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    repository.setFormula(source.trimmingCharacters(in: .whitespacesAndNewlines), of: property)
                    dismiss()
                }
            }
        }
        .onAppear {
            source = property.settings.formula ?? ""
            isFocused = true
        }
    }

    @ViewBuilder
    private var preview: some View {
        if source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text("For example: if(prop(\"Grade\") >= 5, \"Pass\", \"Fail\")")
        } else if let row {
            let result = repository.evaluateFormula(source, in: row, for: property)
            if let error = result.error {
                Label { Text(error.message) } icon: { GlyphIcon(.function, size: Theme.Icon.xs) }
                    .foregroundStyle(Theme.overdue)
            } else {
                HStack(spacing: Theme.Space.xs) {
                    Text("For “\(row.displayTitle)”:")
                    Text(verbatim: result.isEmpty ? "—" : result.display(yes: String(localized: "Yes"), no: String(localized: "No")))
                        .foregroundStyle(Theme.ink)
                        .fontWeight(.semibold)
                }
            }
        } else {
            Text("Add a row to see the result.")
        }
    }

    private func insertRow(_ name: String, glyph: Glyph, insert text: String) -> some View {
        Button { insert(text) } label: {
            Label { Text(verbatim: name).foregroundStyle(Theme.ink) } icon: { GlyphIcon(glyph, size: Theme.Icon.m).foregroundStyle(Theme.graphite) }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
    }

    /// Puts text where the caret is (at the end when there is none).
    private func insert(_ text: String) {
        if let selection, case .selection(let range) = selection.indices {
            let lower = range.lowerBound, upper = range.upperBound
            if lower >= source.startIndex, upper <= source.endIndex {
                let offset = source.distance(from: source.startIndex, to: lower) + text.count
                source.replaceSubrange(lower..<upper, with: text)
                let caret = source.index(source.startIndex, offsetBy: min(offset, source.count))
                self.selection = TextSelection(insertionPoint: caret)
                isFocused = true
                return
            }
        }
        source += (source.isEmpty || source.hasSuffix(" ") || source.hasSuffix("(") ? "" : " ") + text
        isFocused = true
    }
}

/// One function in the formula editor's list.
struct FormulaHelp: Identifiable {
    let signature: String
    let summary: LocalizedStringKey
    let insert: String
    var id: String { signature }

    static let all: [FormulaHelp] = [
        .init(signature: "if(test, yes, no)", summary: "One value or another, depending on a test.", insert: "if("),
        .init(signature: "ifs(test, value, …, otherwise)", summary: "The value of the first test that holds.", insert: "ifs("),
        .init(signature: "and(a, b) · or(a, b) · not(a)", summary: "Combine tests.", insert: "and("),
        .init(signature: "empty(value)", summary: "Whether a value is blank.", insert: "empty("),
        .init(signature: "round(number, places)", summary: "Rounds, to a number of decimals.", insert: "round("),
        .init(signature: "sum(…) · average(…) · min(…) · max(…)", summary: "Add up, average or pick the extremes.", insert: "sum("),
        .init(signature: "floor · ceil · abs · sqrt · pow · mod", summary: "Other arithmetic.", insert: "abs("),
        .init(signature: "today() · now()", summary: "Today's date, or this moment.", insert: "today()"),
        .init(signature: "dateBetween(a, b, \"days\")", summary: "Time from b to a, in days, weeks, months or years.", insert: "dateBetween("),
        .init(signature: "dateAdd(date, 1, \"weeks\")", summary: "A date moved forward (dateSubtract moves it back).", insert: "dateAdd("),
        .init(signature: "year · month · day · weekday", summary: "Parts of a date (weekday: 1 is Monday).", insert: "month("),
        .init(signature: "formatDate(date, \"d MMM\")", summary: "A date written the way you want.", insert: "formatDate("),
        .init(signature: "concat(a, b) · join(list, \", \")", summary: "Put texts together.", insert: "concat("),
        .init(signature: "contains(text, \"word\")", summary: "Whether a text or list has something.", insert: "contains("),
        .init(signature: "length · lower · upper · trim", summary: "Count letters or change their case.", insert: "length("),
        .init(signature: "replace(text, old, new) · replaceAll", summary: "Swap words.", insert: "replaceAll("),
        .init(signature: "slice(text, start, end)", summary: "Part of a text.", insert: "slice("),
        .init(signature: "format(value) · toNumber(text)", summary: "Turn values into text or numbers.", insert: "format("),
    ]
}

extension FormulaError {
    /// What went wrong, for the person writing the formula.
    var message: LocalizedStringKey {
        switch self {
        case .empty: "Write a formula."
        case .unexpectedEnd: "The formula ends too soon: a bracket or value is missing."
        case .unexpected(let text): "“\(text)” isn't expected there."
        case .unclosedText: "A text in quotes isn't closed."
        case .unknownFunction(let name): "There's no function called “\(name)”."
        case .unknownProperty(let name): "There's no property called “\(name)”."
        case .wrongArguments(let name): "“\(name)” got the wrong values."
        case .divisionByZero: "Division by zero."
        case .notANumber: "A number was expected."
        case .unknownUnit(let unit): "“\(unit)” isn't a unit of time (days, weeks, months, years…)."
        case .circular(let name): "“\(name)” ends up using itself."
        }
    }
}

/// Which relation, which property of its rows and how to summarise them.
private struct RollupSettings: View {
    let property: PropertyDefinition
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    private var repository: PageRepository { PageRepository(context: modelContext) }

    var body: some View {
        let relations = (property.database?.orderedProperties ?? []).filter { $0.type == .relation }
        let config = property.settings.rollup
        let relation = config.flatMap { current in relations.first { $0.uuid == current.relation } } ?? relations.first
        let target = relation.flatMap(repository.relationTarget(of:))
        let targetProperties = target?.orderedProperties ?? []
        let chosenProperty = config?.property ?? DatabaseField.title
        let targetType = targetProperties.first { $0.uuid == chosenProperty }?.type
        let functions = RollupFunction.available(for: chosenProperty == DatabaseField.title ? nil : targetType)
        Form {
            if relations.isEmpty {
                Section {
                    Text("A rollup summarises the rows a relation points to. Add a relation to this database first.")
                        .foregroundStyle(Theme.graphite)
                }
            } else if let relation {
                Section {
                    Picker("Relation", selection: Binding(
                        get: { relation.uuid },
                        set: { id in save(RollupConfig(relation: id, property: DatabaseField.title, function: .count)) }
                    )) {
                        ForEach(relations) { Text($0.name).tag($0.uuid) }
                    }
                    Picker("Property", selection: Binding(
                        get: { chosenProperty },
                        set: { id in
                            let type = targetProperties.first { $0.uuid == id }?.type
                            let allowed = RollupFunction.available(for: id == DatabaseField.title ? nil : type)
                            let function = config?.function ?? .count
                            save(RollupConfig(relation: relation.uuid, property: id, function: allowed.contains(function) ? function : .count))
                        }
                    )) {
                        Text("Name").tag(DatabaseField.title)
                        ForEach(targetProperties.filter { $0.uuid != property.uuid }) { Text($0.name).tag($0.uuid) }
                    }
                    Picker("Calculate", selection: Binding(
                        get: { config?.function ?? .count },
                        set: { function in save(RollupConfig(relation: relation.uuid, property: chosenProperty, function: function)) }
                    )) {
                        ForEach(functions, id: \.self) { Text($0.title).tag($0) }
                    }
                } footer: {
                    if let host = target?.hostPage {
                        Text("Summarises the rows of “\(host.displayTitle)” linked by \(relation.name).")
                    }
                }
            }
        }
        .jfGroupedBackground()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .onAppear {
            // A new rollup starts on the first relation, counting.
            if config == nil, let relation {
                save(RollupConfig(relation: relation.uuid, property: DatabaseField.title, function: .count))
            }
        }
    }

    private func save(_ config: RollupConfig) {
        repository.setRollup(config, of: property)
    }
}

/// The database a relation points to.
private struct RelationSettings: View {
    let property: PropertyDefinition
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    private var repository: PageRepository { PageRepository(context: modelContext) }

    var body: some View {
        Form {
            Section {
                Picker("Database", selection: Binding(
                    get: { property.settings.relationTarget },
                    set: { id in
                        if let id, let page = repository.page(with: id) { repository.setRelationTarget(page, of: property) }
                    }
                )) {
                    Text("Choose…").tag(UUID?.none)
                    ForEach(repository.databasePages()) { page in
                        Text(page.displayTitle).tag(UUID?.some(page.uuid))
                    }
                }
            } footer: {
                Text("Changing the database clears the rows already linked.")
            }
        }
        .jfGroupedBackground()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
    }
}

/// The letters before an ID's number.
private struct IDSettings: View {
    let property: PropertyDefinition
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var prefix = ""

    var body: some View {
        Form {
            Section {
                TextField("Prefix", text: $prefix)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.characters)
                    #endif
            } footer: {
                let cleaned = prefix.trimmingCharacters(in: .whitespaces).uppercased()
                Text("Each row gets the next number, for good: \(cleaned.isEmpty ? "12" : cleaned + "-12").")
            }
        }
        .jfGroupedBackground()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    PageRepository(context: modelContext).setIDPrefix(prefix, of: property)
                    dismiss()
                }
            }
        }
        .onAppear { prefix = property.settings.idPrefix ?? "" }
    }
}

extension RollupFunction {
    var title: LocalizedStringKey {
        switch self {
        case .showOriginal: "Show Original"
        case .count: "Count All"
        case .countValues: "Count Values"
        case .countUnique: "Count Unique"
        case .countEmpty: "Count Empty"
        case .sum: "Sum"
        case .average: "Average"
        case .median: "Median"
        case .min: "Min"
        case .max: "Max"
        case .range: "Range"
        case .earliest: "Earliest Date"
        case .latest: "Latest Date"
        case .percentChecked: "Percent Checked"
        case .percentNotChecked: "Percent Not Checked"
        case .percentEmpty: "Percent Empty"
        case .percentNotEmpty: "Percent Not Empty"
        case .percentDone: "Percent Done"
        }
    }
}
