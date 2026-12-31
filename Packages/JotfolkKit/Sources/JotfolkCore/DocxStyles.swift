import Foundation

// What Word's file says of how text looks: its styles, one over another, and its lists.

/// How a run of text looks. What's `nil` hasn't been said, and is as whatever it goes over.
struct DocxRun: Hashable {
    var isBold, isItalic, isStruck, isUnderlined, isCaps, isHidden: Bool?
    /// 1 above the line, -1 below, 0 on it.
    var script: Int?
    /// Black when the file leaves it to Word ("auto").
    var color: UInt32?
    /// What's behind it; white is nothing.
    var fill: UInt32?
    /// Word's own marker, by its color's name.
    var marker: String?
    var size: Double?
    var face: String?

    init() {}

    init(_ node: Docx.Node?, theme: [String: String]) {
        for mark in node?.children ?? [] {
            switch mark.name {
            case "b": isBold = mark.wIsOn
            case "i": isItalic = mark.wIsOn
            case "strike", "dstrike": isStruck = mark.wIsOn || isStruck == true
            case "u": isUnderlined = mark.w() != nil && mark.wIsOn
            case "caps": isCaps = mark.wIsOn
            case "vanish": isHidden = mark.wIsOn
            case "vertAlign": script = mark.w() == "superscript" ? 1 : mark.w() == "subscript" ? -1 : 0
            case "color": color = Self.color(mark.w()) ?? 0
            case "shd": fill = Self.shade(mark)
            case "highlight": marker = mark.w()
            case "sz":
                guard let text = mark.w(), let points = text.last?.isLetter == true ? mark.wPoints("val") : Double(text).map({ $0 / 2 }), points >= 1, points <= 1638 else { continue }
                size = points
            case "rFonts":
                // The theme's wins over the name written next to it, as in Word.
                if let named = (mark.w("asciiTheme") ?? mark.w("hAnsiTheme")).flatMap({ theme[String($0.prefix(5)).lowercased()] }) ?? mark.w("ascii") ?? mark.w("hAnsi"), !named.isEmpty { face = named }
            default: break
            }
        }
    }

    static func color(_ text: String?) -> UInt32? {
        guard let text, text.count == 6 || text.count == 7 && text.hasPrefix("#") else { return nil }
        return UInt32(text.suffix(6), radix: 16)
    }

    static func shade(_ node: Docx.Node) -> UInt32 {
        (node.w() == "solid" ? color(node.w("color")) : nil) ?? color(node.w("fill")) ?? 0xFFFFFF
    }

    func over(_ under: DocxRun) -> DocxRun {
        var out = under
        if let isBold { out.isBold = isBold }
        if let isItalic { out.isItalic = isItalic }
        if let isStruck { out.isStruck = isStruck }
        if let isUnderlined { out.isUnderlined = isUnderlined }
        if let isCaps { out.isCaps = isCaps }
        if let isHidden { out.isHidden = isHidden }
        if let script { out.script = script }
        if let color { out.color = color }
        if let fill { out.fill = fill }
        if let marker { out.marker = marker }
        if let size { out.size = size }
        if let face { out.face = face }
        return out
    }

    /// A character style over a paragraph's: what's bold in both isn't, as Word has it ("Strong"
    /// inside a bold heading stands out by being light).
    func named(over under: DocxRun) -> DocxRun {
        var out = over(under)
        if isBold == true, under.isBold == true { out.isBold = false }
        if isItalic == true, under.isItalic == true { out.isItalic = false }
        return out
    }

    /// The nearest of the faces the app has, for the ones that aren't for symbols.
    var known: PaperFace? { face.flatMap { Docx.isForSymbols($0) ? nil : PaperFace(named: $0) } }
}

/// How a paragraph lies. What's `nil` hasn't been said.
struct DocxLook: Hashable {
    var align: PaperAlign?
    var before, after, left, right: Double?
    /// How far in the first line starts from the rest; negative when it hangs out.
    var first: Double?
    /// Times the face's own line height or, with `isFixed`, points.
    var line: Double?
    var isFixed = false
    var breaksPage: Bool?
    /// 0 to 8; 9 is body text.
    var outline: Int?
    var list: String?
    var level: Int?
    var fill: UInt32?
    /// A line under it (or over it), and lines on every side.
    var hasRule: Bool?
    var isBoxed: Bool?

    init() {}

    init(_ node: Docx.Node?) {
        for fact in node?.children ?? [] {
            switch fact.name {
            case "jc": align = Self.align(fact.w())
            case "spacing":
                // "Automatic" is a web page's space, which nobody chose: as if it said nothing.
                if fact.w("beforeAutospacing").map({ $0 == "0" || $0 == "false" }) ?? true { before = fact.wPoints("before") }
                if fact.w("afterAutospacing").map({ $0 == "0" || $0 == "false" }) ?? true { after = fact.wPoints("after") }
                guard fact.w("line") != nil else { continue }
                isFixed = ["exact", "atLeast"].contains(fact.w("lineRule") ?? "auto")
                line = isFixed ? fact.wPoints("line") : fact.wInt("line").map { Double($0) / 240 }
                if line.map({ $0 <= 0 }) ?? true { line = nil; isFixed = false }
            case "ind":
                left = fact.wPoints("left") ?? fact.wPoints("start")
                right = fact.wPoints("right") ?? fact.wPoints("end")
                if let hanging = fact.wPoints("hanging"), hanging != 0 { first = -hanging } else { first = fact.wPoints("firstLine") ?? fact.wPoints("hanging") }
            case "pageBreakBefore": breaksPage = fact.wIsOn
            case "outlineLvl": outline = fact.wInt()
            case "numPr":
                list = fact.child("numId")?.w()
                level = fact.child("ilvl")?.wInt()
            case "shd": fill = DocxRun.shade(fact)
            case "pBdr":
                func has(_ side: String) -> Bool { fact.child(side).map { !["nil", "none"].contains($0.w() ?? "nil") } ?? false }
                let isLevel = has("top") != has("bottom"), isWhole = has("top") && has("bottom") && has("left") && has("right")
                hasRule = isLevel && !has("left") && !has("right")
                isBoxed = isWhole
            default: break
            }
        }
    }

    static func align(_ text: String?) -> PaperAlign? {
        switch text {
        case "left", "start": .left
        case "center": .center
        case "right", "end": .right
        case "both", "distribute", "thaiDistribute", "lowKashida", "mediumKashida", "highKashida": .justify
        default: nil
        }
    }

    func over(_ under: DocxLook) -> DocxLook {
        var out = under
        if let align { out.align = align }
        if let before { out.before = before }
        if let after { out.after = after }
        if let left { out.left = left }
        if let right { out.right = right }
        if let first { out.first = first }
        if let line { out.line = line; out.isFixed = isFixed }
        if let breaksPage { out.breaksPage = breaksPage }
        if let outline { out.outline = outline }
        if let list { out.list = list }
        if let level { out.level = level }
        if let fill { out.fill = fill }
        if let hasRule { out.hasRule = hasRule }
        if let isBoxed { out.isBoxed = isBoxed }
        return out
    }

    /// Its lines as times the face's own height, whatever way they were said, for letters of `size`.
    func times(_ size: Double) -> Double? {
        guard let line else { return nil }
        let times = isFixed ? line / (size * 1.17) : line
        return (min(max(times, 0.8), 3) * 100).rounded() / 100
    }
}

// MARK: - Styles

final class DocxStyles {
    private struct Style { var kind: String; var id: String; var plain: String; var parent: String?; var look: DocxLook; var run: DocxRun; var node: Docx.Node }

    private var styles: [String: Style] = [:]
    private var known: [String: (look: DocxLook, run: DocxRun)] = [:]
    private var roles: [String: PaperRole?] = [:]
    private var tables: [String: Bool] = [:]
    private let start: (look: DocxLook, run: DocxRun)
    let theme: [String: String]
    private(set) var usual = "Normal"

    init(_ root: Docx.Node?, theme root2: Docx.Node?) {
        var theme: [String: String] = [:]
        let faces = root2?.child("themeElements", "fontScheme")
        for (key, name) in [("major", "majorFont"), ("minor", "minorFont")] { theme[key] = faces?.child(name, "latin")?["typeface"] }
        self.theme = theme
        let defaults = root?.child("docDefaults")
        start = (DocxLook(defaults?.child("pPrDefault", "pPr")), DocxRun(defaults?.child("rPrDefault", "rPr"), theme: theme))
        for node in root?.children ?? [] where node.name == "style" {
            guard let id = node.w("styleId") else { continue }
            let kind = node.w("type") ?? "paragraph"
            let name = node.child("name")?.w() ?? id
            styles[id] = Style(kind: kind, id: id, plain: Self.plain(name), parent: node.child("basedOn")?.w(), look: DocxLook(node.child("pPr")), run: DocxRun(node.child("rPr"), theme: theme), node: node)
            if kind == "paragraph", let first = node.w("default"), first != "0", first != "false" { usual = id }
        }
    }

    func has(_ id: String) -> Bool { styles[id] != nil }

    /// From a style to the one it's based on, and so on. Files made to do harm go round in circles.
    private func chain(_ id: String) -> [Style] {
        var out: [Style] = [], next: String? = id
        while let id = next, let style = styles[id], out.count < 24 { out.append(style); next = style.parent }
        return out
    }

    /// A paragraph style whole: its own over those it's based on, over the document's.
    func paragraph(_ id: String?) -> (look: DocxLook, run: DocxRun) {
        let id = id.flatMap { styles[$0]?.kind == "paragraph" ? $0 : nil } ?? usual
        if let done = known[id] { return done }
        let done = chain(id).reversed().reduce(start) { ($1.look.over($0.look), $1.run.over($0.run)) }
        known[id] = done
        return done
    }

    /// A character style, only what it says itself. A link's blue and underline say nothing: its
    /// address already does.
    func character(_ id: String) -> DocxRun? {
        guard styles[id]?.kind == "character" else { return nil }
        let key = "\u{1}" + id
        if let done = known[key] { return done.run }
        let chain = chain(id), isLink = chain.contains { ["hyperlink", "followedhyperlink", "internetlink", "visitedinternetlink"].contains($0.plain) }
        let isNote = chain.contains { ["footnotereference", "endnotereference", "annotationreference"].contains($0.plain) }
        let run = isLink || isNote ? DocxRun() : chain.reversed().reduce(DocxRun()) { $1.run.over($0) }
        known[key] = (DocxLook(), run)
        return run
    }

    /// The list a style puts its paragraphs in (numbered headings), and the id of who says so.
    func list(of id: String?) -> (list: String, level: Int?, style: String)? {
        for style in chain(id ?? usual) { if let list = style.look.list { return (list, style.look.level, style.id) } }
        return nil
    }

    /// The list a numbering style stands for.
    func list(named id: String) -> String? { styles[id]?.look.list }

    /// A style's name, plain, or nothing.
    func name(_ id: String?) -> String { id.flatMap { styles[$0]?.plain } ?? "" }

    /// What a table style does with the first row or column, when it does something.
    func marks(_ part: String, table id: String) -> Bool {
        let key = part + " " + id
        if let done = tables[key] { return done }
        let does = chain(id).contains { style in
            style.node.children.contains { node in
                guard node.name == "tblStylePr", node.w("type") == part else { return false }
                return node.child("rPr", "b")?.wIsOn == true || node.child("tcPr", "shd").map { DocxRun.shade($0) != 0xFFFFFF } == true
            }
        }
        tables[key] = does
        return does
    }

    // MARK: What each is for

    /// What a style is for: by its name, in any of the languages Word and the others write it, by
    /// its level in the outline, or by the style it's based on. `nil` for ordinary text.
    func role(_ id: String?) -> PaperRole? {
        guard let id else { return nil }
        if let done = roles[id] { return done }
        var found: PaperRole?
        for style in chain(id) {
            let name = style.plain
            if let role = Self.role(named: name) ?? Self.role(named: Self.plain(style.id)) { found = role; break }
            if ["tocheading", "normal", "standard", "bodytext"].contains(name) { break }
            if let outline = style.look.outline { found = Self.role(outline: outline); break }
        }
        roles[id] = .some(found)
        return found
    }

    /// The style a file has for something, though nobody used it.
    func known(for role: PaperRole) -> String? { styles.values.filter { $0.kind == "paragraph" && self.role($0.id) == role }.map(\.id).min { ($0.count, $0) < ($1.count, $1) } }

    static func role(outline: Int) -> PaperRole? {
        switch outline {
        case 0: .heading1
        case 1: .heading2
        case 2...8: .heading3
        default: nil
        }
    }

    /// "Título 1" and "heading 1" without what changes from one program to another.
    static func plain(_ name: String) -> String {
        String(String.UnicodeScalarView(name.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil).unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
    }

    private static let headings: Set<String> = [
        "heading", "titulo", "ttulo", "titre", "uberschrift", "berschrift", "titolo", "encabezado", "cabecalho", "kop", "rubrik", "overskrift", "otsikko", "nagłowek", "naglowek", "nagwek", "nadpis",
        "cimsor", "cmsor", "baslik", "balk", "titlu", "zaglavlje", "naslov", "заголовок", "заглавие", "επικεφαλιδα", "标题", "標題", "見出し", "제목", "כותרת", "عنوان", "العنوان", "titol", "judul", "tieuđe",
    ]
    private static let names: [String: PaperRole] = {
        let lists: [(PaperRole, String)] = [
            (.title, "title titulo ttulo titre titel titolo puesto titeldesdokuments название 标题 標題 表題 제목 tytuł tytul nazev cim titol judul titlu tittel"),
            (.subtitle, "subtitle subtitulo subttulo soustitre untertitel sottotitolo ondertitel underrubrik undertitel undertittel podtytuł podtytul podtitul подзаголовок 副标题 副標題 副題 부제"),
            (.quote, "quote intensequote cita citadestacada citaintensa citation citationintense zitat intensiveszitat citazione citazioneintensa citacao citacaointensa quotations quotation blockquote blocktext blockquotation textodebloque citat цитата 引用 引用文 인용"),
            (.caption, "caption epigrafe epgrafe descripcion descripcin leyenda legende lgende beschriftung didascalia legenda bijschrift beskrivning billedtekst bildtext imagecaption tablecaption piedefoto 题注 標號 図表番号 캡션 названиеобъекта"),
            (.code, "code sourcecode codeblock codigo cdigo codigofuente cdigofuente htmlpreformatted htmlconformatoprevio preformattedtext textopreformateado preformatted macrotext verbatim quellcode codice listing"),
            (.callout, "callout admonition"),
        ]
        return Dictionary(lists.flatMap { role, words in words.split(separator: " ").map { (String($0), role) } }, uniquingKeysWith: { first, _ in first })
    }()

    static func role(named name: String) -> PaperRole? {
        if let known = names[name] { return known }
        guard let last = name.last, let level = last.wholeNumberValue, (1...9).contains(level), headings.contains(String(name.dropLast())) else { return nil }
        return role(outline: level - 1)
    }
}

// MARK: - Lists

struct DocxNumbering {
    struct Level {
        var format = "decimal"
        var text = ""
        var start = 1
        /// Numbers of any kind shown as 1, 2, 3 ("1.1" under chapter "I").
        var isPlain = false
        /// The level that starts it over; 0, none.
        var restarts: Int?
        var style: String?
        var left: Double?
        var face: String?

        var isBullet: Bool { format == "bullet" || format == "none" && !text.isEmpty }
        /// A list of boxes to tick.
        var isBox: Bool {
            guard isBullet, let first = text.unicodeScalars.first else { return false }
            return ["☐", "☑", "☒", "□", "❏", "❑", "❐", "❒"].contains(Docx.symbol(first.value, face: face) ?? text)
        }
    }

    private var kinds: [String: [Int: Level]] = [:]
    private var lists: [String: (kind: String, own: [Int: Level], starts: [Int: Int])] = [:]
    private var counts: [String: [Int: Int]] = [:]
    private var begun: Set<String> = []

    init(_ root: Docx.Node?, styles: DocxStyles) {
        var links: [String: String] = [:]
        for node in root?.children ?? [] {
            if node.name == "abstractNum", let id = node.w("abstractNumId") {
                kinds[id] = Dictionary(node.children.filter { $0.name == "lvl" }.map { ($0.wInt("ilvl") ?? 0, Self.level($0, styles)) }, uniquingKeysWith: { first, _ in first })
                links[id] = node.child("numStyleLink")?.w()
            } else if node.name == "num", let id = node.w("numId"), let kind = node.child("abstractNumId")?.w() {
                var own: [Int: Level] = [:], starts: [Int: Int] = [:]
                for change in node.children where change.name == "lvlOverride" {
                    let place = change.wInt("ilvl") ?? 0
                    if let level = change.child("lvl") { own[place] = Self.level(level, styles) }
                    if let first = change.child("startOverride")?.wInt() { starts[place] = first }
                }
                lists[id] = (kind, own, starts)
            }
        }
        // Some only say "as that style's list", which is somewhere else.
        for (id, style) in links where kinds[id]?.isEmpty ?? true { if let list = styles.list(named: style), let real = lists[list]?.kind { kinds[id] = kinds[real] } }
    }

    private static func level(_ node: Docx.Node, _ styles: DocxStyles) -> Level {
        var level = Level()
        // The newest formats come with an older one for who doesn't know them.
        level.format = node.child("numFmt")?.w() ?? node.child("AlternateContent", "Fallback", "numFmt")?.w() ?? "decimal"
        level.text = String((node.child("lvlText")?.w() ?? "").prefix(60))
        level.start = node.child("start")?.wInt() ?? 1
        level.isPlain = node.child("isLgl")?.wIsOn ?? false
        level.restarts = node.child("lvlRestart")?.wInt()
        level.style = node.child("pStyle")?.w()
        level.left = DocxLook(node.child("pPr")).left
        level.face = DocxRun(node.child("rPr"), theme: styles.theme).face
        return level
    }

    func level(_ list: String, _ place: Int) -> Level? {
        guard let found = lists[list] else { return nil }
        return found.own[place] ?? kinds[found.kind]?[place]
    }

    /// The level a style has in the list it names.
    func place(of style: String, in list: String) -> Int? {
        guard let kind = lists[list]?.kind else { return nil }
        return kinds[kind]?.first { $0.value.style == style }?.key
    }

    /// The next number of a list at a level, as Word counts, and as it's written ("2.1", "c)").
    mutating func next(_ list: String, _ place: Int) -> (number: Int, label: String)? {
        guard let found = lists[list], let level = level(list, place) else { return nil }
        var counts = counts[found.kind] ?? [:]
        // Lists of the same kind go on counting together, unless one says it starts over.
        if let start = found.starts[place], begun.insert("\(list) \(place)").inserted { counts[place] = start } else { counts[place] = min((counts[place] ?? level.start - 1) + 1, 1_000_000) }
        for deeper in counts.keys where deeper > place {
            if let over = self.level(list, deeper)?.restarts, over == 0 || over <= place { continue }
            counts[deeper] = nil
        }
        self.counts[found.kind] = counts
        guard level.text.contains("%") else { return (counts[place]!, level.text) }
        var label = level.text
        for other in 0..<9 where label.contains("%\(other + 1)") {
            let said = self.level(list, other)
            label = label.replacingOccurrences(of: "%\(other + 1)", with: Self.written(counts[other] ?? said?.start ?? 1, level.isPlain ? "decimal" : said?.format ?? "decimal"))
        }
        return (counts[place]!, label)
    }

    static func written(_ number: Int, _ format: String) -> String {
        switch format {
        case "lowerLetter", "upperLetter":
            guard number > 0, number <= 780 else { return "\(number)" }
            let letter = String(repeating: String(UnicodeScalar(UInt8(97 + (number - 1) % 26))), count: (number - 1) / 26 + 1)
            return format == "upperLetter" ? letter.uppercased() : letter
        case "lowerRoman", "upperRoman":
            guard number > 0, number < 4000 else { return "\(number)" }
            var left = number, out = ""
            for (value, sign) in [(1000, "m"), (900, "cm"), (500, "d"), (400, "cd"), (100, "c"), (90, "xc"), (50, "l"), (40, "xl"), (10, "x"), (9, "ix"), (5, "v"), (4, "iv"), (1, "i")] {
                while left >= value { out += sign; left -= value }
            }
            return format == "upperRoman" ? out.uppercased() : out
        case "decimalZero": return number < 10 ? "0\(number)" : "\(number)"
        case "none": return ""
        default: return "\(number)"
        }
    }
}

// MARK: - Symbols

extension Docx {
    static func isForSymbols(_ face: String) -> Bool {
        let face = face.lowercased()
        return face == "symbol" || face.hasPrefix("wingdings") || face == "webdings" || face == "zapfdingbats"
    }

    /// What a sign of the old symbol fonts is today: they put their drawings in the places of the
    /// letters. `nil` when it isn't one of those, or nobody would know it.
    static func symbol(_ code: UInt32, face: String?) -> String? {
        let place = (0xF000...0xF0FF).contains(code) ? code - 0xF000 : code
        guard place < 256 else { return nil }
        let face = (face ?? "").lowercased()
        if face == "wingdings 2" { return ["P": "✓", "R": "☑", "S": "☒", "T": "☒", "O": "✗", "£": "☐"][Character(UnicodeScalar(place)!)] }
        if face.hasPrefix("wingdings") || face == "zapfdingbats" { return wingdings[place] }
        return greek[place]
    }

    private static let wingdings: [UInt32: String] = [
        0x4A: "☺", 0x4C: "☹", 0x6C: "●", 0x6E: "■", 0x6F: "□", 0x70: "❐", 0x71: "❑", 0x72: "❒", 0x73: "⬧", 0x75: "◆", 0x76: "❖", 0x77: "⬥", 0x9E: "·", 0x9F: "•", 0xA0: "▪", 0xA1: "○", 0xA7: "▪",
        0xA8: "☐", 0xAB: "★", 0xB2: "✧", 0xD8: "➢", 0xDF: "←", 0xE0: "→", 0xE1: "↑", 0xE2: "↓", 0xE8: "➔", 0xEF: "⇦", 0xF0: "⇨", 0xF1: "⇧", 0xF2: "⇩", 0xF3: "⇔", 0xFB: "✗", 0xFC: "✓", 0xFD: "☒", 0xFE: "☑",
        0x28: "☎", 0x2A: "✉", 0x36: "⌛", 0x21: "✎", 0x46: "☞",
    ]

    private static let greek: [UInt32: String] = {
        var out: [UInt32: String] = [
            0x22: "∀", 0x24: "∃", 0x27: "∋", 0x2A: "∗", 0x2D: "−", 0x40: "≅", 0x5C: "∴", 0x5E: "⊥", 0x7E: "∼", 0xA0: "€", 0xA2: "′", 0xA3: "≤", 0xA5: "∞", 0xAB: "↔", 0xAC: "←", 0xAD: "↑", 0xAE: "→", 0xAF: "↓",
            0xB0: "°", 0xB1: "±", 0xB2: "″", 0xB3: "≥", 0xB4: "×", 0xB5: "∝", 0xB6: "∂", 0xB7: "•", 0xB8: "÷", 0xB9: "≠", 0xBA: "≡", 0xBB: "≈", 0xBC: "…", 0xC0: "ℵ", 0xC4: "⊗", 0xC5: "⊕", 0xC6: "∅", 0xC7: "∩",
            0xC8: "∪", 0xC9: "⊃", 0xCA: "⊇", 0xCC: "⊂", 0xCD: "⊆", 0xCE: "∈", 0xCF: "∉", 0xD0: "∠", 0xD1: "∇", 0xD5: "∏", 0xD6: "√", 0xD7: "⋅", 0xD8: "¬", 0xD9: "∧", 0xDA: "∨", 0xDB: "⇔", 0xDC: "⇐", 0xDE: "⇒",
            0xE0: "◊", 0xE5: "∑", 0xF2: "∫",
        ]
        for (latin, letter) in zip("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz".unicodeScalars, "ΑΒΧΔΕΦΓΗΙϑΚΛΜΝΟΠΘΡΣΤΥςΩΞΨΖαβχδεφγηιϕκλμνοπθρστυϖωξψζ") { out[latin.value] = String(letter) }
        return out
    }()
}
