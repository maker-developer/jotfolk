import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI
import SwiftData

// MARK: - Groups

extension GroupKey {
    /// A stable id, for remembering which groups are folded.
    var id: String {
        switch self {
        case .none: "none"
        case .option(let id): "option-\(id)"
        case .checked(let checked): checked ? "checked" : "unchecked"
        case .date(let date): "date-\(Int(date.timeIntervalSince1970))"
        }
    }

    /// The value a row added to this group gets.
    func value(for property: PropertyDefinition) -> CellValue? {
        switch self {
        case .none: nil
        case .option(let id): CellValue(optionIDs: [id])
        case .checked(let checked): CellValue(bool: checked)
        case .date(let date): property.type == .date ? CellValue(date: date) : nil
        }
    }
}

/// The top of a group of rows: what they share, how many there are, and a fold arrow.
struct GroupHeader: View {
    let key: GroupKey
    let property: PropertyDefinition
    let dates: DateGrouping
    let count: Int
    let isFolded: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: Theme.Space.xs) {
                GlyphIcon(.chevronRight, size: Theme.Icon.xs)
                    .rotationEffect(.degrees(isFolded ? 0 : 90))
                    .foregroundStyle(Theme.graphite)
                    .frame(width: 18)
                label
                Text("\(count)")
                    .font(.jfLabel)
                    .monospacedDigit()
                    .foregroundStyle(Theme.graphite)
                Spacer(minLength: 0)
            }
            .padding(.vertical, Theme.Space.xs)
            .padding(.horizontal, Theme.Space.xxs)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityValue(Text(isFolded ? "Collapsed" : "Expanded"))
    }

    @ViewBuilder
    private var label: some View {
        switch key {
        case .option(let id):
            if let option = property.settings.options.first(where: { $0.id == id }) {
                OptionChip(option: option, isStatus: property.type == .status, isPerson: property.type == .person)
            }
        case .checked(let checked):
            Label {
                Text(checked ? "Checked" : "Unchecked")
            } icon: {
                GlyphIcon(checked ? .checkSquare : .minus, size: Theme.Icon.xs)
            }
            .font(.jfLabel)
            .foregroundStyle(Theme.ink2)
        case .date(let date):
            Text(Self.title(of: date, dates: dates))
                .font(.jfLabel)
                .foregroundStyle(Theme.ink2)
        case .none:
            Text("No \(property.name)")
                .font(.jfLabel)
                .foregroundStyle(Theme.graphite)
        }
    }

    static func title(of date: Date, dates: DateGrouping) -> String {
        let calendar = Calendar.current
        switch dates {
        case .day:
            if calendar.isDateInToday(date) { return String(localized: "Today") }
            if calendar.isDateInTomorrow(date) { return String(localized: "Tomorrow") }
            if calendar.isDateInYesterday(date) { return String(localized: "Yesterday") }
            return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
        case .week:
            if calendar.isDate(date, equalTo: .now, toGranularity: .weekOfYear) { return String(localized: "This Week") }
            return String(localized: "Week of \(date.formatted(.dateTime.day().month(.abbreviated)))")
        case .month:
            return date.formatted(.dateTime.month(.wide).year())
        case .year:
            return date.formatted(.dateTime.year())
        }
    }
}

extension ViewDefinition {
    /// The property a table or list is grouped by, when it can be.
    func grouping(in database: Database) -> PropertyDefinition? {
        guard let property = settings.groupBy.flatMap(database.property),
              DatabaseGrouping.canGroup(by: property.type) else { return nil }
        return property
    }
}

// MARK: - Calculations

extension RollupFunction {
    /// The calculations a column's footer offers.
    static func calculations(for type: PropertyType?) -> [RollupFunction] {
        available(for: type).filter { $0 != .showOriginal }
    }

    /// The short name in front of a footer's result.
    var shortTitle: LocalizedStringKey {
        switch self {
        case .showOriginal: "Show Original"
        case .count: "Count"
        case .countValues: "Values"
        case .countUnique: "Unique"
        case .countEmpty: "Empty"
        case .sum: "Sum"
        case .average: "Average"
        case .median: "Median"
        case .min: "Min"
        case .max: "Max"
        case .range: "Range"
        case .earliest: "Earliest"
        case .latest: "Latest"
        case .percentChecked: "Checked"
        case .percentNotChecked: "Unchecked"
        case .percentEmpty: "Empty"
        case .percentNotEmpty: "Not Empty"
        case .percentDone: "Done"
        }
    }

    /// The result as the footer shows it. `percentColumn`: the column itself holds shares out
    /// of 100 (a percent rollup), so its averages and sums are shares too.
    func text(of result: FormulaValue, percentColumn: Bool = false) -> String {
        let keepsUnit: Set<RollupFunction> = [.sum, .average, .median, .min, .max, .range]
        if isPercent || (percentColumn && keepsUnit.contains(self)), let number = result.number {
            return (number / 100).formatted(.percent.precision(.fractionLength(0...1)))
        }
        if result.isEmpty { return "—" }
        return result.display()
    }
}

/// A column's footer in a table: its calculation and result, or a faint "Calculate" to pick
/// one. The choice is the view's, so every group shows the same calculations.
struct CalculationCell: View {
    let database: Database
    let view: ViewDefinition?
    /// The property id, or `DatabaseField.title`.
    let column: UUID
    let type: PropertyType?
    let rows: [Page]
    let width: CGFloat
    @Environment(\.modelContext) private var modelContext

    private var repository: PageRepository { PageRepository(context: modelContext) }

    /// What a money or share column adds up to, drawn like its numbers.
    private func money(_ result: FormulaValue, _ function: RollupFunction) -> String? {
        guard let look = database.property(column)?.settings.number, look.style == .currency || look.style == .percent,
              [.sum, .average, .median, .min, .max, .range].contains(function), case .number(let number) = result else { return nil }
        return look.text(number)
    }

    var body: some View {
        let function = view?.settings.calculation(for: column)
        Menu {
            Button { set(nil) } label: {
                Label("None", glyph: function == nil ? .check : .minus)
            }
            Divider()
            ForEach(RollupFunction.calculations(for: type), id: \.self) { option in
                Button { set(option) } label: {
                    if option == function { Label(option.title, glyph: .check) } else { Text(option.title) }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Spacer(minLength: 0)
                if let function {
                    Text(function.shortTitle)
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                    let percent = database.property(column)?.settings.rollup?.function.isPercent == true
                    let result = repository.calculate(function, of: column, in: rows, database: database)
                    Text(verbatim: money(result, function) ?? function.text(of: result, percentColumn: percent))
                        .font(.jfSecondary.monospacedDigit())
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .layoutPriority(1)
                } else {
                    Text("Calculate")
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite.opacity(0.55))
                }
            }
            .padding(.horizontal, Theme.Space.s)
            .frame(width: width, height: 32, alignment: .trailing)
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.pressable)
        .disabled(view == nil)
        .accessibilityLabel(Text("Calculate"))
    }

    private func set(_ function: RollupFunction?) {
        guard let view else { return }
        var config = view.settings
        config.setCalculation(function, for: column)
        withAnimation(Theme.Motion.quick) { repository.setSettings(config, of: view) }
    }
}
