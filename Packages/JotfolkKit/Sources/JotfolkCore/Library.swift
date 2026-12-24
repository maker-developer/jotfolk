import Foundation

// The Projects screen without a screen: what a folder says about what it holds, how its shelf is
// laid out and gone through by hand, what a search asks for, and what's kept of all that.

// MARK: - What a folder says

/// The one thing worth saying under a folder's name.
public enum FolderLine: Equatable, Sendable {
    case late(Int)
    case next(title: String, day: DueDay)
    case open(Int)
    case pages(Int, last: Date?)

    /// What's late first, then what's coming in two weeks, then what's left to do.
    public init(late: Int, next: (title: String, day: DueDay)?, open: Int, pages: Int, last: Date?, today: DueDay) {
        if late > 0 {
            self = .late(late)
        } else if let next, today.days(to: next.day) <= 14 {
            self = .next(title: next.title, day: next.day)
        } else if open > 0 {
            self = .open(open)
        } else {
            self = .pages(pages, last: last)
        }
    }
}

// MARK: - The shelf

public enum ShelfGrid {
    /// How many of at least this width fit side by side.
    public static func columns(width: Double, least: Double, gap: Double) -> Int {
        guard width > 0, least > 0 else { return 1 }
        return max(1, Int((width + gap) / (least + gap)))
    }

    public static func item(width: Double, columns: Int, gap: Double) -> Double {
        let columns = max(columns, 1)
        return ((width - Double(columns - 1) * gap) / Double(columns)).rounded(.down)
    }
}

/// Going across things with a finger to choose them: from where it began to where it is, each
/// turns to the other state, and going back leaves them as they were.
public enum SweepSelection {
    public static func select<ID: Hashable>(_ base: Set<ID>, in order: [ID], from start: ID, to end: ID) -> Set<ID> {
        guard let a = order.firstIndex(of: start), let b = order.firstIndex(of: end) else { return base }
        let range = Set(order[min(a, b)...max(a, b)])
        // The first one says whether it's choosing or letting go.
        return base.contains(start) ? base.subtracting(range) : base.union(range)
    }
}

/// Where what's carried would go, let go here.
public enum ShelfDrop: Equatable, Sendable {
    case into(UUID)
    /// Both become the first pages of a new folder.
    case join(UUID)
    case before(UUID)
    case after(UUID)

    public struct Spot: Equatable, Sendable {
        public enum Kind: Sendable { case folder, page, file }
        public var id: UUID
        public var kind: Kind
        public var x: Double, y: Double, width: Double, height: Double

        public init(id: UUID, kind: Kind, x: Double, y: Double, width: Double, height: Double) {
            self.id = id
            self.kind = kind
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }

        func contains(_ px: Double, _ py: Double, slack: Double = 0) -> Bool {
            px >= x - slack && px <= x + width + slack && py >= y - slack && py <= y + height + slack
        }
    }

    /// - Parameters:
    ///   - carried: what's in hand, which is never a place to drop.
    ///   - closed: places that take nothing (view only, or inside what's carried).
    ///   - holdsFolders: whether a folder is in hand: at the sides of another it goes beside it.
    ///   - canPlace: whether things can be put in order by hand here.
    public static func resolve(x: Double, y: Double, spots: [Spot], carried: Set<UUID>, closed: Set<UUID>, holdsFolders: Bool, canPlace: Bool) -> ShelfDrop? {
        guard let spot = spots.first(where: { $0.contains(x, y) }) ?? spots.first(where: { $0.contains(x, y, slack: 9) }), !carried.contains(spot.id) else { return nil }
        let across = spot.width > 0 ? (x - spot.x) / spot.width : 0.5, down = spot.height > 0 ? (y - spot.y) / spot.height : 0.5
        let takes = !closed.contains(spot.id)
        switch spot.kind {
        case .folder:
            if holdsFolders, canPlace {
                if across < 0.22 { return .before(spot.id) }
                if across > 0.78 { return .after(spot.id) }
            }
            return takes ? .into(spot.id) : nil
        case .page, .file:
            if !holdsFolders, spot.kind == .page, takes, (0.3...0.7).contains(down) || !canPlace { return .join(spot.id) }
            guard canPlace else { return nil }
            return down < 0.5 ? .before(spot.id) : .after(spot.id)
        }
    }
}

// MARK: - Search

/// What a page is, for looking it up.
public enum LibraryFilter: String, Codable, CaseIterable, Sendable {
    case tasks, late, favorites, week, checklists, papers, decks, meetings, databases, sheets, drawings, code, shared

    /// The ones that say what a page is: any of them will do. The rest all have to hold.
    public var isKind: Bool { [.checklists, .papers, .decks, .meetings, .databases, .sheets, .drawings, .code].contains(self) }
}

/// A page as a search sees it, free of the database.
public struct LibraryFact: Sendable, Equatable {
    public var id: UUID
    public var title: String
    public var text: String
    /// The pages it's under, the nearest first.
    public var above: [UUID]
    public var kinds: Set<LibraryFilter>
    public var edited: Date
    public var isRow: Bool

    public init(id: UUID, title: String, text: String, above: [UUID] = [], kinds: Set<LibraryFilter> = [], edited: Date, isRow: Bool = false) {
        self.id = id
        self.title = title
        self.text = text
        self.above = above
        self.kinds = kinds
        self.edited = edited
        self.isRow = isRow
    }
}

/// Words, what the pages have to be, and where to look.
public struct LibraryQuery: Codable, Equatable, Sendable {
    public var words: String
    public var filters: Set<LibraryFilter>
    public var place: UUID?

    public init(words: String = "", filters: Set<LibraryFilter> = [], place: UUID? = nil) {
        self.words = words
        self.filters = filters
        self.place = place
    }

    public var isEmpty: Bool { trimmed.isEmpty && filters.isEmpty && place == nil }
    public var trimmed: String { words.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// How well a page answers, or nil when it doesn't.
    public func score(_ fact: LibraryFact) -> Int? {
        if let place, !fact.above.contains(place) { return nil }
        let kinds = filters.filter(\.isKind)
        if !kinds.isEmpty, fact.kinds.isDisjoint(with: kinds) { return nil }
        if !filters.subtracting(kinds).isSubset(of: fact.kinds) { return nil }
        let query = trimmed
        guard !query.isEmpty else { return 0 }
        if let score = QuickOpenMatch.score(fact.title, query: query) { return score + 10 }
        let words = query.split(separator: " ")
        return words.allSatisfy { fact.text.localizedStandardContains($0) || fact.title.localizedStandardContains($0) } ? 1 : nil
    }

    /// The pages that answer, the best first and among equals the last edited.
    public func matches(_ facts: [LibraryFact]) -> [UUID] {
        facts.compactMap { fact in score(fact).map { (fact, $0) } }
            .sorted { ($0.1, $0.0.edited) > ($1.1, $1.0.edited) }
            .map(\.0.id)
    }
}

// MARK: - What's kept

/// How a place is seen: its order, how large its folders are, and its pages as rows or sheets.
public struct LibraryView: Codable, Equatable, Sendable {
    public enum Size: String, Codable, CaseIterable, Sendable { case small, normal, large }

    /// The order's name; none is the order of Projects.
    public var sort: String?
    public var isReversed: Bool
    public var size: Size
    public var showsSheets: Bool

    public init(sort: String? = nil, isReversed: Bool = false, size: Size = .normal, showsSheets: Bool = false) {
        self.sort = sort
        self.isReversed = isReversed
        self.size = size
        self.showsSheets = showsSheets
    }

    public init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        sort = try? box.decodeIfPresent(String.self, forKey: .sort)
        isReversed = (try? box.decodeIfPresent(Bool.self, forKey: .isReversed)) ?? false
        size = (try? box.decodeIfPresent(Size.self, forKey: .size)) ?? .normal
        showsSheets = (try? box.decodeIfPresent(Bool.self, forKey: .showsSheets)) ?? false
    }
}

/// A folder that fills itself: a search, dressed as a folder.
public struct SavedFolder: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    /// Its sign, paint and pattern, written as a page's.
    public var icon: String?
    public var query: LibraryQuery

    public init(id: UUID = UUID(), name: String, icon: String? = nil, query: LibraryQuery) {
        self.id = id
        self.name = name
        self.icon = icon
        self.query = query
    }
}

public struct LibraryKept: Codable, Equatable, Sendable {
    /// By place: a folder's id, or `root`.
    public var views: [String: LibraryView] = [:]
    public var saved: [SavedFolder] = []
    public var recent: [String] = []

    public init() {}

    private struct Lenient<T: Decodable>: Decodable {
        var value: T?
        init(from decoder: any Decoder) throws { value = try? T(from: decoder) }
    }

    /// What this version can't read is left out, not everything.
    public init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        views = (try? box.decodeIfPresent([String: LibraryView].self, forKey: .views)) ?? [:]
        saved = ((try? box.decodeIfPresent([Lenient<SavedFolder>].self, forKey: .saved)) ?? []).compactMap(\.value)
        recent = (try? box.decodeIfPresent([String].self, forKey: .recent)) ?? []
    }

    public mutating func remember(_ words: String) {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard words.count > 1 else { return }
        recent.removeAll { $0.localizedCaseInsensitiveCompare(words) == .orderedSame }
        recent.insert(words, at: 0)
        recent = Array(recent.prefix(6))
    }
}
