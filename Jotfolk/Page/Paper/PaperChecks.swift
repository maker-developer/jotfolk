#if os(iOS) && DEBUG
import JotfolkCore
import JotfolkData
import SwiftData
import UIKit

/// Writes in a document the way the keyboard does, through the text view's own ways in, and looks at the
/// blocks that come out. `-paperDemo -paperState checks`, or `fuzz`, `speed`; each line it prints says PASS or
/// FAIL. What it watches for above all is words lost or put in another place.
@MainActor
final class PaperChecks {
    private let model: PaperModel
    private var view: PaperTextView { model.view! }
    private var repository: PageRepository { PageRepository(context: model.page.modelContext!) }
    private var failures = 0, passed = 0
    /// `-paperVerbose`: every step, for when one closes the app.
    private let verbose = ProcessInfo.processInfo.arguments.contains("-paperVerbose")

    init(_ model: PaperModel) { self.model = model }

    // MARK: - Saying it

    private func say(_ text: String) { print(text); fflush(stdout) }

    private func check(_ name: String, _ isRight: Bool, _ more: @autoclosure () -> String = "") {
        if isRight { passed += 1; say("PASS \(name)") } else { failures += 1; say("FAIL \(name) \(more())") }
    }

    private func same(_ name: String, _ got: String, _ wanted: String) { check(name, got == wanted, "\n   got    \(got)\n   wanted \(wanted)") }

    /// The document in short: `h1:Uno|p:Hola *mundo*|b1:punto|[tabla]`.
    private func short(_ lines: [PaperLine]) -> String {
        lines.map { line in
            let kind: String = switch line.type {
            case .heading1: "h1"; case .heading2: "h2"; case .heading3: "h3"; case .bulleted: "b"; case .numbered: "n"; case .todo: line.isChecked ? "x" : "t"
            case .quote: "q"; case .code: "c"; case .callout: "o"; case .paragraph: line.look.role.map { "\($0)" } ?? "p"
            default: "\(line.type)"
            }
            switch line.object {
            case .table(let table): return "[\(table.rows.map { $0.joined(separator: ",") }.joined(separator: ";"))]"
            case .picture: return "[foto]"
            case .rule: return "[---]"
            case .contents: return "[índice]"
            case .formula(let source): return "[$\(source)$]"
            case .sheets: return "[hoja]"
            case nil:
                let words = line.rich.segments(of: line.text).map { $0.marks.contains(.bold) ? "*\($0.text)*" : $0.text }.joined()
                return kind + (line.indent > 0 ? "\(line.indent)" : "") + (line.look.breaksPage == true ? "^" : "") + ":" + words.replacingOccurrences(of: "\n", with: "⏎")
            }
        }.joined(separator: "|")
    }

    private var now: String { short(model.lines) }

    /// What the blocks say, read apart from the model.
    private var stored: String {
        let pictures = PaperPictures()
        return short(model.page.orderedBlocks.compactMap { PaperLine($0, pictures: pictures, named: { _ in nil }) })
    }

    /// The text and its lines say the same, everywhere.
    private func sound() -> String? {
        let galley = model.galley, string = galley.storage.string as NSString
        guard galley.starts.count == galley.lines.count else { return "starts \(galley.starts.count) lines \(galley.lines.count)" }
        var at = 0
        for (index, line) in galley.lines.enumerated() {
            guard galley.starts[index] == at else { return "line \(index) starts at \(galley.starts[index]), not \(at)" }
            let length = line.shown.utf16.count
            guard at + length + 1 <= string.length else { return "line \(index) goes past the end" }
            guard string.substring(with: NSRange(location: at, length: length)) == line.shown else { return "line \(index) says \(line.shown), the text \(string.substring(with: NSRange(location: at, length: length)))" }
            guard string.character(at: at + length) == 10 else { return "line \(index) has no end" }
            if line.object == nil {
                let marks = galley.marks(in: NSRange(location: at, length: length))
                guard marks.normalized(textLength: length) == line.rich.normalized(textLength: length) else { return "marks of line \(index)" }
                let dresser = galley.ink.dresser(line)
                for (stretch, marks) in line.rich.stretches(length) {
                    var isRight = true
                    galley.storage.enumerateAttribute(.paperStamp, in: NSRange(location: at + stretch.location, length: stretch.length)) { value, _, _ in if value as? Int != dresser(marks)[.paperStamp] as? Int { isRight = false } }
                    guard isRight else { return "line \(index) isn't dressed" }
                }
            } else {
                guard (galley.storage.attribute(.attachment, at: at, effectiveRange: nil) as? PaperAttachment)?.line == line.id else { return "line \(index) lost its thing" }
            }
            at += length + 1
        }
        guard at == string.length else { return "\(string.length - at) letters left over" }
        guard Set(galley.lines.map(\.id)).count == galley.lines.count else { return "two lines with one name" }
        return nil
    }

    /// No row of letters off its sheet, none over another, no heading alone at a foot.
    private func laidOut(_ galley: PaperGalley) -> String? {
        galley.finish()
        guard galley.pitch > 0 else { return nil }
        var wrong: String?, last = CGRect(x: 0, y: -1, width: 0, height: 0)
        let manager = galley.manager
        manager.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: manager.numberOfGlyphs)) { rect, _, _, glyphs, stop in
            let offset = manager.characterIndexForGlyph(at: glyphs.location), index = galley.line(at: offset)
            let top = CGFloat(galley.page(at: rect.minY)) * galley.pitch, isThing = galley.lines[index].object != nil
            if rect.minY < last.maxY - 0.6 { wrong = "row at \(offset) over the one above: \(rect) \(last)" }
            if !isThing, rect.maxY > top + galley.room + 1, rect.height < galley.room { wrong = "row at \(offset) off its sheet: \(rect.maxY - top) of \(galley.room)" }
            if wrong != nil { stop.pointee = true }
            last = rect
        }
        if let wrong { return wrong }
        for index in galley.lines.indices.dropLast() where galley.lines[index].isHeading && galley.keepsNext(index) && galley.lines[index + 1].look.breaksPage != true {
            let mine = galley.page(at: galley.frame(of: index).maxY - 1), next = galley.page(of: index + 1)
            if mine != next { return "heading \(index) alone on sheet \(mine)" }
        }
        return nil
    }

    // MARK: - Doing it

    private func fresh(_ lines: [PaperLine]) {
        var pictures: [PaperLine] = lines
        if pictures.isEmpty { pictures = [PaperLine()] }
        model.bring(PaperDocument(setup: model.setup, parts: PaperClip.parts(pictures, model.pictures)), keepsPaper: true)
        model.save()
        model.undo.forget()
        view.becomeFirstResponder()
    }

    private func caret(_ line: Int, _ offset: Int = 0, to other: (Int, Int)? = nil) {
        let start = model.galley.starts[line] + offset, end = other.map { model.galley.starts[$0.0] + $0.1 } ?? start
        view.selectedRange = NSRange(location: start, length: end - start)
    }

    private func type(_ text: String) { for letter in text { view.insertText(String(letter)) } }

    private func p(_ text: String) -> PaperLine { .words(.paragraph, text) }

    func run(_ state: String) async {
        try? await Task.sleep(for: .milliseconds(600))
        switch state {
        case "speed": await speed()
        case "fuzz": await fuzz(sheets: false); model.sight = .sheets; await fuzz(sheets: true)
        default:
            await writing()
            await outside()
            await things()
            await pasting()
            sheets()
            model.sight = .sheets
            await writing()
            await things()
            model.sight = .write
        }
        say("DONE \(passed) passed, \(failures) failed")
    }

    private func writing() async {
        let place = model.sight == .sheets ? "sheets: " : ""
        func finish(_ name: String, _ wanted: String) {
            same(place + name, now, wanted)
            if let wrong = sound() { check(place + name + " (text)", false, wrong) }
            model.save()
            if stored != now { check(place + name + " (blocks)", false, "\n   blocks \(stored)\n   text   \(now)") }
        }

        fresh([])
        type("Hola mundo")
        finish("typing", "p:Hola mundo")
        view.insertText("\n")
        type("Dos")
        finish("return at the end", "p:Hola mundo|p:Dos")
        let first = model.lines[0].id
        caret(0, 4)
        view.insertText("\n")
        finish("return in the middle", "p:Hola|p: mundo|p:Dos")
        check(place + "the first half keeps its block", model.lines[0].id == first)
        view.deleteBackward()
        finish("backspace joins", "p:Hola mundo|p:Dos")
        check(place + "joined, it's still the same block", model.lines[0].id == first && view.selectedRange == NSRange(location: 4, length: 0), "\(view.selectedRange)")
        for _ in 0..<40 where model.undo.canUndo { view.undoManager?.undo() }
        same(place + "undone to the start", now, "p:")
        for _ in 0..<40 where model.undo.canRedo { view.undoManager?.redo() }
        finish("done again to the end", "p:Hola mundo|p:Dos")

        fresh([.words(.heading1, "Uno"), p("dos"), p("tres"), p("cuatro")])
        caret(1, 1, to: (3, 2))
        view.insertText("X")
        finish("a letter over three paragraphs", "h1:Uno|p:dXatro")
        view.undoManager?.undo()
        finish("and back", "h1:Uno|p:dos|p:tres|p:cuatro")
        caret(0, 0, to: (1, 0))
        view.deleteBackward()
        finish("taking a whole line leaves the next as it was", "p:dos|p:tres|p:cuatro")
        view.undoManager?.undo()
        finish("the line is back", "h1:Uno|p:dos|p:tres|p:cuatro")
        caret(0, 3)
        view.insertText("\n")
        type("t")
        finish("after a heading, text", "h1:Uno|p:t|p:dos|p:tres|p:cuatro")
        view.selectAll(nil)
        view.deleteBackward()
        check(place + "everything deleted", model.lines.count == 1 && model.lines[0].isEmpty, now)
        model.save()
        view.undoManager?.undo()
        finish("everything back", "h1:Uno|p:t|p:dos|p:tres|p:cuatro")

        // Shortcuts and lists.
        fresh([])
        type("- uno")
        finish("a list", "b:uno")
        view.insertText("\n")
        type("dos")
        view.insertText("\n")
        model.tab()
        type("dentro")
        view.insertText("\n")
        finish("its items", "b:uno|b:dos|b1:dentro|b1:")
        view.insertText("\n")
        view.insertText("\n")
        type("fuera")
        finish("return leaves the list", "b:uno|b:dos|b1:dentro|p:fuera")
        caret(1, 0)
        view.deleteBackward()
        finish("backspace makes it text", "b:uno|p:dos|b1:dentro|p:fuera")
        view.deleteBackward()
        finish("and then joins", "b:unodos|b1:dentro|p:fuera")
        for (keys, wanted) in [("# a", "h1:a"), ("## a", "h2:a"), ("### a", "h3:a"), ("1. a", "n:a"), ("[] a", "t:a"), ("> a", "q:a"), ("* a", "b:a"), ("--- ", "[---]|p: "), ("```x", "c:x"), ("a # b", "p:a # b")] {
            fresh([])
            type(keys)
            finish("“\(keys)”", wanted)
        }
        fresh([])
        type("# ")
        view.undoManager?.undo()
        finish("a shortcut undone stays as it was written", "p:# ")
        fresh([])
        type("```si x {")
        view.insertText("\n")
        type("y")
        view.insertText("\n")
        view.insertText("\n")
        type("z")
        finish("code keeps its rows, and is left", "c:si x {⏎y|p:z")
        fresh([p("uno")])
        caret(0, 3)
        model.softBreak()
        type("dos")
        finish("a row in the same paragraph", "p:uno⏎dos")

        // Marks.
        fresh([p("uno dos"), p("tres cuatro")])
        caret(0, 4, to: (1, 4))
        view.toggleBoldface(nil)
        finish("bold over two paragraphs", "p:uno *dos*|p:*tres* cuatro")
        caret(0, 7)
        type("!")
        finish("goes on in bold", "p:uno *dos!*|p:*tres* cuatro")
        view.toggleBoldface(nil)
        type("?")
        finish("and out of it", "p:uno *dos!*?|p:*tres* cuatro")
        caret(0, 0, to: (1, 11))
        view.toggleBoldface(nil)
        finish("all bold", "p:*uno dos!?*|p:*tres cuatro*")
        view.toggleBoldface(nil)
        finish("none", "p:uno dos!?|p:tres cuatro")
        while model.undo.canUndo { view.undoManager?.undo() }
        finish("marks undone", "p:uno dos|p:tres cuatro")

        // As the system writes: composing, correcting.
        fresh([p("caf")])
        caret(0, 3)
        view.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0))
        view.setMarkedText("é", selectedRange: NSRange(location: 1, length: 0))
        view.unmarkText()
        finish("a letter composed", "p:café")
        view.undoManager?.undo()
        finish("and undone", "p:caf")
        fresh([p("hloa mundo"), p("fin")])
        if let from = view.position(from: view.beginningOfDocument, offset: 0), let to = view.position(from: from, offset: 4), let range = view.textRange(from: from, to: to) { view.replace(range, withText: "hola") }
        finish("a word corrected", "p:hola mundo|p:fin")
        if let from = view.position(from: view.beginningOfDocument, offset: 5), let to = view.position(from: from, offset: 7), let range = view.textRange(from: from, to: to) { view.replace(range, withText: "A\nB") }
        finish("a piece dictated with a line in it", "p:hola A|p:Bin")
        fresh([p("uno"), p("dos")])
        view.selectedRange = NSRange(location: 0, length: view.textStorage.length)
        view.insertText("z")
        finish("over all of it, its end too", "p:z")

        // Styles, sheets, words.
        fresh([p("uno"), p("dos"), p("tres")])
        caret(0, 1, to: (1, 1))
        model.style(.heading2)
        finish("a style on two", "h2:uno|h2:dos|p:tres")
        caret(2, 0)
        model.breakPage()
        finish("a page break", "h2:uno|h2:dos|p^:tres")
        view.deleteBackward()
        finish("taken away with backspace", "h2:uno|h2:dos|p:tres")
        caret(2, 2)
        model.breakPage()
        finish("a page break through a paragraph", "h2:uno|h2:dos|p:tr|p^:es")
        caret(0, 0)
        model.style(.title)
        finish("a title", "title:uno|h2:dos|p:tr|p^:es")
        caret(0, 3)
        view.insertText("\n")
        type("x")
        finish("text after a title", "title:uno|p:x|h2:dos|p:tr|p^:es")
        fresh([p("sol y sol"), p("Sol")])
        model.isFinding = true
        model.query = "sol"
        check(place + "found three", model.found.count == 3)
        _ = model.replaceAll(with: "luna")
        finish("replaced", "p:luna y luna|p:luna")
        model.isFinding = false
        view.undoManager?.undo()
        finish("in one step", "p:sol y sol|p:Sol")
        let old = model.setup
        var other = old
        other.look = .classic
        type("a")
        model.set(other)
        type("b")
        check(place + "another look", model.paper.paperSetup.look == old.look || model.setup.look == .classic)
        model.save()
        check(place + "kept", model.paper.paperSetup.look == .classic)
        view.undoManager?.undo()
        view.undoManager?.undo()
        check(place + "the look undone in its turn", model.setup == old && now.contains("a"), now)
        model.save()
        check(place + "and kept so", model.paper.paperSetup == old)
    }

    /// Another hand in the same document.
    private func outside() async {
        func rest() async { try? await Task.sleep(for: .milliseconds(120)) }
        func block(_ line: Int) -> Block { model.block(of: model.lines[line].id)! }
        fresh([p("uno"), p("dos"), p("tres")])
        await rest()
        caret(1, 3)
        type(" más")
        repository.setText(block(2), "tres de fuera")
        await rest()
        same("a change elsewhere comes in while writing", now, "p:uno|p:dos más|p:tres de fuera")
        check("and the caret stays", view.selectedRange == NSRange(location: 11, length: 0), "\(view.selectedRange)")
        model.save()
        same("both are kept", stored, "p:uno|p:dos más|p:tres de fuera")
        caret(1, 7)
        type("!")
        let new = repository.insertBlock(in: model.page, after: block(0), text: "nuevo")
        await rest()
        same("a new block above", now, "p:uno|p:nuevo|p:dos más!|p:tres de fuera")
        type("?")
        same("the next letter goes where the caret was", now, "p:uno|p:nuevo|p:dos más!?|p:tres de fuera")
        repository.deleteBlock(new)
        await rest()
        same("and taken away", now, "p:uno|p:dos más!?|p:tres de fuera")
        model.save()
        same("kept", stored, now)
        fresh([p("el perro come"), p("fin")])
        await rest()
        caret(0, 13)
        type(" pan")
        repository.setText(block(0), "el gran perro come")
        await rest()
        same("two hands in one paragraph", now, "p:el gran perro come pan|p:fin")
        model.save()
        same("both kept in the block", stored, now)
        caret(0, 0)
        type("A")
        repository.deleteBlock(block(0))
        await rest()
        check("what was being written isn't taken away from here", now.contains("Ael gran perro come pan"), now)
        model.save()
        same("it has a block again", stored, now)
        fresh([p("uno"), p("dos")])
        await rest()
        caret(0, 3)
        type("X")
        model.save()
        repository.setText(block(1), "dos de fuera")
        await rest()
        view.undoManager?.undo()
        same("undoing mine leaves theirs", now, "p:uno|p:dos de fuera")
        model.save()
        same("in the blocks too", stored, now)
        // Written by an agent: hidden, then letter by letter.
        let made = repository.insertBlock(in: model.page, after: block(1), text: "escrito por Jot")
        await rest()
        let input = model.editor.input(made.uuid)
        check("a new line answers to an agent", input != nil && input?.wordCount == 15)
        input?.coverWords()
        check("its words wait", model.galley.manager.covered.count == 1)
        check("and it says where the caret is", input?.uncover(0.5) != nil)
        input?.showWords()
        check("they're seen", model.galley.manager.covered.isEmpty)
    }

    private func things() async {
        let place = model.sight == .sheets ? "sheets: " : ""
        func finish(_ name: String, _ wanted: String) {
            same(place + name, now, wanted)
            if let wrong = sound() { check(place + name + " (text)", false, wrong) }
            model.save()
            if stored != now { check(place + name + " (blocks)", false, "\n   blocks \(stored)\n   text   \(now)") }
        }
        let table = PaperLine.thing(.table(TableContent(rows: [["a", "b"], ["1", "2"]])))
        fresh([p("antes"), table, p("después")])
        caret(0, 2, to: (2, 3))
        view.deleteBackward()
        finish("deleting over a table", "p:anpués")
        view.undoManager?.undo()
        finish("the table is back", "p:antes|[a,b;1,2]|p:después")
        check(place + "with its cells in its block", model.page.orderedBlocks.contains { $0.type == .table && $0.table.rows == [["a", "b"], ["1", "2"]] })
        caret(2, 0)
        view.deleteBackward()
        check(place + "backspace chooses the table first", model.picked == model.lines[1].id, "\(view.selectedRange)")
        view.deleteBackward()
        finish("and then takes it away", "p:antes|p:|p:después")
        view.undoManager?.undo()
        finish("back again", "p:antes|[a,b;1,2]|p:después")
        caret(0, 1)
        caret(1, 0)
        view.insertText("w")
        finish("writing beside a table goes after it", "p:antes|[a,b;1,2]|p:w|p:después")
        view.undoManager?.undo()
        caret(0, 2, to: (1, 0))
        view.insertText("k")
        finish("up to a table, it stays", "p:ank|[a,b;1,2]|p:después")
        view.undoManager?.undo()
        // Its cells.
        model.begin(PaperCell(line: model.lines[1].id, row: 1, column: 0))
        view.field?.insertText("0")
        view.field?.insertText("0")
        same(place + "a cell written", now, "p:antes|[a,b;100,2]|p:después")
        view.field?.insertText("\t")
        view.field?.insertText("z")
        view.field?.insertText("\n")
        view.field?.insertText("nueva")
        finish("tab, and return makes a row", "p:antes|[a,b;100,2z;nueva,]|p:después")
        model.rearrange { $0.removeRow(at: 0) }
        finish("a row less", "p:antes|[100,2z;nueva,]|p:después")
        for _ in 0..<12 where model.undo.canUndo { view.field?.undoManager?.undo() ?? view.undoManager?.undo() }
        finish("the table undone", "p:antes|[a,b;1,2]|p:después")
        model.endCell()
        view.becomeFirstResponder()

        // Pictures.
        fresh([p("antes"), p("después")])
        caret(0, 5)
        model.addPhoto(PaperDemo.picture())
        finish("a photo", "p:antes|[foto]|p:después")
        let photo = model.page.orderedBlocks.first { $0.type == .image }?.asset?.data.count ?? 0
        check(place + "with its file", photo > 1000)
        model.change(model.lines[1].id) { $0.look.width = 0.5 }
        model.save()
        check(place + "half as wide", model.page.orderedBlocks.first { $0.type == .image }?.paragraphLook.width == 0.5)
        model.remove(model.lines[1].id)
        finish("taken away", "p:antes|p:después")
        view.undoManager?.undo()
        finish("and back", "p:antes|[foto]|p:después")
        check(place + "with the same file", model.page.orderedBlocks.first { $0.type == .image }?.asset?.data.count == photo)
        for _ in 0..<8 where model.undo.canUndo { view.undoManager?.undo() }
        finish("as if it had never been", "p:antes|p:después")
        for _ in 0..<8 where model.undo.canRedo { view.undoManager?.redo() }
        finish("again", "p:antes|p:después")

        // What names something else can't be written in.
        fresh([p("antes"), p("después")])
        let target = repository.createPage(title: "Otra página")
        repository.insertPageLink(in: model.page, after: model.block(of: model.lines[0].id), to: target)
        try? await Task.sleep(for: .milliseconds(120))
        same(place + "a link comes in", now, "p:antes|pageLink:→ Otra página|p:después")
        caret(1, 4)
        view.insertText("x")
        check(place + "it isn't written in", model.lines[1].text == "→ Otra página" && now.contains("p:x"), now)
        view.undoManager?.undo()
        caret(0, 3, to: (2, 2))
        view.insertText("-")
        same(place + "it goes with what's around it", now, "p:ant-spués")
        model.save()
        view.undoManager?.undo()
        model.save()
        check(place + "and still leads there", model.page.orderedBlocks.contains { $0.type == .pageLink && $0.linkedPageID == target.uuid }, stored)
        repository.deletePermanently(target)
    }

    private func pasting() async {
        func finish(_ name: String, _ wanted: String) {
            same(name, now, wanted)
            if let wrong = sound() { check(name + " (text)", false, wrong) }
            model.save()
            if stored != now { check(name + " (blocks)", false, "\n   blocks \(stored)\n   text   \(now)") }
        }
        let board = UIPasteboard.general
        fresh([p("ab")])
        caret(0, 1)
        board.string = "uno\n\ndos\ntres"
        view.paste(nil)
        finish("plain text", "p:auno|p:dos|p:tresb")
        view.undoManager?.undo()
        finish("in one step", "p:ab")
        board.string = "# Título\n\nTexto con **negrita**\n\n- uno\n- dos\n\n| a | b |\n|---|---|\n| 1 | 2 |"
        fresh([])
        view.paste(nil)
        finish("Markdown", "h1:Título|p:Texto con *negrita*|b:uno|b:dos|[a,b;1,2]|p:")
        board.setItems([["public.html": Data("<html><head><style>p{color:red}</style></head><body><h1>Uno &amp; dos</h1><p>Texto <b>fuerte</b>, <span style=\"font-weight:700\">más</span> y&nbsp;ya.</p><ul><li>a<ul><li>b</li></ul></li><li>c</li></ul><ol><li>d</li></ol><blockquote><p>cita</p></blockquote><table><tr><th>x</th><th>y</th></tr><tr><td>1</td><td><p>2</p></td></tr></table><pre>si x\n  y</pre></body></html>".utf8), "public.utf8-plain-text": "x"]])
        fresh([])
        view.paste(nil)
        finish("from the web", "h1:Uno & dos|p:Texto *fuerte*, *más* y\u{A0}ya.|b:a|b1:b|b:c|n:d|q:cita|[x,y;1,2]|c:si x⏎  y")
        board.setItems([["public.html": Data("<b style=\"font-weight:normal;\" id=\"docs-internal-guid-1\"><p dir=\"ltr\" style=\"text-align:center\"><span style=\"font-size:11pt;font-weight:400\">normal </span><span style=\"font-weight:700\">fuerte</span></p><br><h2><span style=\"font-weight:400\">Sub</span></h2></b>".utf8)]])
        fresh([])
        view.paste(nil)
        finish("from Google Docs", "p:normal *fuerte*|h2:Sub")
        check("centered", model.lines[0].look.align == .center)
        board.setItems([["public.html": Data("<p class=MsoTitle>Título</p><p class=MsoListParagraph style='text-indent:-18.0pt;mso-list:l0 level1 lfo1'><![if !supportLists]><span>1.<span>&nbsp;&nbsp;</span></span><![endif]>uno</p><p class=MsoNormal><o:p>&nbsp;</o:p></p><p class=MsoNormal>fin</p>".utf8)]])
        fresh([])
        view.paste(nil)
        finish("from Word", "title:Título|n:uno|p:fin")
        // Its own, there and back.
        let table = PaperLine.thing(.table(TableContent(rows: [["a", "b"], ["1", "2"]])))
        var bold = p("uno dos")
        bold.rich = RichText(runs: [.init(location: 4, length: 3, marks: .bold)])
        fresh([bold, table, .words(.heading1, "tres"), p("cuatro")])
        caret(0, 4, to: (2, 2))
        view.copy(nil)
        check("rich and plain on the pasteboard", board.contains(pasteboardTypes: ["public.html"]) && board.string == "dos\na\tb\n1\t2\ntr", board.string ?? "")
        caret(3, 6)
        view.paste(nil)
        finish("its own", "p:uno *dos*|[a,b;1,2]|h1:tres|p:cuatro*dos*|[a,b;1,2]|h1:tr")
        view.selectAll(nil)
        view.cut(nil)
        check("cut leaves one empty line", model.lines.count == 1 && model.lines[0].isEmpty, now)
        view.paste(nil)
        finish("and pasted all back", "p:uno *dos*|[a,b;1,2]|h1:tres|p:cuatro*dos*|[a,b;1,2]|h1:tr")
        view.copy(nil)
        let html = "<p>x</p>"
        board.setItems([["public.html": Data(html.utf8)]])
        fresh([p("medio")])
        caret(0, 2)
        view.paste(nil)
        finish("one paragraph goes into the line", "p:mexdio")
    }

    /// The sheets are right, and the PDF has the same ones.
    private func sheets() {
        for (name, parts) in [("report", PaperDemo.report()), ("long", PaperDemo.long())] {
            for look in PaperLook.allCases {
                let setup = PaperSetup(look: look), document = PaperDocument(setup: setup, parts: parts), pictures = PaperPictures()
                let lines = PaperLine.lines(of: document, pictures)
                let paper = PaperGalley(ink: PaperInk(sheets: setup, scale: 1), pictures: pictures)
                paper.set(lines)
                check("\(name), \(look): laid out", laidOut(paper) == nil, laidOut(paper) ?? "")
                let starts = paper.pageStarts()
                for scale in [0.6487, 1.3] {
                    let screen = PaperGalley(ink: PaperInk(sheets: setup, scale: scale), pictures: pictures, gap: 18)
                    screen.set(lines)
                    check("\(name), \(look): the same \(starts.count) sheets at \(scale)", screen.pageStarts() == starts, "\(zip(screen.pageStarts(), starts).enumerated().first { $0.element.0 != $0.element.1 }.map { "from sheet \($0.offset): \($0.element)" } ?? "\(screen.pageStarts().count)")")
                    if screen.pageStarts() != starts { say("   \(screen.pageStarts().prefix(20))\n   \(starts.prefix(20))"); for index in max(0, paper.line(at: 26500) - 2)..<paper.line(at: 26700) + 4 { say("   \(index) \(lines[index].type) \(screen.frame(of: index)) \(paper.frame(of: index)) page \(screen.page(of: index)) \(paper.page(of: index)) starts \(paper.starts[index])") } }
                }
                // Laid out piece by piece it's no different.
                let slow = PaperGalley(ink: PaperInk(sheets: setup, scale: 1), pictures: pictures)
                slow.hold(at: 1500)
                slow.set(lines)
                while slow.goOn(by: 1700) {}
                check("\(name), \(look): piece by piece", slow.pageStarts() == starts)
            }
        }
    }

    // MARK: - At random

    private struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state ^ (state >> 29)
        }
    }

    /// Hundreds of things at random; after each the text and its lines agree. Then all of it undone, and all
    /// done again, must be what was there and what there was.
    private func fuzz(sheets: Bool) async {
        for seed in 1...8 {
            var dice = Dice(state: UInt64(seed) &* 7919)
            fresh([.words(.heading1, "Inicio"), p("El perro come pan."), .thing(.table(TableContent(rows: [["a", "b"], ["1", "2"]]))), .words(.bulleted, "uno"), .words(.bulleted, "dos"), p("fin")])
            let start = model.lines.map(\.text), first = now
            var wrong: String?, last = ""
            for step in 0..<220 {
                let end = model.galley.end
                let a = Int.random(in: 0...end, using: &dice), b = min(end, a + Int.random(in: 0...12, using: &dice))
                if Int.random(in: 0..<3, using: &dice) == 0 { view.selectedRange = NSRange(location: a, length: Bool.random(using: &dice) ? b - a : 0) }
                let what = Int.random(in: 0..<22, using: &dice)
                if verbose { say("\(seed).\(step) \(what) at \(view.selectedRange) of \(end): \(now)") }
                switch what {
                case 0...5: last = "letters"; type(["casa ", "sol", "é", " y ", "# ", "- "].randomElement(using: &dice)!)
                case 6, 7: last = "return"; view.insertText("\n")
                case 8...10: last = "backspace"; view.deleteBackward()
                case 11: last = "bold"; view.toggleBoldface(nil)
                case 12: last = "style"; model.style(PaperRole.allCases.randomElement(using: &dice)!)
                case 13: last = "list"; model.list([.bulleted, .numbered, .todo].randomElement(using: &dice)!)
                case 14: last = "tab"; model.tab()
                case 15: last = "outdent"; model.indent(by: -1)
                case 16: last = "undo"; view.undoManager?.undo()
                case 17: last = "redo"; view.undoManager?.redo()
                case 18: last = "copy and paste"; view.copy(nil); view.selectedRange = NSRange(location: Int.random(in: 0...model.galley.end, using: &dice), length: 0); view.paste(nil)
                case 19: last = "break"; Bool.random(using: &dice) ? model.breakPage() : model.softBreak()
                case 20: last = "thing"; model.add(Bool.random(using: &dice) ? .rule : .contents)
                default: last = "corrected"; if let from = view.position(from: view.beginningOfDocument, offset: a), let to = view.position(from: view.beginningOfDocument, offset: b), let range = view.textRange(from: from, to: to) { view.replace(range, withText: "ver\ndad") }
                }
                if step % 37 == 0 { model.save(); if stored != now { wrong = "blocks differ after \(last) at \(step)\n   \(stored)\n   \(now)"; break } }
                if let bad = sound() { wrong = "\(bad), after \(last) at step \(step)"; break }
            }
            check("\(sheets ? "sheets" : "write"), at random \(seed)", wrong == nil, wrong ?? "")
            if wrong != nil { continue }
            model.save()
            let final = now
            if sheets { check("sheets, at random \(seed): laid out", laidOut(model.galley) == nil, laidOut(model.galley) ?? "") }
            while model.undo.canUndo { view.undoManager?.undo() }
            same("undone \(seed)", now, first)
            check("undone, sound \(seed)", sound() == nil && model.lines.map(\.text) == start, sound() ?? "")
            model.save()
            same("undone, in the blocks \(seed)", stored, now)
            while model.undo.canRedo { view.undoManager?.redo() }
            same("done again \(seed)", now, final)
            model.save()
            same("done again, in the blocks \(seed)", stored, now)
            await Task.yield()
        }
    }

    // MARK: - How long it takes

    private func speed() async {
        for sight in [PaperSight.write, .sheets] {
            model.sight = sight
            var clock = Date.now
            model.bring(PaperDocument(setup: PaperSetup(number: .footerCenter), parts: PaperDemo.long()))
            say("\(sight): brought in \(ms(clock)) ms, \(model.lines.count) lines, \(model.galley.storage.length) letters")
            clock = .now
            model.save()
            say("\(sight): first save \(ms(clock)) ms")
            view.becomeFirstResponder()
            try? await Task.sleep(for: .seconds(2.5))
            say("\(sight): \(model.pages) sheets")
            for (name, part) in [("start", 0.02), ("middle", 0.5), ("end", 0.98)] {
                view.selectedRange = NSRange(location: Int(Double(model.galley.end) * part), length: 0)
                view.reveal(view.selectedRange, animated: false)
                view.layoutIfNeeded()
                try? await Task.sleep(for: .seconds(0.6))
                var all: [Double] = []
                for letter in "Una frase escrita aquí para ver cuánto tarda cada letra en salir, con sus líneas nuevas incluidas y alguna más.\nOtra línea." {
                    clock = .now
                    view.insertText(String(letter))
                    view.layoutIfNeeded()
                    all.append(ms(clock))
                    try? await Task.sleep(for: .milliseconds(30))
                }
                let sorted = all.sorted()
                say("\(sight), \(name): a letter takes \(sorted[sorted.count / 2]) ms, the slowest \(sorted.last!) ms, 95% under \(sorted[sorted.count * 95 / 100])")
            }
            scrolling()
            clock = .now
            model.save()
            say("\(sight): save \(ms(clock)) ms")
            clock = .now
            view.undoManager?.undo()
            say("\(sight): undo \(ms(clock)) ms")
            if let wrong = sound() { say("FAIL \(wrong)") }
        }
    }

    /// What a step of the finger costs, at each size.
    private func scrolling() {
        for zoom in [nil, 1.5] as [CGFloat?] {
            if zoom != nil, model.sight == .write { continue }
            view.zoom(to: zoom)
            RunLoop.main.run(until: .now + 0.8)
            var all: [Double] = []
            for step in 0..<240 {
                let clock = Date.now
                view.contentOffset.y = 4000 + CGFloat(step) * 24
                view.layoutIfNeeded()
                CATransaction.flush()
                all.append(ms(clock))
                RunLoop.main.run(until: .now + 0.004)
            }
            let sorted = all.sorted()
            say("\(model.sight), scrolling at \(zoom.map { "\($0)" } ?? "fit"): \(sorted[sorted.count / 2]) ms, 95% under \(sorted[sorted.count * 95 / 100]), the slowest \(sorted.last!)")
        }
        view.zoom(to: nil)
        RunLoop.main.run(until: .now + 0.8)
    }

    private func ms(_ since: Date) -> Double { (Date.now.timeIntervalSince(since) * 10_000).rounded() / 10 }
}
#endif
