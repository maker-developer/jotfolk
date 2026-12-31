import Foundation

/// A page as it was at one moment: its title, icon and blocks, enough to look at it again
/// and put it back. Drawings travel inside; photos and PDFs are kept by reference (their
/// files stay in the store after a block is deleted).
public struct PageSnapshot: Codable, Identifiable, Hashable, Sendable {
    public struct Item: Codable, Hashable, Sendable {
        /// The block's id when the snapshot was taken, to put the same block back in place.
        public var id: UUID
        public var type: String
        public var text: String
        public var rich: Data
        public var indent: Int
        public var checked: Bool
        public var collapsed: Bool
        public var payload: Data
        public var drawing: Data?
        public var canvasHeight: Double?
        public var paper: String?
        public var asset: UUID?
        /// The photos on a canvas (`PageCanvas.pictures`, packed).
        public var pictures: Data?

        public init(
            id: UUID, type: String, text: String, rich: Data = Data(), indent: Int = 0,
            checked: Bool = false, collapsed: Bool = false, payload: Data = Data(),
            drawing: Data? = nil, canvasHeight: Double? = nil, paper: String? = nil, asset: UUID? = nil, pictures: Data? = nil
        ) {
            self.id = id
            self.type = type
            self.text = text
            self.rich = rich
            self.indent = indent
            self.checked = checked
            self.collapsed = collapsed
            self.payload = payload
            self.drawing = drawing
            self.canvasHeight = canvasHeight
            self.paper = paper
            self.asset = asset
            self.pictures = pictures
        }
    }

    public var id: UUID
    public var date: Date
    public var title: String
    public var icon: String?
    public var items: [Item]

    public init(id: UUID = UUID(), date: Date, title: String, icon: String?, items: [Item]) {
        self.id = id
        self.date = date
        self.title = title
        self.icon = icon
        self.items = items
    }

    /// The same page content, whenever it was taken.
    public func hasSameContent(as other: PageSnapshot) -> Bool {
        title == other.title && icon == other.icon && items == other.items
    }

    /// Nothing worth keeping: no title and no words or drawings.
    public var isEmpty: Bool {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && items.allSatisfy { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.drawing == nil && $0.asset == nil }
    }

    public var wordCount: Int {
        items.reduce(0) { count, item in
            count + item.text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
        }
    }

    /// The first words of the page, to tell versions apart in a list.
    public var preview: String {
        let text = items.lazy.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty } ?? ""
        return String(text.prefix(120))
    }
}

/// When to take a page's snapshots and how many to keep.
public enum PageHistoryRules {
    /// While writing, a page is kept at most this often.
    public static let interval: TimeInterval = 10 * 60
    public static let maxCount = 40
    public static let maxAge: TimeInterval = 60 * 24 * 60 * 60

    /// The list (newest first) with `snapshot` added, unless the newest already has the same
    /// content; old and surplus snapshots fall off the end.
    public static func adding(_ snapshot: PageSnapshot, to list: [PageSnapshot], now: Date = .now) -> [PageSnapshot] {
        var list = list.sorted { $0.date > $1.date }
        if let newest = list.first, newest.hasSameContent(as: snapshot) { return pruned(list, now: now) }
        list.insert(snapshot, at: 0)
        return pruned(list, now: now)
    }

    public static func pruned(_ list: [PageSnapshot], now: Date = .now) -> [PageSnapshot] {
        let recent = list.filter { now.timeIntervalSince($0.date) <= maxAge }
        // The newest is kept even when old, so a page left alone still has a version.
        let kept = recent.isEmpty ? Array(list.prefix(1)) : recent
        return Array(kept.prefix(maxCount))
    }

    /// Whether writing now should keep a new snapshot, given when the last one was taken.
    public static func isDue(last: Date?, now: Date = .now) -> Bool {
        guard let last else { return true }
        return now.timeIntervalSince(last) >= interval
    }
}
