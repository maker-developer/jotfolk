import Foundation

/// A page that's a list of things to do, and nothing else: what makes it one, how it's laid out
/// and what moving, sorting or pasting into it does. The blocks stay the page's own.
public enum Checklist {
    /// A block of the page, as the list sees it.
    public struct Item: Equatable, Sendable {
        public var id: UUID
        public var type: BlockType
        public var indent: Int
        public var isDone: Bool
        public var text: String
        public var due: DueDay?
        public var time: ReminderTime?
        public var priority: TaskPriority?

        public init(id: UUID = UUID(), type: BlockType = .todo, indent: Int = 0, isDone: Bool = false, text: String,
                    due: DueDay? = nil, time: ReminderTime? = nil, priority: TaskPriority? = nil) {
            self.id = id
            self.type = type
            self.indent = indent
            self.isDone = isDone
            self.text = text
            self.due = due
            self.time = time
            self.priority = priority
        }

        public var isSection: Bool { [.heading1, .heading2, .heading3].contains(type) }
        public var isBlank: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// Only things to do, with headings as its sections; empty lines don't count.
    public static func isList(_ items: [Item]) -> Bool {
        items.allSatisfy { $0.type == .todo || $0.isSection || ($0.type == .paragraph && $0.isBlank) }
    }

    /// The same, with something in it to do: a page that wasn't made as a list opens as one.
    public static func readsAsList(_ items: [Item]) -> Bool {
        isList(items) && items.contains { $0.type == .todo && !$0.isBlank }
    }

    // MARK: - Laid out

    public struct Row: Equatable, Sendable, Identifiable {
        public var id: UUID
        public var isSection: Bool
        /// No deeper than the row above allows: what it hung from may be done and further down.
        public var indent: Int
    }

    /// What's to do, in the page's order with its sections, and what's done, apart. `staying` are
    /// done but still in their place, so nothing moves under the finger the moment it's ticked;
    /// `writing` shows even while it's empty.
    public static func rows(_ items: [Item], staying: Set<UUID> = [], writing: UUID? = nil) -> (open: [Row], done: [Row]) {
        var open: [Row] = [], done: [Row] = []
        for item in items where item.isSection || item.type == .todo {
            if item.isBlank, item.id != writing { continue }
            if item.type == .todo, item.isDone, !staying.contains(item.id) {
                done.append(Row(id: item.id, isSection: false, indent: 0))
            } else {
                let allowed = open.last.map { $0.isSection ? 0 : $0.indent + 1 } ?? 0
                open.append(Row(id: item.id, isSection: item.isSection, indent: item.isSection ? 0 : min(item.indent, allowed)))
            }
        }
        return (open, done)
    }

    public struct Tally: Equatable, Sendable {
        public var total = 0, done = 0, late = 0, today = 0
        public var left: Int { total - done }
        public var isFinished: Bool { total > 0 && left == 0 }
        public var share: Double { total == 0 ? 0 : Double(done) / Double(total) }

        public init(total: Int = 0, done: Int = 0, late: Int = 0, today: Int = 0) {
            self.total = total
            self.done = done
            self.late = late
            self.today = today
        }
    }

    public static func tally(_ items: [Item], today: DueDay = .today()) -> Tally {
        var tally = Tally()
        for item in items where item.type == .todo && !item.isBlank {
            tally.total += 1
            if item.isDone { tally.done += 1 } else if let due = item.due {
                if due < today { tally.late += 1 } else if due == today { tally.today += 1 }
            }
        }
        return tally
    }

    /// Where a thing and what hangs from it are. A section's name is alone: what's under it isn't its own.
    public static func family(_ items: [Item], at first: Int) -> Range<Int> {
        var end = first + 1
        if !items[first].isSection {
            while end < items.count, items[end].type == .todo, items[end].indent > items[first].indent { end += 1 }
        }
        return first..<end
    }

    // MARK: - Moving

    public struct Move: Equatable, Sendable {
        /// Which of the page's blocks go, and before which one.
        public var source: IndexSet
        public var destination: Int
        /// How much further in or out they end up.
        public var shift: Int
    }

    /// A row dragged from `from` to `to` among the ones shown, as the page's blocks: what hangs
    /// from it goes along. Nil when it stays where it was.
    public static func move(_ items: [Item], open: [Row], from: Int, to: Int) -> Move? {
        guard open.indices.contains(from), (0...open.count).contains(to),
              let first = items.firstIndex(where: { $0.id == open[from].id }) else { return nil }
        let family = family(items, at: first), source = IndexSet(integersIn: family), moving = Set(items[family].map(\.id))
        let before = open[..<to].last { !moving.contains($0.id) }, after = open[to...].first { !moving.contains($0.id) }
        let destination: Int
        if let after, let index = items.firstIndex(where: { $0.id == after.id }) {
            destination = index
        } else if let before, let index = items.firstIndex(where: { $0.id == before.id }) {
            // Last: after what's shown last and whatever hangs from it.
            destination = Checklist.family(items, at: index).upperBound
        } else { return nil }
        // Between a thing and what hangs from it, it hangs too; it can't hang from nothing.
        let least = after.map { $0.isSection ? 0 : $0.indent } ?? 0
        let most = before.map { $0.isSection ? 0 : $0.indent + 1 } ?? 0
        let indent = items[first].isSection ? items[first].indent : min(max(items[first].indent, min(least, most)), most)
        let shift = indent - items[first].indent
        guard shift != 0 || !(first...family.upperBound).contains(destination) else { return nil }
        return Move(source: source, destination: destination, shift: shift)
    }

    // MARK: - Sorting

    public enum Order: String, CaseIterable, Sendable { case date, priority, name }

    /// The page's blocks in a new order: each section on its own, what hangs from a thing with it,
    /// and equal ones as they were.
    public static func sorted(_ items: [Item], by order: Order) -> [UUID] {
        var result: [UUID] = [], groups: [[Item]] = []
        func flush() {
            let ranked = groups.enumerated().sorted { a, b in
                switch compare(a.element[0], b.element[0], order) {
                case .orderedAscending: true
                case .orderedDescending: false
                case .orderedSame: a.offset < b.offset
                }
            }
            result += ranked.flatMap { $0.element.map(\.id) }
            groups = []
        }
        for item in items {
            if item.type != .todo {
                flush()
                result.append(item.id)
            } else if item.indent > 0, let root = groups.last?.first, item.indent > root.indent {
                groups[groups.count - 1].append(item)
            } else {
                groups.append([item])
            }
        }
        flush()
        return result
    }

    private static func compare(_ a: Item, _ b: Item, _ order: Order) -> ComparisonResult {
        func rank<T: Comparable>(_ x: T?, _ y: T?) -> ComparisonResult {
            switch (x, y) {
            case (nil, nil): .orderedSame
            case (nil, _): .orderedDescending
            case (_, nil): .orderedAscending
            case let (x?, y?): x == y ? .orderedSame : x < y ? .orderedAscending : .orderedDescending
            }
        }
        switch order {
        case .date:
            let day = rank(a.due, b.due)
            return day == .orderedSame ? rank(a.time?.minutes, b.time?.minutes) : day
        case .priority: return rank(a.priority.map { -$0.weight }, b.priority.map { -$0.weight })
        case .name: return a.text.localizedStandardCompare(b.text)
        }
    }

    // MARK: - Written or pasted

    public struct Line: Equatable, Sendable {
        public var text: String
        public var isSection = false
        public var isDone = false

        public init(text: String, isSection: Bool = false, isDone: Bool = false) {
            self.text = text
            self.isSection = isSection
            self.isDone = isDone
        }
    }

    /// Lines written or copied from anywhere, one thing each: without the dashes, boxes, bullets
    /// or numbers they came with. "# Fruit" begins a section.
    public static func lines(_ text: String) -> [Line] {
        let raw = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        // "1." only means a number when they're all numbered: "3. planta" is a thing by itself.
        let areNumbered = raw.count > 1 && raw.allSatisfy { $0.range(of: #"^\d{1,3}[.)]\s+\S"#, options: .regularExpression) != nil }
        return raw.prefix(500).compactMap { line in
            var line = line, isDone = false
            if let mark = line.range(of: #"^#{1,3}\s+"#, options: .regularExpression) {
                line.removeSubrange(mark)
                return line.isEmpty ? nil : Line(text: line, isSection: true)
            }
            if areNumbered, let mark = line.range(of: #"^\d{1,3}[.)]\s+"#, options: .regularExpression) { line.removeSubrange(mark) }
            if let mark = line.range(of: #"^[-*+\u{2022}\u{25E6}\u{2013}\u{2014}\u{00B7}]\s+"#, options: .regularExpression) { line.removeSubrange(mark) }
            if let mark = line.range(of: #"^(\[[ xX]\]|[\u{2610}\u{2611}\u{2612}\u{2705}\u{2714}\u{25A1}]\u{FE0F}?)\s*"#, options: .regularExpression) {
                isDone = !["[ ]", "\u{2610}", "\u{25A1}"].contains(line[mark].trimmingCharacters(in: .whitespaces))
                line.removeSubrange(mark)
            }
            return line.isEmpty ? nil : Line(text: line, isDone: isDone)
        }
    }
}

private extension TaskPriority {
    var weight: Int { TaskPriority.allCases.firstIndex(of: self) ?? 0 }
}
