import Charts
import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI
import SwiftData

/// Rows counted (or a number added up) per group of a property, as bars or a donut. Every
/// group is named next to its mark, so nothing depends on telling colours apart.
struct DatabaseChart: View {
    let database: Database
    let view: ViewDefinition
    let rows: [Page]
    let onOpen: (Page) -> Void
    @Environment(\.modelContext) private var modelContext
    @State private var selectedAngle: Double?

    private var repository: PageRepository { PageRepository(context: modelContext) }

    /// One group of rows and what it adds up to.
    struct Slice: Identifiable {
        let id: String
        let name: String
        let value: Double
        let color: Color
    }

    private var valueProperty: PropertyDefinition? {
        view.settings.chartValue.flatMap(database.property).flatMap { Self.canMeasure($0.type) ? $0 : nil }
    }

    static func canMeasure(_ type: PropertyType) -> Bool {
        [.number, .formula, .rollup].contains(type)
    }

    var body: some View {
        if let grouping = view.grouping(in: database) {
            let slices = slices(by: grouping)
            let total = totalValue(slices)
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                header(total: total)
                if slices.allSatisfy({ $0.value == 0 }) {
                    Text("Nothing to count yet.")
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else if (view.settings.chartStyle ?? .bars) == .donut {
                    donut(slices, total: total)
                } else {
                    bars(slices)
                }
            }
            .padding(Theme.Space.m)
            .background(Theme.paper.opacity(0.5), in: .rect(cornerRadius: Theme.Radius.card))
        } else {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text("A chart counts rows by a status, select, checkbox or date property.")
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                let candidates = database.orderedProperties.filter { DatabaseGrouping.canGroup(by: $0.type) }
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

    private func group(by property: PropertyDefinition) {
        var config = view.settings
        config.groupBy = property.uuid
        repository.setSettings(config, of: view)
    }

    // MARK: Data

    private func slices(by grouping: PropertyDefinition) -> [Slice] {
        let dates = view.settings.dateGrouping ?? .month
        let measure = valueProperty
        let isPercent = measure?.settings.rollup?.function.isPercent == true
        let groups = repository.grouped(rows, by: grouping, dates: dates)
        var fallback = 0
        return groups.compactMap { group in
            let value: Double = if let measure {
                repository.calculate(
                    RollupFunction.chartMeasure(for: measure.type, isPercent: isPercent),
                    of: measure.uuid, in: group.rows, database: database
                ).number ?? 0
            } else {
                Double(group.rows.count)
            }
            // Rows without a value only show when there are some.
            if group.key == .none, group.rows.isEmpty { return nil }
            let name: String
            let color: Color
            switch group.key {
            case .option(let id):
                let option = grouping.settings.options.first { $0.id == id }
                name = option?.name ?? ""
                color = option?.color.chart ?? OptionColor.gray.chart
            case .checked(let checked):
                name = String(localized: checked ? "Checked" : "Unchecked")
                color = checked ? OptionColor.green.chart : OptionColor.gray.chart
            case .date(let date):
                name = GroupHeader.title(of: date, dates: dates)
                // Dates have no colour of their own: they take the fixed order, skipping gray.
                let order = OptionColor.allCases.filter { $0 != .gray }
                color = order[fallback % order.count].chart
                fallback += 1
            case .none:
                name = String(localized: "No \(grouping.name)")
                color = OptionColor.gray.chart
            }
            return Slice(id: group.key.id, name: name, value: value, color: color)
        }
    }

    private func totalValue(_ slices: [Slice]) -> Double {
        let isPercent = valueProperty?.settings.rollup?.function.isPercent == true
        let values = slices.map(\.value)
        guard isPercent else { return values.reduce(0, +) }
        return values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }

    private func format(_ value: Double) -> String {
        if valueProperty?.settings.rollup?.function.isPercent == true {
            return (value / 100).formatted(.percent.precision(.fractionLength(0)))
        }
        return FormulaValue.format(value)
    }

    // MARK: Header

    private func header(total: Double) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(format(total))
                    .font(.jfHeading2.monospacedDigit())
                    .foregroundStyle(Theme.ink)
                    .contentTransition(.numericText())
                Text(valueProperty.map { $0.name } ?? String(localized: "Rows"))
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
            }
            Spacer(minLength: 0)
            Picker("Chart", selection: Binding(
                get: { view.settings.chartStyle ?? .bars },
                set: { style in
                    var config = view.settings
                    config.chartStyle = style == .bars ? nil : style
                    withAnimation(Theme.Motion.standard) { repository.setSettings(config, of: view) }
                }
            )) {
                ForEach(ChartStyle.allCases, id: \.self) { style in
                    Label(style.title, glyph: style.glyph).tag(style)
                }
            }
            .pickerStyle(.segmented)
            .labelStyle(.iconOnly)
            .labelsHidden()
            .fixedSize()
        }
    }

    // MARK: Bars

    /// Horizontal bars: long names fit on a phone, and each bar carries its value.
    private func bars(_ slices: [Slice]) -> some View {
        Chart(slices) { slice in
            BarMark(
                x: .value("Value", slice.value),
                y: .value("Group", slice.name),
                height: .fixed(18)
            )
            .foregroundStyle(slice.color)
            .cornerRadius(4)
            .annotation(position: .trailing, spacing: 6) {
                Text(format(slice.value))
                    .font(.jfLabel.monospacedDigit())
                    .foregroundStyle(Theme.ink2)
            }
            .accessibilityLabel(slice.name)
            .accessibilityValue(format(slice.value))
        }
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(position: .leading) { _ in
                AxisValueLabel()
                    .font(.jfLabel)
                    .foregroundStyle(Theme.ink2)
            }
        }
        // Room for the value after the longest bar.
        .chartXScale(domain: 0...(max(slices.map(\.value).max() ?? 1, 1) * 1.18))
        .frame(height: CGFloat(slices.count) * 34 + 8)
    }

    // MARK: Donut

    private func donut(_ slices: [Slice], total: Double) -> some View {
        let shown = slices.filter { $0.value > 0 }
        let selected = selectedSlice(in: shown)
        let sum = shown.reduce(0) { $0 + $1.value }
        return VStack(spacing: Theme.Space.m) {
            Chart(shown) { slice in
                SectorMark(
                    angle: .value("Value", slice.value),
                    innerRadius: .ratio(0.64),
                    angularInset: 1.5
                )
                .cornerRadius(4)
                .foregroundStyle(slice.color)
                .opacity(selected == nil || selected?.id == slice.id ? 1 : 0.35)
                .accessibilityLabel(slice.name)
                .accessibilityValue(format(slice.value))
            }
            .chartAngleSelection(value: $selectedAngle)
            .chartBackground { _ in
                VStack(spacing: 2) {
                    Text(format(selected?.value ?? total))
                        .font(.jfHeading2.monospacedDigit())
                        .foregroundStyle(Theme.ink)
                        .contentTransition(.numericText())
                    Text(selected?.name ?? String(localized: "Total"))
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(1)
                }
                .padding(.horizontal, Theme.Space.xl)
            }
            .frame(height: 200)
            .animation(Theme.Motion.quick, value: selected?.id)
            // The legend names every slice, with its value and share.
            VStack(spacing: 0) {
                ForEach(shown) { slice in
                    HStack(spacing: Theme.Space.s) {
                        RoundedRectangle(cornerRadius: Theme.Radius.mark)
                            .fill(slice.color)
                            .frame(width: 10, height: 10)
                        Text(slice.name)
                            .font(.jfSecondary)
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                        Spacer(minLength: Theme.Space.s)
                        Text(format(slice.value))
                            .font(.jfSecondary.monospacedDigit())
                            .foregroundStyle(Theme.ink2)
                        Text((sum > 0 ? slice.value / sum : 0).formatted(.percent.precision(.fractionLength(0))))
                            .font(.jfLabel.monospacedDigit())
                            .foregroundStyle(Theme.graphite)
                            .frame(minWidth: 40, alignment: .trailing)
                    }
                    .padding(.vertical, Theme.Space.rowCompact)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    /// The slice under the finger, from the angle the chart reports.
    private func selectedSlice(in slices: [Slice]) -> Slice? {
        guard let selectedAngle else { return nil }
        var running = 0.0
        for slice in slices {
            running += slice.value
            if selectedAngle <= running { return slice }
        }
        return nil
    }
}

extension ChartStyle {
    var title: LocalizedStringKey {
        switch self {
        case .bars: "Bars"
        case .donut: "Donut"
        }
    }

    var glyph: Glyph {
        switch self {
        case .bars: .barChart
        case .donut: .chartDonut
        }
    }
}

extension OptionColor {
    /// The colour of a chart mark: between the pale chip fill and the dark chip text, so marks
    /// stand out on the page in light and dark.
    var chart: Color {
        switch self {
        case .gray: .dynamic(light: 0x8F8B84, dark: 0x8C8780)
        case .brown: .dynamic(light: 0xA8703F, dark: 0xB07A50)
        case .orange: .dynamic(light: 0xE07B2E, dark: 0xD9823A)
        case .yellow: .dynamic(light: 0xC7A51A, dark: 0xBF9A22)
        case .green: .dynamic(light: 0x3E9A5A, dark: 0x4FA868)
        case .blue: .dynamic(light: 0x3F78D6, dark: 0x5A8FE6)
        case .purple: .dynamic(light: 0x8A5BC9, dark: 0x9C72DB)
        case .pink: .dynamic(light: 0xD0508F, dark: 0xD9649E)
        case .red: .dynamic(light: 0xD64A3F, dark: 0xDD5F52)
        }
    }
}
