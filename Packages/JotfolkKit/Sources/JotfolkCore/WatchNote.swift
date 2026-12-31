import Foundation

/// What the person's agents see to by themselves: every time something happens, the one they told does
/// what they said, with the app open. The same on every device; they see it in the agent's details and
/// take it off there.
public struct WatchNote: SyncedNote {
    public enum Cause: String, Codable, CaseIterable, Sendable {
        /// A to-do whose day has gone by, and one that's just been ticked.
        case late = "late_task", done = "done_task"
        /// A row in a table, written in it or answered in its form; a page in a folder.
        case row = "new_row", page = "new_page"
        /// Something written in a page, in a row of a table or in a page of a folder.
        case change

        /// Those of a to-do can be about any of them; the rest are about somewhere.
        public var needsPlace: Bool { [.row, .page, .change].contains(self) }
    }

    public struct Watch: Codable, Equatable, Identifiable, Sendable {
        public var id: UUID
        /// Whose it is; none, Jot's.
        public var agent: UUID?
        public var cause: Cause
        /// The page, the folder or the page of the table it's about, and what that was called.
        public var place: UUID?
        public var name: String
        /// What it does then.
        public var order: String
        /// The person's own words when they asked for it: what they let it do goes by them.
        public var said: String
        public var date: Date

        public init(id: UUID = UUID(), agent: UUID?, cause: Cause, place: UUID?, name: String = "", order: String, said: String, date: Date = .now) {
            self.id = id
            self.agent = agent
            self.cause = cause
            self.place = place
            self.name = String(name.prefix(120))
            self.order = String(order.trimmingCharacters(in: .whitespacesAndNewlines).prefix(600))
            self.said = String(said.trimmingCharacters(in: .whitespacesAndNewlines).prefix(600))
            // In whole seconds, which every device reads the same.
            self.date = Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
        }

        /// How an AI names it.
        public var mark: String { String(id.uuidString.prefix(5)).lowercased() }
    }

    /// The device that sees to something every one of them can see.
    struct Claim: Codable, Equatable, Sendable {
        var device: String
        var at: Date
        func isBefore(_ other: Claim) -> Bool { (at, device) < (other.at, other.device) }
    }

    /// The oldest first.
    public private(set) var watches: [Watch] = []
    /// Those that went, so a device that still has them doesn't bring them back.
    private var erased: [UUID] = []
    private var claims: [String: Claim] = [:]
    public var changedAt = Date.distantPast

    public init() {}

    public static let recordID = UUID(uuid: (0x4A, 0x4F, 0x54, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, 4))

    public static let most = 24

    /// False when there's no room for more. The same thing asked again takes the place of the first.
    @discardableResult
    public mutating func add(_ watch: Watch) -> Bool {
        for same in watches where (same.agent, same.cause, same.place, same.order) == (watch.agent, watch.cause, watch.place, watch.order) { erase(same.id) }
        guard watches.count < Self.most else { return false }
        watches.append(watch)
        return true
    }

    public mutating func erase(_ id: UUID) {
        guard watches.contains(where: { $0.id == id }) else { return }
        watches.removeAll { $0.id == id }
        erased = Array((erased + [id]).suffix(200))
    }

    /// The agent isn't there any more, nor what it saw to.
    public mutating func eraseAll(of agent: UUID?) { watches(of: agent).forEach { erase($0.id) } }

    public func watches(of agent: UUID?) -> [Watch] { watches.filter { $0.agent == agent } }

    /// The one an AI means, by its mark.
    public func watch(_ reference: String) -> Watch? {
        let wanted = reference.trimmingCharacters(in: CharacterSet(charactersIn: "[]\"“”«» \n")).lowercased()
        return wanted.count < 4 ? nil : watches.first { $0.id.uuidString.lowercased().hasPrefix(wanted) }
    }

    // MARK: One device for each

    /// This device says it sees to them, unless another had said so.
    public mutating func claim(_ keys: [String], by device: String, at date: Date = .now) {
        for key in keys where claims[key] == nil { claims[key] = Claim(device: device, at: Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))) }
        if claims.count > 400 { claims = Dictionary(uniqueKeysWithValues: claims.sorted { $0.value.at > $1.value.at }.prefix(300).map { ($0.key, $0.value) }) }
    }

    public func isClaimed(_ key: String) -> Bool { claims[key] != nil }
    public func isClaimed(_ key: String, by device: String) -> Bool { claims[key]?.device == device }

    /// What each device has: what one took off is gone from the other, and the first to claim something
    /// has it.
    public func joined(with other: WatchNote) -> WatchNote {
        var both = other.changedAt > changedAt ? other : self
        both.erased = (erased + other.erased.filter { !erased.contains($0) }).suffix(200)
        let gone = Set(both.erased)
        var all: [UUID: Watch] = [:]
        for watch in watches + other.watches where !gone.contains(watch.id) { all[watch.id] = watch }
        both.watches = all.values.sorted { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }
        both.claims = claims.merging(other.claims) { $1.isBefore($0) ? $1 : $0 }
        // The same as one of them, it's that one: nothing new to tell.
        for one in [other, self] where one.watches == both.watches && Set(one.erased) == gone && one.claims == both.claims { return one }
        return both
    }
}

/// Why an agent has gone to work by itself: it travels with what it's asked, and its thread says it.
public struct WatchNews: Codable, Hashable, Sendable {
    public var cause: WatchNote.Cause
    /// Where it was, by its name, and where a touch goes.
    public var place: String?
    public var page: UUID?
    /// What it was, by name, the first of them.
    public var things: [String]
    public var count: Int
    /// All it's about, with the place: what it may change without asking.
    public var ids: [UUID]
    /// The person's own words when they asked for it.
    public var said: String

    public init(cause: WatchNote.Cause, place: String?, page: UUID?, things: [String], count: Int, ids: [UUID] = [], said: String) {
        self.cause = cause
        self.place = place.map { String($0.prefix(80)) }
        self.page = page
        self.things = things.prefix(3).map { String($0.prefix(80)) }
        self.count = max(count, 1)
        self.ids = ids
        self.said = said
    }

    /// What it answers when there was nothing to do: a dash, or something as short.
    public static func isNothing(_ words: String) -> Bool { words.count < 4 && words.allSatisfy { !$0.isLetter && !$0.isNumber } }

    var json: JSONValue? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return try? JSONValue(data: data)
    }

    init?(json: JSONValue?) {
        guard let data = try? json?.data(), let news = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        self = news
    }
}

/// What has happened and waits for its agent: not while the person is still at it, nor more often than
/// it should.
public struct WatchDesk: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Sendable {
        public var watch: UUID
        /// The to-do, the row or the page.
        public var thing: UUID
        public var touched: Date
        /// What it's claimed by, when every device sees it.
        public var key: String?
    }

    public enum State: Sendable { case ready, notYet, gone }

    private struct Turn: Codable, Equatable, Sendable { var agent: UUID?; var at: Date }

    /// How long they have to have left it for, and how often an agent goes by itself.
    public static let quiet: TimeInterval = 20, hourly = 5, daily = 12
    /// How many things go in one turn, and how many can wait.
    static let together = 20, most = 60

    public private(set) var items: [Item] = []
    private var turns: [Turn] = []

    public init() {}

    public mutating func notice(_ thing: UUID, for watch: UUID, key: String? = nil, at now: Date) {
        if let index = items.firstIndex(where: { $0.watch == watch && $0.thing == thing }) {
            items[index].touched = now
        } else if items.count(where: { $0.watch == watch }) < Self.most {
            items.append(Item(watch: watch, thing: thing, touched: now, key: key))
        }
    }

    /// An agent goes by itself a few times an hour and a few more in a day; the rest waits.
    public func hasRoom(_ agent: UUID?, at now: Date) -> Bool {
        let theirs = turns.filter { $0.agent == agent }.map { now.timeIntervalSince($0.at) }
        return theirs.count { $0 < 3_600 } < Self.hourly && theirs.count { $0 < 86_400 } < Self.daily
    }

    /// The next thing to see to, all of the same watch together.
    /// - Parameter isAway: the app leaves the front: whatever they were at, they've left it.
    public mutating func next(_ watches: [WatchNote.Watch], at now: Date, isAway: Bool = false, isFree: (UUID?) -> Bool, state: (WatchNote.Watch, Item) -> State) -> (watch: WatchNote.Watch, items: [Item])? {
        let known = Set(watches.map(\.id))
        items.removeAll { !known.contains($0.watch) }
        for watch in watches {
            guard items.contains(where: { $0.watch == watch.id }) else { continue }
            var ready: [Item] = [], isAtIt = false
            for item in items where item.watch == watch.id {
                switch state(watch, item) {
                case .gone: items.removeAll { $0 == item }
                case .notYet: continue
                case .ready:
                    // What every device sees is settled among them, with time.
                    if isAway, item.key != nil { continue }
                    if !isAway, item.key == nil, now.timeIntervalSince(item.touched) < Self.quiet { isAtIt = true }
                    ready.append(item)
                }
            }
            // Still adding to it: they go together when that's over.
            guard !ready.isEmpty, !isAtIt, hasRoom(watch.agent, at: now), isFree(watch.agent) else { continue }
            return (watch, Array(ready.prefix(Self.together)))
        }
        return nil
    }

    /// It goes to its agent.
    public mutating func take(_ taken: [Item], by agent: UUID?, at now: Date) {
        drop(taken)
        turns = turns.filter { now.timeIntervalSince($0.at) < 86_400 } + [Turn(agent: agent, at: now)]
    }

    public mutating func drop(_ taken: [Item]) { items.removeAll { item in taken.contains { $0.watch == item.watch && $0.thing == item.thing } } }

    /// It couldn't go: it waits as before, and the turn doesn't count.
    public mutating func putBack(_ taken: [Item], of agent: UUID?) {
        items = taken + items.filter { item in !taken.contains { $0.watch == item.watch && $0.thing == item.thing } }
        if let last = turns.lastIndex(where: { $0.agent == agent }) { turns.remove(at: last) }
    }
}
