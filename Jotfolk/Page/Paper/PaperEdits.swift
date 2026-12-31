#if os(iOS)
import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI
import UIKit

// What's done to a document: by the keys that mean more than a letter, by the tools, and by what's
// pasted or put in. Each is one change of some lines for others (`PaperModel.edit`), so each is undone whole.

extension PaperLine {
    var length: Int { text.utf16.count }

    /// Some of its words, with their marks.
    func part(_ range: Range<Int>) -> PaperLine {
        var part = self
        let range = range.clamped(to: 0..<length)
        part.text = (text as NSString).substring(with: NSRange(range))
        part.rich = rich.slice(range)
        return part
    }

    /// Its words and then another's. It's still the same line.
    func joined(_ other: PaperLine) -> PaperLine {
        var line = self
        line.rich = rich.appending(other.rich, length: length, otherLength: other.length)
        line.text += other.text
        return line
    }

    /// Another line like it, to go on in when it's cut through the middle.
    fileprivate var twin: PaperLine {
        var line = PaperLine(type: type, indent: indent, look: look)
        line.look.breaksPage = nil
        return line
    }

    fileprivate func styled(_ role: PaperRole) -> PaperLine {
        var line = self
        line.type = switch role {
        case .heading1: .heading1
        case .heading2: .heading2
        case .heading3: .heading3
        case .quote: .quote
        case .code: .code
        case .callout: .callout
        case .title, .subtitle, .caption, .body: .paragraph
        }
        // It looks as its style says: what it had of its own, but for starting a sheet, goes.
        line.look = ParagraphLook(role: [.title, .subtitle, .caption].contains(role) ? role : nil, breaksPage: look.breaksPage)
        line.isChecked = false
        if role != .body { line.indent = 0 }
        // And so do a size and a face that all of it had.
        let all = rich.stretches(length)
        if let size = all.first?.marks.size, all.allSatisfy({ $0.marks.size == size }) { line.rich = line.rich.changing(0..<length, length: length) { $0.with(size: nil) } }
        if let face = all.first?.marks.face, all.allSatisfy({ $0.marks.face == face }) { line.rich = line.rich.changing(0..<length, length: length) { $0.with(face: nil) } }
        return line
    }
}

extension PaperModel {
    // MARK: - Where

    private var range: NSRange { view?.selectedRange ?? NSRange(location: 0, length: 0) }

    /// The lines the selection touches. One it only reaches the beginning of isn't.
    private func reach(_ range: NSRange) -> Range<Int> {
        let first = galley.line(at: range.location)
        var last = galley.line(at: NSMaxRange(range))
        if last > first, NSMaxRange(range) == galley.starts[last] { last -= 1 }
        return first..<last + 1
    }

    // MARK: - Keys

    /// Whether what's typed goes straight into the text. What means something else, or falls on what isn't
    /// words, is done here.
    func canType(_ text: String, in range: NSRange) -> Bool {
        let a = galley.line(at: range.location), b = galley.line(at: NSMaxRange(range))
        guard lines[a].isWords, lines[b].isWords else {
            guard !text.isEmpty else { replace(range, with: []); return false }
            // Beside a thing there's no room for words: they go on a line of their own, after it.
            let after = lines[a].isWords ? range : NSRange(location: max(NSMaxRange(range), galley.starts[a] + (lines[a].isFixed ? galley.range(of: a).length : 1)), length: 0)
            let new = text == "\n" ? [PaperLine()] : text.components(separatedBy: "\n").map { PaperLine.words(.paragraph, $0) }
            replace(after, with: new)
            return false
        }
        switch text {
        case "\n":
            breakLine(range)
            return false
        case "\t":
            tab()
            return false
        case " " where range.length == 0:
            return !shortcut(a, at: range.location - galley.starts[a])
        case "-", "`", "*", "_":
            return range.length > 0 || !turns(a, with: text, at: range.location - galley.starts[a])
        default: return true
        }
    }

    /// "# ", "- ", "1. ", "[] ", "> " at the start of a paragraph turn it into what they stand for. It's
    /// undone in two steps, so they can also be written as they are.
    private func shortcut(_ index: Int, at place: Int) -> Bool {
        let line = lines[index]
        guard line.type == .paragraph, line.look.role == nil, place > 0, place <= 5 else { return false }
        let sign = line.part(0..<place).text
        var new = line.part(place..<line.length)
        switch sign {
        case "#": new = new.styled(.heading1)
        case "##": new = new.styled(.heading2)
        case "###": new = new.styled(.heading3)
        case ">": new = new.styled(.quote)
        case "-", "*", "•", "–": new.type = .bulleted
        case "[]", "[ ]": new.type = .todo
        case "[x]", "[X]": new.type = .todo; new.isChecked = true
        default:
            let digits = sign.dropLast()
            guard !digits.isEmpty, digits.count <= 3, digits.allSatisfy(\.isNumber), sign.hasSuffix(".") || sign.hasSuffix(")") else { return false }
            new.type = .numbered
        }
        let space = line.part(0..<place).joined(.words(.paragraph, " ")).joined(line.part(place..<line.length))
        edit(index..<index + 1, [space], select: PaperSelection(line.id, place + 1))
        edit(index..<index + 1, [new], select: PaperSelection(line.id, 0))
        return true
    }

    /// Three dashes are a line across, and three backticks a piece of code.
    private func turns(_ index: Int, with key: String, at place: Int) -> Bool {
        let line = lines[index]
        guard line.type == .paragraph, line.look.role == nil, line.length < 3, place == line.length else { return false }
        let whole = line.text + key
        if ["---", "—-", "–-", "***", "___"].contains(whole) {
            var rest = PaperLine()
            rest.id = line.id
            edit(index..<index + 1, [.thing(.rule), rest], select: PaperSelection(rest.id))
            return true
        }
        guard whole == "```" else { return false }
        edit(index..<index + 1, [line.part(0..<0).styled(.code)], select: PaperSelection(line.id))
        return true
    }

    /// What's left of the lines of a selection once it's taken out, as one, and where in it.
    private func without(_ range: NSRange) -> (span: Range<Int>, line: PaperLine, at: Int) {
        let a = galley.line(at: range.location), b = galley.line(at: NSMaxRange(range)), at = range.location - galley.starts[a]
        let head = lines[a].part(0..<at), tail = lines[b].part(NSMaxRange(range) - galley.starts[b]..<lines[b].length)
        // With nothing before it, what's left is the line that comes after.
        if a != b, at == 0, range.length > 0, tail.length > 0 { return (a..<b + 1, tail, 0) }
        return (a..<b + 1, head.joined(tail), at)
    }

    /// Whether both ends of a part of the text are among words.
    private func isAllWords(_ range: NSRange) -> Bool { lines[galley.line(at: range.location)].isWords && lines[galley.line(at: NSMaxRange(range))].isWords }

    private func breakLine(_ range: NSRange) {
        let (span, line, at) = without(range), length = line.length
        // In code the line goes on, unless the last one is empty: then it's left.
        if line.type == .code, line.look.role == nil {
            guard at == length, line.text.isEmpty || line.text.hasSuffix("\n") else { insert("\n", in: line, at: at, over: span); return }
            let next = PaperLine()
            edit(span, line.text.isEmpty ? [line.styled(.body)] : [line.part(0..<length - 1), next], select: PaperSelection(line.text.isEmpty ? line.id : next.id))
            return
        }
        if line.text.isEmpty, line.isList || line.type != .paragraph || line.look.role != nil {
            // An empty one more is a way out: a step back, and then plain text.
            var new = line
            if line.isList, line.indent > 0 { new.indent -= 1 } else if line.isList { new.type = .paragraph; new.isChecked = false } else { new = line.styled(.body) }
            edit(span, [new], select: PaperSelection(line.id))
            return
        }
        if at == 0, length > 0 {
            // At the very start the words go down and stay who they are.
            var above = line.next, below = line
            above.look.breaksPage = line.look.breaksPage
            below.look.breaksPage = nil
            edit(span, [above, below], select: PaperSelection(line.id))
            return
        }
        let marks = at == length && at > 0 ? line.rich.marks(at: at - 1).subtracting([.superscript, .subscript, .date]) : []
        let tail = (at < length ? line.twin : line.next).joined(line.part(at..<length))
        edit(span, [line.part(0..<at), tail], select: PaperSelection(tail.id))
        // Writing in bold goes on in bold; after a heading, text is text.
        if !marks.isEmpty, tail.role == line.role { write(with: marks) }
    }

    private func insert(_ words: String, in line: PaperLine, at place: Int, over span: Range<Int>) {
        var piece = PaperLine.words(.paragraph, words)
        let marks = line.length > 0 ? line.rich.marks(at: max(place - 1, 0)) : []
        if !marks.isEmpty { piece.rich = RichText(runs: [.init(location: 0, length: piece.length, marks: marks)]) }
        let new = line.part(0..<place).joined(piece).joined(line.part(place..<line.length))
        edit(span, [new], select: PaperSelection(line.id, place + piece.length))
    }

    /// Another row in the same paragraph.
    func softBreak() {
        let range = range
        guard isAllWords(range) else { return }
        let (span, line, at) = without(range)
        insert("\n", in: line, at: at, over: span)
    }

    func tab() {
        let range = range, span = reach(range), line = lines[span.lowerBound]
        guard line.isWords, isAllWords(range) || span.count > 1 else { return }
        if line.type == .code, span.count == 1 {
            let (span, line, at) = without(range)
            insert("    ", in: line, at: at, over: span)
        } else if line.isList || span.count > 1 || range.location == galley.starts[span.lowerBound] {
            indent(by: 1)
        } else {
            let (span, line, at) = without(range)
            insert("\t", in: line, at: at, over: span)
        }
    }

    /// Backspace where it means more than taking a letter away. False when it's just that.
    func erase(backward: Bool) -> Bool {
        let range = range, index = galley.line(at: range.location), line = lines[index]
        guard range.length == 0 else {
            guard !line.isWords || !lines[galley.line(at: NSMaxRange(range))].isWords else { return false }
            replace(range, with: [])
            return true
        }
        if line.isFixed {
            // It goes whole: first it's chosen, then it's taken away.
            if line.text.isEmpty { remove(line.id) } else { choose(index) }
            return true
        }
        guard range.location == galley.starts[index] else { return false }
        var new = line
        if line.isList || line.indent > 0 {
            // First a step back, then plain text, and only then with the line above.
            if line.indent > 0 { new.indent -= 1 } else { new.type = .paragraph; new.isChecked = false }
        } else if line.role != .body {
            new = line.styled(.body)
        } else if line.look.breaksPage == true {
            new.look.breaksPage = nil
        } else {
            guard index > 0 else { return true }
            let above = lines[index - 1]
            guard above.isWords else {
                if line.text.isEmpty, index + 1 < lines.count || above.isFixed { edit(index..<index + 1, []) }
                choose(index - 1)
                return true
            }
            if above.text.isEmpty { edit(index - 1..<index + 1, [line], select: PaperSelection(line.id)) } else {
                edit(index - 1..<index + 1, [above.joined(line)], select: PaperSelection(above.id, above.length))
            }
            return true
        }
        edit(index..<index + 1, [new], select: PaperSelection(line.id))
        return true
    }

    private func choose(_ index: Int) {
        let line = lines[index]
        view?.select(PaperSelection(start: PaperSpot(line: line.id, offset: 0), end: PaperSpot(line: line.id, offset: max(galley.range(of: index).length, 1))), scrolls: true)
    }

    // MARK: - Putting in and taking out

    func replaceSelection(with new: [PaperLine]) { replace(range, with: new) }

    /// Puts lines in place of a part of the text. The first goes on from what's before it, and what comes
    /// after goes on from the last, as when one writes; things keep lines of their own.
    func replace(_ range: NSRange, with new: [PaperLine]) {
        let a = galley.line(at: range.location), b = galley.line(at: NSMaxRange(range))
        var above: [PaperLine] = [], below: [PaperLine] = [], head: PaperLine?, tail: PaperLine?
        if lines[a].isWords { head = lines[a].part(0..<range.location - galley.starts[a]) } else if range.location > galley.starts[a] || (lines[a].isFixed && a == b && range.length < lines[a].length) { above = [lines[a]] }
        if lines[b].isWords { tail = lines[b].part(NSMaxRange(range) - galley.starts[b]..<lines[b].length) } else if NSMaxRange(range) == galley.starts[b], a != b || range.length == 0, above.isEmpty || a != b { below = [lines[b]] }
        var middle: [PaperLine] = []
        var caret: PaperSelection
        if new.isEmpty {
            if let head, let tail {
                let line = a != b && head.text.isEmpty && !tail.text.isEmpty ? tail : head.joined(tail)
                middle = [line]
                caret = PaperSelection(line.id, head.length)
            } else if let line = head ?? tail {
                middle = [line]
                caret = PaperSelection(line.id, head == nil ? 0 : line.length)
            } else {
                let line = PaperLine()
                middle = [line]
                caret = PaperSelection(line.id)
            }
        } else {
            middle = new
            let isPlain = new[0].isWords && new[0].type == .paragraph && new[0].look.isEmpty
            if var head {
                if new[0].isWords, head.length > 0 || isPlain {
                    // Words that go on from others take their style.
                    let own = middle[0]
                    head.text += own.text
                    head.rich = lines[a].part(0..<range.location - galley.starts[a]).rich.appending(own.rich, length: range.location - galley.starts[a], otherLength: own.length)
                    middle[0] = head
                } else if head.length > 0 { middle.insert(head, at: 0) } else if new[0].isWords { middle[0].id = head.id }
            }
            let last = middle[middle.count - 1]
            caret = PaperSelection(last.id, last.object == nil ? last.length : 1)
            if let tail, tail.length > 0 {
                if last.isWords {
                    middle[middle.count - 1] = last.joined(tail)
                } else {
                    var rest = tail
                    if a == b, head != nil, middle.contains(where: { $0.id == rest.id }) { rest.id = UUID() }
                    middle.append(rest)
                    caret = PaperSelection(rest.id)
                }
            } else if !last.isWords, below.isEmpty {
                // After a thing there's always a line to go on writing.
                if b + 1 < lines.count, lines[b + 1].isWords { caret = PaperSelection(lines[b + 1].id) } else {
                    let line = PaperLine()
                    middle.append(line)
                    caret = PaperSelection(line.id)
                }
            }
        }
        edit(a..<b + 1, above + middle + below, select: caret)
        view?.reveal(view?.selectedRange ?? range)
    }

    /// The lines of the selection, only with the words it has of them.
    func selected() -> [PaperLine] {
        let range = range
        guard range.length > 0 else { return [] }
        let a = galley.line(at: range.location), b = galley.line(at: NSMaxRange(range))
        return (a...b).compactMap { index in
            let line = lines[index]
            guard line.object == nil else { return index == b && NSMaxRange(range) == galley.starts[b] ? nil : line }
            let from = max(range.location - galley.starts[index], 0), to = min(NSMaxRange(range) - galley.starts[index], line.length)
            // Only its end, or only its beginning: nothing of it.
            if a != b, index == b, to == 0 { return nil }
            return line.part(from..<max(to, from))
        }
    }

    func paste(_ lines: [PaperLine]) {
        guard !lines.isEmpty else { return }
        replace(range, with: lines)
    }

    /// Puts a thing where the caret is, on a line of its own, and goes on after it.
    func add(_ object: PaperObject, look: ParagraphLook = ParagraphLook()) {
        endCell()
        let thing = PaperLine.thing(object, look: look), range = range, index = galley.line(at: NSMaxRange(range))
        // After what's chosen, or after the words when nothing was being written.
        let place = lines[index].isWords ? NSRange(location: NSMaxRange(range), length: 0) : NSRange(location: galley.starts[index] + galley.range(of: index).length, length: 0)
        replace(place, with: [thing])
        Sounds.play(.create)
        if case .table = object { begin(PaperCell(line: thing.id, row: 0, column: 0)) }
        if case .formula(let source) = object, source.isEmpty { asks = .formula(thing.id) }
    }

    func addPhoto(_ data: Data) {
        guard let size = PaperPictures.pixels(data) else { return }
        add(.picture(PaperPhoto(key: pictures.keep(data), width: size.width, height: size.height)))
    }

    func replacePhoto(_ id: UUID, with data: Data) {
        guard let size = PaperPictures.pixels(data) else { return }
        change(id) { line in
            guard case .picture(let old) = line.object else { return }
            line.type = .image
            line.object = .picture(PaperPhoto(key: pictures.keep(data), width: size.width, height: size.height, words: old.words))
        }
    }

    /// The next line starts a new sheet.
    func breakPage() {
        let range = range, index = galley.line(at: NSMaxRange(range))
        guard isAllWords(range) else {
            var next = PaperLine()
            next.look.breaksPage = true
            edit(index + 1..<index + 1, [next], select: PaperSelection(next.id))
            return
        }
        let (span, line, at) = without(range)
        if at == 0, line.length > 0 {
            var new = line
            new.look.breaksPage = true
            edit(span, [new], select: PaperSelection(line.id))
        } else {
            var tail = (at < line.length ? line.twin : line.next).joined(line.part(at..<line.length))
            if at == line.length { tail.type = .paragraph; tail.indent = 0 }
            tail.look.breaksPage = true
            edit(span, [line.part(0..<at), tail], select: PaperSelection(tail.id))
        }
        view?.reveal(view?.selectedRange ?? range)
    }

    /// Writes at the end: in the last line if it's empty, or in one more.
    func goOnAtEnd() {
        guard canEdit, let last = lines.last else { return }
        view?.becomeFirstResponder()
        if last.isWords, last.text.isEmpty || last.role == .body { view?.select(PaperSelection(last.id, last.length), scrolls: true) } else {
            let line = PaperLine()
            edit(lines.count..<lines.count, [line], select: PaperSelection(line.id))
        }
    }

    // MARK: - Lines

    /// Changes each line of the selection.
    private func each(things: Bool = false, _ work: (inout PaperLine, Int) -> Void) {
        guard let view else { return }
        let span = reach(range), select = view.selection
        var new = Array(lines[span])
        for at in new.indices where new[at].isWords || things { work(&new[at], span.lowerBound + at) }
        edit(span, new, select: select)
    }

    func change(_ id: UUID, _ work: (inout PaperLine) -> Void) {
        guard let index = galley.index(of: id), let view else { return }
        var new = lines[index]
        work(&new)
        edit(index..<index + 1, [new], select: view.selection)
    }

    func style(_ role: PaperRole) { each { line, _ in line = line.styled(role) } }

    /// A list, or plain text again when all of it is one already.
    func list(_ type: BlockType) {
        let isOn = lines[reach(range)].allSatisfy { $0.type == type || !$0.isWords }
        each { line, _ in
            if line.look.role != nil || !line.isList { line = line.styled(.body) }
            line.type = isOn ? .paragraph : type
            if line.type != .todo { line.isChecked = false }
        }
    }

    func indent(by step: Int) {
        each { line, index in
            guard step > 0 else { line.indent = max(line.indent - 1, 0); return }
            let above = index > 0 ? lines[index - 1] : nil
            // One level under the item above, as an outline goes; plain text as far as it likes.
            let most = line.isList ? BlockEditing.allowedIndent(after: above.map { BlockEditing.Shape($0.isList ? $0.type : .paragraph, indent: $0.indent) }) : BlockEditing.maxIndent
            line.indent = min(line.indent + 1, max(most, line.isList ? 1 : most))
        }
    }

    func align(_ align: PaperAlign) {
        each(things: true) { line, _ in
            if case .picture = line.object { line.look.align = align == .center || align == .justify ? nil : align; return }
            if case .formula = line.object { line.look.align = align == .center || align == .justify ? nil : align; return }
            guard line.isWords else { return }
            line.look.align = align == galley.ink.style(line.role).align ? nil : align
        }
    }

    func space(_ lines: Double) { each { line, _ in line.look.line = lines == galley.ink.style(line.role).line ? nil : lines } }

    // MARK: - Letters

    /// Changes the marks of what's selected, or of what's typed next.
    private func mark(_ work: @escaping (TextMarks, PaperTextStyle) -> TextMarks) {
        let range = range
        guard range.length > 0 else {
            write(with: work(caret.marks, galley.ink.style(of: lines[galley.line(at: range.location)])))
            return
        }
        each { line, index in
            let from = max(range.location - galley.starts[index], 0), to = min(NSMaxRange(range) - galley.starts[index], line.length)
            guard to > from else { return }
            let style = galley.ink.style(of: line)
            line.rich = line.rich.changing(from..<to, length: line.length) { work($0, style) }
        }
    }

    func toggle(_ mark: TextMarks) {
        let range = range
        var isOn = true
        if range.length == 0 { isOn = caret.marks.contains(mark) } else {
            for index in reach(range) where lines[index].isWords {
                let from = max(range.location - galley.starts[index], 0), to = min(NSMaxRange(range) - galley.starts[index], lines[index].length)
                if to > from, !lines[index].rich.allHave(mark, in: from..<to) { isOn = false; break }
            }
        }
        self.mark { marks, _ in
            var marks = isOn ? marks.subtracting(mark) : marks.union(mark)
            if !isOn, mark == .superscript { marks.remove(.subscript) }
            if !isOn, mark == .subscript { marks.remove(.superscript) }
            return marks
        }
    }

    func color(_ color: OptionColor?, background: Bool) {
        mark { marks, _ in
            var marks = marks.with(color, background: background)
            // "No color" also takes away the highlighter's.
            if background { marks.remove(.highlight) }
            return marks
        }
    }

    func resize(by step: Double) {
        mark { marks, style in
            let size = min(max(((marks.size ?? style.size) + step).rounded(), 6), 96)
            return marks.with(size: size == style.size ? nil : size)
        }
    }

    func resize(to size: Double) { mark { marks, style in marks.with(size: size == style.size ? nil : size) } }

    func face(_ face: PaperFace?) { mark { marks, style in marks.with(face: face == style.face ? nil : face) } }

    // MARK: - Things

    func tick(_ id: UUID) {
        guard let index = galley.index(of: id), canEdit else { return }
        // One that comes back, or that rings, is the calendar's too: it's done as anywhere else.
        if let block = block(of: id), block.dueDay != nil {
            save()
            editor.toggleChecked(block)
            follow()
            return
        }
        var new = lines[index]
        new.isChecked.toggle()
        guard let view else { return }
        edit(index..<index + 1, [new], select: view.selection)
    }

    /// A picture, wider or narrower. It follows the finger, and is one change when it's let go.
    func widen(_ id: UUID, to share: Double, isDone: Bool) {
        guard let index = galley.index(of: id), let view else { return }
        let line = widening?.id == id ? widening! : lines[index]
        widening = line
        // It's drawn to the quarters, where most pictures go.
        let near = [0.25, 0.5, 0.75, 1].first { abs($0 - share) < 0.02 }
        var new = line
        new.look.width = near ?? (min(max(share, 0.1), 1) * 100).rounded() / 100
        if near != nil, lines[index].look.width != near, Haptics.isEnabled { UISelectionFeedbackGenerator().selectionChanged() }
        view.willRelay()
        if isDone {
            widening = nil
            galley.reset(index, to: line)
            edit(index..<index + 1, [new], select: view.selection)
        } else {
            galley.reset(index, to: new)
        }
        view.didRelay()
    }

    func addCaption(to id: UUID) {
        guard let index = galley.index(of: id) else { return }
        if index + 1 < lines.count, lines[index + 1].look.role == .caption {
            view?.becomeFirstResponder()
            view?.select(PaperSelection(lines[index + 1].id, lines[index + 1].length), scrolls: true)
            return
        }
        let caption = PaperLine.words(.paragraph, "", role: .caption)
        view?.becomeFirstResponder()
        edit(index + 1..<index + 1, [caption], select: PaperSelection(caption.id))
        view?.reveal(view?.selectedRange ?? range)
    }

    /// A line's thing goes, and the caret stays where it was.
    func remove(_ id: UUID) {
        guard let index = galley.index(of: id) else { return }
        endCell()
        let next = index + 1 < lines.count ? PaperSelection(lines[index + 1].id) : index > 0 ? PaperSelection(lines[index - 1].id, lines[index - 1].length) : nil
        if lines.count == 1 {
            let line = PaperLine()
            edit(0..<1, [line], select: PaperSelection(line.id))
        } else {
            edit(index..<index + 1, [], select: next)
        }
    }

    func open(_ id: UUID) {
        guard let block = block(of: id) else { return }
        view?.resignFirstResponder()
        save()
        onOpen(block)
    }

    // MARK: - Around a table

    /// Return in a cell goes down, making a row when the last one has something in it.
    func nextRow() {
        guard let cell, let table else { return }
        if cell.row + 1 < table.rowCount { begin(PaperCell(line: cell.line, row: cell.row + 1, column: cell.column)); return }
        guard table.rowCount < TableContent.maxRows, table.rows[cell.row].contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { leaveTable(); return }
        change(cell.line) { $0.insertRow(at: cell.row + 1) }
        begin(PaperCell(line: cell.line, row: cell.row + 1, column: 0))
    }

    func nextColumn(_ step: Int) {
        guard let cell, let table else { return }
        let place = cell.row * table.columnCount + cell.column + step
        guard place >= 0 else { return }
        if place >= table.rowCount * table.columnCount {
            guard table.rowCount < TableContent.maxRows else { return }
            change(cell.line) { $0.insertRow(at: $0.rowCount) }
        }
        begin(PaperCell(line: cell.line, row: place / table.columnCount, column: place % table.columnCount))
    }

    /// On to the text after the table.
    func leaveTable() {
        guard let cell, let index = galley.index(of: cell.line) else { return }
        view?.becomeFirstResponder()
        if index + 1 < lines.count, lines[index + 1].isWords { view?.select(PaperSelection(lines[index + 1].id), scrolls: true) } else {
            let line = PaperLine()
            edit(index + 1..<index + 1, [line], select: PaperSelection(line.id))
        }
    }

    /// Changes the table being written in and stays in the cell that's now at that place.
    func rearrange(row: Int? = nil, column: Int? = nil, _ work: (inout TableContent) -> Void) {
        guard let cell else { return }
        view?.galleyForgetsWidths(cell.line)
        change(cell.line, work)
        guard let table else { return }
        begin(PaperCell(line: cell.line, row: min(max(row ?? cell.row, 0), table.rowCount - 1), column: min(max(column ?? cell.column, 0), table.columnCount - 1)))
    }
}
#endif
