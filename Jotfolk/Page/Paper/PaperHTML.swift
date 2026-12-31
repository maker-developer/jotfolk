#if os(iOS)
import JotfolkCore
import UIKit

/// Reads what another app or a web page puts on the pasteboard as HTML, for what it is rather than how
/// it looks: headings, lists, tables, bold. Nothing is fetched: a picture comes only if it's in the text.
struct PaperHTML {
    private var lines: [PaperLine] = []
    private let keep: (Data) -> PaperLine?

    private struct Mark { var tag: String, marks: TextMarks }
    private var marks: [Mark] = []
    private var lists: [Bool] = []
    private var text = ""
    private var units: [TextMarks] = []
    private var type = BlockType.paragraph
    private var look = ParagraphLook()
    private var isChecked = false
    private var quotes = 0, pre = 0
    private var mute: String?
    private var rows: [[String]]?
    private var cell: String?
    private var tables = 0
    private var hasHeader = false
    /// Word writes the bullet itself between two comments: it says which kind of list it is.
    private var marker: String?

    static func lines(_ html: String, keep: @escaping (Data) -> PaperLine?) -> [PaperLine] {
        var reader = PaperHTML(keep: keep)
        reader.read(html)
        return reader.lines
    }

    private init(keep: @escaping (Data) -> PaperLine?) { self.keep = keep }

    private var now: TextMarks { marks.last?.marks ?? [] }

    private mutating func read(_ html: String) {
        var rest = Substring(html)
        // What's copied from the web marks where the piece begins.
        if let start = rest.range(of: "<!--StartFragment-->"), let end = rest.range(of: "<!--EndFragment-->", options: .backwards), start.upperBound < end.lowerBound { rest = rest[start.upperBound..<end.lowerBound] }
        while !rest.isEmpty {
            guard let open = rest.firstIndex(of: "<") else { say(rest); break }
            say(rest[..<open])
            rest = rest[open...]
            if rest.hasPrefix("<!--") {
                let close = rest.range(of: "-->"), words = rest[..<(close?.lowerBound ?? rest.endIndex)]
                note(words)
                rest = close.map { rest[$0.upperBound...] } ?? ""
                continue
            }
            guard let close = Self.end(of: rest) else { break }
            let body = rest[rest.index(after: rest.startIndex)..<close]
            rest = rest[rest.index(after: close)...]
            if body.hasPrefix("!") { note(body) } else { tag(String(body)) }
        }
        flush()
    }

    /// The end of a tag, past any ">" inside quotes.
    private static func end(of text: Substring) -> Substring.Index? {
        var quote: Character?
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if let open = quote { if character == open { quote = nil } } else if character == "\"" || character == "'" { quote = character } else if character == ">" { return index }
            index = text.index(after: index)
        }
        return text.firstIndex(of: ">")
    }

    private mutating func note(_ words: Substring) {
        if words.contains("supportLists") { marker = "" } else if words.contains("endif"), let sign = marker {
            marker = nil
            type = sign.contains(where: \.isNumber) ? .numbered : .bulleted
        }
    }

    private mutating func say(_ words: Substring) {
        guard !words.isEmpty, mute == nil else { return }
        let clean = Self.plain(words)
        if marker != nil { marker! += clean; return }
        if cell != nil { cell! += clean; return }
        guard rows == nil else { return }
        if pre > 0 { put(clean); return }
        var out = ""
        for scalar in clean.unicodeScalars {
            if scalar == " " || scalar == "\n" || scalar == "\r" || scalar == "\t" {
                if !(out.isEmpty ? text.isEmpty || text.last?.isWhitespace == true : out.last == " ") { out.append(" ") }
            } else { out.unicodeScalars.append(scalar) }
        }
        put(out)
    }

    private mutating func put(_ words: String) {
        text += words
        units += Array(repeating: now, count: words.utf16.count)
    }

    private mutating func flush() {
        defer { text = ""; units = []; look = ParagraphLook(); isChecked = false; type = lists.isEmpty ? (quotes > 0 ? .quote : .paragraph) : type }
        var words = text
        while let last = words.last, last.isWhitespace || last == "\u{A0}" { words.removeLast() }
        let lead = pre > 0 ? 0 : words.prefix { $0.isWhitespace || $0 == "\u{A0}" }.utf16.count
        words = String(words.utf16.dropFirst(lead)) ?? words
        guard !words.isEmpty else { return }
        var line = PaperLine(type: type, text: words, rich: RichText(perUnit: Array(units.dropFirst(lead).prefix(words.utf16.count))), isChecked: isChecked, look: look)
        if line.isList { line.indent = max(0, min(lists.count - 1, BlockEditing.maxIndent)) }
        // A heading is already as strong as it has to be.
        if line.isHeading { line.rich = line.rich.changing(0..<line.length, length: line.length) { $0.subtracting(.bold) } }
        lines.append(line)
    }

    private mutating func tag(_ body: String) {
        let isEnd = body.hasPrefix("/"), name = String(body.drop { $0 == "/" }.prefix { !$0.isWhitespace && $0 != "/" && $0 != ">" }).lowercased()
        if let mute {
            if isEnd, name == mute { self.mute = nil }
            return
        }
        switch name {
        case "style", "script", "head", "title", "noscript", "template", "svg":
            if !isEnd, !body.hasSuffix("/") { mute = name }
        case "p", "div", "section", "article", "header", "footer", "main", "address", "figure", "figcaption", "dt", "dd", "center":
            guard cell == nil else { if !(cell!.isEmpty || cell!.hasSuffix(" ")) { cell! += " " }; return }
            flush()
            guard !isEnd else { return }
            let style = Self.value("style", in: body), kind = Self.value("class", in: body)
            if kind.contains("MsoTitle") { look.role = .title } else if kind.contains("MsoSubtitle") { look.role = .subtitle } else if kind.contains("MsoCaption") || name == "figcaption" { look.role = .caption }
            if style.contains("mso-list") {
                let level = style.range(of: "level").flatMap { Int(style[$0.upperBound...].prefix(while: \.isNumber)) } ?? 1
                lists = Array(repeating: false, count: level)
                type = .bulleted
            } else if kind.hasPrefix("Mso") { lists = []; type = quotes > 0 ? .quote : .paragraph }
            align(style, body)
        case "h1", "h2", "h3", "h4", "h5", "h6":
            guard cell == nil else { return }
            flush()
            guard !isEnd else { type = .paragraph; return }
            type = name == "h1" ? .heading1 : name == "h2" ? .heading2 : .heading3
            align(Self.value("style", in: body), body)
        case "ul", "ol":
            guard cell == nil else { return }
            flush()
            if isEnd { if !lists.isEmpty { lists.removeLast() }; type = lists.last.map { $0 ? .numbered : .bulleted } ?? .paragraph } else { lists.append(name == "ol") }
        case "li":
            guard cell == nil else { if !isEnd, !cell!.isEmpty { cell! += " " }; return }
            flush()
            guard !isEnd else { return }
            type = lists.last == true ? .numbered : .bulleted
            let checked = Self.value("data-checked", in: body) + Self.value("aria-checked", in: body)
            if !checked.isEmpty { type = .todo; isChecked = checked.contains("true") }
        case "input":
            guard Self.value("type", in: body).lowercased() == "checkbox", cell == nil else { return }
            type = .todo
            isChecked = body.lowercased().contains(" checked")
        case "blockquote":
            flush()
            quotes = max(0, quotes + (isEnd ? -1 : 1))
            type = quotes > 0 ? .quote : .paragraph
        case "pre":
            flush()
            pre = max(0, pre + (isEnd ? -1 : 1))
            type = isEnd ? .paragraph : .code
        case "br":
            if cell != nil { cell! += " "; return }
            // Two in a row part paragraphs, in letters written without them.
            if pre == 0, text.hasSuffix("\n") { let kind = type; flush(); type = kind } else { put("\n") }
        case "hr":
            flush()
            lines.append(.thing(.rule))
        case "table":
            tables = max(0, tables + (isEnd ? -1 : 1))
            if !isEnd, tables == 1 { flush(); rows = []; hasHeader = false } else if isEnd, tables == 0, let made = rows {
                rows = nil
                cell = nil
                let filled = made.filter { !$0.isEmpty }
                if !filled.isEmpty { lines.append(.thing(.table(TableContent(rows: filled, hasHeaderRow: hasHeader)))) }
            }
        case "tr" where tables == 1 && !isEnd: rows?.append([])
        case "td", "th":
            guard tables == 1, rows != nil else { return }
            if rows!.isEmpty { rows!.append([]) }
            if isEnd {
                if let cell { rows![rows!.count - 1].append(cell.split(whereSeparator: \.isWhitespace).joined(separator: " ")) }
                cell = nil
            } else {
                if name == "th", rows!.count == 1 { hasHeader = true }
                cell = ""
            }
        case "img":
            guard cell == nil, let bytes = Self.data(Self.value("src", in: body)), let line = keep(bytes) else { return }
            flush()
            lines.append(line)
        case "b", "strong", "i", "em", "cite", "u", "ins", "s", "strike", "del", "mark", "sup", "sub", "span", "a", "font":
            if isEnd {
                if let at = marks.lastIndex(where: { $0.tag == name }) { marks.removeSubrange(at...) }
                return
            }
            guard !body.hasSuffix("/") else { return }
            marks.append(Mark(tag: name, marks: styled(now, name, Self.value("style", in: body).lowercased())))
        default: break
        }
    }

    private mutating func align(_ style: String, _ body: String) {
        let said = style.lowercased().replacingOccurrences(of: " ", with: "") + "text-align:" + Self.value("align", in: body).lowercased()
        look.align = said.contains("text-align:center") ? .center : said.contains("text-align:right") || said.contains("text-align:end") ? .right : said.contains("text-align:justify") ? .justify : nil
    }

    private func styled(_ old: TextMarks, _ tag: String, _ style: String) -> TextMarks {
        var marks = old
        switch tag {
        case "b", "strong": marks.insert(.bold)
        case "i", "em", "cite": marks.insert(.italic)
        case "u", "ins": marks.insert(.underline)
        case "s", "strike", "del": marks.insert(.strikethrough)
        case "mark": marks.insert(.highlight)
        case "sup": marks.insert(.superscript)
        case "sub": marks.insert(.subscript)
        default: break
        }
        func said(_ name: String) -> Substring? {
            guard let range = style.range(of: name + ":") else { return nil }
            return style[range.upperBound...].prefix { $0 != ";" }.drop { $0 == " " }
        }
        if let weight = said("font-weight") { if weight.hasPrefix("bold") || (Int(weight.prefix { $0.isNumber }) ?? 0) >= 600 { marks.insert(.bold) } else { marks.remove(.bold) } }
        if let slant = said("font-style") { if slant.hasPrefix("italic") || slant.hasPrefix("oblique") { marks.insert(.italic) } else { marks.remove(.italic) } }
        if let line = said("text-decoration") ?? said("text-decoration-line") {
            if line.contains("underline"), tag != "a" { marks.insert(.underline) }
            if line.contains("line-through") { marks.insert(.strikethrough) }
        }
        if let raised = said("vertical-align") { if raised.hasPrefix("super") { marks.insert(.superscript) } else if raised.hasPrefix("sub") { marks.insert(.subscript) } }
        return marks
    }

    private static func value(_ name: String, in tag: String) -> String {
        var from = tag.startIndex
        while let range = tag.range(of: name, options: .caseInsensitive, range: from..<tag.endIndex) {
            from = range.upperBound
            guard range.lowerBound > tag.startIndex, tag[tag.index(before: range.lowerBound)].isWhitespace else { continue }
            var rest = tag[range.upperBound...].drop { $0.isWhitespace }
            guard rest.first == "=" else { continue }
            rest = rest.dropFirst().drop { $0.isWhitespace }
            if let quote = rest.first, quote == "\"" || quote == "'" { return plain(rest.dropFirst().prefix { $0 != quote }) }
            return plain(rest.prefix { !$0.isWhitespace })
        }
        return ""
    }

    private static func data(_ source: String) -> Data? {
        guard source.hasPrefix("data:image/"), let comma = source.firstIndex(of: ","), source[..<comma].contains("base64") else { return nil }
        return Data(base64Encoded: String(source[source.index(after: comma)...]), options: .ignoreUnknownCharacters)
    }

    private static let names: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{A0}", "aacute": "á", "eacute": "é", "iacute": "í", "oacute": "ó", "uacute": "ú", "Aacute": "Á", "Eacute": "É",
        "Iacute": "Í", "Oacute": "Ó", "Uacute": "Ú", "ntilde": "ñ", "Ntilde": "Ñ", "uuml": "ü", "Uuml": "Ü", "ouml": "ö", "auml": "ä", "agrave": "à", "egrave": "è", "ograve": "ò", "ccedil": "ç",
        "iquest": "¿", "iexcl": "¡", "mdash": "—", "ndash": "–", "hellip": "…", "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "laquo": "«", "raquo": "»", "bull": "•", "middot": "·",
        "euro": "€", "pound": "£", "copy": "©", "reg": "®", "trade": "™", "deg": "°", "times": "×", "divide": "÷", "plusmn": "±", "frac12": "½", "ordf": "ª", "ordm": "º", "rarr": "→", "larr": "←",
    ]

    private static func plain(_ words: Substring) -> String {
        guard words.contains("&") else { return String(words) }
        var out = "", rest = words
        while let sign = rest.firstIndex(of: "&") {
            out += rest[..<sign]
            rest = rest[rest.index(after: sign)...]
            guard let end = rest.prefix(12).firstIndex(of: ";") else { out += "&"; continue }
            let name = rest[..<end]
            let scalar: UInt32? = name.hasPrefix("#x") || name.hasPrefix("#X") ? UInt32(name.dropFirst(2), radix: 16) : name.hasPrefix("#") ? UInt32(name.dropFirst()) : nil
            if let known = names[String(name)] { out += known } else if let scalar, let letter = Unicode.Scalar(scalar) { out.unicodeScalars.append(letter) } else { out += "&"; continue }
            rest = rest[rest.index(after: end)...]
        }
        return out + rest
    }

    // MARK: - And back

    /// Lines as HTML, for another app to have them as they are.
    static func html(_ lines: [PaperLine], picture: (String) -> Data?) -> String {
        func escaped(_ text: String) -> String {
            text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\n", with: "<br>")
        }
        func words(_ line: PaperLine) -> String {
            line.rich.segments(of: line.text).map { piece in
                var text = escaped(piece.text)
                if piece.marks.contains(.bold) { text = "<b>\(text)</b>" }
                if piece.marks.contains(.italic) { text = "<i>\(text)</i>" }
                if piece.marks.contains(.underline) { text = "<u>\(text)</u>" }
                if piece.marks.contains(.strikethrough) { text = "<s>\(text)</s>" }
                if piece.marks.contains(.highlight) { text = "<mark>\(text)</mark>" }
                if piece.marks.contains(.superscript) { text = "<sup>\(text)</sup>" }
                if piece.marks.contains(.subscript) { text = "<sub>\(text)</sub>" }
                return text
            }.joined()
        }
        func table(_ table: TableContent) -> String {
            "<table border=\"1\" cellspacing=\"0\" cellpadding=\"4\">" + table.rows.enumerated().map { row, cells in
                let tag = table.hasHeaderRow && row == 0 ? "th" : "td"
                return "<tr>" + cells.map { "<\(tag)>\(escaped($0))</\(tag)>" }.joined() + "</tr>"
            }.joined() + "</table>"
        }
        var out = "", open: [String] = []
        func close(to depth: Int) { while open.count > depth { out += "</\(open.removeLast())>" } }
        for line in lines {
            if line.isList {
                let tag = line.type == .numbered ? "ol" : "ul"
                close(to: line.indent + 1)
                if open.count == line.indent + 1, open.last != tag { close(to: line.indent) }
                while open.count <= line.indent { out += "<\(tag)>"; open.append(tag) }
                out += line.type == .todo ? "<li data-checked=\"\(line.isChecked)\">\(words(line))</li>" : "<li>\(words(line))</li>"
                continue
            }
            close(to: 0)
            let style = line.look.align.map { " style=\"text-align:\($0.rawValue)\"" } ?? ""
            switch line.object {
            case .table(let content): out += table(content)
            case .sheets(let stills): out += stills.map { table($0.table) }.joined()
            case .rule: out += "<hr>"
            case .formula(let source): out += "<p>\(escaped(source))</p>"
            case .contents: break
            case .picture(let photo):
                if let data = picture(photo.key) { out += "<p><img src=\"data:image/\(data.first == 0x89 ? "png" : "jpeg");base64,\(data.base64EncodedString())\"></p>" }
            case nil:
                switch line.role {
                case .title: out += "<h1\(style)>\(words(line))</h1>"
                case .heading1: out += "<h1\(style)>\(words(line))</h1>"
                case .heading2: out += "<h2\(style)>\(words(line))</h2>"
                case .heading3: out += "<h3\(style)>\(words(line))</h3>"
                case .quote: out += "<blockquote>\(words(line))</blockquote>"
                case .code: out += "<pre>\(escaped(line.text).replacingOccurrences(of: "<br>", with: "\n"))</pre>"
                default: out += "<p\(style)>\(words(line))</p>"
                }
            }
        }
        close(to: 0)
        return out
    }
}
#endif
