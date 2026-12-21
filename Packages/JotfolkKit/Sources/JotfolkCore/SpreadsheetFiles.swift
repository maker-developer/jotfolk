import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

// Spreadsheets in and out: comma-separated text, and Excel's own files.

public enum SheetText {
    /// Rows of values from text with tabs, commas or semicolons between: whichever the first
    /// line uses most.
    public static func rows(_ text: String) -> [[String]] {
        let text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}"))
        let first = text.prefix { $0 != "\n" }
        let mark = ["\t", ";", ","].map { Character($0) }.max { a, b in first.count { $0 == a } < first.count { $0 == b } } ?? ","
        return rows(text, between: first.contains("\t") ? "\t" : mark)
    }

    public static func rows(_ text: String, between mark: Character) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = ""
        var isQuoted = false
        var characters = Array(text)[...]
        while let next = characters.popFirst() {
            if isQuoted {
                if next != "\"" { field.append(next) }
                else if characters.first == "\"" { field.append("\""); characters.removeFirst() }
                else { isQuoted = false }
            } else if next == "\"", field.isEmpty { isQuoted = true
            } else if next == mark { row.append(field); field = ""
            } else if next == "\n" { rows.append(row + [field]); row = []; field = ""
            } else { field.append(next) }
        }
        if !field.isEmpty || !row.isEmpty { rows.append(row + [field]) }
        return rows
    }
}

extension Workbook {
    /// A sheet's values as comma-separated text, with points in decimals.
    public func csv(sheet index: Int) -> String {
        guard sheets.indices.contains(index), let end = sheets[index].usedExtent else { return "" }
        let calculator = SheetCalculator(self)
        return (0...end.row).map { row in
            (0...end.column).map { column in
                let text = calculator.value(sheet: index, CellAddress(column: column, row: row)).text
                return text.contains { "\",\n;".contains($0) } ? "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : text
            }.joined(separator: ",")
        }.joined(separator: "\r\n") + "\r\n"
    }

    // MARK: Excel, writing

    /// The workbook as an Excel file, its formulas still working.
    public func xlsx() -> Data {
        let calculator = SheetCalculator(self)
        var looks: [SheetCell] = [SheetCell()]
        var places: [SheetCell: Int] = [looks[0]: 0]
        func style(_ cell: SheetCell) -> Int {
            var look = cell
            look.input = ""
            if let known = places[look] { return known }
            looks.append(look)
            places[look] = looks.count - 1
            return looks.count - 1
        }
        let pages = sheets.indices.map { index -> String in
            let sheet = sheets[index]
            var rows: [Int: [(Int, SheetCell)]] = [:]
            for (key, cell) in sheet.cells {
                guard let address = CellAddress(key) else { continue }
                rows[address.row, default: []].append((address.column, cell))
            }
            let body = rows.keys.sorted().map { row -> String in
                let cells = rows[row]!.sorted { $0.0 < $1.0 }.map { column, stored -> String in
                    let address = CellAddress(column: column, row: row)
                    var look = stored
                    look.format = calculator.format(sheet: index, address)
                    if look.format == .currency, look.currency == nil { look.currency = SheetNumber.currency(in: stored.input) }
                    let value = calculator.value(sheet: index, address)
                    // Excel can't reach the app's databases: what was read from one goes as its value.
                    let isFormula = stored.input.hasPrefix("=") && !Self.readsDatabase(stored.input)
                    let formula = isFormula ? "<f>\(Self.escaped(String(SheetFormula.standard(stored.input).dropFirst())))</f>" : ""
                    if !isFormula, case .text(let text) = value, let day = SheetDate.parse(text) {
                        look.format = .date
                        return "<c r=\"\(address)\" s=\"\(style(look))\"><v>\(day)</v></c>"
                    }
                    let start = "<c r=\"\(address)\" s=\"\(style(look))\""
                    switch value {
                    case .empty: return start + (isFormula ? ">\(formula)</c>" : "/>")
                    case .number(let number): return start + ">\(formula)<v>\(number)</v></c>"
                    case .bool(let truth): return start + " t=\"b\">\(formula)<v>\(truth ? 1 : 0)</v></c>"
                    case .error(let error): return start + " t=\"e\">\(formula)<v>\(error == .circular || error == .syntax ? "#VALUE!" : error.rawValue)</v></c>"
                    case .text(let text):
                        return isFormula ? start + " t=\"str\">\(formula)<v>\(Self.escaped(text))</v></c>"
                            : start + " t=\"inlineStr\"><is><t xml:space=\"preserve\">\(Self.escaped(text))</t></is></c>"
                    }
                }
                return "<row r=\"\(row + 1)\">\(cells.joined())</row>"
            }
            let widths = sheet.widths.compactMap { key, width in CellAddress.columnIndex(key).map { ($0 + 1, width / 7) } }.sorted { $0.0 < $1.0 }
            let columns = widths.isEmpty ? "" : "<cols>" + widths.map { "<col min=\"\($0.0)\" max=\"\($0.0)\" width=\"\($0.1)\" customWidth=\"1\"/>" }.joined() + "</cols>"
            var pane = ""
            if sheet.frozenRows > 0 || sheet.frozenColumns > 0 {
                let corner = CellAddress(column: sheet.frozenColumns, row: sheet.frozenRows)
                let part = sheet.frozenRows > 0 ? (sheet.frozenColumns > 0 ? "bottomRight" : "bottomLeft") : "topRight"
                pane = "<pane" + (sheet.frozenColumns > 0 ? " xSplit=\"\(sheet.frozenColumns)\"" : "") + (sheet.frozenRows > 0 ? " ySplit=\"\(sheet.frozenRows)\"" : "")
                    + " topLeftCell=\"\(corner)\" activePane=\"\(part)\" state=\"frozen\"/>"
            }
            return Self.head + "<worksheet xmlns=\"\(Self.main)\"><sheetViews><sheetView workbookViewId=\"0\">\(pane)</sheetView></sheetViews>\(columns)<sheetData>\(body.joined())</sheetData></worksheet>"
        }

        let office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        let package = "http://schemas.openxmlformats.org/package/2006"
        let kind = "application/vnd.openxmlformats-officedocument.spreadsheetml"
        var zip = ZipWriter(listsFolders: false)
        zip.add("[Content_Types].xml", text: Self.head + "<Types xmlns=\"\(package)/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/xl/workbook.xml\" ContentType=\"\(kind).sheet.main+xml\"/><Override PartName=\"/xl/styles.xml\" ContentType=\"\(kind).styles+xml\"/>"
            + sheets.indices.map { "<Override PartName=\"/xl/worksheets/sheet\($0 + 1).xml\" ContentType=\"\(kind).worksheet+xml\"/>" }.joined() + "</Types>")
        zip.add("_rels/.rels", text: Self.head + "<Relationships xmlns=\"\(package)/relationships\"><Relationship Id=\"rId1\" Type=\"\(office)/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>")
        zip.add("xl/workbook.xml", text: Self.head + "<workbook xmlns=\"\(Self.main)\" xmlns:r=\"\(office)\"><sheets>"
            + excelNames.enumerated().map { "<sheet name=\"\(Self.escaped($1))\" sheetId=\"\($0 + 1)\" r:id=\"rId\($0 + 1)\"/>" }.joined() + "</sheets></workbook>")
        zip.add("xl/_rels/workbook.xml.rels", text: Self.head + "<Relationships xmlns=\"\(package)/relationships\">"
            + sheets.indices.map { "<Relationship Id=\"rId\($0 + 1)\" Type=\"\(office)/worksheet\" Target=\"worksheets/sheet\($0 + 1).xml\"/>" }.joined()
            + "<Relationship Id=\"rId\(sheets.count + 1)\" Type=\"\(office)/styles\" Target=\"styles.xml\"/></Relationships>")
        zip.add("xl/styles.xml", text: Self.styles(looks))
        for (index, page) in pages.enumerated() { zip.add("xl/worksheets/sheet\(index + 1).xml", text: page) }
        return zip.archive()
    }

    private static func readsDatabase(_ input: String) -> Bool {
        let tokens = (try? SheetFormula.tokens(String(input.dropFirst()))) ?? []
        return tokens.contains { if case .name(let name) = $0.token { SheetFunctions.known(name) == "DATABASE" } else { false } }
    }

    /// Names Excel takes: 31 letters, none of []:*?/\.
    private var excelNames: [String] {
        var used: Set<String> = []
        return sheets.map { sheet in
            let clean = String(sheet.name.map { "[]:*?/\\".contains($0) ? "-" : $0 }.prefix(28))
            var name = clean, number = 2
            while !used.insert(name.lowercased()).inserted { name = "\(clean) \(number)"; number += 1 }
            return name
        }
    }

    private static let head = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
    private static let main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"

    private static func escaped(_ text: String) -> String {
        // XML has no place for control characters.
        String(String.UnicodeScalarView(text.unicodeScalars.filter { $0.value >= 32 || $0 == "\n" || $0 == "\t" }))
            .replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// Each look as a font, a fill, a number format and an alignment of its own.
    private static func styles(_ looks: [SheetCell]) -> String {
        func pattern(_ look: SheetCell) -> String {
            let places = look.decimals.map { $0 == 0 ? "" : "." + String(repeating: "0", count: $0) }
            switch look.format {
            case .automatic: return places.map { "0" + $0 } ?? "General"
            case .number: return "#,##0" + (places ?? ".##")
            case .percent: return "0" + (places ?? ".##") + "%"
            case .date: return "yyyy\\-mm\\-dd"
            case .currency:
                let sign = ["EUR": "€", "GBP": "£", "USD": "$"][look.currency ?? ""] ?? Locale.current.currencySymbol ?? "$"
                return "#,##0" + (places ?? ".00") + "\\ \"\(sign)\""
            }
        }
        let fonts = looks.map { look in
            "<font>" + (look.bold ? "<b/>" : "") + (look.italic ? "<i/>" : "") + (look.strike ? "<strike/>" : "") + "<sz val=\"11\"/>"
                + (look.ink.map { "<color rgb=\"FF\(tones[$0]!.ink)\"/>" } ?? "") + "<name val=\"Calibri\"/></font>"
        }
        let fills = ["<fill><patternFill patternType=\"none\"/></fill>", "<fill><patternFill patternType=\"gray125\"/></fill>"] + looks.map { look in
            look.fill.map { "<fill><patternFill patternType=\"solid\"><fgColor rgb=\"FF\(tones[$0]!.fill)\"/></patternFill></fill>" } ?? "<fill><patternFill patternType=\"none\"/></fill>"
        }
        let formats = looks.enumerated().map { "<numFmt numFmtId=\"\(200 + $0)\" formatCode=\"\(escaped(pattern($1)))\"/>" }
        let marks = looks.enumerated().map { index, look in
            "<xf numFmtId=\"\(200 + index)\" fontId=\"\(index)\" fillId=\"\(index + 2)\" borderId=\"0\" xfId=\"0\" applyNumberFormat=\"1\" applyFont=\"1\" applyFill=\"1\""
                + (look.align.map { " applyAlignment=\"1\"><alignment horizontal=\"\($0.rawValue)\"/></xf>" } ?? "/>")
        }
        return head + "<styleSheet xmlns=\"\(main)\"><numFmts count=\"\(formats.count)\">\(formats.joined())</numFmts><fonts count=\"\(fonts.count)\">\(fonts.joined())</fonts><fills count=\"\(fills.count)\">\(fills.joined())</fills><borders count=\"1\"><border/></borders><cellStyleXfs count=\"1\"><xf/></cellStyleXfs><cellXfs count=\"\(marks.count)\">\(marks.joined())</cellXfs></styleSheet>"
    }

    private static let tones: [OptionColor: (fill: String, ink: String)] = [
        .gray: ("ECEAE6", "7A766E"), .brown: ("F0E4D8", "8A5A32"), .orange: ("FBE3CF", "B85C14"), .yellow: ("FBF0C4", "9A7A0C"), .green: ("DCEFDD", "2F7D48"),
        .blue: ("DCE8FB", "2962CD"), .purple: ("E9DFF8", "7446B5"), .pink: ("F9DDEB", "B83A79"), .red: ("FADDDA", "B93A2F"),
    ]

    // MARK: Excel, reading

    public enum FileProblem: Error, Equatable { case notASpreadsheet }

    /// Reads an Excel file: its sheets, values, formulas, widths, and bold, italics and number
    /// formats. Past the most rows and columns a sheet holds, the rest is left out.
    public init(xlsx data: Data, inflate: ZipReader.Inflate) throws {
        guard let zip = try? ZipReader(data: data) else { throw FileProblem.notASpreadsheet }
        func part(_ path: String) -> XMLNodes? {
            guard let entry = zip.files.first(where: { $0.path.lowercased() == path.lowercased() }),
                  let data = try? zip.contents(of: entry, inflate: inflate) else { return nil }
            return XMLNodes(data)
        }
        guard let book = part("xl/workbook.xml") else { throw FileProblem.notASpreadsheet }
        let targets = Dictionary((part("xl/_rels/workbook.xml.rels")?.root.all("Relationship") ?? []).compactMap { node in
            node["Id"].flatMap { id in node["Target"].map { (id, $0) } }
        }, uniquingKeysWith: { first, _ in first })
        let words = (part("xl/sharedStrings.xml")?.root.children ?? []).filter { $0.name == "si" }.map(\.spoken)
        let looks = Self.looks(part("xl/styles.xml")?.root)

        var out: [Sheet] = []
        for (index, node) in book.root.all("sheet").enumerated() {
            let target = node["r:id"].flatMap { targets[$0] } ?? "worksheets/sheet\(index + 1).xml"
            guard let page = part(target.hasPrefix("/") ? String(target.dropFirst()) : "xl/" + target) else { continue }
            var sheet = Sheet(name: node["name"] ?? "\(index + 1)")
            var shared: [String: (CellAddress, String)] = [:]
            for cell in page.root.all("c") {
                guard let address = cell["r"].flatMap({ CellAddress($0) }), address.row < Sheet.maxRows, address.column < Sheet.maxColumns else { continue }
                var made = cell["s"].flatMap { Int($0) }.flatMap { looks.indices.contains($0) ? looks[$0] : nil } ?? SheetCell()
                let raw = cell.child("v")?.text ?? ""
                if let formula = cell.child("f"), !formula.text.isEmpty || formula["t"] == "shared" {
                    var written = formula.text
                    if formula["t"] == "shared", let id = formula["si"] {
                        if written.isEmpty, let (from, text) = shared[id] {
                            written = String(SheetFormula.translated("=" + text, columns: address.column - from.column, rows: address.row - from.row).dropFirst())
                        } else {
                            shared[id] = (address, written)
                        }
                    }
                    made.input = "=" + written.replacingOccurrences(of: "_xlfn.", with: "")
                } else {
                    switch cell["t"] {
                    case "s": made.input = Int(raw).flatMap { words.indices.contains($0) ? words[$0] : nil } ?? ""
                    case "inlineStr": made.input = cell.child("is")?.spoken ?? ""
                    case "b": made.input = raw == "1" ? "TRUE" : "FALSE"
                    case "str", "e": made.input = raw
                    default:
                        if made.format == .date, let day = Double(raw), abs(day) < 3_000_000 { made.input = SheetDate.iso(Int(day)) }
                        else { made.input = Double(raw).map(SheetNumber.plain) ?? raw }
                    }
                }
                if !made.isBlank { sheet[address] = made }
            }
            for column in page.root.all("col") {
                guard let low = column["min"].flatMap({ Int($0) }), let high = column["max"].flatMap({ Int($0) }), let width = column["width"].flatMap({ Double($0) }), low >= 1, low <= high else { continue }
                for index in low...min(high, max(low, 60)) { sheet.widths[CellAddress.columnName(index - 1)] = min(max(width * 7, 40), 400) }
            }
            if let pane = page.root.all("pane").first, pane["state"] == "frozen" {
                sheet.frozenRows = min(pane["ySplit"].flatMap { Double($0) }.map { Int($0) } ?? 0, 5)
                sheet.frozenColumns = min(pane["xSplit"].flatMap { Double($0) }.map { Int($0) } ?? 0, 3)
            }
            out.append(sheet)
        }
        guard !out.isEmpty else { throw FileProblem.notASpreadsheet }
        self.init(sheets: out)
    }

    private static func looks(_ root: XMLNodes.Node?) -> [SheetCell] {
        guard let root else { return [] }
        let fonts = root.child("fonts")?.children ?? []
        let codes = Dictionary((root.child("numFmts")?.children ?? []).compactMap { node in
            node["numFmtId"].flatMap { Int($0) }.map { ($0, node["formatCode"] ?? "") }
        }, uniquingKeysWith: { first, _ in first })
        return (root.child("cellXfs")?.children ?? []).map { mark in
            var look = SheetCell()
            if let font = mark["fontId"].flatMap({ Int($0) }), fonts.indices.contains(font) {
                look.bold = fonts[font].child("b") != nil
                look.italic = fonts[font].child("i") != nil
                look.strike = fonts[font].child("strike") != nil
            }
            look.align = mark.child("alignment")?["horizontal"].flatMap(SheetCell.Align.init)
            let id = mark["numFmtId"].flatMap { Int($0) } ?? 0
            // What's in quotes or brackets are words and colours, not the pattern itself.
            let code = codes[id] ?? ""
            let bare = code.replacingOccurrences(of: "\"[^\"]*\"|\\[[^\\]]*\\]", with: "", options: .regularExpression).lowercased()
            if (14...17).contains(id) || id == 22 || bare.contains("yy") || (bare.contains("d") && bare.contains("m")) {
                look.format = .date
            } else if id == 9 || id == 10 || bare.contains("%") {
                look.format = .percent
            } else if (5...8).contains(id) || id == 44 || id == 42 || code.contains("€") || code.contains("$") || code.contains("£") {
                look.format = .currency
                look.currency = code.contains("€") ? "EUR" : code.contains("£") ? "GBP" : code.contains("$") ? SheetNumber.currency(in: "$") : nil
            } else if (3...4).contains(id) || bare.contains("#,##") {
                look.format = .number
            }
            return look
        }
    }
}

/// An XML file as a small tree.
private final class XMLNodes: NSObject, XMLParserDelegate {
    final class Node {
        let name: String
        let attributes: [String: String]
        var children: [Node] = []
        var text = ""

        init(_ name: String, _ attributes: [String: String]) {
            self.name = name
            self.attributes = attributes
        }

        subscript(key: String) -> String? { attributes[key] }
        func child(_ name: String) -> Node? { children.first { $0.name == name } }

        func all(_ name: String) -> [Node] {
            children.flatMap { ($0.name == name ? [$0] : []) + $0.all(name) }
        }

        /// The words of a string, its runs joined, without the readings over them.
        var spoken: String {
            children.map { $0.name == "t" ? $0.text : $0.name == "r" ? $0.spoken : "" }.joined()
        }
    }

    let root = Node("", [:])
    private var open: [Node] = []

    init?(_ data: Data) {
        super.init()
        open = [root]
        let parser = XMLParser(data: data)
        parser.delegate = self
        guard parser.parse(), let top = root.children.first else { return nil }
        root.children = top.children
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        let node = Node(name.split(separator: ":").last.map(String.init) ?? name, attributes)
        open.last?.children.append(node)
        open.append(node)
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { open.last?.text += string }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) { open.removeLast() }
}
