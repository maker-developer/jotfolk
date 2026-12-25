import Foundation
import SwiftData
import JotfolkCore

// Jot's hands on several pages at once: some joined into one, one made into several, a word changed
// wherever it's written, a page put back as it was, and what was done in some days. Each is one thing
// done, with one card, taken back in one go.

extension AssistantTools {
    nonisolated public static let mergeTool = "merge_pages"
    nonisolated public static let splitTool = "split_page"
    nonisolated public static let replaceAllTool = "replace_everywhere"
    nonisolated public static let lookBackTool = "look_back"
    /// The ones that change pages they don't name one by one.
    nonisolated static let shapingTools: Set<String> = [mergeTool, splitTool, replaceAllTool]

    nonisolated static let mostMerged = 40
    nonisolated static let mostSplit = 60

    // MARK: Several into one

    /// Pages joined into the first, in order, each under its name. The rest go to the Trash.
    func mergePages(_ args: JSONValue) -> Outcome {
        trying {
            let pages = try pagesToMerge(args)
            let first = pages[0], others = Array(pages.dropFirst())
            let before = repository.snapshot(of: first).items, wasTitled = first.title
            var memory = ChangeMemory(action: .merged), written: [UUID] = []
            let isDeck = first.deckBlock != nil
            for page in others {
                var last = first.orderedBlocks.last
                let blocks = page.orderedBlocks.filter { $0.type != .paper && $0.type != .deck }
                let opens = blocks.first.map { Self.headings[$0.type] != nil && Self.fold($0.plainText) == Self.fold(page.title) } ?? false
                if !isDeck, !opens, !page.title.isEmpty {
                    let heading = repository.insertBlock(in: first, after: last, type: .heading2)
                    repository.setText(heading, page.title)
                    written.append(heading.uuid)
                    last = heading
                }
                written += repository.copyBlocks(blocks, into: first, after: last).filter { !$0.plainText.isEmpty }.map(\.uuid)
                // What it kept inside goes on being inside.
                for child in page.visibleChildren {
                    memory.pages.append(.init(id: child.uuid, place: .init(parent: page.uuid, sortKey: child.sortKey)))
                    try? repository.move(child, to: first)
                }
            }
            others.forEach(repository.trash)
            memory.trashed = others.map(\.uuid)
            if let title = args["title"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty, title != first.title {
                memory.pages.append(.init(id: first.uuid, title: wasTitled))
                repository.rename(first, to: String(title.prefix(200)))
            }
            repository.refreshPlainText(of: first)
            memory.edits = [.init(id: first.uuid, edit: PageEdit(before: before, after: repository.snapshot(of: first).items))]
            edits.forget(first.uuid)
            return Outcome(response: [
                "page_id": .string(first.uuid.uuidString), "path": .string(path(of: first)), "joined": .number(Double(pages.count)),
                "note": "The others are in the Trash; nothing in them was lost.",
            ], change: AssistantChange(kind: .arrangedPages, pageID: first.uuid, pageTitle: first.title, detail: String(pages.count), memory: memory), written: Array(written.prefix(60)))
        }
    }

    func pagesToMerge(_ args: JSONValue) throws -> [Page] {
        var seen: Set<UUID> = []
        let references = pageList(args["pages"])
        var pages: [Page] = []
        for reference in references {
            guard let page = findPage(reference) else { throw ToolFailure("No page matches “\(reference)”.") }
            if seen.insert(page.uuid).inserted { pages.append(page) }
        }
        guard pages.count > 1 else { throw ToolFailure("Give two pages or more, in order: the first keeps what the others say.") }
        guard pages.count <= Self.mostMerged else { throw ToolFailure("At most \(Self.mostMerged) at once.") }
        if let odd = pages.first(where: { $0.kind != .document }) { throw ToolFailure("“\(odd.title)” is a \(kindWord(odd)): only pages can be joined.") }
        let decks = pages.filter { $0.deckBlock != nil }
        guard decks.isEmpty || decks.count == pages.count else { throw ToolFailure("“\(decks[0].title)” is a presentation: it can only be joined with others.") }
        // One inside another would go to the Trash with it.
        if let inner = pages.dropFirst().first(where: { $0.contains(pages[0]) }) { throw ToolFailure("“\(pages[0].title)” is inside “\(inner.title)”: put “\(inner.title)” first.") }
        return pages
    }

    static let headings: [BlockType: Int] = [.heading1: 1, .heading2: 2, .heading3: 3]

    // MARK: One into several

    /// A long page made into one for each of its headings, inside it, with a link where each was.
    func splitPage(_ args: JSONValue) -> Outcome {
        trying {
            guard let page = findPage(args["page"]?.stringValue) ?? openPage else { throw ToolFailure("No page matches that id or title.") }
            guard page.kind == .document, page.deckBlock == nil else { throw ToolFailure("Only a page with words can be split.") }
            let blocks = page.orderedBlocks
            let levels = blocks.compactMap { Self.headings[$0.type] }
            // The largest headings there are two of: one alone is the page's own name.
            guard let level = args["level"]?.intValue ?? (1...3).first(where: { level in levels.count { $0 == level } > 1 }), levels.contains(level) else {
                throw ToolFailure("It has no headings to split it by. Put them first with insert_blocks or edit_block.")
            }
            var parts: [(heading: Block, blocks: [Block])] = []
            for block in blocks {
                if let own = Self.headings[block.type], own <= level {
                    if own == level { parts.append((block, [])) } else { break }
                } else if !parts.isEmpty { parts[parts.count - 1].blocks.append(block) }
            }
            guard parts.count <= Self.mostSplit else { throw ToolFailure("That would make \(parts.count) pages: too many. Split it by larger headings.") }
            guard parts.count > 1 || args["level"] != nil, !parts.isEmpty else { throw ToolFailure("It has only one part: there's nothing to split.") }
            let before = repository.snapshot(of: page).items
            var made: [Page] = []
            for part in parts {
                let title = part.heading.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
                let new = repository.createPage(title: String((title.isEmpty ? page.title : title).prefix(200)), parent: page)
                repository.copyBlocks(part.blocks, into: new, after: nil)
                repository.insertPageLink(in: page, after: part.heading, to: new)
                for block in part.blocks + [part.heading] { repository.deleteBlock(block) }
                made.append(new)
            }
            repository.refreshPlainText(of: page)
            edits.forget(page.uuid)
            var memory = ChangeMemory(action: .split)
            memory.edits = [.init(id: page.uuid, edit: PageEdit(before: before, after: repository.snapshot(of: page).items))]
            return Outcome(response: [
                "page_id": .string(page.uuid.uuidString),
                "pages": .array(made.map { ["id": .string($0.uuid.uuidString), "title": .string($0.title)] }),
                "note": "They're inside it, with a link where each part was.",
            ], change: AssistantChange(kind: .arrangedPages, pageID: page.uuid, pageTitle: page.title, detail: String(made.count), createdPageIDs: made.map(\.uuid), memory: memory))
        }
    }

    // MARK: A word wherever it's written

    /// Where some words are, among the pages that may be changed: how many in each, titles too.
    func written(_ words: String, inside: Page?, partly: Bool) -> [(page: Page, inTitle: [Range<Int>], blocks: [(Block, [Range<Int>])])] {
        let pages = (inside.map { subtree($0) } ?? repository.livePages() + searchableRows()).filter { page in
            !page.isTrashed && page.kind != .database && canEdit(page) && (projectPage.map { isInProject(page, project: $0) } ?? true)
        }
        return pages.compactMap { page in
            let blocks = page.orderedBlocks.compactMap { block -> (Block, [Range<Int>])? in
                guard Self.textTypes.contains(block.type) || block.type == .code else { return nil }
                let ranges = Self.ranges(of: words, in: block.plainText, partly: partly)
                return ranges.isEmpty ? nil : (block, ranges)
            }
            let inTitle = Self.ranges(of: words, in: page.title, partly: partly)
            return blocks.isEmpty && inTitle.isEmpty ? nil : (page, inTitle, blocks)
        }
        .sorted { ($0.page.updatedAt, $0.page.title) > ($1.page.updatedAt, $1.page.title) }
    }

    /// Whole words, unless parts of them are asked for: “Ana” isn't in “mañana”.
    nonisolated static func ranges(of words: String, in text: String, partly: Bool) -> [Range<Int>] {
        let found = TextFind.ranges(of: words, in: text)
        guard !partly, !found.isEmpty else { return found }
        let source = text as NSString
        func isWord(_ at: Int) -> Bool {
            guard at >= 0, at < source.length else { return false }
            let whole = source.substring(with: source.rangeOfComposedCharacterSequence(at: at))
            return whole.first.map { $0.isLetter || $0.isNumber } ?? false
        }
        return found.filter { range in
            !(isWord(range.lowerBound) && isWord(range.lowerBound - 1)) && !(isWord(range.upperBound - 1) && isWord(range.upperBound))
        }
    }

    func replaceEverywhere(_ args: JSONValue) -> Outcome {
        trying {
            let find = (args["find"]?.stringValue ?? "").trimmingCharacters(in: .newlines), new = args["replace"]?.stringValue ?? ""
            guard find.trimmingCharacters(in: .whitespaces).count > 1 else { throw ToolFailure("Say what to find: two letters or more.") }
            var inside: Page?
            if let reference = args["inside"]?.stringValue, !reference.isEmpty {
                guard let page = findPage(reference) else { throw ToolFailure("No page matches “\(reference)”.") }
                inside = page
            }
            let found = written(find, inside: inside, partly: args["partly"]?.boolValue ?? false)
            guard let first = found.first else { throw ToolFailure("“\(find)” isn't written in any page\(inside.map { " inside “\($0.title)”" } ?? "").") }
            var memory = ChangeMemory(action: .replaced), changed: [ChangeMemory.EditBefore] = [], count = 0, lines: [JSONValue] = []
            for (page, inTitle, blocks) in found {
                let before = repository.snapshot(of: page).items, title = page.title
                for (block, ranges) in blocks {
                    let (text, rich) = TextFind.replacing(ranges, in: block.plainText, rich: block.rich, with: new)
                    repository.setText(block, text, rich: rich)
                    count += ranges.count
                }
                if !inTitle.isEmpty {
                    memory.pages.append(.init(id: page.uuid, title: title))
                    repository.rename(page, to: TextFind.replacing(inTitle, in: title, rich: .empty, with: new).text)
                    count += inTitle.count
                }
                repository.refreshPlainText(of: page)
                if !blocks.isEmpty { changed.append(.init(id: page.uuid, edit: PageEdit(before: before, after: repository.snapshot(of: page).items))) }
                edits.forget(page.uuid)
                if lines.count < 30 { lines.append(.string("\(path(of: page)): \(blocks.reduce(inTitle.count) { $0 + $1.1.count })")) }
            }
            memory.edits = changed
            var response: [String: JSONValue] = ["replaced": .number(Double(count)), "pages": .array(lines), "in_all": .number(Double(found.count))]
            if found.count > lines.count { response["note"] = "Only the first are listed." }
            return Outcome(response: .object(response), change: AssistantChange(kind: .arrangedPages, pageID: first.page.uuid, pageTitle: "\(find) → \(new)", detail: String(found.count), memory: memory))
        }
    }

    // MARK: As it was

    /// Puts a page back as an earlier version has it, with its card to take that back.
    public func bringBack(_ snapshot: PageSnapshot, to page: Page) -> Outcome {
        let before = repository.snapshot(of: page).items, title = page.title
        repository.restore(snapshot, to: page)
        edits.forget(page.uuid)
        var memory = ChangeMemory(action: .version)
        memory.edits = [.init(id: page.uuid, edit: PageEdit(before: before, after: repository.snapshot(of: page).items))]
        if page.title != title { memory.pages.append(.init(id: page.uuid, title: title)) }
        return Outcome(response: ["page_id": .string(page.uuid.uuidString), "title": .string(page.title), "content": .string(String(outline(of: page).prefix(2_000)))],
                       change: AssistantChange(kind: .arrangedPages, pageID: page.uuid, pageTitle: page.title, memory: memory))
    }

    // MARK: What was done

    /// What they did between two days: to-dos done, pages made and changed, and what was left.
    func lookBack(_ args: JSONValue) -> Outcome {
        let to = args["to"]?.stringValue.flatMap(DueDay.init(string:)) ?? today
        let from = min(args["from"]?.stringValue.flatMap(DueDay.init(string:)) ?? to.adding(days: -6, calendar: calendar), to)
        func isIn(_ date: Date) -> Bool { (from...to).contains(DueDay(date, calendar: calendar)) }
        let todo = BlockType.todo.rawValue
        let tasks = ((try? repository.context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.typeRaw == todo }))) ?? []).filter { block in
            guard let page = block.page, !page.isTrashed, !page.isTemplate, !block.plainText.isEmpty else { return false }
            return projectPage.map { isInProject(page, project: $0) } ?? true
        }
        let done = tasks.filter { $0.isChecked && isIn($0.updatedAt) }.sorted { $0.updatedAt < $1.updatedAt }
        let left = tasks.filter { !$0.isChecked && $0.dueDay.map { (from...to).contains($0) && $0 < today } ?? false }.sorted { ($0.dueDay ?? today) < ($1.dueDay ?? today) }
        let pages = documentPages().filter { page in !page.isTemplate && !page.title.isEmpty && (projectPage.map { isInProject(page, project: $0) } ?? true) }
        let made = pages.filter { isIn($0.createdAt) }.sorted { $0.createdAt < $1.createdAt }
        let changed = pages.filter { !isIn($0.createdAt) && isIn($0.updatedAt) }.sorted { $0.updatedAt < $1.updatedAt }
        let rows = Dictionary(grouping: searchableRows().filter { isIn($0.createdAt) }) { $0.rowOf?.hostPage?.title ?? "" }
        func list(_ items: [String], _ most: Int = 40) -> JSONValue { .array((items.prefix(most) + (items.count > most ? ["… and \(items.count - most) more"] : [])).map { .string($0) }) }
        func day(_ date: Date) -> String { DueDay(date, calendar: calendar).string }
        return Outcome(response: [
            "from": .string(dayLine(from)), "to": .string(dayLine(to)),
            "done": list(done.map { "\(day($0.updatedAt)): \($0.plainText) (\($0.page?.title ?? ""))" }),
            "left_undone": list(left.map { "\($0.dueDay?.string ?? ""): \($0.plainText) (\($0.page?.title ?? ""))" }, 25),
            "pages_made": list(made.map { "\(day($0.createdAt)): \(path(of: $0))" }),
            "pages_changed": list(changed.map { "\(day($0.updatedAt)): \(path(of: $0))" }),
            "rows_added": list(rows.keys.sorted().map { "\($0): \(rows[$0]?.count ?? 0)" }),
        ])
    }

    // MARK: Asking first

    /// Asked unless it's what they've asked for, or all in it is its own. What others see always is.
    func shapingPermission(_ name: String, _ args: JSONValue, alwaysAllowed: Set<String>) -> AssistantPermissionRequest? {
        func free(_ pages: [Page]) -> Bool {
            !pages.contains(where: isShared) && (alwaysAllowed.contains(name) || JotRequest.asksToReshape(request) || pages.allSatisfy { ownPages.contains($0.uuid) || newPages.contains($0.uuid) })
        }
        switch name {
        case Self.mergeTool:
            guard let pages = try? pagesToMerge(args), !free(pages) else { return nil }
            var asked = AssistantPermissionRequest(tool: name, action: .trashPage, target: pages[1].title, place: pages[0].title, count: 0)
            if pages.count > 2 { asked.list = pages.dropFirst().map(\.title) }
            return asked
        case Self.splitTool:
            guard let page = findPage(args["page"]?.stringValue) ?? openPage, !free([page]), !isNamed(page) else { return nil }
            return AssistantPermissionRequest(tool: name, action: .editPage, target: page.title)
        default:
            let find = args["find"]?.stringValue ?? ""
            let found = written(find, inside: findPage(args["inside"]?.stringValue), partly: args["partly"]?.boolValue ?? false).map(\.page)
            guard let first = found.first, !free(found) else { return nil }
            var asked = AssistantPermissionRequest(tool: name, action: .editPage, target: first.title, count: found.count, changes: ["find": find, "replace": args["replace"]?.stringValue ?? ""])
            if found.count > 1 { asked.list = found.prefix(12).map(\.title) }
            return asked
        }
    }

    /// The pages a call changes, besides the ones its arguments call `page`.
    func shapes(_ name: String, _ args: JSONValue) -> [Page] {
        switch name {
        case Self.mergeTool: pageList(args["pages"]).compactMap { findPage($0) }
        case Self.splitTool: [findPage(args["page"]?.stringValue) ?? openPage].compactMap { $0 }
        default: []
        }
    }

    // MARK: Declarations

    nonisolated static let shapingDeclarations: [JSONValue] = [
        [
            "name": .string(mergeTool),
            "description": "Joins pages into the first one, in order, each under its name. The others go to the Trash.",
            "parameters": ["type": "object", "properties": [
                "pages": ["type": "array", "items": ["type": "string"], "description": "Their ids, in order."],
                "title": ["type": "string", "description": "A new name for it all."],
            ], "required": ["pages"]],
        ],
        [
            "name": .string(splitTool),
            "description": "Makes a long page into several, one for each of its headings, inside it.",
            "parameters": ["type": "object", "properties": ["page": ["type": "string"], "level": ["type": "integer", "description": "By which headings, 1 to 3."]], "required": ["page"]],
        ],
        [
            "name": .string(replaceAllTool),
            "description": "Changes a word or a phrase in every page at once, titles too, or only inside one. In one page, replace_text.",
            "parameters": ["type": "object", "properties": [
                "find": ["type": "string"], "replace": ["type": "string"], "inside": ["type": "string", "description": "A folder's or page's id."],
                "partly": ["type": "boolean", "description": "Also inside longer words."],
            ], "required": ["find", "replace"]],
        ],
        [
            "name": .string(lookBackTool),
            "description": "What they did between two days (the last seven, without them): to-dos done and left, pages made and changed, rows added. For a review of the day, the week or the month.",
            "parameters": ["type": "object", "properties": ["from": ["type": "string", "description": "yyyy-MM-dd"], "to": ["type": "string"]]],
        ],
    ]
}
