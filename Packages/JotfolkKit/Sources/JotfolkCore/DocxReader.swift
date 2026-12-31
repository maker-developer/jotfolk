import Foundation

/// Reads anyone's Word file.
///
/// It goes through the file once and leaves what it finds as drafts, each with how it really looks
/// after all its styles. Only then is it known what's usual in the document, which becomes how it's
/// set up; what a paragraph or a few words have apart from that is what somebody did by hand.
///
/// Nothing in here trusts the file: how deep it goes, how many things it has and how big they are
/// all have an end.
final class DocxReader {
    typealias Node = Docx.Node

    struct Draft {
        var text = ""
        var runs: [(length: Int, look: DocxRun)] = []
        var style: String?
        var role: PaperRole?
        /// As it is, and only what the paragraph itself says.
        var look = DocxLook(), own = DocxLook()
        var type: BlockType = .paragraph
        var indent = 0
        var isChecked = false
        var breaksPage: Bool?
        var list: String?
        /// Word's own number, and how it writes it.
        var number: Int?, label = ""
        /// How far in its list is, to tell which one is inside which.
        var left = 0.0
        /// Its look isn't anyone's idea of the document's (a footnote).
        var isAside = false
        var isGuessed = false
    }

    enum Item {
        case draft(Draft)
        case table(TableContent)
        /// With the points it takes on paper.
        case picture(PaperPicture, width: Double?, height: Double?)
        case rule, contents
        case equation(String, PaperPicture?)
    }

    private enum Piece {
        case text(String, DocxRun)
        case check(Bool)
        case pageBreak, contents, rule
        case picture(PaperPicture, width: Double?, height: Double?)
        case equation(String, PaperPicture)
        case math(Node, isAlone: Bool)
        case box([Node])
    }

    private struct Field { var code = ""; var isResult = false; var isHiding = true; var isTicked: Bool?; var start: Int; var paragraph: Int }

    private let file: OfficeFile
    private let entries: [String: ZipReader.Entry]
    private var body: [Node]
    /// Written by us, and nobody has touched it since.
    private let isOurs: Bool
    /// Ours once, and saved again by another program: it says things its own way, but our styles are there.
    private let wasOurs: Bool
    private let styles: DocxStyles
    private var numbering: DocxNumbering
    /// What the document points at, and what the part being read does: each has its own.
    private let targets: [OfficeFile.Relation]
    private var relations: [String: OfficeFile.Relation] = [:]

    private var items: [Item] = []
    private var pieces: [Piece] = []
    /// What a paragraph whose end was deleted leaves for the next one.
    private var held: [Piece] = []
    private var willBreak = false
    private var fields: [Field] = []
    private var hiding = 0
    private var paragraphs = 0
    private var sections: [(start: Int, node: Node)] = []
    private var sectionStart = 0
    private var notes: [(isEnd: Bool, id: String)] = []
    /// In a header the page's number is a mark, to know where it goes.
    private var isInEdge = false
    private var isInNote = false
    private var nested = 0
    /// In a cell there are only words, formulas too; these are the ones found there, in LaTeX.
    private var isInCell = false
    private var framed: [(latex: String, plain: String)] = []
    private var bytesLeft = 400_000_000
    private var known: [String: PaperPicture] = [:]

    /// `nested` is how many tables and text boxes there can be one inside another: a background
    /// thread's stack is small, and nobody can read past the third anyway.
    private static let most = (items: 150_000, depth: 48, nested: 12, part: 80_000_000, picture: 80_000_000, pictures: 4_000)

    // MARK: - The file

    init?(_ data: Data, inflate: @escaping ZipReader.Inflate) {
        guard let file = OfficeFile(data, inflate: inflate) else { return nil }
        let entries = Dictionary(file.zip.files.map { ($0.path.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        func tree(_ path: String) -> Node? { Self.xml(path, entries, file)?.root }
        let named = tree("_rels/.rels")?.all("Relationship").first { $0["Type"]?.hasSuffix("/officeDocument") == true }?["Target"]
        let main = named.map { $0.hasPrefix("/") ? String($0.dropFirst()) : $0 } ?? "word/document.xml"
        guard let body = tree(main)?.child("body") else { return nil }
        let targets = file.relations(of: main)
        func related(_ type: String, _ usual: String) -> Node? { tree(targets.first { $0.type == type }?.target ?? usual) }
        self.file = file
        self.entries = entries
        self.body = body.children
        self.targets = targets
        relations = Dictionary(targets.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        styles = DocxStyles(related("styles", "word/styles.xml"), theme: related("theme", "word/theme/theme1.xml"))
        numbering = DocxNumbering(related("numbering", "word/numbering.xml"), styles: styles)
        isOurs = tree("docProps/app.xml")?.child("Application")?.text == Docx.maker
        wasOurs = !isOurs && styles.has(Docx.gap) && styles.has(Docx.figure) && styles.has(Docx.style(.callout))
    }

    private static func xml(_ path: String, _ entries: [String: ZipReader.Entry], _ file: OfficeFile) -> XMLNodes? {
        guard let entry = entries[path.lowercased()], entry.size <= most.part, entry.compressedSize <= most.part, let data = try? file.zip.contents(of: entry, inflate: file.inflate), data.count <= most.part else { return nil }
        return XMLNodes(data)
    }

    private func tree(_ path: String) -> Node? { Self.xml(path, entries, file)?.root }

    // MARK: - The document

    func document() -> PaperDocument? {
        walk(body, 0)
        body = []
        if sections.last.map({ $0.start != sectionStart }) ?? true, sectionStart < items.count { sections.append((sectionStart, Node("sectPr", [:]))) }
        var setup = PaperSetup()
        let chosen = readSections(&setup)
        readNotes()
        breakSections()
        if !isOurs, case .draft(var first)? = items.first { first.breaksPage = nil; items[0] = .draft(first) }
        dress(&setup)
        let title = tree("docProps/core.xml")?.child("title")?.text.trimmingCharacters(in: isOurs ? CharacterSet() : .whitespacesAndNewlines) ?? ""
        var parts = compose(setup, room: chosen)
        if !isOurs { while case .paragraph(let last)? = parts.last, last.text.isEmpty, last.type == .paragraph { parts.removeLast() } }
        // A file always has a paragraph, though nothing was ever written in it.
        if parts.count == 1, case .paragraph(let only) = parts[0], only.text.isEmpty, only.type == .paragraph, only.look.isEmpty { parts = [] }
        return PaperDocument(title: title, setup: setup, parts: parts)
    }

    private func walk(_ nodes: [Node], _ depth: Int) {
        guard depth < Self.most.depth else { return }
        for node in nodes {
            guard items.count < Self.most.items else { return }
            switch node.name {
            case "p": paragraph(node, depth)
            case "tbl": if hiding == 0 { table(node, depth) }
            case "sdt":
                let content = node.child("sdtContent")?.children ?? []
                if Docx.gallery(node) == "table of contents" { contents(content, depth) } else { walk(content, depth + 1) }
            case "ins", "moveTo", "smartTag", "customXml", "sdtContent": walk(node.children, depth + 1)
            case "AlternateContent": walk(chosen(node), depth + 1)
            case "oMathPara", "oMath": formulas(node).forEach { put(.equation($0, nil)) }
            case "sectPr": endSection(node)
            default: break
            }
        }
    }

    private func endSection(_ node: Node) {
        sections.append((sectionStart, node))
        sectionStart = items.count
    }

    /// Of a thing told in two ways, the new one if it's of a kind known here and the old one if
    /// not: never both, which are the same.
    private func chosen(_ node: Node) -> [Node] {
        let known: Set<String> = ["wps", "wpg", "wpc", "w14", "w15", "w16", "wp14", "w16cid", "w16cex", "pic14"]
        for choice in node.children where choice.name == "Choice" {
            let needs = (choice["Requires"] ?? "").split(separator: " ").map(String.init)
            if !needs.isEmpty, needs.allSatisfy(known.contains) { return choice.children }
        }
        return node.child("Fallback")?.children ?? []
    }

    /// Word's table of contents in its own box: its heading stays as words, and all its lines are
    /// one part here.
    private func contents(_ nodes: [Node], _ depth: Int) {
        let titles = nodes.prefix { $0.name == "p" && styles.name($0.child("pPr", "pStyle")?.w()) == "tocheading" }
        walk(Array(titles), depth + 1)
        put(.contents)
    }

    // MARK: - Paragraphs

    private func paragraph(_ node: Node, _ depth: Int) {
        paragraphs += 1
        let facts = node.child("pPr"), style = facts?.child("pStyle")?.w()
        // A field that nobody closed would take the rest of the document with it.
        if hiding > 0, let last = fields.last, paragraphs - last.paragraph > 2 && !last.isResult || styles.role(style).map({ [.heading1, .heading2, .heading3].contains($0) }) == true { fields = []; hiding = 0 }
        let wasHiding = hiding > 0
        let base = styles.paragraph(style)
        pieces = held
        held = []
        collect(node.children, base.run, false, depth + 1)
        let marks = facts?.child("rPr")
        // The end of a paragraph can be what was deleted: then it goes on in the next one.
        if marks?.child("del") != nil || marks?.child("moveFrom") != nil, facts?.child("sectPr") == nil {
            held = pieces
            return
        }
        let isEmpty = pieces.isEmpty
        var draft = Draft()
        draft.style = style
        draft.own = DocxLook(facts)
        draft.look = draft.own.over(base.look)
        draft.role = isOurs ? nil : styles.role(style)
        if let outline = draft.own.outline { draft.role = DocxStyles.role(outline: outline) ?? draft.role }
        draft.breaksPage = isOurs ? draft.own.breaksPage : draft.look.breaksPage == true ? true : nil
        draft.isAside = isInNote
        if !(wasHiding && isEmpty) { listing(&draft) }
        // The lines of a field's result that hide (a table of contents) leave nothing behind.
        if !(wasHiding && isEmpty) { settle(draft, isEmpty: isEmpty, depth) }
        if let section = facts?.child("sectPr") { endSection(section) }
    }

    /// The list a paragraph is in, by itself or by its style, and the number it has there.
    private func listing(_ draft: inout Draft) {
        var list = draft.own.list, place = draft.own.level
        if list == nil, let named = styles.list(of: draft.style) {
            list = named.list
            place = place ?? numbering.place(of: named.style, in: named.list) ?? named.level
        }
        guard let list, list != "0", let level = numbering.level(list, min(max(place ?? 0, 0), 8)) else { return }
        let at = min(max(place ?? 0, 0), 8)
        guard let next = numbering.next(list, at), level.isBullet || !next.label.isEmpty else { return }
        draft.list = list
        draft.indent = min(at, BlockEditing.maxIndent)
        draft.left = draft.own.left ?? level.left ?? draft.look.left ?? 0
        if isOurs {
            draft.type = list == "1" ? .bulleted : list == "2" ? .toggle : .numbered
        } else if level.isBullet {
            draft.type = level.isBox ? .todo : wasOurs && level.text == "▸" ? .toggle : .bulleted
        } else {
            draft.type = .numbered
            draft.number = next.number
            draft.label = next.label.trimmingCharacters(in: .whitespaces)
        }
    }

    /// Turns the pieces of a paragraph into what the document is made of: words, and what stands
    /// on its own between them.
    private func settle(_ draft: Draft, isEmpty: Bool, _ depth: Int) {
        var draft = draft, words: [(String, DocxRun)] = [], later: [Item] = [], isStart = true, didAdd = false, afterPicture = false
        // What's waiting to be said: whether it's anything, and whether it ends its line.
        var isBlank = true, isEnded = false
        func add(_ item: Item) { put(item); didAdd = true }
        func flush(always: Bool = false) {
            while !isOurs, let last = words.last, last.0.hasSuffix("\n") {
                words[words.count - 1].0 = String(last.0.dropLast())
                if words[words.count - 1].0.isEmpty { words.removeLast() }
            }
            guard always || words.contains(where: { !$0.0.isEmpty }) else { return }
            var out = draft
            fill(&out, words, isStart: isStart)
            words = []; isBlank = true; isEnded = false
            add(.draft(out))
            // What comes after in the same paragraph isn't another item of its list.
            draft.type = .paragraph; draft.list = nil; draft.number = nil; draft.breaksPage = nil
            isStart = false
        }

        // A formula with nothing around it but, at most, its number.
        let texts = pieces.compactMap { if case .text(let text, _) = $0 { text } else { nil } }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        var hasMath = false, hasMore = false
        for piece in pieces {
            switch piece {
            case .math: hasMath = true
            case .text, .contents: break
            default: hasMore = true
            }
        }
        let isTag = Self.isTag(texts)
        if hasMath, !hasMore, !isInCell, texts.isEmpty || isTag || texts == "." || texts == "," {
            for piece in pieces { if case .math(let node, _) = piece { formulas(node).forEach { add(.equation(isTag ? $0 + " \\qquad " + texts : $0, nil)) } } }
            return
        }

        for piece in pieces {
            switch piece {
            case .text(let text, let look):
                let text = afterPicture && words.isEmpty && text.hasPrefix("\n") ? String(text.dropFirst()) : text
                guard !text.isEmpty else { continue }
                words.append((text, look))
                afterPicture = false
                if isBlank, !text.allSatisfy(\.isWhitespace) { isBlank = false }
                isEnded = text.hasSuffix("\n")
            case .check(let isOn):
                words.append((isOn ? "\u{10F0F1}" : "\u{10F0F0}", DocxRun()))
                isBlank = false; isEnded = false
            case .pageBreak:
                flush()
                willBreak = true
            case .contents:
                flush()
                add(.contents)
            case .rule:
                flush()
                add(.rule)
            case .equation(let formula, var picture):
                flush()
                picture.align = draft.look.align ?? .left
                add(.equation(formula, picture))
            case .math(let node, let isAlone):
                if isAlone, !isInCell { later += formulas(node).map { .equation($0, nil) }; continue }
                let plain = DocxMath.plain(node)
                if isInCell { formulas(node).forEach { framed.append(($0, plain)) } }
                words.append((plain, DocxRun()))
                isBlank = false; isEnded = false
            case .picture(let picture, let width, let height):
                // In the middle of a sentence it waits for its end; on a line of its own, it's its turn.
                if isBlank { words = [] } else if isEnded { flush() } else { later.append(.picture(picture, width: width, height: height)); continue }
                put(align(.picture(picture, width: width, height: height), draft.look.align))
                didAdd = true
                afterPicture = true
            case .box(let nodes):
                later += within { walk(nodes, depth + 1) }
            }
        }
        let onlyBroke = !isEmpty && pieces.allSatisfy { if case .pageBreak = $0 { true } else { false } }
        flush(always: !didAdd && later.isEmpty && !onlyBroke)
        later.forEach { add(align($0, draft.look.align)) }
        // A line under an empty paragraph is a line across the page.
        if draft.own.hasRule == true || draft.style.map({ styles.name($0) == "horizontalline" }) == true {
            if case .draft(let last)? = items.last, last.text.allSatisfy(\.isWhitespace), last.type == .paragraph, last.breaksPage != true { items.removeLast() }
            put(.rule)
        }
    }

    /// The number of a formula: "(2.1)".
    private static func isTag(_ text: String) -> Bool { text.count <= 8 && text.contains(where: \.isNumber) && text.first == "(" && text.last == ")" }

    private func align(_ item: Item, _ align: PaperAlign?) -> Item {
        guard case .picture(var picture, let width, let height) = item, let align, picture.align == .left else { return item }
        picture.align = align
        return .picture(picture, width: width, height: height)
    }

    /// Adds what's next, on a new sheet if that's where it goes.
    private func put(_ item: Item) {
        var item = item
        if willBreak {
            willBreak = false
            if case .draft(var draft) = item { draft.breaksPage = true; item = .draft(draft) } else {
                var empty = Draft()
                empty.breaksPage = true
                items.append(.draft(empty))
            }
        }
        items.append(item)
    }

    /// What `work` finds, apart from the rest.
    private func within(_ work: () -> Void) -> [Item] {
        guard nested < Self.most.nested else { return [] }
        nested += 1
        defer { nested -= 1 }
        let (outside, before, breaks, holding) = (items, pieces, willBreak, held)
        items = []; willBreak = false; held = []
        work()
        let found = items
        (items, pieces, willBreak, held) = (outside, before, breaks, holding)
        return found
    }

    private func fill(_ draft: inout Draft, _ words: [(String, DocxRun)], isStart: Bool) {
        var words = words
        // While it's not known if a box is the paragraph's own, it's a sign no text has.
        func isMark(_ character: Character) -> Bool? { character == "\u{10F0F1}" || character == "\u{10F0F2}" ? true : character == "\u{10F0F0}" ? false : nil }
        var whole = words.map(\.0).joined()
        if !isOurs {
            // Boxes drawn as letters count too.
            for (index, word) in words.enumerated() where word.0.contains(where: { "☐☑☒".contains($0) }) {
                words[index].0 = word.0.replacingOccurrences(of: "☐", with: "\u{10F0F0}").replacingOccurrences(of: "☑", with: "\u{10F0F1}").replacingOccurrences(of: "☒", with: "\u{10F0F2}")
            }
            whole = words.map(\.0).joined()
        }
        if !isOurs, isStart, draft.type == .paragraph, draft.role == nil, let mark = Self.typed(whole) {
            // The sign goes, and what's left is an item like any other.
            draft.type = mark.number == nil ? .bulleted : .numbered
            draft.number = mark.number; draft.label = mark.label
            draft.list = "typed"
            draft.left = draft.look.left ?? 0
            draft.indent = min(max(0, Int((draft.left / 36).rounded()) - 1), BlockEditing.maxIndent)
            var gone = mark.length
            for index in words.indices where gone > 0 {
                let units = Array(words[index].0.utf16), cut = min(gone, units.count)
                words[index].0 = String(decoding: units[cut...], as: UTF16.self)
                gone -= cut
            }
        }
        let boxes = whole.count { isMark($0) != nil }
        if boxes == 1, isStart, let first = whole.first(where: { !$0.isWhitespace }), let isOn = isMark(first), draft.role == nil {
            draft.type = .todo
            draft.isChecked = isOn
            if draft.list == nil, !isOurs { draft.indent = min(max(0, Int(((draft.look.left ?? 0) + min(0, draft.look.first ?? 0)) / (wasOurs ? Double(Docx.step) / 20 : 36) + 0.4)), BlockEditing.maxIndent) }
            // The box goes, and the space between it and what it's about.
            var isAfter = false, isDone = false
            for index in words.indices where !isDone {
                var rest = Substring(words[index].0)
                while let next = rest.first {
                    if isMark(next) != nil { isAfter = true } else if !next.isWhitespace || isOurs && next != "\t" { isDone = true; break }
                    rest.removeFirst()
                    if isOurs, isAfter, next == "\t" { isDone = true; break }
                }
                words[index].0 = String(rest)
            }
        } else if boxes > 0 {
            for index in words.indices { words[index].0 = words[index].0.replacingOccurrences(of: "\u{10F0F0}", with: "☐").replacingOccurrences(of: "\u{10F0F1}", with: "☑").replacingOccurrences(of: "\u{10F0F2}", with: "☒") }
        }
        draft.text = words.map(\.0).joined()
        draft.runs = words.compactMap { $0.0.isEmpty ? nil : ($0.0.utf16.count, $0.1) }
    }

    /// A list somebody typed, with its signs as letters: "• " at the start or, as TextEdit writes
    /// them all, between two tabs. A number needs the tabs: "1. " may well be how a title starts.
    private static func typed(_ text: String) -> (length: Int, label: String, number: Int?)? {
        let bare = text.drop { $0 == "\t" }, tabs = text.count - bare.count
        guard tabs < 4, let first = bare.first else { return nil }
        let sign = bare.prefix { !$0.isWhitespace }, after = bare[sign.endIndex...].prefix { $0.isWhitespace }
        guard sign.count <= 5, !after.isEmpty, bare.count > sign.count + after.count else { return nil }
        let length = tabs + sign.utf16.count + after.utf16.count
        if sign.count == 1, "•◦▪‣●○■∙".contains(first) || "⁃–-".contains(first) && tabs > 0 && after.first == "\t" { return (length, "", nil) }
        guard tabs > 0, after.first == "\t" else { return nil }
        let name = sign.filter { !".()".contains($0) }
        if let number = Int(name), number > 0, number < 1000 { return (length, sign == name ? sign + "." : String(sign), number) }
        guard name.count == 1, let letter = name.lowercased().unicodeScalars.first, ("a"..."z").contains(letter) else { return nil }
        return (length, sign == name ? sign + "." : String(sign), Int(letter.value) - 96)
    }

    // MARK: - What a paragraph has in it

    private func say(_ text: String, _ look: DocxRun) {
        if hiding == 0, !text.isEmpty { pieces.append(.text(text, look)) }
    }

    private func collect(_ nodes: [Node], _ base: DocxRun, _ isLink: Bool, _ depth: Int) {
        guard depth < Self.most.depth else { return }
        for node in nodes {
            switch node.name {
            case "r": run(node, base, isLink, depth)
            case "hyperlink":
                let start = pieces.count
                collect(node.children, base, true, depth + 1)
                if let target = (node["r:id"] ?? node.w("id")).flatMap({ relations[$0] }), target.isExternal { address(target.target, from: start) }
            case "fldSimple":
                open(node.w("instr") ?? "")
                separate()
                collect(node.children, base, isLink, depth + 1)
                close()
            case "ins", "moveTo", "smartTag", "customXml", "dir", "bdo", "sdtContent": collect(node.children, base, isLink, depth + 1)
            case "sdt":
                if let box = node.child("sdtPr")?.child("checkbox") { if hiding == 0 { pieces.append(.check(box.child("checked").map(\.wIsOn) ?? false)) } } else { collect(node.child("sdtContent")?.children ?? [], base, isLink, depth + 1) }
            case "AlternateContent": collect(chosen(node), base, isLink, depth + 1)
            case "oMath": if hiding == 0 { pieces.append(.math(node, isAlone: false)) }
            case "oMathPara": if hiding == 0 { pieces.append(.math(node, isAlone: true)) }
            default: break
            }
        }
    }

    private func formulas(_ node: Node) -> [String] {
        let each = node.name == "oMathPara" ? node.children.filter { $0.name == "oMath" } : [node]
        return each.map(DocxMath.latex).filter { !$0.isEmpty }
    }

    private func run(_ node: Node, _ base: DocxRun, _ isLink: Bool, _ depth: Int) {
        guard depth < Self.most.depth else { return }
        let facts = node.child("rPr")
        var own = DocxRun(facts, theme: styles.theme)
        var look = own
        if !isOurs {
            // Google Docs and others paint their links by hand.
            if isLink { own.color = nil; own.isUnderlined = nil }
            look = own.over(facts?.child("rStyle")?.w().flatMap(styles.character)?.named(over: base) ?? base)
        }
        if look.isHidden == true { return }
        let symbols = (look.face ?? base.face).flatMap { Docx.isForSymbols($0) ? $0 : nil }
        func words(_ text: String) {
            var text = text
            if symbols != nil || text.unicodeScalars.contains(where: { (0xF000...0xF0FF).contains($0.value) }) {
                text = text.unicodeScalars.map { scalar in
                    if symbols == nil, !(0xF000...0xF0FF).contains(scalar.value) { return String(scalar) }
                    return Docx.symbol(scalar.value, face: symbols) ?? ((0xE000...0xF8FF).contains(scalar.value) ? "" : String(scalar))
                }.joined()
            }
            // An XML laid out to be read by people has line breaks that aren't in the text.
            if text.contains(where: \.isNewline) { text = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ") }
            say(own.isCaps == true && !isOurs ? text.uppercased() : text, look)
        }
        for child in node.children {
            switch child.name {
            case "t": words(child.text)
            case "tab": say("\t", look)
            case "ptab": say(child.w("alignment") == "right" ? "\t\t" : "\t", look)
            case "br":
                if child.w("type") == "page" { if hiding == 0 { pieces.append(.pageBreak) } } else if child.w("type") != "column" { say("\n", look) }
            case "cr": say("\n", look)
            case "noBreakHyphen": say("\u{2011}", look)
            case "softHyphen": say("\u{AD}", look)
            case "sym":
                guard let code = child.w("char").flatMap({ UInt32($0, radix: 16) }) else { continue }
                say(Docx.symbol(code, face: child.w("font")) ?? ((0xE000...0xF8FF).contains(code) ? "" : UnicodeScalar(code).map { String($0) } ?? ""), look)
            case "fldChar":
                switch child.w("fldCharType") {
                case "begin":
                    open("")
                    if let box = child.child("ffData", "checkBox") { fields[fields.count - 1].isTicked = (box.child("checked") ?? box.child("default"))?.wIsOn ?? false }
                case "separate": separate()
                case "end": close(look)
                default: break
                }
            case "instrText": if let last = fields.indices.last, !fields[last].isResult, fields[last].code.utf8.count < 4_000 { fields[last].code += child.text }
            case "drawing": if hiding == 0 { drawing(child, depth + 1) }
            case "pict", "object": if hiding == 0 { shape(child, depth + 1) }
            case "AlternateContent":
                // Both an emoji and a text box can be told in two ways.
                let nodes = chosen(child)
                run(XMLNodes.Node("r", [:], (facts.map { [$0] } ?? []) + nodes), base, isLink, depth + 1)
            case "footnoteReference", "endnoteReference":
                guard hiding == 0, !isInEdge, let id = child.w("id") else { continue }
                notes.append((child.name == "endnoteReference", id))
                var small = DocxRun()
                small.script = 1
                say("\(notes.count)", small.over(isOurs ? DocxRun() : base))
                // The writer's own sign for it, right after, would be a second number.
                if child.w("customMarkFollows").map({ $0 != "0" }) == true { return }
            case "ruby": collect(child.child("rubyBase")?.children ?? [], base, isLink, depth + 1)
            default: break
            }
        }
    }

    // MARK: Fields

    private func open(_ code: String) {
        fields.append(Field(code: code, start: pieces.count, paragraph: paragraphs))
        hiding += 1
    }

    private func words(of code: String) -> [Substring] { code.split(maxSplits: 3, whereSeparator: \.isWhitespace) }

    /// The field has said what it is; what follows is what it gives, except for a table of
    /// contents, which is one thing here.
    private func separate() {
        guard let last = fields.indices.last, !fields[last].isResult else { return }
        fields[last].isResult = true
        fields[last].start = pieces.count
        fields[last].paragraph = paragraphs
        let code = fields[last].code, kind = words(of: code).first?.uppercased()
        if kind == "TOC", !code.contains("\\c"), !code.contains("\\a") {
            // One inside another field's hidden part isn't shown.
            if hiding == 1 { hiding = 0; pieces.append(.contents); hiding = 1 }
        } else if isInEdge, ["PAGE", "NUMPAGES", "SECTIONPAGES"].contains(kind) {
            if hiding == 1 { hiding = 0; say(kind == "PAGE" ? "\u{10F0F3}" : "\u{10F0F4}", DocxRun()); hiding = 1 }
        } else {
            fields[last].isHiding = false
            hiding -= 1
        }
    }

    private func close(_ look: DocxRun = DocxRun()) {
        guard let field = fields.popLast() else { return }
        if field.isHiding { hiding -= 1 }
        let words = words(of: field.code)
        switch words.first?.uppercased() {
        case "HYPERLINK" where field.isResult && field.paragraph == paragraphs:
            guard let first = field.code.firstIndex(of: "\""), let last = field.code[field.code.index(after: first)...].firstIndex(of: "\""), !field.code[..<first].contains("\\l") else { return }
            address(String(field.code[field.code.index(after: first)..<last]), from: field.start)
        case "FORMCHECKBOX" where hiding == 0: pieces.append(.check(field.isTicked ?? false))
        case "SYMBOL" where !field.isResult && words.count > 1:
            let face = field.code.split(separator: "\"").dropFirst().first.map(String.init)
            if let code = words[1].lowercased().hasPrefix("0x") ? UInt32(words[1].dropFirst(2), radix: 16) : UInt32(words[1]) { say(face.flatMap { Docx.isForSymbols($0) ? Docx.symbol(code, face: $0) : nil } ?? UnicodeScalar(code).map { String($0) } ?? "", look) }
        case "TOC" where !field.isResult && hiding == 0: pieces.append(.contents)
        case "PAGE" where !field.isResult && isInEdge: say("\u{10F0F3}", DocxRun())
        default: break
        }
    }

    /// Where a link goes stays after its words, unless they already say it.
    private func address(_ target: String, from start: Int) {
        guard !isOurs, hiding == 0, start <= pieces.count, pieces.count - start < 1_000, ["http://", "https://", "mailto:", "ftp://", "tel:"].contains(where: { target.lowercased().hasPrefix($0) }), target.utf8.count < 4_000 else { return }
        func bare(_ text: String) -> String {
            var text = (text.removingPercentEncoding ?? text).lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            for start in ["http://", "https://", "mailto:", "tel:", "www."] where text.hasPrefix(start) { text.removeFirst(start.count) }
            while text.hasSuffix("/") { text.removeLast() }
            return text
        }
        let text = pieces[start...].compactMap { if case .text(let text, _) = $0 { text } else { nil } }.joined(), place = bare(target)
        guard !text.allSatisfy(\.isWhitespace), !bare(text).contains(place), !place.isEmpty else { return }
        let clean = target.lowercased().hasPrefix("mailto:") ? String(target.dropFirst(7).prefix { $0 != "?" }) : target.lowercased().hasPrefix("tel:") ? String(target.dropFirst(4)) : target
        guard case .text(let last, let look)? = pieces.last(where: { if case .text = $0 { true } else { false } }) else { return }
        // The words' own look, without what only the words had.
        let space = last.last?.isWhitespace == true ? "" : " "
        say("\(space)(\(clean))", look)
    }

    // MARK: - Pictures

    private func drawing(_ node: Node, _ depth: Int) {
        for frame in node.children where frame.name == "inline" || frame.name == "anchor" {
            let facts = frame.child("docPr"), words = facts?.w("descr") ?? "", name = facts?.w("name") ?? ""
            let extent = frame.child("extent"), width = extent?.w("cx").flatMap { Double($0) }.map { $0 / 12_700 }, height = extent?.w("cy").flatMap { Double($0) }.map { $0 / 12_700 }
            let side = frame.child("positionH", "align")?.text
            var found: [(id: String, width: Double?, height: Double?, words: String)] = [], boxes: [[Node]] = []
            look(frame.child("graphic", "graphicData")?.children ?? [], &found, &boxes, depth, 1)
            // Only one, and the frame's measures are its own; with more, each has the ones it says.
            if found.count == 1 { found[0].width = width; found[0].height = height }
            for picture in found {
                guard var made = self.picture(picture.id) else {
                    named(words.isEmpty ? picture.words : words)
                    continue
                }
                made.words = words.isEmpty ? picture.words : words
                made.align = side == "center" ? .center : side == "right" || side == "outside" ? .right : .left
                // A formula of ours says it's one, wherever it's been since.
                let formula = words.hasPrefix(Docx.formula) ? String(words.dropFirst(Docx.formula.count)) : nil
                if formula != nil { made.words = facts?.w("title") ?? "" }
                // And our pictures say their size in their name; what somebody changed since is in the frame.
                let sizes = name.split(separator: ",").dropFirst().map { $0.trimmingCharacters(in: .whitespaces) }
                let sides = sizes.first?.components(separatedBy: " × ").compactMap { Double($0) }.filter { $0.isFinite && $0 > 0 } ?? []
                if sides.count == 2 { made.width = sides[0]; made.height = sides[1]; made.share = isOurs && sizes.count > 1 ? Double(sizes[1]) : nil }
                pieces.append(formula.map { .equation($0, made) } ?? .picture(made, width: picture.width, height: picture.height))
            }
            if found.isEmpty, boxes.isEmpty {
                // A line drawn from side to side is a line across the page.
                if let width, let height, height < 2, width > 200 { pieces.append(.rule) } else { named(words) }
            }
            boxes.forEach { pieces.append(.box($0)) }
        }
    }

    /// What can't be shown here (an EMF, a chart without its picture) leaves what it says of itself.
    private func named(_ words: String) {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, !isInEdge else { return }
        let node = Node("p", [:], [Node("pPr", [:], [Node("jc", ["val": "center"])]), Node("r", [:], [Node("t", [:], [], words)])])
        pieces.append(.box([node]))
    }

    private func look(_ nodes: [Node], _ found: inout [(id: String, width: Double?, height: Double?, words: String)], _ boxes: inout [[Node]], _ depth: Int, _ scale: Double) {
        guard depth < Self.most.depth else { return }
        for node in nodes {
            switch node.name {
            case "pic":
                guard let id = node.child("blipFill", "blip")?["r:embed"] ?? node.child("blipFill", "blip")?.w("embed") else { continue }
                let size = node.child("spPr", "xfrm", "ext")
                func side(_ name: String) -> Double? { size?[name].flatMap { Double($0) }.map { $0 / 12_700 * scale } }
                found.append((id, side("cx"), side("cy"), node.child("nvPicPr", "cNvPr")?["descr"] ?? ""))
            case "txbxContent": boxes.append(node.children)
            case "AlternateContent": look(chosen(node), &found, &boxes, depth + 1, scale)
            case "wgp", "grpSp":
                // What's in a group is measured in the group's own way.
                let place = node.child("grpSpPr", "xfrm"), real = place?.child("ext")?["cx"].flatMap { Double($0) }, inside = place?.child("chExt")?["cx"].flatMap { Double($0) }
                let ratio = real.flatMap { real in inside.map { $0 > 0 ? real / $0 : 1 } } ?? 1
                look(node.children, &found, &boxes, depth + 1, scale * min(max(ratio, 0.001), 1000))
            default: look(node.children, &found, &boxes, depth + 1, scale)
            }
        }
    }

    /// The drawings of Word 2007 and before, and what other programs leave inside a document.
    private func shape(_ node: Node, _ depth: Int) {
        guard depth < Self.most.depth else { return }
        for child in node.children {
            if child.name == "txbxContent" { pieces.append(.box(child.children)); continue }
            if child["o:hr"] == "t" || child["o:hr"] == "true" { pieces.append(.rule); continue }
            if child.name == "imagedata" {
                let words = node.w("alt") ?? child.w("title") ?? "", style = node["style"] ?? ""
                func side(_ name: String) -> Double? {
                    style.split(separator: ";").first { $0.trimmingCharacters(in: .whitespaces).hasPrefix(name + ":") }.flatMap { Node("", ["w:val": String($0.split(separator: ":").last ?? "")]).wPoints("val") }
                }
                guard let id = child["r:id"] ?? child.w("relid") ?? child.w("id"), var made = picture(id) else { named(words); continue }
                made.words = words
                made.align = style.contains("mso-position-horizontal:center") ? .center : style.contains("mso-position-horizontal:right") ? .right : .left
                pieces.append(.picture(made, width: side("width"), height: side("height")))
            } else { shape(child, depth + 1) }
        }
    }

    private func picture(_ id: String) -> PaperPicture? {
        guard let target = relations[id], !target.isExternal else { return nil }
        if let done = known[target.target] { return done }
        guard known.count < Self.most.pictures, let entry = entries[target.target.lowercased()], entry.size <= min(Self.most.picture, bytesLeft), entry.compressedSize <= Self.most.picture,
              let data = try? file.zip.contents(of: entry, inflate: file.inflate), !data.isEmpty, data.count <= Self.most.picture,
              let mime = Docx.mime(of: data) ?? OfficeXML.mime(extension: String(target.target.split(separator: ".").last ?? "")) else { return nil }
        bytesLeft -= data.count
        let pixels = Docx.pixels(of: data) ?? (0, 0)
        let made = PaperPicture(data: data, mime: mime, width: pixels.width, height: pixels.height, align: .left)
        known[target.target] = made
        return made
    }

    // MARK: - Tables

    private func table(_ node: Node, _ depth: Int) {
        guard depth < Self.most.depth else { return }
        var rows: [[String]] = [], isBold: [[Bool?]] = [], later: [Item] = [], isHeader = false, cells = 0
        var only: [Item] = [], onlyFill: UInt32?
        let outside = (isInCell, framed)
        isInCell = true; framed = []

        func each(_ nodes: [Node], _ name: String, _ level: Int = 0, _ body: (Node) -> Void) {
            guard level < 16 else { return }
            for node in nodes {
                if node.name == name { body(node) } else if ["sdt", "sdtContent", "customXml", "ins", "smartTag", "moveTo"].contains(node.name) { each(node.children, name, level + 1, body) } else if node.name == "AlternateContent" { each(chosen(node), name, level + 1, body) }
            }
        }
        each(node.children, "tr") { row in
            guard rows.count < 20_000, cells < 200_000, row.child("trPr", "del") == nil else { return }
            var line: [String] = [], bold: [Bool?] = []
            func blank(_ count: Int) { for _ in 0..<min(max(count, 0), 200 - min(line.count, 200)) { line.append(""); bold.append(nil) } }
            blank(row.child("trPr", "gridBefore")?.wInt() ?? 0)
            each(row.children, "tc") { cell in
                guard line.count < 200 else { return }
                cells += 1
                let facts = cell.child("tcPr"), span = facts?.child("gridSpan")?.wInt() ?? 1
                let goesOn = facts?.child("vMerge").map { $0.w() != "restart" } == true || facts?.child("hMerge").map { $0.w() != "restart" } == true
                let found = goesOn ? [] : within { walk(cell.children, depth + 1) }
                let said = flat(found, &later)
                line.append(said.text)
                bold.append(said.isBold)
                blank(span - 1)
                if cells == 1 { only = found; onlyFill = facts?.child("shd").map(DocxRun.shade) }
            }
            if row.child("trPr", "tblHeader")?.wIsOn == true, rows.isEmpty { isHeader = true }
            if !line.isEmpty { rows.append(line); isBold.append(bold) }
        }
        let formulas = framed
        (isInCell, framed) = outside
        guard !rows.isEmpty else { return }
        // Many put a formula and its number in a table without lines, to have each in its place.
        if !isOurs, !isInCell, rows.count == 1, formulas.count == 1, later.isEmpty {
            let texts = rows[0].filter { !$0.isEmpty && $0 != formulas[0].plain }
            if texts.isEmpty || texts.count == 1 && Self.isTag(texts[0]) { return put(.equation(formulas[0].latex + (texts.isEmpty ? "" : " \\qquad " + texts[0]), nil)) }
        }
        if cells == 1, !isOurs { return box(only, onlyFill) }

        let facts = node.child("tblPr"), look = facts?.child("tblLook"), style = facts?.child("tblStyle")?.w()
        let bits = look?.w().flatMap { Int($0, radix: 16) } ?? 0
        func says(_ name: String, _ bit: Int) -> Bool { look?.w(name).map { $0 == "1" || $0 == "true" || $0 == "on" } ?? (bits & bit != 0) }
        var isColumn = says("firstColumn", 0x80)
        if !isOurs {
            func isAll(_ marks: [Bool?]) -> Bool { let said = marks.compactMap { $0 }; return !said.isEmpty && said.allSatisfy { $0 } }
            if !isHeader, let style, says("firstRow", 0x20) { isHeader = styles.marks("firstRow", table: style) }
            // Without saying it: all of the first row in bold, and not everything else.
            if !isHeader, rows.count > 1 { isHeader = isAll(isBold[0]) && !isBold.dropFirst().allSatisfy { isAll($0) } }
            let first = isBold.dropFirst(isHeader ? 1 : 0).map { $0.first ?? nil }
            isColumn = isColumn && style.map { styles.marks("firstCol", table: $0) } == true || first.count > 1 && isAll(first) && rows.contains { $0.count > 1 } && !isBold.dropFirst(isHeader ? 1 : 0).allSatisfy { isAll($0) }
        }
        // More than what a table holds goes on in others, each with its header.
        let width = rows.map(\.count).max() ?? 1, head = isHeader && rows.count > 1 ? 1 : 0
        for left in stride(from: 0, to: width, by: TableContent.maxColumns) {
            var top = head
            repeat {
                let bottom = min(top + TableContent.maxRows - head, rows.count)
                let part = (head == 1 ? [rows[0]] : []) + rows[top..<bottom]
                put(.table(TableContent(rows: width <= TableContent.maxColumns ? part : part.map { row in left < row.count ? Array(row[left..<min(left + TableContent.maxColumns, row.count)]) : [""] }, hasHeaderRow: isHeader, hasHeaderColumn: isColumn && left == 0)))
                top = bottom
            } while top < rows.count
        }
        later.forEach(put)
    }

    /// Everything in a cell as plain lines; what isn't words waits until after the table.
    private func flat(_ items: [Item], _ later: inout [Item]) -> (text: String, isBold: Bool?) {
        var lines: [String] = [], isBold: Bool?
        for item in items {
            switch item {
            case .draft(let draft):
                let mark = draft.type == .bulleted ? "• " : draft.type == .numbered ? draft.label + " " : draft.type == .todo ? (draft.isChecked ? "☑ " : "☐ ") : ""
                lines.append(mark + draft.text)
                var place = draft.text.utf16.startIndex
                for run in draft.runs {
                    let end = draft.text.utf16.index(place, offsetBy: run.length)
                    if draft.text[place..<end].contains(where: { !$0.isWhitespace }) { isBold = (isBold ?? true) && run.look.isBold == true }
                    place = end
                }
            case .table(let table): lines.append(table.plainText)
            case .equation(let formula, _): lines.append(formula)
            case .picture: later.append(item)
            case .rule, .contents: break
            }
        }
        let text = lines.joined(separator: "\n")
        return (isOurs ? text : text.trimmingCharacters(in: .whitespacesAndNewlines), isBold)
    }

    /// A table with only one cell is a box around something: a callout or, if it holds more than
    /// words, only what it holds.
    private func box(_ items: [Item], _ fill: UInt32?) {
        var drafts: [Draft] = [], isMore = false
        for item in items { if case .draft(let draft) = item { drafts.append(draft) } else { isMore = true } }
        if isMore || drafts.count > 14 || drafts.reduce(0, { $0 + $1.text.utf16.count }) > 1_500 { return items.forEach(put) }
        while drafts.last?.text.isEmpty == true { drafts.removeLast() }
        guard var whole = drafts.first else { return }
        let isCode = drafts.allSatisfy { $0.role == .code || Self.isCode($0) }
        for draft in drafts.dropFirst() {
            let start = "\n" + (draft.type == .bulleted ? "• " : draft.type == .numbered ? draft.label + " " : "")
            whole.text += start + draft.text
            whole.runs += [(start.utf16.count, DocxRun())] + draft.runs
        }
        whole.type = .paragraph; whole.list = nil; whole.number = nil; whole.indent = 0
        whole.role = isCode ? .code : .callout
        whole.look.fill = fill ?? whole.look.fill
        put(.draft(whole))
    }

    private static func isCode(_ draft: Draft) -> Bool {
        !draft.runs.isEmpty && draft.text.contains { !$0.isWhitespace } && draft.runs.allSatisfy { $0.look.known == .courier }
    }

    // MARK: - Notes at the foot

    private func readNotes() {
        guard !notes.isEmpty else { return }
        let asked = notes
        var found: [Bool: [String: Node]] = [:]
        var links: [Bool: [String: OfficeFile.Relation]] = [:]
        for isEnd in [false, true] where asked.contains(where: { $0.isEnd == isEnd }) {
            let kind = isEnd ? "endnote" : "footnote", path = targets.first { $0.type == kind + "s" }?.target ?? "word/\(kind)s.xml"
            links[isEnd] = Dictionary(file.relations(of: path).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            found[isEnd] = Dictionary((tree(path)?.children ?? []).compactMap { node in node.name == kind ? node.w("id").map { ($0, node) } : nil }, uniquingKeysWith: { first, _ in first })
        }
        items.append(.rule)
        isInNote = true
        let before = relations
        for (index, note) in asked.enumerated() {
            guard items.count < Self.most.items, let node = found[note.isEnd]?.removeValue(forKey: note.id) else { continue }
            relations = links[note.isEnd] ?? [:]
            var lines = within { walk(node.children, 1) }
            var number = DocxRun()
            number.script = 1
            if case .draft(var first)? = lines.first {
                var blanks = first.text.prefix { $0.isWhitespace }.utf16.count
                first.text = "\(index + 1) " + first.text.drop { $0.isWhitespace }
                let runs = first.runs.compactMap { run -> (length: Int, look: DocxRun)? in
                    let gone = min(blanks, run.length)
                    blanks -= gone
                    return run.length > gone ? (run.length - gone, run.look) : nil
                }
                first.runs = [("\(index + 1)".utf16.count, number.over(runs.first?.look ?? DocxRun())), (1, runs.first?.look ?? DocxRun())] + runs
                lines[0] = .draft(first)
            }
            items += lines
        }
        relations = before
        isInNote = false
    }

    // MARK: - Sheets

    /// Sets the paper up as in the part of the document that has the most in it: a cover or a wide
    /// table in the middle don't speak for the rest.
    private func readSections(_ setup: inout PaperSetup) -> (width: Double, height: Double) {
        guard !sections.isEmpty else { return setup.room }
        let sizes = sections.indices.map { ($0 + 1 < sections.count ? sections[$0 + 1].start : items.count) - sections[$0].start }
        let chosen = sizes.indices.max { sizes[$0] < sizes[$1] } ?? 0
        let node = sections[chosen].node

        if let size = node.child("pgSz"), let width = size.wPoints("w"), let height = size.wPoints("h"), width > 36, height > 36 {
            setup.isLandscape = width > height
            let short = min(width, height), long = max(width, height)
            setup.size = PaperSize.allCases.min { a, b in abs(a.points.width - short) + abs(a.points.height - long) < abs(b.points.width - short) + abs(b.points.height - long) } ?? .a4
        }
        if let margins = node.child("pgMar") {
            // Below zero says "whatever the header needs"; it's the same margin.
            func side(_ name: String, _ most: Double) -> Double { margins.wPoints(name).map { isOurs ? abs($0) : min(abs($0), most * 0.42) } ?? 72 }
            let gutter = max(0, margins.wPoints("gutter") ?? 0), paper = setup.paper
            setup.margins = PaperMargins(top: side("top", paper.height), bottom: side("bottom", paper.height), left: side("left", paper.width) + min(gutter, 72), right: side("right", paper.width))
        }
        setup.skipsFirst = node.child("titlePg")?.wIsOn ?? false

        // A section without a header has the one before's.
        for isHeader in [true, false] {
            let name = isHeader ? "headerReference" : "footerReference"
            var id: String?
            for section in sections[...chosen] { id = section.node.children.first { $0.name == name && ($0.w("type") ?? "default") == "default" }.flatMap { $0["r:id"] ?? $0.w("id") } ?? id }
            guard let id, let path = relations[id]?.target else { continue }
            let edge = readEdge(path)
            if isHeader { setup.header = edge.text } else { setup.footer = edge.text }
            guard let place = edge.number else { continue }
            if isHeader { setup.number = .headerRight } else if setup.number == .none { setup.number = place == .right ? .footerRight : .footerCenter }
        }
        // A cover that's a section apart, with nothing on top or at the foot.
        let hasEdges = { (section: Node) in section.children.contains { $0.name == "headerReference" || $0.name == "footerReference" } }
        if chosen > 0, !setup.header.isEmpty || !setup.footer.isEmpty || setup.number != .none, !hasEdges(sections[0].node) || sections[0].node.child("titlePg")?.wIsOn == true { setup.skipsFirst = true }
        return setup.room
    }

    /// The words of a header or a footer, and where the page's number is in it.
    private func readEdge(_ path: String) -> (text: String, number: PaperAlign?) {
        guard let root = tree(path) else { return ("", nil) }
        let before = relations
        relations = Dictionary(file.relations(of: path).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        isInEdge = true
        fields = []; hiding = 0
        let found = within { walk(root.children, 1) }
        isInEdge = false
        relations = before

        var lines: [String] = [], number: PaperAlign?
        func read(_ text: String, _ align: PaperAlign?) {
            var text = text
            if let place = text.firstIndex(of: "\u{10F0F3}") {
                // Word's headers have a stop in the middle and another on the right.
                let tabs = text[..<place].count { $0 == "\t" }
                number = number ?? (tabs > 1 || align == .right ? .right : tabs == 1 || align == .center ? .center : .left)
                if isOurs { text = String(text[..<place].reversed().drop { $0 == "\t" }.reversed()) }
            }
            if !isOurs {
                // "Page 3 of 10" is the number too.
                let pattern = #"(?i)(\b(page|p[aá]gina|p[aá]g\.?|p\.|seite|sayfa|strana|стр\.?|страница)\s*)?\x{10F0F3}(\s*(of|de|von|di|sur|из|/|\|)\s*\x{10F0F4})?"#
                text = text.replacingOccurrences(of: pattern, with: "", options: .regularExpression).filter { $0 != "\u{10F0F3}" && $0 != "\u{10F0F4}" }
                let edges = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "|·-–—"))
                text = text.split(separator: "\t").map { $0.trimmingCharacters(in: edges) }.filter { !$0.isEmpty }.joined(separator: " · ")
            }
            if !text.isEmpty { lines.append(text) }
        }
        for item in found {
            switch item {
            case .draft(let draft): read(draft.text, draft.look.align)
            case .table(let table): for row in table.rows { read(row.joined(separator: "\t"), nil) }
            default: break
            }
        }
        return (lines.joined(separator: "\n"), number)
    }

    /// Each section starts on a new sheet unless it says it goes on.
    private func breakSections() {
        for section in sections.dropFirst().reversed() where section.start < items.count && section.node.child("type")?.w() != "continuous" {
            if case .draft(var first) = items[section.start] { first.breaksPage = true; items[section.start] = .draft(first) } else {
                var empty = Draft()
                empty.breaksPage = true
                items.insert(.draft(empty), at: section.start)
            }
        }
    }

    // MARK: - What's usual

    /// How most of the body looks, by its styles and by hand: people write a whole thesis in
    /// "Normal" and put it in Times 12 by selecting it all.
    private struct Usual { var run = DocxRun(); var look = DocxLook(); var line = 1.15 }
    private var usual = Usual()

    /// Finds out what's usual and sets the document up like it.
    private func dress(_ setup: inout PaperSetup) {
        let drafts = items.indices.compactMap { index in if case .draft(let draft) = items[index] { (index, draft) } else { nil } }
        func most<Value: Hashable>(_ values: [(Value, Int)]) -> Value? {
            var counts: [Value: Int] = [:], whole = 0
            for (value, weight) in values { counts[value, default: 0] += weight; whole += weight }
            return counts.max { $0.value < $1.value }.flatMap { $0.value * 2 > whole ? $0.key : nil }
        }
        // The style most of the text is in, which in many files isn't the first one.
        let bodies = isOurs ? [] : drafts.map(\.1).filter { $0.role == nil && !$0.isAside && !$0.text.isEmpty }
        let plain = bodies.contains { $0.type == .paragraph } ? bodies.filter { $0.type == .paragraph } : bodies
        let base = styles.paragraph(most(plain.map { ($0.style ?? styles.usual, $0.text.utf16.count) }))
        usual.run = base.run
        usual.look = base.look
        let runs = bodies.flatMap(\.runs)
        if let size = most(runs.map { ($0.look.size ?? 0, $0.length) }), size > 0 { usual.run.size = size }
        if let face = most(runs.compactMap { run in run.look.face.map { ($0, run.length) } }) { usual.run.face = face }
        if let color = most(runs.map { ($0.look.color ?? 0, $0.length) }) { usual.run.color = color }
        let size = usual.run.size ?? (isOurs ? 11 : 10)
        usual.run.size = size
        if let line = most(plain.map { ($0.look.times(size) ?? 1, 1) }) { usual.line = line } else { usual.line = base.look.times(size) ?? 1 }
        if let before = most(plain.map { ($0.look.before ?? 0, 1) }) { usual.look.before = before }
        if let after = most(plain.map { ($0.look.after ?? 0, 1) }) { usual.look.after = after }
        if let align = most(plain.map { ($0.look.align ?? .left, 1) }) { usual.look.align = align }
        if let first = most(plain.map { ($0.look.first ?? 0, 1) }) { usual.look.first = first }
        usual.look.left = most(plain.map { ($0.look.left ?? 0, 1) }) ?? 0

        if !isOurs { guess() }
        var facts: [PaperRole: Facts] = [.body: Facts(usual.run, usual.look, usual.line, size)]
        for role in PaperRole.allCases where role != .body && (isOurs || role != .code && role != .callout) {
            let id = isOurs ? Docx.style(role) : drafts.lazy.map(\.1).first { $0.role == role && self.styles.role($0.style) == role }?.style ?? styles.known(for: role)
            if let id, styles.has(id) {
                let found = styles.paragraph(id)
                facts[role] = Facts(found.run, found.look, found.look.times(found.run.size ?? size) ?? 1, size)
            }
        }
        // Headings made by hand say how headings are, too.
        for case .draft(let draft) in items where draft.isGuessed { if let role = draft.role, facts[role] == nil, let run = draft.runs.first { facts[role] = Facts(run.look, draft.look, draft.look.times(run.look.size ?? size) ?? 1, size) } }
        Self.choose(&setup, facts)
    }

    /// What a kind of paragraph looks like in the file, to find the nearest look.
    private struct Facts {
        var face: PaperFace?, size, before, after, line, first, inset: Double, isBold, isItalic: Bool, color: UInt32, align: PaperAlign

        init(_ run: DocxRun, _ look: DocxLook, _ line: Double, _ body: Double) {
            face = run.known; size = run.size ?? body; isBold = run.isBold ?? false; isItalic = run.isItalic ?? false; color = run.color ?? 0
            align = look.align ?? .left; before = look.before ?? 0; after = look.after ?? 0; first = look.first ?? 0; inset = look.left ?? 0; self.line = line
        }
    }

    /// The nearest look, and over it only what it doesn't have.
    private static func choose(_ setup: inout PaperSetup, _ facts: [PaperRole: Facts]) {
        guard let body = facts[.body] else { return }
        func isInk(_ color: UInt32) -> Bool { max(color >> 16 & 0xFF, color >> 8 & 0xFF, color & 0xFF) < 0x40 }
        func gap(_ a: UInt32, _ b: UInt32) -> Double {
            if isInk(a) && isInk(b) { return 0 }
            var sum = 0.0
            for shift: UInt32 in [16, 8, 0] { sum += abs(Double(a >> shift & 0xFF) - Double(b >> shift & 0xFF)) }
            return sum / 765
        }
        var best: (Double, PaperSetup)?
        for look in PaperLook.allCases {
            let own = look.style(.body)
            for face in [nil, body.face] as [PaperFace?] {
                var made = setup
                made.look = look
                made.face = face
                made.bodySize = abs(body.size - own.size) < 0.25 ? nil : min(max((body.size * 2).rounded() / 2, 6), 40)
                made.line = abs(body.line - own.line) < 0.02 ? nil : body.line
                if let role = [PaperRole.heading1, .heading2, .heading3, .quote].first(where: { look.style($0).usesAccent && facts[$0] != nil }), let color = facts[role]?.color, color != look.style(role).color, gap(color, look.style(role).color) > 0 {
                    made.accent = color
                }
                var distance = face == nil ? 0 : 0.01
                for (role, fact) in facts {
                    let style = made.style(role), weight = role == .body ? 3.0 : 1
                    var away = min(abs(log(max(fact.size, 1) / style.size)) * 5, 3) + gap(fact.color, style.color) * 2
                    if let known = fact.face, known != style.face { away += known.isSerif == style.face.isSerif ? 0.6 : 1.2 }
                    if fact.isBold != style.isBold { away += 0.8 }
                    if fact.isItalic != style.isItalic { away += 0.6 }
                    // Nothing in a setup says how the body is aligned, or how its first lines
                    // start: only the look does.
                    if fact.align != style.align { away += role == .body ? 1.5 : 1 }
                    away += min(abs(fact.first - style.firstLine) / 24, 1) + min(abs(fact.line - style.line), 1) * 0.8
                    away += (min(abs(fact.before - style.before), 24) + min(abs(fact.after - style.after), 24)) / 40 + min(abs(fact.inset - style.inset), 36) / 60
                    distance += away * weight
                }
                if best.map({ distance < $0.0 }) ?? true { best = (distance, made) }
            }
        }
        if let best { setup = best.1 }
    }

    // MARK: - What isn't said

    /// What a paragraph is, when only its look says it: a box, some code, or a heading made with
    /// big bold letters in a document without headings.
    private func guess() {
        let size = usual.run.size ?? 11
        let hasHeadings = items.contains { if case .draft(let draft) = $0, let role = draft.role { [.heading1, .heading2, .heading3].contains(role) } else { false } }
        var sizes: Set<Double> = []
        func height(_ draft: Draft) -> Double? {
            guard !hasHeadings, draft.role == nil, draft.type == .paragraph, !draft.isAside, draft.text.utf16.count <= 120, !draft.text.contains("\n") else { return nil }
            var least = Double.infinity, place = draft.text.utf16.startIndex
            for run in draft.runs {
                let end = draft.text.utf16.index(place, offsetBy: run.length)
                if draft.text[place..<end].contains(where: { !$0.isWhitespace }) {
                    guard run.look.isBold == true, let size = run.look.size else { return nil }
                    least = min(least, size)
                }
                place = end
            }
            return least.isFinite && least >= max(size * 1.12, size + 1) ? least : nil
        }
        for case .draft(let draft) in items { if let size = height(draft) { sizes.insert(size) } }
        let ranks = sizes.sorted(by: >)
        var out: [Item] = []
        out.reserveCapacity(items.count)
        for item in items {
            guard case .draft(var draft) = item, !draft.isAside else { out.append(item); continue }
            if let size = height(draft) {
                draft.role = size == ranks[0] ? .heading1 : size == ranks[min(1, ranks.count - 1)] ? .heading2 : .heading3
                draft.isGuessed = true
            } else if draft.role == nil, draft.type == .paragraph, !draft.text.isEmpty {
                if usual.run.known != .courier, Self.isCode(draft) { draft.role = .code } else if let fill = draft.look.fill, Docx.color(fill, isFill: true) != nil, fill != usual.look.fill { draft.role = .callout }
            }
            // Word has a paragraph for each line of a piece of code, and for each of a box.
            let isMore = if let role = draft.role, role == .code || role == .callout, draft.breaksPage != true, case .draft(let last)? = out.last { last.role == role && last.look.fill == draft.look.fill && last.style == draft.style } else { false }
            // Taken out to be changed: left in, it'd be copied whole for each line.
            if isMore, case .draft(var last)? = out.popLast() {
                last.text += "\n" + draft.text
                last.runs.append((1, DocxRun()))
                last.runs += draft.runs
                out.append(.draft(last))
            } else { out.append(.draft(draft)) }
        }
        items = out
        number()
    }

    /// The app counts by what comes before and Word by list, so their numbers can part ways: a list
    /// inside another that Word doesn't know is inside, a paragraph in the middle, a list that goes
    /// on later. First each is put where the count is right and, where there's no such place, its
    /// number stays as words.
    private func number() {
        // The lists that are open, and how much further in than it says each one is.
        var stack: [(list: String, left: Double, level: Int)] = [], shifts: [String: Int] = [:]
        var counts: [Int: Int] = [:], last: [Int: (index: Int, number: Int, list: String)] = [:]
        for index in items.indices {
            guard case .draft(var draft) = items[index] else { stack = []; counts = [:]; continue }
            defer { items[index] = .draft(draft) }
            if draft.role != nil, !draft.label.isEmpty, draft.type == .numbered {
                // The numbers of numbered headings are theirs, wherever they come from.
                write(draft.label, on: &draft)
            }
            guard let list = draft.list, draft.role == nil else {
                if draft.type == .paragraph, draft.role == nil {
                    let left = (draft.look.left ?? 0) - (usual.look.left ?? 0)
                    draft.indent = left < 10 ? 0 : min(max(1, Int((left / (wasOurs ? Double(Docx.step) / 20 : 36)).rounded())), BlockEditing.maxIndent)
                }
                if draft.type != .paragraph || draft.indent == 0 { stack = [] }
                counts = counts.filter { $0.key < draft.indent }
                continue
            }
            // One list next to another, further in: it's inside it, whatever its level says.
            if stack.isEmpty { shifts = [:] } else if stack.last?.list != list { shifts[list] = stack.last { $0.left < draft.left - 8 }.map { max(0, $0.level + 1 - draft.indent) } ?? 0 }
            draft.indent = min(draft.indent + (shifts[list] ?? 0), BlockEditing.maxIndent)
            stack.removeAll { $0.left >= draft.left - 8 || $0.level >= draft.indent }
            stack.append((list, draft.left, draft.indent))
            let level = draft.indent
            guard draft.type == .numbered, let number = draft.number else { counts = counts.filter { $0.key < level }; continue }
            var next = (counts[level] ?? 0) + 1
            if next != number, let before = last[level], before.list == list, before.number + 1 == number, index - before.index <= 5, items[(before.index + 1)..<index].allSatisfy({ if case .draft(let between) = $0 { between.type == .paragraph && between.role == nil && between.breaksPage != true } else { false } }) {
                // A paragraph or two between two items are about the first one.
                for between in (before.index + 1)..<index { if case .draft(var inside) = items[between] { inside.indent = min(max(inside.indent, level + 1), BlockEditing.maxIndent); items[between] = .draft(inside) } }
                next = number
            }
            counts = counts.filter { $0.key < level }
            if next == number { counts[level] = number; last[level] = (index, number, list) } else { write(draft.label, on: &draft); last[level] = nil }
        }
    }

    /// Puts a list's number in the text itself.
    private func write(_ label: String, on draft: inout Draft) {
        draft.text = label + " " + draft.text
        draft.runs = [(label.utf16.count + 1, draft.runs.first?.look ?? usual.run)] + draft.runs
        draft.type = .paragraph
        draft.list = nil
    }

    // MARK: - Putting it together

    private func compose(_ setup: PaperSetup, room: (width: Double, height: Double)) -> [PaperPart] {
        var out: [PaperPart] = []
        out.reserveCapacity(items.count)
        for item in items {
            switch item {
            case .draft(let draft):
                if isOurs || wasOurs, draft.style == Docx.gap, draft.text.isEmpty { continue }
                if isOurs || wasOurs, draft.style == Docx.equation, !draft.text.isEmpty { out.append(.equation(draft.text, nil)); continue }
                out.append(.paragraph(isOurs ? ours(draft, setup) : theirs(draft, setup)))
            case .table(let table): out.append(.table(table))
            case .rule: out.append(.rule)
            case .contents: if out.last != .contents { out.append(.contents) }
            case .equation(let formula, let picture): out.append(.equation(formula, picture))
            case .picture(var picture, let width, let height):
                if !isOurs { measure(&picture, width, height, room) }
                out.append(.picture(picture))
            }
        }
        return out
    }

    /// How much of the text's width it takes, unless that's simply its size.
    private func measure(_ picture: inout PaperPicture, _ width: Double?, _ height: Double?, _ room: (width: Double, height: Double)) {
        let width = width.flatMap { $0.isFinite && $0 > 0.5 ? min($0, 5_000) : nil }, height = height.flatMap { $0.isFinite && $0 > 0.5 ? min($0, 5_000) : nil }
        if picture.width < 1 || picture.height < 1 { picture.width = (width ?? 0) / 0.75; picture.height = (height ?? 0) / 0.75 }
        // A photo taken upright says so apart, and its pixels are lying down.
        if let width, let height, picture.height != picture.width, abs(height / width - picture.width / picture.height) < 0.02, abs(height / width - picture.height / picture.width) > 0.05 { swap(&picture.width, &picture.height) }
        guard let width else { return }
        if abs(picture.drawn(in: room).width - width) > max(2, width * 0.02) { picture.share = (min(max(width / room.width, 0.02), 1) * 10_000).rounded() / 10_000 }
    }

    /// One of our own paragraphs: what it says is what it is.
    private func ours(_ draft: Draft, _ setup: PaperSetup) -> PaperParagraph {
        let role = PaperRole.allCases.first { Docx.style($0) == draft.style } ?? .body, own = draft.own
        var look = ParagraphLook(align: own.align, line: own.times(1), before: own.before, after: own.after, breaksPage: draft.breaksPage)
        var type = draft.type, indent = draft.indent
        switch role {
        case .title, .subtitle, .caption: look.role = role
        case .body: break
        default: if type == .paragraph { type = [.heading1: .heading1, .heading2: .heading2, .heading3: .heading3, .quote: .quote, .code: .code, .callout: .callout][role] ?? type } else { look.role = role }
        }
        let inset = styles.paragraph(draft.style).look.left ?? 0, step = Double(Docx.step) / 20, isItem = draft.type != .paragraph
        if draft.list == nil, let left = own.left {
            let base = draft.style == Docx.list ? 0 : inset
            indent = min(max(0, Int(((left - base) / step).rounded()) - (isItem ? 1 : 0)), BlockEditing.maxIndent)
        }
        if let first = own.first { look.firstLine = isItem ? (abs(first + step) < 0.01 ? nil : ((first + step) * 100).rounded() / 100) : first }
        var marks: [TextMarks] = []
        for run in draft.runs {
            let run = (length: run.length, look: run.look)
            var mark: TextMarks = []
            if run.look.isBold == true { mark.insert(.bold) }
            if run.look.isItalic == true { mark.insert(.italic) }
            if run.look.isStruck == true { mark.insert(.strikethrough) }
            if run.look.isUnderlined == true { mark.insert(.underline) }
            if run.look.script == 1 { mark.insert(.superscript) } else if run.look.script == -1 { mark.insert(.subscript) }
            if run.look.marker != nil || run.look.fill == Docx.markerFill { mark.insert(.highlight) }
            if let color = run.look.color.flatMap({ Docx.color($0, isFill: false) }) { mark = mark.with(color, background: false) }
            if let fill = run.look.fill, fill != Docx.markerFill, let color = Docx.color(fill, isFill: true) { mark = mark.with(color, background: true) }
            if let size = run.look.size { mark = mark.with(size: size) }
            if let face = run.look.known { mark = mark.with(face: face) }
            marks += Array(repeating: mark, count: run.length)
        }
        return PaperParagraph(type, draft.text, rich: RichText(perUnit: marks), indent: indent, isChecked: draft.isChecked, look: look)
    }

    /// Someone else's paragraph: only what sets it apart from the rest of its document.
    private func theirs(_ draft: Draft, _ setup: PaperSetup) -> PaperParagraph {
        let role = draft.role ?? .body, app = setup.style(role), own = draft.own, isBody = role == .body, isItem = draft.type != .paragraph
        let base = draft.isGuessed ? (look: draft.look, run: draft.runs.first?.look ?? usual.run) : (isBody || role != styles.role(draft.style) && (role == .code || role == .callout)) && !draft.isAside ? (look: usual.look, run: usual.run) : styles.paragraph(draft.style)
        let size = draft.runs.max { $0.length < $1.length }?.look.size ?? base.run.size ?? app.size
        var look = ParagraphLook(breaksPage: draft.breaksPage)
        var type = draft.type
        switch role {
        case .title, .subtitle, .caption: look.role = role
        case .heading1: type = .heading1
        case .heading2: type = .heading2
        case .heading3: type = .heading3
        case .quote: type = .quote
        case .code: type = .code
        case .callout: type = .callout
        case .body: break
        }
        if !draft.text.allSatisfy(\.isWhitespace) {
            func apart(_ value: Double?, _ usual: Double?, _ least: Double) -> Double? { value.flatMap { abs($0 - (usual ?? 0)) >= least ? $0 : nil } }
            let align = draft.look.align ?? .left
            // By hand, or by a style of the writer's own that isn't for anything we know.
            let isOwn = !isItem && isBody && !draft.isAside
            if role != .code, role != .callout, isBody && !draft.isAside || own.align != nil && own.align != base.look.align, align != app.align { look.align = align }
            if own.line != nil || isOwn {
                let line = draft.look.times(size) ?? 1
                if apart(line, usual.line, 0.05) != nil, isBody || apart(line, base.look.times(size) ?? 1, 0.05) != nil { look.line = line }
            }
            if own.before != nil || isOwn { look.before = apart(draft.look.before ?? 0, base.look.before, 1).map { max(0, $0) } }
            if own.after != nil || isOwn { look.after = apart(draft.look.after ?? 0, base.look.after, 1).map { max(0, $0) } }
            if isOwn, let first = apart(draft.look.first ?? 0, app.firstLine, 1) { look.firstLine = max(first, -Double(draft.indent * Docx.step) / 20) }
            if look.firstLine == 0, app.firstLine == 0 { look.firstLine = nil }
        }
        var marks: [TextMarks] = []
        marks.reserveCapacity(draft.text.utf16.count)
        for run in draft.runs {
            var mark: TextMarks = []
            let it = run.look
            if it.isBold == true, base.run.isBold != true, !app.isBold { mark.insert(.bold) }
            if it.isItalic == true, base.run.isItalic != true, !app.isItalic { mark.insert(.italic) }
            if it.isStruck == true, base.run.isStruck != true { mark.insert(.strikethrough) }
            if it.isUnderlined == true, base.run.isUnderlined != true { mark.insert(.underline) }
            if it.script == 1 { mark.insert(.superscript) } else if it.script == -1 { mark.insert(.subscript) }
            if let color = it.color, color != base.run.color, color != app.color, let known = Docx.color(color, isFill: false) { mark = mark.with(known, background: false) }
            if let fill = it.fill, fill != draft.look.fill, fill != base.run.fill, let known = Docx.color(fill, isFill: true) {
                // Yellow behind the words is a marker, however it was put there.
                if known == .yellow { mark.insert(.highlight) } else { mark = mark.with(known, background: true) }
            }
            switch it.marker {
            case "yellow": mark.insert(.highlight)
            case let name?: if let color = Self.markers[name] { mark = mark.with(color, background: true) }
            case nil: break
            }
            if let size = it.size, abs(size - (base.run.size ?? size)) >= 0.5, abs(size - app.size) >= 0.5 { mark = mark.with(size: size) }
            if role != .code, let face = it.known, face != base.run.known, face != app.face { mark = mark.with(face: face) }
            marks += Array(repeating: mark, count: run.length)
        }
        return PaperParagraph(type, draft.text, rich: RichText(perUnit: marks), indent: draft.indent, isChecked: draft.isChecked, look: look)
    }

    private static let markers: [String: OptionColor] = [
        "green": .green, "darkGreen": .green, "cyan": .blue, "darkCyan": .blue, "blue": .blue, "darkBlue": .blue, "magenta": .pink, "darkMagenta": .purple,
        "red": .red, "darkRed": .red, "darkYellow": .yellow, "lightGray": .gray, "darkGray": .gray,
    ]
}
