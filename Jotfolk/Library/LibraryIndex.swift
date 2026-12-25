import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// What Projects knows about every page, read once for the whole screen, and what it keeps on this
// device about how it's seen.

/// What a page holds, all the way down.
struct PageFact {
    let page: Page
    var isFolder = false
    var isProject = false
    /// The pages right inside, in the order they were put in.
    var inside: [Page] = []
    /// When it, or anything in it, was last written in.
    var last: Date
    var done = 0
    var late = 0
    /// What's still to do in it, what has a day first.
    var tasks: [Block] = []
    /// The first of them from today on.
    var next: (block: Block, day: DueDay)?

    var open: Int { tasks.count }

    /// `saysLate` for whoever hears it: on screen a red dot says there's something overdue.
    func line(today: DueDay, saysLate: Bool = true) -> FolderLine {
        FolderLine(late: saysLate ? late : 0, next: next.map { (CalendarTaskRow.text(of: $0.block), $0.day) }, open: open, pages: inside.count, last: last, today: today)
    }

    /// Its line, aloud, with how many pages it has.
    func spoken(today: DueDay) -> Text {
        let pages = Text("\(inside.count) pages")
        switch line(today: today) {
        case .late(let count): return Text("\(Text("\(count) overdue")), \(pages)")
        case .next(let title, let day): return Text("\(Text(verbatim: "\(title), \(DueFormat.label(for: day, today: today))")), \(pages)")
        case .open(let count): return Text("\(Text("\(count) to do")), \(pages)")
        case .pages: return pages
        }
    }
}

struct LibraryIndex {
    var facts: [UUID: PageFact] = [:]
    var today = DueDay.today()
    /// Another whenever something in it changed.
    var stamp = 0

    subscript(_ page: Page) -> PageFact { facts[page.uuid] ?? PageFact(page: page, last: page.updatedAt) }

    @MainActor
    static func make(pages: [Page], todos: [Block], today: DueDay) -> LibraryIndex {
        var index = LibraryIndex(today: today)
        let live = pages.filter { $0.kind != .row }
        let inside = Dictionary(grouping: live.filter { $0.parent != nil }, by: { $0.parent!.uuid }).mapValues { $0.sorted(by: Page.siblingOrder) }
        for page in live {
            var fact = PageFact(page: page, last: page.updatedAt)
            fact.inside = inside[page.uuid] ?? []
            if page.kind == .document, page.mark.isFolder || !fact.inside.isEmpty {
                fact.isProject = page.isCodeProject
                fact.isFolder = !fact.isProject
            }
            index.facts[page.uuid] = fact
        }
        /// The page and everything it's in, up to the top.
        func way(up page: Page) -> [UUID] {
            var way: [UUID] = [], next: Page? = page
            while let current = next, way.count < 60 {
                way.append(current.uuid)
                next = current.parent ?? current.rowOf?.hostPage
            }
            return way
        }
        for page in live {
            for id in way(up: page).dropFirst() where (index.facts[id]?.last ?? .distantFuture) < page.updatedAt { index.facts[id]?.last = page.updatedAt }
        }
        // Its day is read from its payload: once each, not at every comparison.
        var open: [(block: Block, due: DueDay?, key: String, way: [UUID])] = []
        for block in todos {
            guard let page = block.page, page.trashedAt == nil, !page.isTemplate else { continue }
            let up = way(up: page)
            if block.isChecked { for id in up { index.facts[id]?.done += 1 } } else { open.append((block, block.dueDay, block.sortKey, up)) }
        }
        let far = DueDay(year: 9999, month: 1, day: 1)
        open.sort { ($0.due ?? far, $0.key) < ($1.due ?? far, $1.key) }
        for item in open {
            for id in item.way {
                index.facts[id]?.tasks.append(item.block)
                guard let due = item.due else { continue }
                if due < today { index.facts[id]?.late += 1 } else if index.facts[id]?.next == nil { index.facts[id]?.next = (item.block, due) }
            }
        }
        return index
    }

    /// Every page as a search sees it.
    @MainActor
    func searchable(rows: [Page]) -> [LibraryFact] {
        let sync = AccountSpaces.shared.current?.sync, week = Date.now.addingTimeInterval(-7 * 86_400)
        func above(_ page: Page) -> [UUID] {
            var way: [UUID] = [], next = page.parent ?? page.rowOf?.hostPage
            while let current = next, way.count < 60 {
                way.append(current.uuid)
                next = current.parent ?? current.rowOf?.hostPage
            }
            return way
        }
        let pages = facts.values.map { fact in
            let page = fact.page
            var kinds: Set<LibraryFilter> = []
            if page.isFavorite { kinds.insert(.favorites) }
            if page.updatedAt > week { kinds.insert(.week) }
            if page.kind == .database { kinds.insert(.databases) }
            if fact.isProject || page.fileType != nil { kinds.insert(.code) }
            if fact.tasks.contains(where: { $0.page?.uuid == page.uuid }) {
                kinds.insert(.tasks)
                if fact.tasks.contains(where: { $0.page?.uuid == page.uuid && ($0.dueDay.map { $0 < today } ?? false) }) { kinds.insert(.late) }
            }
            switch page.madeAs {
            case .sheet: kinds.insert(.sheets)
            case .paper: kinds.insert(.papers)
            case .deck: kinds.insert(.decks)
            case .meeting: kinds.insert(.meetings)
            case .drawing: kinds.insert(.drawings)
            case .checklist: kinds.insert(.checklists)
            default: break
            }
            if sync?.share(of: page) != nil { kinds.insert(.shared) }
            return LibraryFact(id: page.uuid, title: page.displayTitle, text: page.plainTextCache, above: above(page), kinds: kinds, edited: page.updatedAt)
        }
        return pages + rows.compactMap { row in
            guard let host = row.rowOf?.hostPage, host.trashedAt == nil, !row.isTemplate else { return nil }
            return LibraryFact(id: row.uuid, title: row.displayTitle, text: row.plainTextCache, above: above(row), kinds: [], edited: row.updatedAt, isRow: true)
        }
    }
}

/// Reads the index again only when something it says has changed.
@MainActor
final class LibraryReader {
    private var signature = 0
    private var index = LibraryIndex()
    /// What the folders that fill themselves hold, while nothing changes.
    private var searchable: [LibraryFact]?
    private var answers: [(query: LibraryQuery, ids: [UUID])] = []

    /// What a search finds, best first. Rows of databases stay in their database.
    func pages(_ query: LibraryQuery) -> [Page] {
        if let kept = answers.first(where: { $0.query == query }) { return kept.ids.compactMap { index.facts[$0]?.page } }
        let all = searchable ?? index.searchable(rows: [])
        searchable = all
        let ids = query.matches(all)
        answers.append((query, ids))
        return ids.compactMap { index.facts[$0]?.page }
    }

    func read(pages: [Page], todos: [Block]) -> LibraryIndex {
        let today = DueDay.today()
        var hasher = Hasher()
        hasher.combine(today)
        for page in pages {
            hasher.combine(page.uuid)
            hasher.combine(page.title)
            hasher.combine(page.icon)
            hasher.combine(page.sortKey)
            hasher.combine(page.isFavorite)
            hasher.combine(page.updatedAt)
            hasher.combine(page.parent?.uuid)
        }
        for block in todos {
            hasher.combine(block.uuid)
            hasher.combine(block.isChecked)
            hasher.combine(block.updatedAt)
        }
        let new = hasher.finalize()
        if new != signature {
            signature = new
            searchable = nil
            answers = []
            index = .make(pages: pages, todos: todos, today: today)
            index.stamp = new
        }
        return index
    }
}

// MARK: - What may be done with a page

/// What this account may do with a page: one others shared may be only to look at, and its top
/// stays where its owner put it.
struct PageRights {
    let canEdit: Bool
    let canMove: Bool

    /// The top of a project someone else shared.
    @MainActor
    static func isSharedRoot(_ page: Page) -> Bool {
        AccountSpaces.shared.current?.sync.share(of: page).map { !$0.isMine && $0.rootPage == page.uuid } ?? false
    }

    @MainActor
    init(_ page: Page) {
        let share = AccountSpaces.shared.current?.sync.share(of: page)
        let isSharedRoot = share.map { !$0.isMine && $0.rootPage == page.uuid } ?? false
        canEdit = share?.role.canEdit ?? true
        canMove = canEdit && !isSharedRoot
    }
}

// MARK: - What's kept

/// How each place is seen, the folders that fill themselves and the last searches, on this device
/// and for this account.
@MainActor
@Observable
final class LibraryStore {
    private static let key = "account.library"
    private static var made: (owner: String?, store: LibraryStore)?

    static var shared: LibraryStore {
        let owner = AccountSpaces.shared.current?.userID
        if let made, made.owner == owner { return made.store }
        let store = LibraryStore(defaults: AccountSpaces.shared.current?.defaults ?? .standard)
        made = (owner, store)
        return store
    }

    var kept: LibraryKept { didSet { if kept != oldValue { defaults.set(try? JSONEncoder().encode(kept), forKey: Self.key) } } }
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        kept = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(LibraryKept.self, from: $0) } ?? LibraryKept()
        // The order chosen before each place had its own.
        if kept.views["root"] == nil, let sort = defaults.string(forKey: "pages.sort") { kept.views["root"] = LibraryView(sort: sort) }
    }

    /// How a place is seen; one never touched, as Projects is.
    func view(_ place: UUID?) -> LibraryView {
        let root = kept.views["root"] ?? LibraryView()
        return place.flatMap { kept.views[$0.uuidString] } ?? root
    }

    func change(_ place: UUID?, _ edit: (inout LibraryView) -> Void) {
        var view = view(place)
        edit(&view)
        kept.views[place?.uuidString ?? "root"] = view
    }

    func binding(_ place: UUID?) -> Binding<LibraryView> {
        Binding(get: { self.view(place) }, set: { new in withAnimation(Theme.Motion.lively) { self.kept.views[place?.uuidString ?? "root"] = new } })
    }

    func saved(_ id: UUID) -> SavedFolder? { kept.saved.first { $0.id == id } }
}

extension LibraryView {
    var order: ProjectsSort {
        get { sort.flatMap(ProjectsSort.init(rawValue:)) ?? .manual }
        set { sort = newValue.rawValue }
    }

    @MainActor
    func sorted(_ pages: [Page], _ index: LibraryIndex) -> [Page] {
        let sorted = order.sorted(pages, index)
        return isReversed && order != .manual ? sorted.reversed() : sorted
    }
}

extension LibraryFilter {
    var title: LocalizedStringResource {
        switch self {
        case .tasks: "With Tasks"
        case .late: "Overdue"
        case .favorites: "Favorites"
        case .week: "This Week"
        case .checklists: "Checklists"
        case .papers: "Documents"
        case .decks: "Presentations"
        case .meetings: "Meetings"
        case .databases: "Databases"
        case .sheets: "Spreadsheets"
        case .drawings: "Drawings"
        case .code: "Code"
        case .shared: "Shared"
        }
    }

    var glyph: Glyph {
        switch self {
        case .tasks: .listTodo
        case .late: .alarm
        case .favorites: .star
        case .week: .calendar
        case .checklists: .checkSquare
        case .papers: .paperSheet
        case .decks: .slides
        case .meetings: .waveform
        case .databases: .layoutList
        case .sheets: .spreadsheet
        case .drawings: .penNib
        case .code: .code
        case .shared: .users
        }
    }
}
