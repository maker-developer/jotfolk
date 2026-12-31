import Foundation
import SwiftData
import JotfolkCore

// Block editing: insert, change and reorder the blocks of a page. Every change marks the
// page as edited and keeps its search text current.

extension PageRepository {
    /// Inserts a block right after `previous` (`nil` = at the top of the page).
    @discardableResult
    public func insertBlock(
        in page: Page,
        after previous: Block?,
        type: BlockType = .paragraph,
        text: String = "",
        indent: Int = 0
    ) -> Block {
        let blocks = page.orderedBlocks
        let lower = previous?.sortKey
        let upper: String?
        if let previous, let index = blocks.firstIndex(where: { $0.uuid == previous.uuid }) {
            upper = index + 1 < blocks.count ? blocks[index + 1].sortKey : nil
        } else {
            upper = blocks.first?.sortKey
        }
        let key = (try? FractionalIndex.key(between: lower, and: upper)) ?? FractionalIndex.key(after: blocks.last?.sortKey)
        let block = Block(type: type, plainText: text, sortKey: key, indent: max(0, min(indent, BlockEditing.maxIndent)))
        context.insert(block)
        block.page = page
        refreshPlainText(of: page)
        return block
    }

    /// Sets a block's text and, when given, its inline formatting. Without `rich`, the
    /// existing formatting is kept and trimmed to the new length.
    public func setText(_ block: Block, _ text: String, rich: RichText? = nil) {
        let length = (text as NSString).length
        let newRich = (rich ?? block.rich).normalized(textLength: length)
        guard block.plainText != text || block.rich != newRich else { return }
        block.plainText = text
        block.rich = newRich
        touch(block)
    }

    public func setType(_ block: Block, _ type: BlockType) {
        guard block.type != type else { return }
        block.type = type
        if type != .todo { block.isChecked = false }
        if !block.folds { block.isCollapsed = false }
        touch(block)
    }

    /// Makes a heading fold the blocks indented under it (or a plain heading again).
    public func setToggleHeading(_ block: Block, _ isToggle: Bool) {
        guard block.isToggleHeading != isToggle else { return }
        block.isToggleHeading = isToggle
        if !isToggle { block.isCollapsed = false }
        touch(block)
    }

    public func setIndent(_ block: Block, _ indent: Int) {
        let indent = max(0, min(indent, BlockEditing.maxIndent))
        guard block.indent != indent else { return }
        block.indent = indent
        touch(block)
    }

    public func setChecked(_ block: Block, _ isChecked: Bool) {
        block.isChecked = isChecked
        touch(block)
    }

    /// Sets or clears the day a to-do is due. Clearing the day clears its reminder and repeat
    /// too, since both hang on the due day.
    public func setDue(_ block: Block, _ day: DueDay?) {
        guard block.dueDay != day else { return }
        block.dueDay = day
        if day == nil {
            block.reminderTime = nil
            block.plannedMinutes = nil
            block.isAlarm = false
            block.repeatRule = nil
        }
        touch(block)
    }

    /// Sets or clears how often a to-do comes back. A to-do without a day starts on the first
    /// day the rule allows from today; weekly and monthly rules take the weekday or day of the
    /// month of the due day.
    public func setRepeat(_ block: Block, _ rule: RepeatRule?, today: DueDay = .today(), calendar: Calendar = .current) {
        var changed = false
        var anchored = rule
        if let rule {
            if block.dueDay == nil {
                block.dueDay = rule.first(onOrAfter: today, calendar: calendar)
                changed = true
            }
            if let due = block.dueDay { anchored = rule.anchored(to: due, calendar: calendar) }
        }
        if block.repeatRule != anchored {
            block.repeatRule = anchored
            changed = true
        }
        if changed { touch(block) }
    }

    /// Checks a to-do off, or unchecks it. A repeating to-do with a day isn't left checked: it
    /// moves to its next day (keeping its reminder time) and stays open.
    public func toggleDone(_ block: Block, today: DueDay = .today(), calendar: Calendar = .current) {
        if !block.isChecked, let rule = block.repeatRule, let due = block.dueDay {
            block.dueDay = rule.dueAfterCompleting(due, today: today, calendar: calendar)
            touch(block)
        } else {
            setChecked(block, !block.isChecked)
        }
    }

    /// Sets or clears the time a to-do reminds you. A to-do without a day gets the next day
    /// that time comes round: today if it is still ahead, otherwise tomorrow.
    public func setReminder(_ block: Block, _ time: ReminderTime?, now: Date = .now, calendar: Calendar = .current) {
        var changed = false
        if let time, block.dueDay == nil {
            let today = DueDay(now, calendar: calendar)
            block.dueDay = time.date(on: today, calendar: calendar) > now ? today : today.adding(days: 1, calendar: calendar)
            changed = true
        }
        if block.reminderTime != time {
            block.reminderTime = time
            changed = true
        }
        if time == nil, block.plannedMinutes != nil {
            block.plannedMinutes = nil
            changed = true
        }
        // Without a time there is nothing to ring.
        if time == nil, block.isAlarm {
            block.isAlarm = false
            changed = true
        }
        if changed { touch(block) }
    }

    /// Sets how long a to-do with a time takes.
    public func setPlannedMinutes(_ block: Block, _ minutes: Int?) {
        let minutes = minutes.map { min(max($0, 15), 24 * 60) }
        guard block.plannedMinutes != minutes else { return }
        block.plannedMinutes = minutes
        touch(block)
    }

    public func setPriority(_ block: Block, _ priority: TaskPriority?) {
        guard block.priority != priority else { return }
        block.priority = priority
        touch(block)
    }

    /// When a to-do is: what moving it changes, to put back.
    public struct WhenMemory {
        public let id: UUID
        let day: DueDay?, time: ReminderTime?, minutes: Int?, isAlarm: Bool, rule: RepeatRule?, priority: TaskPriority?
    }

    public func rememberWhen(_ blocks: [Block]) -> [WhenMemory] {
        blocks.map { WhenMemory(id: $0.uuid, day: $0.dueDay, time: $0.reminderTime, minutes: $0.plannedMinutes, isAlarm: $0.isAlarm, rule: $0.repeatRule, priority: $0.priority) }
    }

    /// Those deleted meanwhile stay deleted.
    public func putBack(when memories: [WhenMemory]) {
        for memory in memories {
            let id = memory.id
            guard let block = try? context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.uuid == id })).first else { continue }
            block.dueDay = memory.day
            block.reminderTime = memory.time
            block.plannedMinutes = memory.minutes
            block.isAlarm = memory.isAlarm
            block.repeatRule = memory.rule
            block.priority = memory.priority
            touch(block)
        }
    }

    /// Sets the language a code block is colored as.
    public func setCodeLanguage(_ block: Block, _ language: CodeLanguage?) {
        guard block.codeLanguage != language else { return }
        block.codeLanguage = language
        touch(block)
    }

    /// Makes a to-do's reminder ring as an alarm, or back as a notification. Only a to-do
    /// with a reminder time can be an alarm.
    public func setAlarm(_ block: Block, _ isAlarm: Bool) {
        let value = isAlarm && block.reminderTime != nil
        guard block.isAlarm != value else { return }
        block.isAlarm = value
        touch(block)
    }

    public func setCollapsed(_ block: Block, _ isCollapsed: Bool) {
        block.isCollapsed = isCollapsed
        block.updatedAt = .now
    }

    public func deleteBlock(_ block: Block) {
        let page = block.page
        block.page = nil
        context.delete(block)
        if let page { refreshPlainText(of: page) }
    }

    /// Moves a block one place up (`-1`) or down (`+1`) among the page's blocks.
    public func moveBlock(_ block: Block, by offset: Int) {
        guard let page = block.page else { return }
        var blocks = page.orderedBlocks
        guard let index = blocks.firstIndex(where: { $0.uuid == block.uuid }) else { return }
        let target = index + offset
        guard target >= 0, target < blocks.count else { return }
        blocks.remove(at: index)
        blocks.insert(block, at: target)
        let lower = target > 0 ? blocks[target - 1].sortKey : nil
        let upper = target + 1 < blocks.count ? blocks[target + 1].sortKey : nil
        if let key = try? FractionalIndex.key(between: lower, and: upper) {
            block.sortKey = key
        } else {
            // Equal neighbors (concurrent edits): renumber the whole page.
            let keys = (try? FractionalIndex.keys(count: blocks.count)) ?? []
            for (block, key) in zip(blocks, keys) { block.sortKey = key }
        }
        touch(block)
    }

    /// Moves blocks the way a reorderable list reports it.
    public func reorderBlocks(in page: Page, fromOffsets source: IndexSet, toOffset destination: Int) {
        var blocks = page.orderedBlocks
        let moved = source.map { blocks[$0] }
        let insertAt = destination - source.filter { $0 < destination }.count
        for index in source.sorted(by: >) { blocks.remove(at: index) }
        blocks.insert(contentsOf: moved, at: insertAt)
        let lower = insertAt > 0 ? blocks[insertAt - 1].sortKey : nil
        let upper = insertAt + moved.count < blocks.count ? blocks[insertAt + moved.count].sortKey : nil
        if let keys = try? FractionalIndex.keys(count: moved.count, between: lower, and: upper) {
            for (block, key) in zip(moved, keys) { block.sortKey = key }
        } else if let keys = try? FractionalIndex.keys(count: blocks.count) {
            for (block, key) in zip(blocks, keys) { block.sortKey = key }
        }
        refreshPlainText(of: page)
    }

    /// Inserts a picture after `previous`. The image data is stored outside the database.
    @discardableResult
    public func insertImage(in page: Page, after previous: Block?, data: Data, filename: String = "photo.jpg") -> Block {
        let asset = Asset(kind: .image, filename: filename)
        asset.data = data
        context.insert(asset)
        let block = insertBlock(in: page, after: previous, type: .image, indent: previous?.indent ?? 0)
        block.asset = asset
        return block
    }

    // MARK: - Cover

    /// The picture across the top of a page, if it has one.
    public func cover(of page: Page) -> Asset? {
        guard let id = page.coverAssetUUID else { return nil }
        var descriptor = FetchDescriptor<Asset>(predicate: #Predicate { $0.uuid == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// Gives a page a photo as its cover, replacing any other.
    public func setCover(_ page: Page, imageData: Data) {
        let asset = Asset(kind: .image, filename: "cover.jpg")
        asset.data = imageData
        replaceCover(of: page, with: asset)
    }

    /// Gives a page one of the app's own covers (a name the app knows how to draw).
    public func setCover(_ page: Page, preset: String) {
        replaceCover(of: page, with: Asset(kind: .image, filename: Self.presetPrefix + preset))
    }

    public func removeCover(_ page: Page) {
        if let old = cover(of: page) { context.delete(old) }
        page.coverAssetUUID = nil
        page.updatedAt = .now
    }

    /// The name of the app's own cover an asset stands for, if it is one.
    public static func coverPreset(of asset: Asset) -> String? {
        asset.filename.hasPrefix(presetPrefix) ? String(asset.filename.dropFirst(presetPrefix.count)) : nil
    }

    private static let presetPrefix = "preset:"

    private func replaceCover(of page: Page, with asset: Asset) {
        if let old = cover(of: page) { context.delete(old) }
        context.insert(asset)
        page.coverAssetUUID = asset.uuid
        page.updatedAt = .now
    }

    /// The pages that link to `page` (not in the trash, not itself), most recently edited first.
    public func backlinks(to page: Page) -> [Page] {
        let linkType = BlockType.pageLink.rawValue
        let descriptor = FetchDescriptor<Block>(predicate: #Predicate { $0.typeRaw == linkType })
        let links = (try? context.fetch(descriptor)) ?? []
        var seen: Set<UUID> = []
        return links
            .filter { $0.linkedPageID == page.uuid }
            .compactMap(\.page)
            .filter { $0.trashedAt == nil && $0.uuid != page.uuid && seen.insert($0.uuid).inserted }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Inserts a table after `previous` (`nil` = at the top of the page).
    @discardableResult
    public func insertTable(in page: Page, after previous: Block?, content: TableContent = .empty()) -> Block {
        let block = insertBlock(in: page, after: previous, type: .table, indent: previous?.indent ?? 0)
        setTable(block, content)
        return block
    }

    /// Stores a table's cells, and its words for search and Jot.
    public func setTable(_ block: Block, _ content: TableContent) {
        guard block.type == .table, block.table != content || block.payload.isEmpty else { return }
        block.table = content
        block.plainText = content.plainText
        block.updatedAt = .now
        if let page = block.page { refreshPlainText(of: page) }
    }

    /// Stores a spreadsheet's workbook; its words and numbers become the block's text, for
    /// search and previews.
    public func setWorkbook(_ block: Block, _ workbook: Workbook) {
        guard block.type == .sheet, block.workbook != workbook || block.payload.isEmpty else { return }
        block.workbook = workbook
        block.plainText = workbook.plainText
        block.updatedAt = .now
        if let page = block.page { refreshPlainText(of: page) }
    }

    /// Inserts a spreadsheet with one blank sheet after `previous`.
    @discardableResult
    public func insertSheet(in page: Page, after previous: Block?, sheetName: String = "Sheet 1") -> Block {
        let block = insertBlock(in: page, after: previous, type: .sheet, indent: previous?.indent ?? 0)
        block.workbook = .blank(sheetName: sheetName)
        return block
    }

    /// Inserts a link to another page after `previous`.
    @discardableResult
    public func insertPageLink(in page: Page, after previous: Block?, to target: Page) -> Block {
        let block = insertBlock(in: page, after: previous, type: .pageLink, indent: previous?.indent ?? 0)
        block.linkedPageID = target.uuid
        return block
    }

    /// Turns an existing (empty) block into a link to another page.
    public func makePageLink(_ block: Block, to target: Page) {
        block.plainText = ""
        block.rich = .empty
        block.type = .pageLink
        block.linkedPageID = target.uuid
        touch(block)
    }

    private func touch(_ block: Block) {
        block.updatedAt = .now
        if let page = block.page { refreshPlainText(of: page) }
    }
}
