#if os(iOS)
import JotfolkCore
import JotfolkDesign
import SwiftUI
import UIKit

/// The text of a whole document as it's typeset, on its sheets or across the screen: its lines, the
/// long attributed string they make, and where each goes. It knows nothing of who looks at it, so the
/// screen and the PDF come out the same.
///
/// The text is one paragraph for each line, every one with its end, the last too: that way an empty
/// line carries its own look like the rest. `lines` always says the same as the text, in the same order.
@MainActor
final class PaperGalley: NSObject {
    let storage = NSTextStorage()
    let manager = PaperLayoutManager()
    let container = PaperContainer(size: CGSize(width: 300, height: CGFloat.greatestFiniteMagnitude))
    let pictures: PaperPictures

    private(set) var ink: PaperInk
    private(set) var lines: [PaperLine] = []
    /// Where each line begins in the text.
    private(set) var starts: [Int] = []
    /// The number before each item of a numbered list.
    private(set) var numbers: [Int?] = []

    /// From the top of a sheet's text to the top of the next one's, and how much of that is text.
    private(set) var pitch: CGFloat = 0
    private(set) var room: CGFloat = 0
    /// What's between two sheets.
    private let gap: CGFloat

    /// Long texts are laid out piece by piece, so the keys never wait for the last page: below this
    /// nothing is, until `goOn` is asked for more.
    private(set) var limit = CGFloat.greatestFiniteMagnitude
    /// The first character that has no place yet.
    private(set) var pending: Int?

    private var asked: (offset: Int, from: CGFloat, given: CGFloat)?
    /// Where the lines of a paragraph go over to the next sheet, counted from its start.
    private var breaks: [UUID: Set<Int>] = [:]
    private var plans: [UUID: PaperPlan] = [:]
    private var figures: [UUID: PaperFigure] = [:]
    private var measured: [UUID: [PaperRow]] = [:]
    /// Tables whose columns stay as wide as they are while someone writes in them.
    private var widths: [UUID: [CGFloat]] = [:]
    private var outline: [PaperHeading] = []
    /// Lines to draw again though nobody touched them.
    private var stale: Set<UUID> = []
    private var staleNumbers = false, staleContents = false

    /// The sheet each heading is on, for the table of contents. Kept from the last time everything had a place.
    private(set) var headingPages: [UUID: Int] = [:]
    /// Being drawn on paper: pictures are decoded there and then.
    var isPrinting = false

    /// What a row may go past the foot: as little on a small sheet as on a big one, so they part alike.
    private var slack: CGFloat { 0.4 * ink.scale }

    /// While true the text is being changed by the galley itself, which already knows.
    private(set) var isSetting = false
    /// Told of an edit that came from the keyboard or the system, already in `lines`.
    var onEdit: (PaperChange) -> Void = { _ in }

    init(ink: PaperInk, pictures: PaperPictures, gap: CGFloat = 40) {
        self.ink = ink
        self.pictures = pictures
        self.gap = gap
        super.init()
        container.galley = self
        manager.galley = self
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        storage.delegate = self
        fit()
    }

    private func fit() {
        pitch = ink.isPaper ? ink.setup.paper.height * ink.scale + gap : 0
        room = ink.isPaper ? ink.setup.room.height * ink.scale : 0
        container.width = ink.width
    }

    // MARK: - Reading

    /// The line a place in the text is in.
    func line(at offset: Int) -> Int {
        var low = 0, high = starts.count
        while low < high {
            let middle = (low + high) / 2
            if starts[middle] <= offset { low = middle + 1 } else { high = middle }
        }
        return max(low - 1, 0)
    }

    /// A line's words in the text, without its end.
    func range(of index: Int) -> NSRange {
        let end = index + 1 < starts.count ? starts[index + 1] : storage.length
        return NSRange(location: starts[index], length: max(end - starts[index] - 1, 0))
    }

    func index(of id: UUID) -> Int? { lines.firstIndex { $0.id == id } }

    /// The last place the caret can be: before the end of the last line.
    var end: Int { max(storage.length - 1, 0) }

    var headings: [PaperHeading] { outline }

    // MARK: - Writing

    /// Sets the whole text again, with the look it has now or another.
    func set(_ new: [PaperLine], ink: PaperInk? = nil) {
        if let ink { self.ink = ink }
        lines = new.isEmpty ? [PaperLine()] : new
        breaks = [:]; plans = [:]; figures = [:]; measured = [:]
        pending = nil
        fit()
        asked = nil
        let text = NSMutableAttributedString()
        starts = []
        starts.reserveCapacity(lines.count)
        for line in lines {
            starts.append(text.length)
            text.append(self.ink.text(line, attachment: attachment))
        }
        structure()
        isSetting = true
        storage.setAttributedString(text)
        isSetting = false
        stale = []
        staleNumbers = false
        staleContents = false
    }

    /// Puts other lines in place of some. Only what changes is laid out again.
    func replace(_ range: Range<Int>, with new: [PaperLine]) {
        let from = range.lowerBound < starts.count ? starts[range.lowerBound] : storage.length
        let to = range.upperBound < starts.count ? starts[range.upperBound] : storage.length
        let text = NSMutableAttributedString()
        var fresh: [Int] = []
        for line in new {
            fresh.append(from + text.length)
            text.append(ink.text(line, attachment: attachment))
        }
        let delta = text.length - (to - from)
        for line in lines[range] { forget(line.id) }
        for line in new { forget(line.id) }
        lines.replaceSubrange(range, with: new)
        starts.replaceSubrange(range, with: fresh)
        shift(from: range.lowerBound + new.count, by: delta)
        asked = nil
        movePending(from, to, delta)
        structure()
        isSetting = true
        storage.beginEditing()
        storage.replaceCharacters(in: NSRange(location: from, length: to - from), with: text)
        widen(range.lowerBound..<range.lowerBound + new.count)
        storage.endEditing()
        isSetting = false
        freshen()
    }

    /// Gives a line's stretches the look they should have, where they don't: what the keyboard typed
    /// or the system replaced may come with another.
    func dress(_ index: Int) {
        let line = lines[index], range = range(of: index)
        guard line.object == nil else { return }
        let dresser = ink.dresser(line)
        var wrong: [(NSRange, [NSAttributedString.Key: Any])] = []
        func check(_ range: NSRange, _ marks: TextMarks) {
            guard range.length > 0 else { return }
            let look = dresser(marks), stamp = look[.paperStamp] as? Int
            var isRight = true
            storage.enumerateAttribute(.paperStamp, in: range) { value, _, stop in if value as? Int != stamp { isRight = false; stop.pointee = true } }
            if !isRight { wrong.append((range, look)) }
        }
        let stretches = line.rich.stretches(range.length)
        for (stretch, marks) in stretches { check(NSRange(location: range.location + stretch.location, length: stretch.length), marks) }
        check(NSRange(location: NSMaxRange(range), length: 1), stretches.last?.marks ?? [])
        guard !wrong.isEmpty else { return }
        asked = nil
        measured[line.id] = nil
        isSetting = true
        storage.beginEditing()
        for (range, look) in wrong { storage.setAttributes(look, range: range) }
        widen(index..<index + 1)
        storage.endEditing()
        isSetting = false
    }

    /// Lays a line out again in the same words: its table has grown, its photo is wider.
    func reset(_ index: Int, to line: PaperLine) {
        lines[index] = line
        forget(line.id)
        relay(index)
    }

    private func relay(_ index: Int) {
        asked = nil
        let from = starts[chain(before: index)], to = index + 2 < starts.count ? starts[index + 2] : storage.length
        manager.invalidateLayout(forCharacterRange: NSRange(location: from, length: to - from), actualCharacterRange: nil)
        manager.ensureLayout(forCharacterRange: NSRange(location: from, length: min(to, storage.length) - from))
        manager.invalidateDisplay(forCharacterRange: NSRange(location: from, length: to - from))
    }

    func redraw(_ index: Int) { manager.invalidateDisplay(forCharacterRange: NSRange(location: starts[index], length: range(of: index).length + 1)) }

    func redraw(picture key: String) {
        for (index, line) in lines.enumerated() { if case .picture(let photo) = line.object, photo.key == key { redraw(index) } }
    }

    /// Gives the text back its last end, if it was taken.
    func close() {
        guard let last = lines.last else { return }
        isSetting = true
        storage.append(NSAttributedString(string: "\n", attributes: ink.attributes(last)))
        isSetting = false
    }

    func redrawAll() { manager.invalidateDisplay(forCharacterRange: NSRange(location: 0, length: storage.length)) }

    private func forget(_ id: UUID) { breaks[id] = nil; plans[id] = nil; figures[id] = nil; measured[id] = nil }

    private func shift(from index: Int, by delta: Int) {
        guard delta != 0, index < starts.count else { return }
        for i in index..<starts.count { starts[i] += delta }
    }

    private func attachment(_ line: PaperLine) -> NSTextAttachment {
        let result = PaperAttachment()
        result.line = line.id
        result.galley = self
        return result
    }

    /// What depends on what every line is: the numbers of the lists and the headings.
    private func structure() {
        let old = numbers
        numbers = BlockEditing.listNumbers(lines.map { BlockEditing.Shape($0.isList ? $0.type : .paragraph, indent: $0.indent) })
        let headings = lines.enumerated().filter { $0.element.isHeading && !$0.element.text.isEmpty }.map {
            PaperHeading(id: $0.element.id, text: $0.element.text, level: $0.element.type == .heading1 ? 1 : $0.element.type == .heading2 ? 2 : 3)
        }
        if headings != outline {
            if headings.count != outline.count { staleContents = true }
            outline = headings
            for line in lines where line.object == .contents { figures[line.id] = nil; stale.insert(line.id) }
        }
        // A number that changes further down is drawn again; nothing moves.
        if old.count == numbers.count {
            for index in numbers.indices where numbers[index] != old[index] { stale.insert(lines[index].id) }
        } else if old != numbers, numbers.contains(where: { $0 != nil }) || old.contains(where: { $0 != nil }) { staleNumbers = true }
    }

    /// Draws again what an edit changed further away: numbers, and the table of contents. Called once the
    /// text is at rest, since nothing can be asked of the layout in the middle of an edit.
    func freshen() {
        if staleContents {
            staleContents = false
            for (index, line) in lines.enumerated() where line.object == .contents { stale.remove(line.id); reset(index, to: line) }
        }
        if staleNumbers { staleNumbers = false; stale = []; redrawAll() }
        guard !stale.isEmpty else { return }
        for (index, line) in lines.enumerated() where stale.contains(line.id) { redraw(index) }
        stale = []
    }

    /// Has what's around an edit laid out with it: the headings above that stay with it, and the line
    /// below, whose distance depends on it.
    private func widen(_ range: Range<Int>) {
        guard !starts.isEmpty else { return }
        let first = chain(before: min(range.lowerBound, starts.count - 1))
        let last = range.upperBound < starts.count ? starts[range.upperBound] + 1 : storage.length
        let reach = NSRange(location: starts[first], length: max(min(last, storage.length) - starts[first], 0))
        if reach.length > 0 { storage.edited(.editedAttributes, range: reach, changeInLength: 0) }
    }

    /// The first of the lines right above that keep with this one.
    private func chain(before index: Int) -> Int {
        var index = index
        while index > 0, keepsNext(index - 1) { index -= 1 }
        return index
    }

    // MARK: - An edit from outside the galley

    /// Works out which lines an edit of the text touched and what they are now. The text has changed
    /// already; `lines` hasn't. `edited` is where the new characters are.
    private func splice(_ edited: NSRange, _ delta: Int) -> (change: PaperChange, starts: [Int]) {
        let oldEnd = NSMaxRange(edited) - delta
        let a = line(at: edited.location), b = min(line(at: oldEnd), lines.count - 1)
        let from = starts[a], to = min((b + 1 < starts.count ? starts[b + 1] : storage.length - delta) + delta, storage.length)
        let string = storage.string as NSString
        var parts: [NSRange] = []
        var at = from
        while at < to {
            let next = string.range(of: "\n", range: NSRange(location: at, length: to - at))
            let stop = next.location == NSNotFound ? to : next.location
            parts.append(NSRange(location: at, length: stop - at))
            at = next.location == NSNotFound ? to : stop + 1
        }
        if parts.isEmpty { parts = [NSRange(location: from, length: 0)] }
        let before = Array(lines[a...b]), head = edited.location - from, tail = to - NSMaxRange(edited) - 1
        var after: [PaperLine] = []
        for (index, part) in parts.enumerated() {
            let isFirst = index == 0, isLast = index == parts.count - 1
            // Which of the old lines goes on in this one. Taking away a whole line leaves the next as it was.
            var line: PaperLine
            if parts.count == 1 {
                line = head == 0 && edited.length == 0 && a != b ? before[before.count - 1] : before[0]
            } else if isLast, a != b {
                line = before[before.count - 1]
            } else if isLast, head == 0, tail > 0 {
                line = before[0]
            } else if isFirst, a != b || head > 0 || tail <= 0 {
                line = before[0]
            } else {
                line = before[0].next
            }
            let words = string.substring(with: part)
            // A thing left alone in its line is still itself; with anything else beside it, or gone, its
            // line is one of words and the thing, if it's there, is given another.
            if line.object != nil, words != PaperLine.sign { line = PaperLine() }
            if line.object == nil {
                line.text = PaperLine.written(words)
                line.rich = marks(in: part)
            }
            after.append(line)
        }
        return (PaperChange(index: a, before: before, after: after), parts.map(\.location))
    }

    /// The marks written in a part of the text.
    func marks(in range: NSRange) -> RichText {
        var runs: [RichText.Run] = []
        storage.enumerateAttribute(.jotMarks, in: range) { value, stretch, _ in
            let marks = TextMarks(rawValue: (value as? Int) ?? 0)
            guard !marks.isEmpty else { return }
            if let last = runs.last, last.marks == marks, last.location + last.length == stretch.location - range.location { runs[runs.count - 1].length += stretch.length } else {
                runs.append(RichText.Run(location: stretch.location - range.location, length: stretch.length, marks: marks))
            }
        }
        return RichText(runs: runs)
    }

    private func take(_ change: PaperChange, _ fresh: [Int], edited: NSRange, delta: Int) {
        let range = change.index..<change.index + change.before.count
        for line in change.before + change.after { forget(line.id) }
        lines.replaceSubrange(range, with: change.after)
        starts.replaceSubrange(range, with: fresh)
        shift(from: change.index + change.after.count, by: delta)
        asked = nil
        movePending(edited.location, NSMaxRange(edited) - delta, delta)
        structure()
    }

    // MARK: - Piece by piece

    private func movePending(_ from: Int, _ to: Int, _ delta: Int) {
        guard let pending else { return }
        self.pending = pending >= to ? pending + delta : min(from, pending)
    }

    /// From here on nothing is laid out below `y`, until `goOn`.
    func hold(at y: CGFloat) { limit = y }

    /// Lays out some more. True while there's more to go.
    @discardableResult
    func goOn(by height: CGFloat) -> Bool {
        guard let at = pending else { limit = .greatestFiniteMagnitude; return false }
        let start = starts.isEmpty ? 0 : starts[line(at: min(at, max(storage.length - 1, 0)))]
        pending = nil
        asked = nil
        limit = height == .greatestFiniteMagnitude ? height : max(limit, 0) + height
        manager.invalidateLayout(forCharacterRange: NSRange(location: start, length: storage.length - start), actualCharacterRange: nil)
        manager.ensureLayout(forCharacterRange: NSRange(location: start, length: storage.length > start ? 1 : 0))
        if pending == nil { limit = .greatestFiniteMagnitude }
        return pending != nil
    }

    /// Everything, or up to a place in the text, now.
    func finish(through offset: Int? = nil) {
        while let pending, offset.map({ $0 >= pending }) ?? true { if offset == nil { goOn(by: .greatestFiniteMagnitude) } else { goOn(by: 6000) } }
        if offset == nil { manager.ensureLayout(for: container) }
    }

    // MARK: - Where things go

    /// The space above a line, for what it is and what it comes after.
    func lead(_ index: Int) -> CGFloat {
        guard index > 0 else { return 0 }
        let above = lines[index - 1], line = lines[index]
        let a = ink.style(of: above), b = ink.style(of: line)
        var after = ink.space(a.after), before = ink.space(b.before)
        // The items of a list go together, unless someone said how far apart.
        if above.isList, line.isList {
            if above.look.after == nil { after *= 0.4 }
            if line.look.before == nil { before = 0 }
        }
        if above.hasPanel, line.hasPanel, above.type == line.type {
            after = above.look.after == nil ? after * (line.type == .code ? 0 : 0.6) : after
            before = line.look.before == nil ? 0 : before
        } else {
            if above.hasPanel { after += ink.panelPad }
            if line.hasPanel { before += ink.panelPad }
        }
        if line.object != nil, line.look.before == nil { before = max(before, ink.space(ink.bodySize * 0.3)) }
        // Across the screen the end of a sheet is a line of its own.
        if !ink.isPaper, line.look.breaksPage == true { before = max(before, ink.space(30)) }
        return after + before
    }

    func keepsNext(_ index: Int) -> Bool {
        guard index + 1 < lines.count else { return false }
        let line = lines[index]
        if case .picture = line.object { return lines[index + 1].look.role == .caption }
        return line.isWords && ink.style(line.role).keepsNext
    }

    /// Where a line of letters goes, asked by the typesetter for each one: never between two sheets, and
    /// with the company it needs.
    ///
    /// The same row is asked for again as it turns out taller, the second time from where it was put the
    /// first: it's always worked out from where the row above it ended.
    func place(_ proposed: CGRect, at offset: Int) -> CGRect {
        var proposed = proposed
        if let asked, asked.offset == offset, abs(asked.given - proposed.minY) < 0.01 { proposed.origin.y = asked.from }
        let given = find(proposed, at: offset)
        if given.height > 0 { asked = (offset, proposed.minY, given.minY) }
        return given
    }

    private func find(_ proposed: CGRect, at offset: Int) -> CGRect {
        var rect = proposed
        guard !lines.isEmpty else { return rect }
        let index = line(at: offset), line = lines[index]
        guard offset == starts[index] else {
            // Further into a paragraph.
            guard ink.isPaper else { return rect }
            let foot = foot(rect.minY)
            if breaks[line.id]?.contains(offset - starts[index]) == true || rect.maxY > foot + slack { rect.origin.y = head(after: rect.minY) }
            return rect
        }
        if rect.minY > limit {
            pending = min(offset, pending ?? offset)
            return .zero
        }
        if index > 0 { rect.origin.y += lead(index) }
        guard ink.isPaper else {
            if line.object != nil { plan(index, at: rect.minY, isTop: true) }
            return rect
        }
        var isTop = index == 0
        // The space above may already be past the foot.
        let foot = foot(proposed.minY)
        if !isTop, line.look.breaksPage == true || rect.minY > foot - slack {
            rect.origin.y = head(after: proposed.minY)
            isTop = true
        }
        if line.object != nil {
            rect.origin.y = plan(index, at: rect.minY, isTop: isTop)
        } else {
            rect.origin.y = settle(index, at: rect.minY, isTop: isTop)
        }
        return rect
    }

    /// The top of the next sheet's text.
    private func head(after y: CGFloat) -> CGFloat { (sheet(y) + 1) * pitch }
    /// The foot of the sheet's text a height is on.
    private func foot(_ y: CGFloat) -> CGFloat { sheet(y) * pitch + room }
    /// The very top of a sheet, a hair short for how numbers are kept, is still that sheet.
    private func sheet(_ y: CGFloat) -> CGFloat { floor((y + slack) / pitch) }

    /// Where a paragraph starts and where its lines go over to other sheets: no line of it is left
    /// alone at a foot or at a head, and a heading goes with what it's for.
    private func settle(_ index: Int, at y: CGFloat, isTop: Bool) -> CGFloat {
        let id = lines[index].id
        var y = y, isTop = isTop
        breaks[id] = nil
        var left = foot(y) - y
        let keeps = keepsNext(index), rough = roughHeight(index)
        if rough + (keeps ? roughHeight(index + 1) + lead(index + 1) : 0) <= left { return y }
        let rows = measure(index)
        if keeps, !isTop {
            let needed = rows.reduce(0) { $0 + $1.height } + need(index + 1, depth: 0)
            // Past a sheet's height there's nothing to keep together.
            if needed > left + slack, needed <= room {
                y = head(after: y)
                left = room
                isTop = true
            }
        }
        var over: Set<Int> = [], at = 0
        while at < rows.count {
            var count = 0, used: CGFloat = 0
            while at + count < rows.count, used + rows[at + count].height <= left + slack { used += rows[at + count].height; count += 1 }
            let rest = rows.count - at - count
            guard rest > 0 else { break }
            if rest == 1 { count -= 1 }
            if at == 0, !isTop, count < 2 {
                y = head(after: y)
                left = room
                isTop = true
                over = []
                continue
            }
            at += max(count, 1)
            guard at < rows.count else { break }
            over.insert(rows[at].start)
            left = room
            isTop = true
        }
        if !over.isEmpty { breaks[id] = over }
        return y
    }

    /// How much has to fit under a heading for it to stay where it is.
    private func need(_ index: Int, depth: Int) -> CGFloat {
        guard index < lines.count, depth < 4, lines[index].look.breaksPage != true else { return 0 }
        let gap = lead(index)
        if lines[index].object != nil {
            let heights = figure(index).heights
            return gap + min(heights.prefix(figure(index).header + 1).reduce(0, +), room)
        }
        let rows = measure(index)
        if keepsNext(index) { return gap + rows.reduce(0) { $0 + $1.height } + need(index + 1, depth: depth + 1) }
        return gap + rows.prefix(rows.count == 3 ? 3 : 2).reduce(0) { $0 + $1.height }
    }

    /// More than a line could take, without setting it: most are far from the foot and need no more.
    private func roughHeight(_ index: Int) -> CGFloat {
        let line = lines[index]
        if line.object != nil { return figure(index).heights.prefix(figure(index).header + 1).reduce(0, +) }
        let style = ink.style(of: line), insets = ink.insets(line)
        var size = ink.size(style.size)
        for run in line.rich.runs { if let own = run.marks.size { size = max(size, ink.size(own)) } }
        let width = max(ink.width - insets.left - insets.right - ink.space(max(0, style.firstLine)), size), length = line.text.utf16.count
        let hard = line.text.utf8.reduce(0) { $1 == 10 ? $0 + 1 : $0 }
        return (ceil(CGFloat(length) * size * 0.75 / width) + 1 + CGFloat(hard)) * size * 1.45 * max(style.line, 1)
    }

    /// The lines of letters a paragraph has, set apart from the rest.
    private func measure(_ index: Int) -> [PaperRow] {
        let id = lines[index].id
        if let known = measured[id] { return known }
        let whole = NSRange(location: starts[index], length: min(range(of: index).length + 1, storage.length - starts[index]))
        let rows = PaperRow.rows(storage.attributedSubstring(from: whole), width: ink.width)
        measured[id] = rows
        return rows
    }

    /// Where a thing starts and where its rows go: a table's go over to the next sheet with its header.
    @discardableResult
    private func plan(_ index: Int, at y: CGFloat, isTop: Bool) -> CGFloat {
        let figure = figure(index), heights = figure.heights
        var start = y
        guard ink.isPaper else {
            plans[lines[index].id] = PaperPlan(heights)
            return start
        }
        if !isTop, start + heights.prefix(figure.header + 1).reduce(0, +) > foot(start) + slack { start = head(after: start) }
        // A picture with its words under it.
        if !isTop, keepsNext(index), start == y {
            let needed = heights.reduce(0, +) + need(index + 1, depth: 1)
            if start + needed > foot(start) + slack, needed <= room { start = head(after: start) }
        }
        var plan = PaperPlan([]), at = start
        for (row, height) in heights.enumerated() {
            if row > 0, at + height > foot(at) + slack {
                at = head(after: at)
                if figure.header > 0, row >= figure.header {
                    plan.again.append(at - start)
                    at += heights[0]
                }
            }
            plan.tops.append(at - start)
            at += height
        }
        plan.height = at - start
        plans[lines[index].id] = plan
        return start
    }

    func plan(of id: UUID) -> PaperPlan? { plans[id] }

    /// What a line that isn't words draws, worked out once.
    func figure(_ index: Int) -> PaperFigure {
        let line = lines[index]
        if let known = figures[line.id] { return known }
        let new = PaperFigure.make(line, galley: self)
        figures[line.id] = new
        return new
    }

    func keep(widths new: [CGFloat]?, for id: UUID) { widths[id] = new }
    func keptWidths(_ id: UUID) -> [CGFloat]? { widths[id] }

    // MARK: - Asking where

    /// The place of a line, from its first row of letters to its last. Without its spaces.
    func frame(of index: Int) -> CGRect {
        guard index < starts.count, starts[index] < storage.length else { return .zero }
        finish(through: starts[index])
        let glyphs = manager.glyphRange(forCharacterRange: NSRange(location: starts[index], length: range(of: index).length + 1), actualCharacterRange: nil)
        guard glyphs.length > 0 else { return .zero }
        let first = manager.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        let last = glyphs.length == 1 ? first : manager.lineFragmentRect(forGlyphAt: NSMaxRange(glyphs) - 1, effectiveRange: nil)
        return first.union(last)
    }

    /// The sheet a height falls on, from 0.
    func page(at y: CGFloat) -> Int { pitch > 0 ? max(0, Int(floor((y + 0.5) / pitch))) : 0 }

    func page(of index: Int) -> Int { page(at: frame(of: index).minY) }

    /// How many sheets what's laid out so far takes.
    var pages: Int {
        guard pitch > 0, storage.length > 0 else { return 1 }
        let last = pending.map { max(line(at: $0) - 1, 0) } ?? lines.count - 1
        return page(at: frame(of: last).maxY - 1) + 1
    }

    func headingPage(_ id: UUID) -> Int? { ink.isPaper ? headingPages[id] : nil }

    /// Works out again the pages the table of contents says, once everything has its place.
    func countHeadings() {
        guard ink.isPaper, pending == nil else { return }
        var pages: [UUID: Int] = [:]
        for (index, line) in lines.enumerated() where line.isHeading && !line.text.isEmpty { pages[line.id] = page(of: index) }
        guard pages != headingPages else { return }
        headingPages = pages
        for (index, line) in lines.enumerated() where line.object == .contents { redraw(index) }
    }

    /// The place in the text each sheet begins at.
    func pageStarts() -> [Int] {
        guard pitch > 0 else { return [0] }
        finish()
        var result = [0], page = 0
        manager.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: manager.numberOfGlyphs)) { [self] rect, _, _, glyphs, _ in
            let here = self.page(at: rect.minY)
            guard here > page else { return }
            let offset = manager.characterIndexForGlyph(at: glyphs.location)
            // A sheet a table goes across has no beginning of its own.
            while page < here { page += 1; result.append(offset) }
        }
        return result
    }
}

extension PaperGalley: NSTextStorageDelegate {
    nonisolated func textStorage(_ storage: NSTextStorage, willProcessEditing mask: NSTextStorage.EditActions, range edited: NSRange, changeInLength delta: Int) {
        MainActor.assumeIsolated {
            guard !isSetting, mask.contains(.editedCharacters), !lines.isEmpty else { return }
            let (change, starts) = splice(edited, delta)
            take(change, starts, edited: edited, delta: delta)
            widen(change.index..<change.index + change.after.count)
            onEdit(change)
        }
    }
}

// MARK: - Its pieces

/// Some lines that were others: what's needed to go back, and to go forward again.
struct PaperChange {
    var index: Int
    var before: [PaperLine]
    var after: [PaperLine]
}

struct PaperHeading: Identifiable, Hashable {
    var id: UUID
    var text: String
    /// 1 to 3.
    var level: Int
}

/// Where the rows of a thing go, from its top; and where a table's header is said again.
struct PaperPlan {
    var tops: [CGFloat] = []
    var again: [CGFloat] = []
    var height: CGFloat = 0

    init(_ heights: [CGFloat]) {
        for each in heights { tops.append(height); height += each }
    }
}

/// One row of letters of a paragraph: where it begins, and how tall it is.
struct PaperRow {
    var start: Int
    var height: CGFloat

    @MainActor private static let measurer: (storage: NSTextStorage, manager: NSLayoutManager, container: NSTextContainer) = {
        let storage = NSTextStorage(), manager = NSLayoutManager(), container = NSTextContainer(size: CGSize(width: 300, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        return (storage, manager, container)
    }()

    @MainActor static func rows(_ text: NSAttributedString, width: CGFloat) -> [PaperRow] {
        let (storage, manager, container) = measurer
        container.size = CGSize(width: width, height: CGFloat.greatestFiniteMagnitude)
        storage.setAttributedString(text)
        manager.ensureLayout(for: container)
        var rows: [PaperRow] = []
        manager.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: manager.numberOfGlyphs)) { rect, _, _, glyphs, _ in
            rows.append(PaperRow(start: manager.characterIndexForGlyph(at: glyphs.location), height: rect.height))
        }
        return rows.isEmpty ? [PaperRow(start: 0, height: 0)] : rows
    }
}

extension PaperLine {
    /// The one that follows when this one is cut in two: a list goes on, a heading doesn't.
    var next: PaperLine {
        var line = PaperLine(type: isWords ? type : .paragraph, indent: indent, look: look)
        line.look.breaksPage = nil
        line.look.width = nil
        if look.role != nil || isHeading { line.look = ParagraphLook(); line.type = .paragraph; line.indent = 0 }
        return line
    }
}

/// The room the text runs in: each row of letters asks the galley where it goes.
final class PaperContainer: NSTextContainer {
    nonisolated(unsafe) weak var galley: PaperGalley?

    nonisolated override var isSimpleRectangularTextContainer: Bool { false }

    /// As wide as the paper's text, whatever the view it's in: a text view would have it follow its own width.
    var width: CGFloat = 300 { didSet { if width != oldValue { super.size = CGSize(width: width, height: CGFloat.greatestFiniteMagnitude) } } }

    nonisolated override var size: CGSize {
        get { super.size }
        set {}
    }

    nonisolated override func lineFragmentRect(forProposedRect proposed: CGRect, at offset: Int, writingDirection: NSWritingDirection, remaining: UnsafeMutablePointer<CGRect>?) -> CGRect {
        let rect = super.lineFragmentRect(forProposedRect: proposed, at: offset, writingDirection: writingDirection, remaining: remaining)
        return MainActor.assumeIsolated { galley?.place(rect, at: offset) ?? rect }
    }
}

/// The place of something that isn't words. It draws nothing itself: the layout manager does, whole.
final class PaperAttachment: NSTextAttachment {
    nonisolated(unsafe) weak var galley: PaperGalley?
    nonisolated(unsafe) var line: UUID?

    nonisolated override func attachmentBounds(for container: NSTextContainer?, proposedLineFragment fragment: CGRect, glyphPosition: CGPoint, characterIndex: Int) -> CGRect {
        MainActor.assumeIsolated {
            guard let galley, let line else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
            return CGRect(x: 0, y: 0, width: galley.ink.width, height: max(galley.plan(of: line)?.height ?? 1, 1))
        }
    }

    nonisolated override func image(forBounds bounds: CGRect, textContainer: NSTextContainer?, characterIndex: Int) -> UIImage? { UIImage() }
}
#endif
