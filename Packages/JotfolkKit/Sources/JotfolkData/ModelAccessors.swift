import Foundation
import Synchronization
import JotfolkCore

// Typed accessors over the raw stored fields, plus small read-only helpers.

extension Page {
    public var kind: PageKind {
        get { PageKind(rawValue: kindRaw) ?? .document }
        set { kindRaw = newValue.rawValue }
    }

    public var pageStyle: PageStyle {
        get { PageStyle(rawValue: pageStyleRaw) ?? .sans }
        set { pageStyleRaw = newValue.rawValue }
    }

    public var isTrashed: Bool { trashedAt != nil }

    /// Children that are not in the trash, in sidebar order.
    public var visibleChildren: [Page] {
        (children ?? [])
            .filter { $0.trashedAt == nil }
            .sorted(by: Page.siblingOrder)
    }

    /// Blocks in page order.
    public var orderedBlocks: [Block] {
        (blocks ?? []).sorted { ($0.sortKey, $0.uuid.uuidString) < ($1.sortKey, $1.uuid.uuidString) }
    }

    /// Ancestors from the top-level page down to the direct parent. A database row's parent is
    /// the page that hosts its database.
    public var ancestors: [Page] {
        var result: [Page] = []
        var current = parent ?? rowOf?.hostPage
        while let page = current, !result.contains(where: { $0 === page }) {
            result.insert(page, at: 0)
            current = page.parent ?? page.rowOf?.hostPage
        }
        return result
    }

    /// Whether `other` is this page or one of its descendants.
    public func contains(_ other: Page) -> Bool {
        var current: Page? = other
        while let page = current {
            if page.uuid == uuid { return true }
            current = page.parent
        }
        return false
    }

    /// Order for siblings: by sort key, then by uuid so that equal keys created on two devices
    /// at the same time still sort the same everywhere.
    public static func siblingOrder(_ a: Page, _ b: Page) -> Bool {
        (a.sortKey, a.uuid.uuidString) < (b.sortKey, b.uuid.uuidString)
    }
}

extension Block {
    public var type: BlockType {
        get { BlockType(rawValue: typeRaw) ?? .paragraph }
        set { typeRaw = newValue.rawValue }
    }

    /// Inline formatting over `plainText`.
    public var rich: RichText {
        get { RichText(data: richText) }
        set { richText = newValue.data }
    }

    /// The page a `.pageLink` block points to, kept in the block's JSON payload.
    public var linkedPageID: UUID? {
        get { payloadValue.page.flatMap(UUID.init(uuidString:)) }
        set {
            var value = payloadValue
            value.page = newValue?.uuidString
            payloadValue = value
        }
    }

    /// The day a to-do is due, kept in the block's JSON payload as `"yyyy-MM-dd"`.
    ///
    /// Living in the payload (not a new column) means existing stores need no migration.
    public var dueDay: DueDay? {
        get { payloadValue.due.flatMap(DueDay.init(string:)) }
        set {
            var value = payloadValue
            value.due = newValue?.string
            payloadValue = value
        }
    }

    /// The time of day a dated to-do reminds you, kept in the payload as `"HH:mm"`.
    public var reminderTime: ReminderTime? {
        get { payloadValue.remind.flatMap(ReminderTime.init(string:)) }
        set {
            var value = payloadValue
            value.remind = newValue?.string
            payloadValue = value
        }
    }

    /// How long a to-do with a time takes, in minutes, once someone says so.
    public var plannedMinutes: Int? {
        get { payloadValue.minutes }
        set {
            var value = payloadValue
            value.minutes = newValue
            payloadValue = value
        }
    }

    /// How much the to-do matters, once someone says so.
    public var priority: TaskPriority? {
        get { payloadValue.priority.flatMap(TaskPriority.init(rawValue:)) }
        set {
            var value = payloadValue
            value.priority = newValue?.rawValue
            payloadValue = value
        }
    }

    /// Whether the to-do's reminder rings as a full alarm (iPhone and iPad) instead of a
    /// notification. Only meaningful with a `reminderTime`.
    public var isAlarm: Bool {
        get { payloadValue.alarm ?? false }
        set {
            var value = payloadValue
            value.alarm = newValue ? true : nil
            payloadValue = value
        }
    }

    /// The language a code block is colored as. `nil` until someone picks one: the block then
    /// reads its code to guess (see `CodeLanguage.detect`).
    public var codeLanguage: CodeLanguage? {
        get { payloadValue.lang.flatMap(CodeLanguage.init(rawValue:)) }
        set {
            var value = payloadValue
            value.lang = newValue?.rawValue
            payloadValue = value
        }
    }

    /// The language the block is colored as: the one picked, or a guess from its code.
    public var effectiveCodeLanguage: CodeLanguage {
        codeLanguage ?? CodeLanguage.detect(plainText)
    }

    /// How often a dated to-do comes back, kept in the payload (`daily`, `weekly-2`, …).
    public var repeatRule: RepeatRule? {
        get { payloadValue.repeatRule.flatMap(RepeatRule.init(string:)) }
        set {
            var value = payloadValue
            value.repeatRule = newValue?.string
            payloadValue = value
        }
    }

    /// The cells of a `.table` block, kept in the payload.
    /// A spreadsheet block's sheets; one blank sheet until something is written.
    public var workbook: Workbook {
        get { payloadValue.sheet ?? .blank() }
        set {
            var value = payloadValue
            value.sheet = newValue
            payloadValue = value
        }
    }

    /// How a document's paper is set up, in its `.paper` block.
    public var paperSetup: PaperSetup {
        get { payloadValue.paper ?? PaperSetup() }
        set {
            var value = payloadValue
            value.paper = newValue
            payloadValue = value
        }
    }

    /// What a document's paragraph (or picture) has over its style.
    public var paragraphLook: ParagraphLook {
        get { payloadValue.para ?? ParagraphLook() }
        set {
            var value = payloadValue
            value.para = newValue.isEmpty ? nil : newValue
            payloadValue = value
        }
    }

    /// How a presentation is set up, in its `.deck` block.
    public var deckSetup: DeckSetup {
        get { payloadValue.deck ?? DeckSetup() }
        set {
            var value = payloadValue
            value.deck = newValue
            payloadValue = value
        }
    }

    /// What's on a `.slide` block.
    public var slide: Slide {
        get { payloadValue.slide ?? Slide(layout: .blank) }
        set {
            var value = payloadValue
            value.slide = newValue
            payloadValue = value
        }
    }

    /// What lies on a `.canvas` block besides its ink.
    public var board: Board {
        get { payloadValue.board ?? Board() }
        set {
            var value = payloadValue
            value.board = newValue.isEmpty ? nil : newValue
            payloadValue = value
        }
    }

    /// What a `.code` block keeps about running: its data, its answers and its last result.
    public var codeRun: CodeRunState? {
        get { payloadValue.run }
        set {
            var value = payloadValue
            value.run = newValue
            payloadValue = value
        }
    }

    public var table: TableContent {
        get { payloadValue.table ?? .empty() }
        set {
            var value = payloadValue
            value.table = newValue
            payloadValue = value
        }
    }

    /// The link of a `.bookmark` block and what was read from its page.
    public var bookmark: Bookmark? {
        get { payloadValue.bookmark }
        set {
            var value = payloadValue
            value.bookmark = newValue
            payloadValue = value
        }
    }

    /// Whether a heading folds the blocks under it, like a toggle.
    public var isToggleHeading: Bool {
        get { payloadValue.toggle ?? false }
        set {
            var value = payloadValue
            value.toggle = newValue ? true : nil
            payloadValue = value
        }
    }

    /// A `.databaseEmbed` block's own view of the database (a linked view), if it has one.
    public var embedViewID: UUID? {
        get { payloadValue.view.flatMap(UUID.init(uuidString:)) }
        set {
            var value = payloadValue
            value.view = newValue?.uuidString
            payloadValue = value
        }
    }

    /// Whether the block folds what is indented under it: toggles, and headings made toggles.
    public var folds: Bool {
        type == .toggle || (isToggleHeading && [.heading1, .heading2, .heading3].contains(type))
    }

    /// Every key the payload can hold. Writers go through `payloadValue` so that setting one
    /// key keeps the others.
    struct Payload: Codable, Equatable, Sendable {
        var page: String?
        var due: String?
        var remind: String?
        var minutes: Int?
        var repeatRule: String?
        var priority: String?
        var alarm: Bool?
        var lang: String?
        var table: TableContent?
        var sheet: Workbook?
        var board: Board?
        var paper: PaperSetup?
        var para: ParagraphLook?
        var deck: DeckSetup?
        var slide: Slide?
        var meeting: Meeting?
        var bookmark: Bookmark?
        var toggle: Bool?
        var view: String?
        var run: CodeRunState?
        /// Where the account keeps a picture that's still to be put here (see `AwaitedPicture`).
        var file: String?
        /// Set on a block a sync kept as the other version of a conflict (see `SyncConflict`).
        var syncConflict: ConflictMark?

        enum CodingKeys: String, CodingKey, CaseIterable {
            // Every field of the payload, by hand: one left out here is silently never saved.
            case page, due, remind, minutes, priority, alarm, lang, table, sheet, board, paper, para, deck, slide, meeting, bookmark, toggle, view, run, file, syncConflict
            case repeatRule = "repeat"
        }
    }

    struct ConflictMark: Codable, Equatable, Sendable {
        /// When the copy was made, in seconds since 1970.
        var at: Double
    }

    /// When a sync kept this block as the other version of an edit made on two devices at
    /// once; `nil` for every ordinary block.
    public var conflictCopyDate: Date? {
        payloadValue.syncConflict.map { Date(timeIntervalSince1970: $0.at) }
    }

    /// Keeps a conflict copy as an ordinary block.
    public func keepConflictCopy() {
        var value = payloadValue
        value.syncConflict = nil
        payloadValue = value
    }

    var payloadValue: Payload {
        get { payload.isEmpty ? Payload() : PayloadMemory.read(payload) }
        set { payload = PayloadMemory.written(newValue, over: payload) }
    }

    /// What was read stays read: the folders, the calendar and the reminders ask every to-do its day,
    /// over and over, and nearly all of them say it in the same few words.
    private enum PayloadMemory {
        private static let known = Mutex<[Data: Payload]>([:])
        private static let decoder = JSONDecoder()

        static func read(_ data: Data) -> Payload {
            // Tables, spreadsheets and boards are long and each its own: not worth keeping.
            guard data.count <= 512 else { return decode(data) }
            if let kept = known.withLock({ $0[data] }) { return kept }
            let new = decode(data)
            known.withLock {
                if $0.count >= 4096 { $0.removeAll(keepingCapacity: true) }
                $0[data] = new
            }
            return new
        }

        private static func decode(_ data: Data) -> Payload { (try? decoder.decode(Payload.self, from: data)) ?? Payload() }

        /// The new values, and with them whatever a newer version of the app wrote that this one
        /// doesn't know: editing on an old device doesn't take it away.
        static func written(_ value: Payload, over old: Data) -> Data {
            let new = value == Payload() ? Data() : (try? JSONEncoder().encode(value)) ?? Data()
            guard !old.isEmpty, let before = try? JSONSerialization.jsonObject(with: old) as? [String: Any] else { return new }
            let ours = Set(Payload.CodingKeys.allCases.map(\.rawValue)), others = before.filter { !ours.contains($0.key) }
            guard !others.isEmpty else { return new }
            let mine = (new.isEmpty ? nil : try? JSONSerialization.jsonObject(with: new) as? [String: Any]) ?? [:]
            return (try? JSONSerialization.data(withJSONObject: mine.merging(others) { mine, _ in mine }, options: .sortedKeys)) ?? new
        }
    }
}

extension PageCanvas {
    public var paper: PaperStyle {
        get { PaperStyle(rawValue: paperRaw) ?? .dots }
        set { paperRaw = newValue.rawValue }
    }
}

extension PropertyDefinition {
    public var type: PropertyType {
        get { PropertyType(rawValue: typeRaw) ?? .text }
        set { typeRaw = newValue.rawValue }
    }
}

extension ViewDefinition {
    public var type: DatabaseViewType {
        get { DatabaseViewType(rawValue: typeRaw) ?? .table }
        set { typeRaw = newValue.rawValue }
    }
}

extension Asset {
    public var kind: AssetKind {
        get { AssetKind(rawValue: kindRaw) ?? .image }
        set { kindRaw = newValue.rawValue }
    }
}
