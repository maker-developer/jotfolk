import Foundation

// Home is a board of widgets: which ones, how big, in what order and what each shows. This is
// the part without a screen: what's kept, where each one goes, which one a smart widget puts on
// top, and the figures read from a spreadsheet or a database.

/// One widget on Home.
public struct HomeWidget: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case smart, today, calendar, agent, recent, page, folder, favorites, jot, assistant, data, result, progress, countdown
    }

    /// As on the iPhone: a square, a wide one, a big square, and on iPad a very wide one.
    public enum Size: String, Codable, CaseIterable, Sendable {
        case small, medium, large, extraLarge

        public var columns: Int {
            switch self {
            case .small: 1
            case .medium, .large: 2
            case .extraLarge: 4
            }
        }
        public var rows: Int {
            switch self {
            case .small, .medium: 1
            case .large, .extraLarge: 2
            }
        }
    }

    /// What a figure does with the numbers of a column.
    public enum Measure: String, Codable, CaseIterable, Sendable { case sum, average, count, highest, lowest, last }

    public var id: UUID
    public var kind: Kind
    public var size: Size
    /// The gouache it's painted with; none is paper.
    public var paint: String?
    /// The page, folder, agent or code block it shows; none is the latest of its kind.
    public var target: UUID?
    /// A countdown's name.
    public var title: String?
    /// A countdown's day.
    public var day: DueDay?
    /// The data a figure reads, by name, and its column.
    public var source: String?
    public var column: String?
    public var measure: Measure?

    public init(id: UUID = UUID(), kind: Kind, size: Size, paint: String? = nil, target: UUID? = nil, title: String? = nil, day: DueDay? = nil,
                source: String? = nil, column: String? = nil, measure: Measure? = nil) {
        self.id = id
        self.kind = kind
        self.size = size
        self.paint = paint
        self.target = target
        self.title = title
        self.day = day
        self.source = source
        self.column = column
        self.measure = measure
    }
}

extension HomeWidget.Kind {
    /// The sizes it's drawn in; the first is how it's added.
    public var sizes: [HomeWidget.Size] {
        switch self {
        case .smart, .today, .agent, .recent, .folder, .calendar: [.medium, .small, .large, .extraLarge]
        case .page, .data, .result: [.small, .medium, .large]
        case .favorites, .progress: [.small, .medium, .large]
        case .jot, .assistant, .countdown: [.small, .medium]
        }
    }
}

/// Home, as it's kept.
public struct HomeBoard: Codable, Equatable, Sendable {
    public var widgets: [HomeWidget]
    /// The agents that were given their own widget once: one the person removed stays removed.
    public var placedAgents: [UUID] = []

    public init(widgets: [HomeWidget], placedAgents: [UUID] = []) {
        self.widgets = widgets
        self.placedAgents = placedAgents
    }

    private struct Lenient: Decodable {
        var widget: HomeWidget?
        init(from decoder: any Decoder) throws { widget = try? HomeWidget(from: decoder) }
    }

    /// A widget this version doesn't know is left out, not the whole board.
    public init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        widgets = try box.decode([Lenient].self, forKey: .widgets).compactMap(\.widget)
        placedAgents = try box.decodeIfPresent([UUID].self, forKey: .placedAgents) ?? []
    }

    /// Gives each agent with a card its own Agent widget, the first time it has one: it takes
    /// over an Agent widget that shows no one in particular, or comes in after the other agents'.
    public mutating func place(agents: [UUID]) {
        for agent in agents where !placedAgents.contains(agent) {
            placedAgents.append(agent)
            if widgets.contains(where: { $0.kind == .agent && $0.target == agent }) { continue }
            if let free = widgets.firstIndex(where: { $0.kind == .agent && $0.target == nil }) {
                widgets[free].target = agent
                continue
            }
            let after = widgets.lastIndex { $0.kind == .agent }.map { $0 + 1 } ?? min(2, widgets.count)
            widgets.insert(HomeWidget(kind: .agent, size: .medium, target: agent), at: after)
        }
    }

    /// What Home starts with.
    public static let start = HomeBoard(widgets: [
        HomeWidget(kind: .today, size: .medium),
        HomeWidget(kind: .calendar, size: .small, paint: "coral"),
        HomeWidget(kind: .progress, size: .small),
        HomeWidget(kind: .recent, size: .medium),
        HomeWidget(kind: .agent, size: .large),
        HomeWidget(kind: .favorites, size: .small),
        HomeWidget(kind: .jot, size: .small, paint: "honey"),
    ])

    public mutating func move(_ id: UUID, to index: Int) {
        guard let from = widgets.firstIndex(where: { $0.id == id }) else { return }
        let widget = widgets.remove(at: from)
        widgets.insert(widget, at: min(max(index, 0), widgets.count))
    }
}

// MARK: - Where each one goes

public struct HomeCell: Equatable, Sendable {
    public var column: Int
    public var row: Int
    public var columns: Int
    public var rows: Int
}

public enum HomeLayout {
    /// Each widget in the first gap it fits, in order, on a board this many squares wide.
    public static func place(_ sizes: [HomeWidget.Size], columns: Int) -> [HomeCell] {
        let columns = max(columns, 2)
        var taken: [[Bool]] = []
        func isFree(_ row: Int, _ column: Int, _ width: Int, _ height: Int) -> Bool {
            for y in row..<(row + height) where y < taken.count {
                for x in column..<(column + width) where taken[y][x] { return false }
            }
            return true
        }
        return sizes.map { size in
            // A very wide one is a big square where it doesn't fit.
            let width = min(size.columns, columns >= 4 ? columns : 2), height = size.rows
            var row = 0
            while true {
                for column in 0...(columns - width) where isFree(row, column, width, height) {
                    while taken.count < row + height { taken.append(Array(repeating: false, count: columns)) }
                    for y in row..<(row + height) { for x in column..<(column + width) { taken[y][x] = true } }
                    return HomeCell(column: column, row: row, columns: width, rows: height)
                }
                row += 1
            }
        }
    }
}

// MARK: - What a smart widget shows first

/// What's going on right now, for a smart widget to choose by.
public struct HomeMoment: Equatable, Sendable {
    public var hour: Int
    public var late = 0
    public var dueToday = 0
    public var doneToday = 0
    /// Tasks in the week ahead.
    public var ahead = 0
    /// Minutes since an agent last left something.
    public var agentMinutes: Int?
    /// Minutes since a page was last written in.
    public var pageMinutes: Int?
    public var hasWrittenToday = false
    public var favorites = 0

    public init(hour: Int) { self.hour = hour }

    /// The kinds worth showing now, the most useful first.
    public var ranking: [HomeWidget.Kind] {
        var scores: [(HomeWidget.Kind, Double)] = []
        // Time runs out: what's late or still to do today counts for more as the day goes by.
        if late + dueToday > 0 {
            scores.append((.today, 50 + Double(min(late, 5)) * 6 + (hour >= 16 ? 14 : 0) + (hour < 6 ? -30 : 0)))
        } else if doneToday > 0 {
            scores.append((.today, 24))
        }
        if let agentMinutes { scores.append((.agent, agentMinutes < 180 ? 66 : agentMinutes < 720 ? 46 : 20)) }
        // The week is planned in the morning, and again at night.
        scores.append((.calendar, (ahead > 0 ? 28 : 10) + (hour < 10 || hour >= 20 ? 14 : 0)))
        // Something left half written a while ago.
        if let pageMinutes { scores.append((.recent, pageMinutes < 90 ? 54 : pageMinutes < 1440 ? 32 : 18)) }
        scores.append((.progress, hour >= 20 ? (hasWrittenToday ? 44 : 38) : 12))
        if favorites > 0 { scores.append((.favorites, 15)) }
        return scores.enumerated().sorted { ($0.element.1, -$0.offset) > ($1.element.1, -$1.offset) }.map(\.element.0)
    }
}

// MARK: - Figures

public enum HomeFigure {
    /// The columns of a table that hold numbers, in order.
    public static func columns(_ table: SheetTable) -> [String] {
        table.columns.indices.filter { !numbers(table, $0).isEmpty }.map { table.columns[$0] }
    }

    /// One figure out of a column (counting needs none).
    public static func value(_ table: SheetTable, column: String?, measure: HomeWidget.Measure) -> Double? {
        if measure == .count { return Double(filled(table).count) }
        guard let index = place(table, column) else { return nil }
        let numbers = numbers(table, index)
        guard !numbers.isEmpty else { return nil }
        switch measure {
        case .sum: return numbers.reduce(0, +)
        case .average: return numbers.reduce(0, +) / Double(numbers.count)
        case .highest: return numbers.max()
        case .lowest: return numbers.min()
        case .last: return numbers.last
        case .count: return Double(numbers.count)
        }
    }

    /// The column drawn along its rows: named by the first column of words, repeated names
    /// added up, and only the last `limit`.
    public static func points(_ table: SheetTable, column: String?, limit: Int) -> [(label: String, value: Double)] {
        guard let index = place(table, column) else { return [] }
        let name = table.columns.indices.first { column in
            column != index && table.rows.contains { if column < $0.count, case .text(let text) = $0[column] { !text.isEmpty } else { false } }
        }
        var points: [(label: String, value: Double)] = []
        for (place, row) in table.rows.enumerated() {
            guard let value = number(row, index) else { continue }
            var label = "\(place + 1)"
            if let name, name < row.count, case .text(let text) = row[name], !text.isEmpty { label = text }
            if let same = points.firstIndex(where: { $0.label == label }) { points[same].value += value } else { points.append((label, value)) }
        }
        return Array(points.suffix(limit))
    }

    private static func place(_ table: SheetTable, _ column: String?) -> Int? {
        if let column, let index = table.columns.firstIndex(of: column) { return index }
        return column == nil ? table.columns.indices.last { !numbers(table, $0).isEmpty } : nil
    }

    private static func filled(_ table: SheetTable) -> [[SheetValue]] { table.rows.filter { $0.contains { $0 != .empty } } }

    private static func number(_ row: [SheetValue], _ index: Int) -> Double? {
        guard index < row.count, case .number(let value) = row[index], value.isFinite else { return nil }
        return value
    }

    private static func numbers(_ table: SheetTable, _ index: Int) -> [Double] { table.rows.compactMap { number($0, index) } }
}
