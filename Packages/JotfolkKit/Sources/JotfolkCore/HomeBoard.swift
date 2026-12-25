import Foundation

// Home is a board of widgets: which ones, how big, in what order and what each shows. This is
// the part without a screen: what's kept, where each one goes, which one a smart widget puts on
// top, and the figures read from a spreadsheet or a database.

/// One widget on Home.
public struct HomeWidget: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case smart, today, calendar, agent, recent, page, folder, favorites, jot, assistant, data, result, progress, countdown, habit, focus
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
    /// What a figure is heading for.
    public var goal: Double?
    /// The minutes a focus lasts.
    public var minutes: Int?
    /// Whether a quick note is kept as a task.
    public var keepsTasks: Bool?
    /// A picture of the person's behind it, by the name of its file on this device.
    public var photo: String?
    public var lettering: Lettering?
    public var hidesTitle: Bool?
    /// The widgets under this one, when several share a place.
    public var under: [HomeWidget]?

    /// The hand a widget is written in; none is the app's own.
    public enum Lettering: String, Codable, CaseIterable, Sendable { case rounded, serif, mono }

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
        case .jot, .assistant, .countdown, .habit, .focus: [.small, .medium]
        }
    }
}

extension HomeWidget {
    /// Every widget in its place, the one in front first.
    public var pile: [HomeWidget] {
        var top = self
        top.under = nil
        return [top] + (under ?? [])
    }

    /// Several widgets in one place, all of its size.
    public init?(pile: [HomeWidget]) {
        guard var top = pile.first else { return nil }
        let rest = pile.dropFirst().flatMap(\.pile).map { widget in
            var widget = widget
            widget.size = top.size
            return widget
        }
        top.under = rest.isEmpty ? nil : rest
        self = top
    }

    /// Whether both can share a place: the same size, drawn by both kinds. A smart widget is
    /// already several.
    public func canPile(on other: HomeWidget) -> Bool {
        id != other.id && size == other.size && kind != .smart && other.kind != .smart && pile.count + other.pile.count <= 8
    }
}

/// Home, as it's kept.
public struct HomeBoard: Codable, Equatable, Sendable {
    public var widgets: [HomeWidget]
    /// The agents that were given their own widget once: one the person removed stays removed.
    public var placedAgents: [UUID] = []
    /// Which of the looks Home has had it was last put in order for.
    public private(set) var look = 2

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
        if try box.decodeIfPresent(Int.self, forKey: .look) ?? 1 < 2 { calm() }
    }

    /// Home says the day at its top now, so the painted day it used to start with goes, and with it
    /// the count of days beside it; its quick note is on white like the rest. Only what Home put
    /// there by itself and nobody has changed since: the person's own widgets aren't touched.
    private mutating func calm() {
        let isBare = { (one: HomeWidget) in one.under == nil && one.target == nil && one.photo == nil && one.lettering == nil && one.size == .small }
        if let day = widgets.firstIndex(where: { $0.kind == .calendar && $0.paint == "coral" && isBare($0) }) {
            if widgets.indices.contains(day + 1), widgets[day + 1].kind == .progress, widgets[day + 1].paint == nil, isBare(widgets[day + 1]) { widgets.remove(at: day + 1) }
            widgets.remove(at: day)
        }
        if let note = widgets.firstIndex(where: { $0.kind == .jot && $0.paint == "honey" && isBare($0) }) { widgets[note].paint = nil }
    }

    /// Gives each agent with a card its own Agent widget, the first time it has one: it takes
    /// over an Agent widget that shows no one in particular, or comes in after the other agents'.
    public mutating func place(agents: [UUID]) {
        for agent in agents where !placedAgents.contains(agent) {
            placedAgents.append(agent)
            if widgets.flatMap(\.pile).contains(where: { $0.kind == .agent && $0.target == agent }) { continue }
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
        HomeWidget(kind: .recent, size: .medium),
        HomeWidget(kind: .agent, size: .medium),
        HomeWidget(kind: .favorites, size: .small),
        HomeWidget(kind: .jot, size: .small),
    ])

    /// Boards to start from, for a life of one sort or another.
    public enum Ready: String, CaseIterable, Sendable { case study, work, personal }

    public static func ready(_ kind: Ready) -> HomeBoard {
        switch kind {
        case .study:
            HomeBoard(widgets: [
                HomeWidget(kind: .today, size: .medium),
                HomeWidget(kind: .focus, size: .small),
                HomeWidget(kind: .countdown, size: .small),
                HomeWidget(kind: .recent, size: .medium),
                HomeWidget(kind: .assistant, size: .medium),
                HomeWidget(kind: .progress, size: .medium),
                HomeWidget(kind: .calendar, size: .large),
            ])
        case .work:
            HomeBoard(widgets: [
                HomeWidget(kind: .today, size: .large),
                HomeWidget(kind: .calendar, size: .medium),
                HomeWidget(kind: .data, size: .small),
                HomeWidget(kind: .focus, size: .small),
                HomeWidget(kind: .agent, size: .large),
                HomeWidget(kind: .recent, size: .medium),
            ])
        case .personal:
            HomeBoard(widgets: [
                HomeWidget(kind: .calendar, size: .small),
                HomeWidget(kind: .habit, size: .small),
                HomeWidget(kind: .today, size: .medium),
                HomeWidget(kind: .jot, size: .medium),
                HomeWidget(kind: .favorites, size: .small),
                HomeWidget(kind: .countdown, size: .small),
                HomeWidget(kind: .progress, size: .medium),
            ])
        }
    }

    /// Changes a widget wherever it is, in front or under another.
    public mutating func update(_ widget: HomeWidget) {
        for index in widgets.indices {
            if widgets[index].id == widget.id {
                var changed = widget
                changed.under = widgets[index].under
                widgets[index] = changed
                return
            }
            if let place = widgets[index].under?.firstIndex(where: { $0.id == widget.id }) {
                widgets[index].under?[place] = widget
                return
            }
        }
    }

    /// A widget wherever it is.
    public func widget(_ id: UUID) -> HomeWidget? {
        widgets.lazy.flatMap(\.pile).first { $0.id == id }
    }

    /// Puts a widget on another's place, in front.
    public mutating func pile(_ id: UUID, on other: UUID) {
        guard let from = widgets.firstIndex(where: { $0.id == id }), let to = widgets.firstIndex(where: { $0.id == other }),
              widgets[from].canPile(on: widgets[to]), let made = HomeWidget(pile: widgets[from].pile + widgets[to].pile) else { return }
        widgets[to] = made
        widgets.remove(at: from)
    }

    /// Gives each widget of a pile a place of its own again.
    public mutating func spread(_ id: UUID) {
        guard let index = widgets.firstIndex(where: { $0.id == id }) else { return }
        widgets.replaceSubrange(index...index, with: widgets[index].pile)
    }

    /// Takes a widget off, alone: what was under it stays.
    public mutating func remove(_ id: UUID) {
        for index in widgets.indices {
            let pile = widgets[index].pile
            guard pile.contains(where: { $0.id == id }) else { continue }
            if let left = HomeWidget(pile: pile.filter { $0.id != id }) { widgets[index] = left } else { widgets.remove(at: index) }
            return
        }
    }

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

// MARK: - Habits

/// The days something was done.
public enum HabitTrail {
    /// Days in a row up to today, or up to yesterday while today isn't done yet.
    public static func streak(_ days: Set<DueDay>, today: DueDay) -> Int {
        var day = days.contains(today) ? today : today.adding(days: -1)
        var count = 0
        while days.contains(day) {
            count += 1
            day = day.adding(days: -1)
        }
        return count
    }

    /// The most days in a row there have been.
    public static func best(_ days: Set<DueDay>) -> Int {
        days.filter { !days.contains($0.adding(days: -1)) }.map { first in
            var day = first, count = 0
            while days.contains(day) {
                count += 1
                day = day.adding(days: 1)
            }
            return count
        }.max() ?? 0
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
