import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI

/// A number the way its property draws it: money, a share, a bar that fills up or stars.
struct NumberFace: View {
    let value: Double
    let look: NumberLook
    var size: CGFloat = 13

    var body: some View {
        switch look.style {
        case .bar:
            HStack(spacing: 6) {
                Capsule().fill(Theme.well)
                    .frame(width: 56, height: 6)
                    .overlay(alignment: .leading) {
                        Capsule().fill(OptionColor.blue.chart.gradient).frame(width: max(56 * look.share(value), value > 0 ? 6 : 0))
                    }
                Text(verbatim: look.text(value)).font(.system(size: size - 1)).monospacedDigit().foregroundStyle(Theme.ink2)
            }
            .accessibilityElement(children: .combine)
        case .stars:
            HStack(spacing: 1) {
                ForEach(1...5, id: \.self) { star in
                    Image(systemName: Double(star) <= value + 0.25 ? "star.fill" : "star")
                        .font(.system(size: size - 1))
                        .foregroundStyle(Double(star) <= value + 0.25 ? OptionColor.yellow.chart : Theme.graphite.opacity(0.35))
                }
            }
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: look.text(value)))
        default:
            Text(verbatim: look.text(value)).font(.system(size: size)).monospacedDigit().foregroundStyle(Theme.ink)
        }
    }
}

/// A property ready to draw many times: its settings read once.
struct DatabaseColumn: Identifiable {
    let property: PropertyDefinition
    let config: PropertyConfig
    let type: PropertyType
    let width: CGFloat
    var id: UUID { property.uuid }

    /// Narrower than in a page's table, so a phone shows a third column.
    static func usual(_ type: PropertyType) -> CGFloat {
        switch type {
        case .checkbox: 90
        case .number, .date: 116
        case .select, .status, .uniqueID: 128
        case .text, .url, .multiSelect: 170
        default: type.columnWidth
        }
    }

    init(_ property: PropertyDefinition, view: ViewConfig? = nil) {
        self.property = property
        config = property.settings
        type = property.type
        width = view?.widths?[property.uuid.uuidString].map { CGFloat($0) } ?? Self.usual(property.type)
    }
}

/// What a table cell shows. Light on purpose: a table draws hundreds of them.
struct CellFace: View {
    let column: DatabaseColumn
    let row: Page
    let value: CellValue
    var lines = 1
    /// A day gone by in a row with a status that isn't done.
    var isLate = false

    var body: some View {
        switch column.type {
        case .text: words(value.text)
        case .url: words(value.url, color: Theme.accent)
        case .number:
            if let number = value.number {
                NumberFace(value: number, look: column.config.number ?? NumberLook(.plain), size: 14)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: isRight ? .trailing : .leading)
            }
        case .date:
            if let date = value.date {
                Text(verbatim: Self.day(date) + (value.dateEnd.map { " → " + Self.day($0) } ?? ""))
                    .font(.system(size: Theme.Size.label)).lineLimit(1)
                    .foregroundStyle(isLate ? Theme.overdue : Theme.ink)
            }
        case .checkbox:
            ZStack {
                RoundedRectangle(cornerRadius: Theme.Radius.small)
                    .strokeBorder(value.bool ? Theme.accent : Theme.graphite.opacity(0.5), lineWidth: 1.5)
                    .background(value.bool ? Theme.accent : .clear, in: .rect(cornerRadius: Theme.Radius.small))
                if value.bool { GlyphIcon(.check, size: 13, weight: 2.4).foregroundStyle(Theme.onAccent) }
            }
            .frame(width: 20, height: 20)
        case .select, .status, .multiSelect:
            HStack(spacing: 4) {
                ForEach(value.optionIDs.compactMap(column.config.option)) { OptionChip(option: $0, isStatus: column.type == .status).fixedSize() }
            }
        case .createdTime, .editedTime:
            if let date = value.date {
                Text(date, format: .written.day().month(.abbreviated).hour().minute()).font(.system(size: Theme.Size.label)).foregroundStyle(Theme.graphite).lineLimit(1)
            }
        case .uniqueID:
            Text(verbatim: value.text).font(.system(size: Theme.Size.label, design: .rounded)).monospacedDigit().foregroundStyle(Theme.graphite).lineLimit(1)
        case .person, .relation, .formula, .rollup:
            // These open their own pickers and settings.
            PropertyValueEditor(property: column.property, row: row, compact: true)
        }
    }

    private var isRight: Bool { ![.bar, .stars].contains(column.config.number?.style) }

    private func words(_ text: String, color: Color = Theme.ink) -> some View {
        Text(verbatim: text).font(.system(size: Theme.Size.label)).foregroundStyle(color).lineLimit(lines).multilineTextAlignment(.leading)
    }

    static func day(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return String(localized: "Today") }
        if calendar.isDateInTomorrow(date) { return String(localized: "Tomorrow") }
        if calendar.isDate(date, equalTo: .now, toGranularity: .year) { return date.formatted(.written.day().month(.abbreviated)) }
        return date.formatted(.written.day().month(.abbreviated).year())
    }
}

// MARK: - Choosing a value

/// What a cell that isn't typed asks for: a choice or a day, for one row or for many.
struct ValueRequest: Identifiable {
    let property: PropertyDefinition
    let rows: [Page]
    var id: UUID { property.uuid }
}

struct ValueSheet: View {
    let model: DatabaseModel
    let request: ValueRequest
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var editing: PropertyOption?

    private var property: PropertyDefinition { request.property }
    /// What it shows as chosen: the one row's value, or nothing yet for many.
    private var value: CellValue {
        guard let first = request.rows.first else { return CellValue() }
        let value = model.repository.value(of: property, in: first)
        return request.rows.allSatisfy { model.repository.value(of: property, in: $0) == value } ? value : CellValue()
    }

    var body: some View {
        NavigationStack {
            Group {
                if property.type == .date { dates } else { choices }
            }
            .background(Theme.page)
            .navigationTitle(Text(verbatim: property.name))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents(property.type == .date ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
        .sheet(item: $editing) { OptionEditor(model: model, property: property, option: $0) }
    }

    private func set(_ change: (inout CellValue) -> Void) {
        var next = value
        change(&next)
        model.set(next, for: property, in: request.rows)
    }

    // MARK: Choices

    private var choices: some View {
        let options = property.settings.options
        let text = query.trimmingCharacters(in: .whitespaces)
        let shown = text.isEmpty ? options : options.filter { $0.name.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Theme.Space.s) {
                    GlyphIcon(.searchSoft, size: 17, weight: GlyphStroke.control).foregroundStyle(Theme.graphite)
                    TextField("Find or create", text: $query)
                        .textFieldStyle(.plain)
                        .submitLabel(.done)
                        .onSubmit { if let only = shown.first, shown.count == 1 { choose(only) } else { create(text) } }
                }
                .padding(.horizontal, Theme.Space.m)
                .frame(height: 42)
                .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.control))
                .padding(.bottom, Theme.Space.s)
                if !text.isEmpty, !options.contains(where: { $0.name.localizedCaseInsensitiveCompare(text) == .orderedSame }) {
                    Button { create(text) } label: {
                        line { GlyphIcon(.plus, size: 17, weight: GlyphStroke.control).foregroundStyle(Theme.accent); Text("Create “\(text)”").foregroundStyle(Theme.accent) }
                    }
                }
                if property.type == .status, text.isEmpty {
                    ForEach(StatusGroup.allCases, id: \.self) { group in
                        let inside = shown.filter { ($0.group ?? .toDo) == group }
                        if !inside.isEmpty {
                            Text(group.title).font(.footnote.weight(.semibold)).foregroundStyle(Theme.graphite).padding(.top, Theme.Space.m)
                            ForEach(inside) { choice($0) }
                        }
                    }
                } else {
                    ForEach(shown) { choice($0) }
                }
                if !value.optionIDs.isEmpty, text.isEmpty {
                    Button { set { $0.optionIDs = [] }; if property.type != .multiSelect { dismiss() } } label: {
                        line { GlyphIcon(.eraser, size: 17, weight: GlyphStroke.control); Text("Clear") }.foregroundStyle(Theme.graphite)
                    }
                }
            }
            .buttonStyle(.pressable)
            .padding(Theme.Space.l)
        }
    }

    private func line<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: Theme.Space.s) { content(); Spacer(minLength: 0) }
            .font(.system(size: Theme.Size.control))
            .frame(minHeight: 46)
            .contentShape(.rect)
    }

    private func choice(_ option: PropertyOption) -> some View {
        HStack(spacing: 0) {
            Button { choose(option) } label: {
                line {
                    OptionChip(option: option, isStatus: property.type == .status)
                    if value.optionIDs.contains(option.id) { GlyphIcon(.check, size: 18, weight: 2).foregroundStyle(Theme.accent) }
                }
            }
            Button { editing = option } label: {
                GlyphIcon(.moreHorizontal, size: 18, weight: GlyphStroke.control).foregroundStyle(Theme.graphite)
                    .frame(width: 44, height: 46).contentShape(.rect)
            }
            .accessibilityLabel(Text("Edit Option"))
        }
        .overlay(alignment: .bottom) { Theme.line.opacity(0.6).frame(height: 0.5) }
    }

    private func choose(_ option: PropertyOption) {
        if property.type == .multiSelect {
            set { value in
                if value.optionIDs.contains(option.id) { value.optionIDs.removeAll { $0 == option.id } } else { value.optionIDs.append(option.id) }
            }
            query = ""
        } else {
            set { $0.optionIDs = [option.id] }
            dismiss()
        }
    }

    private func create(_ name: String) {
        guard !name.isEmpty else { return }
        choose(model.repository.addOption(name, to: property))
    }

    // MARK: Days

    private var dates: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        func after(_ days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: today) ?? today }
        return ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                HStack(spacing: Theme.Space.s) {
                    quick("Today", today)
                    quick("Tomorrow", after(1))
                    quick("In a Week", after(7))
                    Button { set { $0.date = nil; $0.dateEnd = nil }; dismiss() } label: { pill("No Date", isOn: false) }
                }
                DatePicker("Date", selection: Binding(get: { value.date ?? .now }, set: { day in
                    set { $0.date = calendar.startOfDay(for: day) }
                }), displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                Toggle("End Date", isOn: Binding(get: { value.dateEnd != nil }, set: { on in
                    set { next in
                        let start = next.date ?? today
                        next.date = start
                        next.dateEnd = on ? calendar.date(byAdding: .day, value: 1, to: start) : nil
                    }
                }))
                .tint(Theme.accent)
                if let end = value.dateEnd {
                    DatePicker("Ends", selection: Binding(get: { end }, set: { day in set { $0.dateEnd = day } }), in: (value.date ?? .distantPast)..., displayedComponents: .date)
                }
            }
            .padding(Theme.Space.l)
        }
    }

    private func quick(_ name: LocalizedStringKey, _ day: Date) -> some View {
        Button { set { $0.date = day }; dismiss() } label: { pill(name, isOn: value.date.map { Calendar.current.isDate($0, inSameDayAs: day) } ?? false) }
    }

    private func pill(_ name: LocalizedStringKey, isOn: Bool) -> some View {
        Text(name)
            .font(.system(size: Theme.Size.label, weight: .medium))
            .foregroundStyle(isOn ? Theme.onAccent : Theme.ink)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background(isOn ? Theme.accent : Theme.paper, in: .capsule)
    }
}

/// A choice's name, colour and, for a status, what it means.
struct OptionEditor: View {
    let model: DatabaseModel
    let property: PropertyDefinition
    @State var option: PropertyOption
    @Environment(\.dismiss) private var dismiss
    @State private var isDeleting = false

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section { TextField("Name", text: $option.name) }
                    Section("Color") {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: Theme.Space.m) {
                            ForEach(OptionColor.allCases, id: \.self) { color in
                                Button { option.color = color } label: {
                                    Circle().fill(color.fill)
                                        .overlay { Circle().strokeBorder(option.color == color ? Theme.accent : color.chart.opacity(0.4), lineWidth: option.color == color ? 2.5 : 1) }
                                        .frame(width: 38, height: 38)
                                }
                                .accessibilityLabel(Text(color.name))
                                .accessibilityAddTraits(option.color == color ? .isSelected : [])
                            }
                        }
                        .buttonStyle(.plain)
                        .padding(.vertical, Theme.Space.xs)
                    }
                    if property.type == .status {
                        Section {
                            Picker("Means", selection: Binding(get: { option.group ?? .toDo }, set: { option.group = $0 })) {
                                ForEach(StatusGroup.allCases, id: \.self) { Text($0.title).tag($0) }
                            }
                        }
                    }
                    Section { Button("Delete Option", role: .destructive) { isDeleting = true } }
                }
                .listRowBackground(Theme.paper)
            }
            .jfGroupedBackground()
            .navigationTitle(Text("Option"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        option.name = option.name.trimmingCharacters(in: .whitespaces)
                        if !option.name.isEmpty { withAnimation(Theme.Motion.quick) { model.repository.updateOption(option, in: property) } }
                        dismiss()
                    }
                }
            }
            .confirmationDialog("Delete this option?", isPresented: $isDeleting, titleVisibility: .visible) {
                Button("Delete Option", role: .destructive) {
                    // One step to undo, the rows that had it included.
                    model.change(model.database.liveRows, property: property) { model.repository.deleteOption(option, from: property); return [] }
                    dismiss()
                }
            } message: {
                Text("Rows that have it are left without it.")
            }
        }
        .presentationDetents([.medium, .large])
    }
}
