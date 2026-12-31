import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI

/// All the properties: which ones the view shows, in what order, and what each one is.
struct FieldsSheet: View {
    let model: DatabaseModel
    let view: ViewDefinition
    @State private var editing: PropertyDefinition?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(model.database.orderedProperties) { property in
                        let isHidden = view.settings.hidden.contains(property.uuid)
                        HStack(spacing: Theme.Space.m) {
                            Button { editing = property } label: {
                                HStack(spacing: Theme.Space.m) {
                                    GlyphIcon(property.type.glyph, size: 18, weight: GlyphStroke.control).foregroundStyle(Theme.graphite)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(verbatim: property.name).foregroundStyle(isHidden ? Theme.graphite : Theme.ink)
                                        Text(property.type.title).font(.footnote).foregroundStyle(Theme.graphite)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            Toggle("Show", isOn: Binding(get: { !isHidden }, set: { shown in
                                model.update(view) { config in
                                    config.hidden.removeAll { $0 == property.uuid }
                                    if !shown { config.hidden.append(property.uuid) }
                                }
                            }))
                            .labelsHidden()
                            .tint(Theme.accent)
                        }
                    }
                    .onMove { from, to in
                        let properties = model.database.orderedProperties
                        guard let index = from.first else { return }
                        model.repository.moveProperty(properties[index], before: to < properties.count ? properties[to] : nil)
                    }
                    AddPropertyMenu(database: model.database, onAdd: { editing = $0 }) {
                        Label("Add a Property", glyph: .plus).foregroundStyle(Theme.accent)
                    }
                } footer: {
                    Text("Hold one to move it. Hidden ones stay on every row; this view just doesn't show them.")
                }
                .listRowBackground(Theme.paper)
            }
            .jfGroupedBackground()
            .navigationTitle(Text("Properties"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .sheetClose()
            // One property is one step further in the same sheet, not another on top.
            .navigationDestination(item: $editing) { FieldEditor(model: model, property: $0) }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

/// One property in a sheet of its own, from the grid.
struct FieldSheet: View {
    let model: DatabaseModel
    let property: PropertyDefinition

    var body: some View {
        NavigationStack { FieldEditor(model: model, property: property).sheetClose() }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
    }
}

/// One property: its name, what kind it is, how its numbers look and its choices.
private struct FieldEditor: View {
    let model: DatabaseModel
    let property: PropertyDefinition
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var editing: PropertyOption?
    @State private var newOption = ""
    @State private var showsMore = false
    @State private var isDeleting = false

    private var look: NumberLook { property.settings.number ?? NumberLook(.plain) }
    private var hasOptions: Bool { [.select, .status, .multiSelect].contains(property.type) }

    var body: some View {
            Form {
                Group {
                    Section {
                        TextField("Name", text: $name)
                        if PageRepository.convertibleKinds.contains(property.type) {
                            Picker(selection: Binding(get: { property.type }, set: convert)) {
                                ForEach(PageRepository.convertibleKinds, id: \.self) { type in Label(type.title, glyph: type.glyph).tag(type) }
                            } label: { Text("Type") }
                        } else {
                            LabeledContent("Type") { Text(property.type.title) }
                        }
                        if [.formula, .rollup, .relation, .uniqueID].contains(property.type) {
                            Button("Settings…") { showsMore = true }
                        }
                    } footer: {
                        if PageRepository.convertibleKinds.contains(property.type) { Text("Changing the type reads what's written again. Undo takes it back.") }
                    }
                    if property.type == .number { numberSection }
                    if hasOptions { optionsSection }
                    Section { Button("Delete Property", role: .destructive) { isDeleting = true } }
                }
                .listRowBackground(Theme.paper)
            }
            .jfGroupedBackground()
            .navigationTitle(Text(verbatim: name.isEmpty ? property.name : name))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        .onAppear { name = property.name }
        .onDisappear { saveName() }
        .sheet(item: $editing) { OptionEditor(model: model, property: property, option: $0) }
        .sheet(isPresented: $showsMore) { PropertySettingsSheet(property: property) }
        .confirmationDialog("Delete this property?", isPresented: $isDeleting, titleVisibility: .visible) {
            Button("Delete Property", role: .destructive) {
                Sounds.delete()
                dismiss()
                withAnimation(Theme.Motion.quick) { model.repository.deleteProperty(property) }
            }
        } message: {
            Text("What's written in it goes from every row. This can't be undone.")
        }
    }

    private func saveName() {
        let new = name.trimmingCharacters(in: .whitespaces)
        guard !property.isDeleted, !new.isEmpty, new != property.name else { return }
        model.repository.renameProperty(property, to: new)
    }

    private func convert(_ type: PropertyType) {
        guard type != property.type else { return }
        model.change(model.database.liveRows, property: property) {
            model.repository.convert(property, to: type, names: .localized)
            return []
        }
    }

    // MARK: Numbers

    private func setLook(_ change: (inout NumberLook) -> Void) {
        var next = look
        change(&next)
        withAnimation(Theme.Motion.quick) { model.repository.setNumberLook(next == NumberLook(.plain) ? nil : next, of: property) }
    }

    private var numberSection: some View {
        Section("Looks Like") {
            ForEach(NumberLook.Style.allCases, id: \.self) { style in
                Button { setLook { look in
                    look.style = style
                    if style == .currency, look.currency == nil { look.currency = Locale.current.currency?.identifier ?? "EUR" }
                } } label: {
                    HStack {
                        Text(style.title).foregroundStyle(Theme.ink)
                        Spacer()
                        NumberFace(value: style == .stars ? 4 : style == .bar ? (look.top ?? 100) * 0.65 : 45, look: example(style), size: 14)
                        GlyphIcon(.check, size: 17, weight: 2).foregroundStyle(Theme.accent).opacity(look.style == style ? 1 : 0)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(look.style == style ? .isSelected : [])
            }
            if look.style == .currency {
                Picker("Currency", selection: Binding(get: { look.currency ?? "EUR" }, set: { code in setLook { $0.currency = code } })) {
                    ForEach(currencies, id: \.self) { code in Text(verbatim: "\(code) · \(Locale.current.localizedString(forCurrencyCode: code) ?? code)").tag(code) }
                }
            }
            if look.style == .bar {
                LabeledContent("Full At") {
                    TextField("100", value: Binding(get: { look.top ?? 100 }, set: { top in setLook { $0.top = top > 0 ? top : nil } }), format: .number)
                        .multilineTextAlignment(.trailing)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                }
            }
        }
    }

    private func example(_ style: NumberLook.Style) -> NumberLook {
        NumberLook(style, currency: look.currency ?? Locale.current.currency?.identifier ?? "EUR", decimals: style == .currency ? 0 : nil, top: look.top)
    }

    private var currencies: [String] {
        var codes = ["EUR", "USD", "GBP", "MXN", "COP", "ARS", "CLP", "PEN"]
        for own in [look.currency, Locale.current.currency?.identifier].compactMap({ $0 }) where !codes.contains(own) { codes.insert(own, at: 0) }
        return codes
    }

    // MARK: Choices

    private var optionsSection: some View {
        Section {
            ForEach(property.settings.options) { option in
                Button { editing = option } label: {
                    HStack {
                        OptionChip(option: option, isStatus: property.type == .status)
                        Spacer()
                        GlyphIcon(.chevronRight, size: 14, weight: GlyphStroke.control).foregroundStyle(Theme.graphite)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            .onMove { from, to in
                var config = property.settings
                config.options.move(fromOffsets: from, toOffset: to)
                property.settings = config
                model.page.updatedAt = .now
            }
            TextField("New option", text: $newOption)
                .onSubmit {
                    let text = newOption.trimmingCharacters(in: .whitespaces)
                    if !text.isEmpty { withAnimation(Theme.Motion.quick) { _ = model.repository.addOption(text, to: property) } }
                    newOption = ""
                }
        } header: {
            Text("Options")
        } footer: {
            Text("Hold one to move it: boards and sorting follow this order.")
        }
    }
}

extension NumberLook.Style {
    var title: LocalizedStringKey {
        switch self {
        case .plain: "Number"
        case .currency: "Money"
        case .percent: "Percent"
        case .bar: "Bar"
        case .stars: "Stars"
        }
    }
}
