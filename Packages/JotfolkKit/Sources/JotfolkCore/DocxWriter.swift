import Foundation

/// Writes a document as Word's file. Word reads its own format to the letter: the children of
/// every element go in the order of its schema, and every part and every link has to be declared.
struct DocxWriter {
    private let document: PaperDocument
    private let setup: PaperSetup
    private let room: (width: Double, height: Double)
    /// The list each numbered paragraph is in, by its place among the parts.
    private let lists: [Int: Int]
    private let listLevels: [Int]
    private let hasContents: Bool

    private var relations: [String] = []
    private var links: [String: String] = [:]
    private var pictures: [Data: (id: String, name: String)] = [:]
    private var media: [(path: String, data: Data)] = []
    private var kinds: Set<String> = []
    private var faces: Set<PaperFace> = []
    /// The last number given to a drawing, a checkbox or a bookmark: none may be repeated.
    private var count = 0
    private var headings: [(level: Int, text: String, bookmark: String)] = []

    init(_ document: PaperDocument) {
        self.document = document
        setup = document.setup
        room = document.setup.room
        (lists, listLevels) = Self.lists(document.parts)
        hasContents = document.parts.contains(.contents)
    }

    // MARK: - The parts

    mutating func file() -> Data {
        // The contents are written with their headings already in, so these are found first.
        if hasContents {
            for case .paragraph(let paragraph) in document.parts {
                guard let level = Self.headingLevel(paragraph) else { continue }
                let text = paragraph.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                if !text.isEmpty { headings.append((level, text, "_Toc\(100_000_000 + headings.count)")) }
            }
        }
        _ = relation("styles", "styles.xml")
        _ = relation("settings", "settings.xml")
        _ = relation("fontTable", "fontTable.xml")
        let hasLists = document.parts.contains(where: Self.isListed)
        if hasLists { _ = relation("numbering", "numbering.xml") }
        let body = self.body()
        let (section, edges) = self.section()
        let styles = Self.styles(setup, room: room, faces: &faces)

        var parts: [(path: String, kind: String, text: String)] = [
            ("word/document.xml", "document.main", Self.open("document") + "<w:body>" + body + section + "</w:body></w:document>"),
            ("word/styles.xml", "styles", styles),
            ("word/settings.xml", "settings", Self.settings),
            ("word/fontTable.xml", "fontTable", Self.fonts(faces)),
        ]
        if hasLists { parts.append(("word/numbering.xml", "numbering", Self.numbering(levels: listLevels))) }
        parts += edges.map { ("word/" + $0.name, $0.isHeader ? "header" : "footer", $0.text) }

        let word = "application/vnd.openxmlformats-officedocument.wordprocessingml.", package = OfficeXML.package, office = OfficeXML.office
        var types = OfficeXML.head + "<Types xmlns=\"\(package)/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/>"
        for kind in kinds.sorted() { types += "<Default Extension=\"\(kind)\" ContentType=\"\(OfficeXML.mime(extension: kind) ?? "application/octet-stream")\"/>" }
        for part in parts { types += "<Override PartName=\"/\(part.path)\" ContentType=\"\(word)\(part.kind)+xml\"/>" }
        types += "<Override PartName=\"/docProps/core.xml\" ContentType=\"application/vnd.openxmlformats-package.core-properties+xml\"/><Override PartName=\"/docProps/app.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.extended-properties+xml\"/></Types>"

        var zip = ZipWriter(listsFolders: false)
        zip.add("[Content_Types].xml", text: types)
        zip.add("_rels/.rels", text: OfficeXML.head + "<Relationships xmlns=\"\(package)/relationships\"><Relationship Id=\"rId1\" Type=\"\(office)/officeDocument\" Target=\"word/document.xml\"/><Relationship Id=\"rId2\" Type=\"\(package)/relationships/metadata/core-properties\" Target=\"docProps/core.xml\"/><Relationship Id=\"rId3\" Type=\"\(office)/extended-properties\" Target=\"docProps/app.xml\"/></Relationships>")
        for part in parts { zip.add(part.path, text: part.text) }
        zip.add("word/_rels/document.xml.rels", text: OfficeXML.head + "<Relationships xmlns=\"\(package)/relationships\">" + relations.joined() + "</Relationships>")
        for picture in media { zip.add(picture.path, picture.data) }
        let now = Date.now.formatted(.iso8601)
        zip.add("docProps/core.xml", text: OfficeXML.head + "<cp:coreProperties xmlns:cp=\"\(package)/metadata/core-properties\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns:dcterms=\"http://purl.org/dc/terms/\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\"><dc:title>\(OfficeXML.escaped(document.title))</dc:title><dcterms:created xsi:type=\"dcterms:W3CDTF\">\(now)</dcterms:created><dcterms:modified xsi:type=\"dcterms:W3CDTF\">\(now)</dcterms:modified></cp:coreProperties>")
        zip.add("docProps/app.xml", text: OfficeXML.head + "<Properties xmlns=\"http://schemas.openxmlformats.org/officeDocument/2006/extended-properties\"><Application>\(Docx.maker)</Application></Properties>")
        return zip.archive()
    }

    private static let mainSpace = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"

    /// A part's outermost element. What's of Word 2010 (checkboxes) is marked as something older
    /// readers may skip.
    private static func open(_ name: String) -> String {
        OfficeXML.head + "<w:\(name) xmlns:w=\"\(mainSpace)\" xmlns:r=\"\(OfficeXML.office)\" xmlns:wp=\"http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing\" xmlns:mc=\"http://schemas.openxmlformats.org/markup-compatibility/2006\" xmlns:w14=\"http://schemas.microsoft.com/office/word/2010/wordml\" mc:Ignorable=\"w14\">"
    }

    private mutating func relation(_ type: String, _ target: String, isExternal: Bool = false) -> String {
        let id = "rId\(relations.count + 1)"
        relations.append("<Relationship Id=\"\(id)\" Type=\"\(OfficeXML.office)/\(type)\" Target=\"\(Self.attribute(target))\"\(isExternal ? " TargetMode=\"External\"" : "")/>")
        return id
    }

    private mutating func next() -> Int {
        count += 1
        return count
    }

    /// An attribute loses its line breaks unless they're written as numbers.
    private static func attribute(_ text: String) -> String {
        let text = OfficeXML.escaped(text)
        return text.contains(where: { $0.isNewline || $0 == "\t" }) ? text.replacingOccurrences(of: "\n", with: "&#10;").replacingOccurrences(of: "\t", with: "&#9;") : text
    }

    private static func twips(_ points: Double) -> Int { points.isFinite ? Int((min(max(points, -1500), 1500) * 20).rounded()) : 0 }
    /// Lines are measured in 240ths of the face's own.
    private static func lines(_ times: Double) -> Int { times.isFinite ? Int((min(max(times, 0.5), 10) * 240).rounded()) : 240 }

    private static func headingLevel(_ paragraph: PaperParagraph) -> Int? {
        switch paragraph.role {
        case .heading1: 1
        case .heading2: 2
        case .heading3: 3
        default: nil
        }
    }

    private static func isListed(_ part: PaperPart) -> Bool {
        if case .paragraph(let paragraph) = part { [.bulleted, .numbered, .toggle].contains(paragraph.type) } else { false }
    }

    // MARK: - The body

    private mutating func body() -> String {
        var out = "", heading = 0
        let parts = document.parts
        out.reserveCapacity(parts.count * 300)
        for (index, part) in parts.enumerated() {
            let following = index + 1 < parts.count ? parts[index + 1] : nil
            switch part {
            case .paragraph(let paragraph):
                var bookmark: String?
                if hasContents, Self.headingLevel(paragraph) != nil, paragraph.text.contains(where: { !$0.isWhitespace }) {
                    bookmark = headings[heading].bookmark
                    heading += 1
                }
                out += self.paragraph(paragraph, list: lists[index], bookmark: bookmark)
                // Two boxes in a row would be drawn as one.
                if case .paragraph(let next)? = following, next.role == paragraph.role, [.callout, .code].contains(paragraph.role) { out += Self.gap }
            case .table(let table):
                out += self.table(table)
                // Word joins a table with the one after it, and can't end with one. What brings
                // its own space above needs none.
                if case .paragraph(let next)? = following, next.look.before ?? setup.style(next.role).before >= 4 { continue }
                out += Self.gap
            case .picture(let picture):
                var isCaptioned = false
                if case .paragraph(let next)? = following { isCaptioned = next.role == .caption }
                out += figure(picture, descr: picture.words, title: "", keepsNext: isCaptioned)
            case .rule:
                out += "<w:p><w:pPr><w:pStyle w:val=\"\(Docx.rule)\"/>\(Self.ruleBorder)</w:pPr></w:p>"
            case .contents:
                out += contents()
            case .equation(let formula, let picture):
                if let picture, Self.isShown(picture) {
                    out += figure(picture, descr: Docx.formula + formula, title: picture.words, keepsNext: false)
                } else {
                    out += "<w:p><w:pPr><w:pStyle w:val=\"\(Docx.equation)\"/></w:pPr>" + words(formula, .empty) + "</w:p>"
                }
            }
        }
        return out.isEmpty ? "<w:p/>" : out
    }

    private static let gap = "<w:p><w:pPr><w:pStyle w:val=\"\(Docx.gap)\"/></w:pPr></w:p>"
    private static let ruleBorder = "<w:pBdr><w:bottom w:val=\"single\" w:sz=\"6\" w:space=\"1\" w:color=\"\(OfficeXML.hex(Docx.line))\"/></w:pBdr>"

    private mutating func paragraph(_ paragraph: PaperParagraph, list: Int?, bookmark: String?) -> String {
        let role = paragraph.role, look = paragraph.look, style = setup.style(role)
        let isItem = [.bulleted, .numbered, .todo, .toggle].contains(paragraph.type)
        let level = min(max(paragraph.indent, 0), BlockEditing.maxIndent)
        let name = isItem && role == .body ? Docx.list : Docx.style(role)

        var facts = ""
        if name != "Normal" { facts += "<w:pStyle w:val=\"\(name)\"/>" }
        if let breaks = look.breaksPage { facts += breaks ? "<w:pageBreakBefore/>" : "<w:pageBreakBefore w:val=\"0\"/>" }
        switch paragraph.type {
        case .bulleted: facts += "<w:numPr><w:ilvl w:val=\"\(level)\"/><w:numId w:val=\"1\"/></w:numPr>"
        case .toggle: facts += "<w:numPr><w:ilvl w:val=\"\(level)\"/><w:numId w:val=\"2\"/></w:numPr>"
        case .numbered: facts += "<w:numPr><w:ilvl w:val=\"\(level)\"/><w:numId w:val=\"\(list ?? 3)\"/></w:numPr>"
        default: break
        }
        // The style already has it, but not every reader draws the shade of a style.
        if role == .callout || role == .code { facts += Self.shade(Docx.boxFill) }
        if paragraph.type == .todo { facts += "<w:tabs><w:tab w:val=\"left\" w:pos=\"\(Self.twips(style.inset) + (level + 1) * Docx.step)\"/></w:tabs>" }
        if look.before != nil || look.after != nil || look.line != nil {
            facts += "<w:spacing" + (look.before.map { " w:before=\"\(max(0, Self.twips($0)))\"" } ?? "") + (look.after.map { " w:after=\"\(max(0, Self.twips($0)))\"" } ?? "")
                + (look.line.map { " w:line=\"\(Self.lines($0))\" w:lineRule=\"auto\"" } ?? "") + "/>"
        }
        // An item's first line starts at its mark; the rest, a step further in.
        let first = Self.twips(look.firstLine ?? 0)
        if isItem, paragraph.type == .todo || first != 0 || role != .body {
            facts += "<w:ind w:left=\"\(Self.twips(style.inset) + (level + 1) * Docx.step)\" " + (first > Docx.step ? "w:firstLine=\"\(first - Docx.step)\"/>" : "w:hanging=\"\(Docx.step - first)\"/>")
        } else if !isItem, level > 0 || look.firstLine != nil {
            facts += "<w:ind" + (level > 0 ? " w:left=\"\(Self.twips(style.inset) + level * Docx.step)\"" : "")
                + (look.firstLine == nil ? "" : first < 0 ? " w:hanging=\"\(-first)\"" : " w:firstLine=\"\(first)\"") + "/>"
        }
        if let align = look.align { facts += Self.align(align) }

        var out = facts.isEmpty ? "<w:p>" : "<w:p><w:pPr>\(facts)</w:pPr>"
        let mark = bookmark.map { ($0, next()) }
        if let mark { out += "<w:bookmarkStart w:id=\"\(mark.1)\" w:name=\"\(mark.0)\"/>" }
        if paragraph.type == .todo { out += checkbox(paragraph.isChecked) }
        out += words(paragraph.text, paragraph.rich)
        if let mark { out += "<w:bookmarkEnd w:id=\"\(mark.1)\"/>" }
        return out + "</w:p>"
    }

    private static func align(_ align: PaperAlign) -> String {
        switch align {
        case .left: "<w:jc w:val=\"left\"/>"
        case .center: "<w:jc w:val=\"center\"/>"
        case .right: "<w:jc w:val=\"right\"/>"
        case .justify: "<w:jc w:val=\"both\"/>"
        }
    }

    /// A box to tick in Word itself, and a tab to where the text starts.
    private mutating func checkbox(_ isOn: Bool) -> String {
        let face = "Segoe UI Symbol"
        return "<w:sdt><w:sdtPr><w:id w:val=\"\(next())\"/><w14:checkbox><w14:checked w14:val=\"\(isOn ? 1 : 0)\"/><w14:checkedState w14:val=\"2611\" w14:font=\"\(face)\"/><w14:uncheckedState w14:val=\"2610\" w14:font=\"\(face)\"/></w14:checkbox></w:sdtPr><w:sdtContent><w:r><w:rPr><w:rFonts w:ascii=\"\(face)\" w:hAnsi=\"\(face)\" w:eastAsia=\"\(face)\" w:cs=\"\(face)\"/></w:rPr><w:t>\(isOn ? "☑" : "☐")</w:t></w:r></w:sdtContent></w:sdt><w:r><w:tab/></w:r>"
    }

    // MARK: - Words

    /// Text with its marks, a run for each stretch that looks the same, and its addresses as links.
    private mutating func words(_ text: String, _ rich: RichText) -> String {
        guard !text.isEmpty else { return "" }
        let addresses = Docx.addresses(in: text)
        if rich.isEmpty, addresses.isEmpty { return Self.run(text, "") }
        let units = Array(text.utf16)
        var marks = rich.expanded(textLength: units.count)
        // An emoji is two units: what its second half says goes with the first.
        for index in units.indices.dropFirst() where UTF16.isTrailSurrogate(units[index]) { marks[index] = marks[index - 1] }

        func runs(_ range: Range<Int>, style: String = "") -> String {
            var out = "", start = range.lowerBound
            while start < range.upperBound {
                var end = start + 1
                while end < range.upperBound, marks[end] == marks[start] { end += 1 }
                if let face = marks[start].face { faces.insert(face) }
                out += Self.run(String(decoding: units[start..<end], as: UTF16.self), style + Self.facts(marks[start]))
                start = end
            }
            return out
        }
        var out = "", place = 0
        for address in addresses {
            out += runs(place..<address.range.lowerBound)
            let id = links[address.target] ?? relation("hyperlink", address.target, isExternal: true)
            links[address.target] = id
            out += "<w:hyperlink r:id=\"\(id)\" w:history=\"1\">" + runs(address.range, style: "<w:rStyle w:val=\"Hyperlink\"/>") + "</w:hyperlink>"
            place = address.range.upperBound
        }
        return out + runs(place..<units.count)
    }

    /// What a run has over its paragraph's style.
    private static func facts(_ marks: TextMarks) -> String {
        guard !marks.isEmpty else { return "" }
        var out = ""
        if let face = marks.face { out += fonts(face) }
        if marks.contains(.bold) { out += "<w:b/><w:bCs/>" }
        if marks.contains(.italic) { out += "<w:i/><w:iCs/>" }
        if marks.contains(.strikethrough) { out += "<w:strike/>" }
        if let color = marks.color { out += "<w:color w:val=\"\(OfficeXML.hex(Docx.inks[color] ?? 0))\"/>" }
        if let size = marks.size { out += Self.size(size) }
        // Word's own yellow is a shout: the marker goes as a shade like the app's. Over another
        // background there's only place for one shade, and then the yellow has to do.
        if marks.contains(.highlight), marks.background != nil { out += "<w:highlight w:val=\"yellow\"/>" }
        if marks.contains(.underline) { out += "<w:u w:val=\"single\"/>" }
        if let fill = marks.background.flatMap({ Docx.fills[$0] }) ?? (marks.contains(.highlight) ? Docx.markerFill : nil) { out += shade(fill) }
        if marks.contains(.superscript) { out += "<w:vertAlign w:val=\"superscript\"/>" } else if marks.contains(.subscript) { out += "<w:vertAlign w:val=\"subscript\"/>" }
        return out
    }

    private static func fonts(_ face: PaperFace) -> String { "<w:rFonts w:ascii=\"\(face.name)\" w:hAnsi=\"\(face.name)\" w:cs=\"\(face.name)\"/>" }
    private static func size(_ points: Double) -> String { "<w:sz w:val=\"\(Int((points * 2).rounded()))\"/><w:szCs w:val=\"\(Int((points * 2).rounded()))\"/>" }
    private static func shade(_ fill: UInt32) -> String { "<w:shd w:val=\"clear\" w:color=\"auto\" w:fill=\"\(OfficeXML.hex(fill))\"/>" }

    private static func run(_ text: String, _ facts: String) -> String {
        var out = facts.isEmpty ? "<w:r>" : "<w:r><w:rPr>\(facts)</w:rPr>"
        var piece = String.UnicodeScalarView()
        func say(_ piece: inout String.UnicodeScalarView, _ out: inout String) {
            if !piece.isEmpty { out += "<w:t xml:space=\"preserve\">\(OfficeXML.escaped(String(piece)))</w:t>" }
            piece = String.UnicodeScalarView()
        }
        for scalar in text.unicodeScalars {
            if scalar == "\n" { say(&piece, &out); out += "<w:br/>" } else if scalar == "\t" { say(&piece, &out); out += "<w:tab/>" } else { piece.append(scalar) }
        }
        say(&piece, &out)
        return out + "</w:r>"
    }

    private static func field(_ code: String, _ result: String) -> String {
        "<w:r><w:fldChar w:fldCharType=\"begin\"/></w:r><w:r><w:instrText xml:space=\"preserve\"> \(code) </w:instrText></w:r><w:r><w:fldChar w:fldCharType=\"separate\"/></w:r><w:r><w:t>\(result)</w:t></w:r><w:r><w:fldChar w:fldCharType=\"end\"/></w:r>"
    }

    // MARK: - Contents

    /// A table of contents of Word's, with its entries already in for whoever opens the file
    /// without working it out (Google Docs, Quick Look, Pages). They have no page numbers: only
    /// Word knows where its sheets end. For it to put them, the field is marked as out of date
    /// (`w:dirty`) and not the whole file (`w:updateFields` in the settings), which makes Word ask
    /// about every field there is each time the file is opened, until somebody saves it.
    private mutating func contents() -> String {
        let opening = "<w:r><w:fldChar w:fldCharType=\"begin\" w:dirty=\"true\"/></w:r><w:r><w:instrText xml:space=\"preserve\"> TOC \\o \"1-3\" \\h \\z \\u </w:instrText></w:r><w:r><w:fldChar w:fldCharType=\"separate\"/></w:r>"
        let entries = headings.enumerated().map { index, heading in
            "<w:p><w:pPr><w:pStyle w:val=\"TOC\(heading.level)\"/></w:pPr>" + (index == 0 ? opening : "") + "<w:hyperlink w:anchor=\"\(heading.bookmark)\" w:history=\"1\">" + Self.run(heading.text, "") + "</w:hyperlink></w:p>"
        }
        return "<w:sdt><w:sdtPr><w:id w:val=\"\(next())\"/><w:docPartObj><w:docPartGallery w:val=\"Table of Contents\"/><w:docPartUnique/></w:docPartObj></w:sdtPr><w:sdtContent>"
            + entries.joined() + "<w:p>" + (entries.isEmpty ? opening : "") + "<w:r><w:fldChar w:fldCharType=\"end\"/></w:r></w:p></w:sdtContent></w:sdt>"
    }

    // MARK: - Tables

    private mutating func table(_ table: TableContent) -> String {
        let width = Self.twips(room.width), columns = max(table.columnCount, 1)
        // A column of numbers doesn't need as much as one of sentences.
        let needs = (0..<columns).map { column in
            Double(min(max(table.rows.lazy.map { row in row[column].split(separator: "\n").lazy.map(\.utf16.count).max() ?? 0 }.max() ?? 0, 8), 40))
        }
        let whole = needs.reduce(0, +)
        let widths = needs.map { Int(Double(width) * $0 / whole) }
        let border = "w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"\(OfficeXML.hex(Docx.line))\"/>"
        let look = 0x0600 | (table.hasHeaderRow ? 0x20 : 0) | (table.hasHeaderColumn ? 0x80 : 0)
        var out = "<w:tbl><w:tblPr><w:tblStyle w:val=\"TableGrid\"/><w:tblW w:w=\"\(width)\" w:type=\"dxa\"/><w:tblBorders>"
            + ["top", "left", "bottom", "right", "insideH", "insideV"].map { "<w:\($0) \(border)" }.joined()
            + "</w:tblBorders><w:tblCellMar><w:top w:w=\"80\" w:type=\"dxa\"/><w:left w:w=\"120\" w:type=\"dxa\"/><w:bottom w:w=\"80\" w:type=\"dxa\"/><w:right w:w=\"120\" w:type=\"dxa\"/></w:tblCellMar>"
            + "<w:tblLook w:val=\"\(String(format: "%04X", look))\" w:firstRow=\"\(table.hasHeaderRow ? 1 : 0)\" w:lastRow=\"0\" w:firstColumn=\"\(table.hasHeaderColumn ? 1 : 0)\" w:lastColumn=\"0\" w:noHBand=\"1\" w:noVBand=\"1\"/></w:tblPr><w:tblGrid>"
            + widths.map { "<w:gridCol w:w=\"\($0)\"/>" }.joined() + "</w:tblGrid>"
        for (index, row) in table.rows.enumerated() {
            let isHeader = table.hasHeaderRow && index == 0
            out += "<w:tr><w:trPr><w:cantSplit/>\(isHeader ? "<w:tblHeader/>" : "")</w:trPr>"
            for (column, text) in row.enumerated() {
                let isBold = isHeader || table.hasHeaderColumn && column == 0
                out += "<w:tc><w:tcPr><w:tcW w:w=\"\(widths[column])\" w:type=\"dxa\"/>\(isHeader ? Self.shade(Docx.boxFill) : "")</w:tcPr>"
                for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
                    out += "<w:p><w:pPr><w:pStyle w:val=\"\(Docx.cell)\"/>\(isHeader ? "<w:keepNext/>" : "")</w:pPr>"
                        + words(String(line), isBold ? RichText(runs: [.init(location: 0, length: line.utf16.count, marks: .bold)]) : .empty) + "</w:p>"
                }
                out += "</w:tc>"
            }
            out += "</w:tr>"
        }
        return out + "</w:tbl>"
    }

    // MARK: - Pictures

    /// The kinds every Word shows. HEIC and WebP it can't, or only the newest.
    private static let shownKinds: Set<String> = ["image/png", "image/jpeg", "image/gif", "image/bmp", "image/tiff"]
    private static func kind(_ picture: PaperPicture) -> String { Docx.mime(of: picture.data) ?? (picture.mime.lowercased() == "image/jpg" ? "image/jpeg" : picture.mime.lowercased()) }
    private static func isShown(_ picture: PaperPicture) -> Bool { !picture.data.isEmpty && shownKinds.contains(kind(picture)) }

    private mutating func figure(_ picture: PaperPicture, descr: String, title: String, keepsNext: Bool) -> String {
        let start = "<w:p><w:pPr><w:pStyle w:val=\"\(Docx.figure)\"/>\(keepsNext ? "<w:keepNext/>" : "")\(picture.align == .center ? "" : Self.align(picture.align))</w:pPr>"
        guard Self.isShown(picture) else {
            return start + words(picture.words.isEmpty ? "[" + OfficeXML.pictureExtension(Self.kind(picture)) + "]" : picture.words, .empty) + "</w:p>"
        }
        let file = pictures[picture.data] ?? {
            let kind = OfficeXML.pictureExtension(Self.kind(picture)), name = "image\(media.count + 1).\(kind)"
            media.append(("word/media/" + name, picture.data))
            kinds.insert(kind)
            return (relation("image", "media/" + name), name)
        }()
        pictures[picture.data] = file
        let size = picture.drawn(in: room), wide = max(1, Int((size.width * 12_700).rounded())), high = max(1, Int((size.height * 12_700).rounded())), id = next()
        // Its name says what its size on paper can't: how big it is, and how much of the width was asked for.
        let name = "Picture \(id), \(picture.width) × \(picture.height)" + (picture.share.map { ", \($0)" } ?? "")
        let main = OfficeXML.drawing, space = main.replacingOccurrences(of: "main", with: "picture")
        return start + "<w:r><w:drawing><wp:inline distT=\"0\" distB=\"0\" distL=\"0\" distR=\"0\"><wp:extent cx=\"\(wide)\" cy=\"\(high)\"/><wp:effectExtent l=\"0\" t=\"0\" r=\"0\" b=\"0\"/>"
            + "<wp:docPr id=\"\(id)\" name=\"\(name)\" descr=\"\(Self.attribute(descr))\"\(title.isEmpty ? "" : " title=\"\(Self.attribute(title))\"")/><wp:cNvGraphicFramePr><a:graphicFrameLocks xmlns:a=\"\(main)\" noChangeAspect=\"1\"/></wp:cNvGraphicFramePr>"
            + "<a:graphic xmlns:a=\"\(main)\"><a:graphicData uri=\"\(space)\"><pic:pic xmlns:pic=\"\(space)\"><pic:nvPicPr><pic:cNvPr id=\"\(id)\" name=\"\(file.name)\"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed=\"\(file.id)\"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>"
            + "<pic:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"\(wide)\" cy=\"\(high)\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>"
    }

    // MARK: - The sheet

    private struct Edge { var name: String; var isHeader: Bool; var text: String }

    /// The sheet's size and margins, and what goes on top and at the foot of each.
    private mutating func section() -> (xml: String, edges: [Edge]) {
        var edges: [Edge] = [], links = ""
        let across = Self.twips(room.width), page = Self.field("PAGE", "1")
        func tab(_ align: String, _ place: Int) -> String { "<w:tab w:val=\"\(align)\" w:pos=\"\(place)\"/>" }
        let hasHeader = !setup.header.isEmpty || setup.number == .headerRight
        let hasFooter = !setup.footer.isEmpty || setup.number == .footerCenter || setup.number == .footerRight
        for isHeader in [true, false] where isHeader ? hasHeader : hasFooter {
            let kind = isHeader ? "header" : "footer", text = isHeader ? setup.header : setup.footer
            let hasPage = isHeader ? setup.number == .headerRight : setup.number != .none && setup.number != .headerRight
            let isCentered = setup.number == .footerCenter
            var line = "<w:p><w:pPr><w:pStyle w:val=\"\(isHeader ? "Header" : "Footer")\"/>"
            if text.isEmpty {
                line += Self.align(isCentered ? .center : .right) + "</w:pPr>" + page
            } else {
                // The words on the left and the number at its own stop, as in Word's own.
                line += "<w:tabs>" + tab("center", across / 2) + tab("right", across) + "</w:tabs></w:pPr>" + Self.run(text, "")
                if hasPage { line += "<w:r><w:tab/>\(isCentered ? "" : "<w:tab/>")</w:r>" + page }
            }
            let element = isHeader ? "hdr" : "ftr"
            edges.append(Edge(name: kind + "1.xml", isHeader: isHeader, text: Self.open(element) + line + "</w:p></w:\(element)>"))
            links += "<w:\(kind)Reference w:type=\"default\" r:id=\"\(relation(kind, kind + "1.xml"))\"/>"
            guard setup.skipsFirst else { continue }
            edges.append(Edge(name: kind + "2.xml", isHeader: isHeader, text: Self.open(element) + "<w:p><w:pPr><w:pStyle w:val=\"\(isHeader ? "Header" : "Footer")\"/></w:pPr></w:p></w:\(element)>"))
            links += "<w:\(kind)Reference w:type=\"first\" r:id=\"\(relation(kind, kind + "2.xml"))\"/>"
        }
        let size = Self.sheet(setup.size), margins = setup.margins
        let (wide, high) = setup.isLandscape ? (size.1, size.0) : size
        func margin(_ points: Double) -> Int { max(0, Self.twips(points)) }
        /// Halfway into its margin, and never more than half an inch in.
        func edge(_ points: Double) -> Int { min(708, margin(points) / 2) }
        return ("<w:sectPr>\(links)<w:pgSz w:w=\"\(wide)\" w:h=\"\(high)\"\(setup.isLandscape ? " w:orient=\"landscape\"" : "")/>"
            + "<w:pgMar w:top=\"\(margin(margins.top))\" w:right=\"\(margin(margins.right))\" w:bottom=\"\(margin(margins.bottom))\" w:left=\"\(margin(margins.left))\" w:header=\"\(edge(margins.top))\" w:footer=\"\(edge(margins.bottom))\" w:gutter=\"0\"/>"
            + "<w:cols w:space=\"708\"/>\(setup.skipsFirst ? "<w:titlePg/>" : "")<w:docGrid w:linePitch=\"360\"/></w:sectPr>", edges)
    }

    /// Word's own measures of each sheet, which its page setup knows by name.
    private static func sheet(_ size: PaperSize) -> (Int, Int) {
        switch size {
        case .a4: (11906, 16838)
        case .letter: (12240, 15840)
        case .legal: (12240, 20160)
        case .a5: (8391, 11906)
        }
    }

    // MARK: - Styles

    private static func styles(_ setup: PaperSetup, room: (width: Double, height: Double), faces: inout Set<PaperFace>) -> String {
        let body = setup.style(.body), caption = setup.style(.caption)
        for role in PaperRole.allCases { faces.insert(setup.style(role).face) }

        func letters(_ style: PaperTextStyle) -> String {
            fonts(style.face) + (style.isBold ? "<w:b/><w:bCs/>" : "") + (style.isItalic ? "<w:i/><w:iCs/>" : "") + "<w:color w:val=\"\(OfficeXML.hex(style.color))\"/>"
                + (style.tracking == 0 ? "" : "<w:spacing w:val=\"\(twips(style.tracking))\"/>") + size(style.size)
        }
        func space(_ style: PaperTextStyle) -> String {
            "<w:spacing w:before=\"\(twips(style.before))\" w:after=\"\(twips(style.after))\" w:line=\"\(lines(style.line))\" w:lineRule=\"auto\"/>"
        }
        func paragraph(_ id: String, _ name: String, next: String? = nil, priority: Int, isInGallery: Bool = true, _ facts: String, _ letters: String) -> String {
            "<w:style w:type=\"paragraph\"\(id == "Normal" ? " w:default=\"1\"" : [Docx.gap, Docx.figure, Docx.equation, Docx.rule, Docx.cell, "Code", "Callout"].contains(id) ? " w:customStyle=\"1\"" : "") w:styleId=\"\(id)\"><w:name w:val=\"\(name)\"/>"
                + (id == "Normal" ? "" : "<w:basedOn w:val=\"Normal\"/>") + (next.map { "<w:next w:val=\"\($0)\"/>" } ?? "") + "<w:uiPriority w:val=\"\(priority)\"/>" + (isInGallery ? "<w:qFormat/>" : "")
                + (facts.isEmpty ? "" : "<w:pPr>\(facts)</w:pPr>") + (letters.isEmpty ? "" : "<w:rPr>\(letters)</w:rPr>") + "</w:style>"
        }
        func role(_ role: PaperRole, _ name: String, next: String?, priority: Int, outline: Int? = nil) -> String {
            let style = setup.style(role), inset = twips(style.inset), isBox = role == .code || role == .callout
            var facts = style.keepsNext ? "<w:keepNext/>" : ""
            if role != .body && role != .quote { facts += "<w:keepLines/>" }
            if isBox {
                // A shade ends where its letters do: borders of its same color give it some air.
                let air = "w:val=\"single\" w:sz=\"4\" w:space=\"6\" w:color=\"\(OfficeXML.hex(Docx.boxFill))\"/>"
                facts += "<w:pBdr><w:top \(air)<w:left \(air)<w:bottom \(air)<w:right \(air)</w:pBdr>" + shade(Docx.boxFill)
            }
            facts += space(style)
            facts += "<w:ind w:left=\"\(inset)\" w:right=\"\(isBox || role == .quote ? inset : 0)\" w:firstLine=\"\(twips(style.firstLine))\"/>" + align(style.align)
            if let outline { facts += "<w:outlineLvl w:val=\"\(outline)\"/>" }
            var words = letters(style)
            // Code isn't in any language to be corrected in.
            if role == .code { words = words.replacingOccurrences(of: "<w:color ", with: "<w:noProof/><w:color ") }
            return paragraph(Docx.style(role), name, next: next, priority: priority, facts, words)
        }

        // What everything starts from: the body's letters and no space of its own.
        var out = open("styles") + "<w:docDefaults><w:rPrDefault><w:rPr>\(fonts(body.face))\(size(body.size))</w:rPr></w:rPrDefault><w:pPrDefault/></w:docDefaults>"
        // Word shows the ones people use and keeps its other hundreds out of the way until they're asked for.
        out += "<w:latentStyles w:defLockedState=\"0\" w:defUIPriority=\"99\" w:defSemiHidden=\"0\" w:defUnhideWhenUsed=\"0\" w:defQFormat=\"0\" w:count=\"376\">"
        for (name, priority) in [("Normal", 0), ("heading 1", 9), ("heading 2", 9), ("heading 3", 9), ("Title", 10), ("Subtitle", 11), ("Quote", 29), ("List Paragraph", 34), ("caption", 35)] {
            out += "<w:lsdException w:name=\"\(name)\" w:uiPriority=\"\(priority)\" w:qFormat=\"1\"/>"
        }
        for level in 1...9 { out += "<w:lsdException w:name=\"toc \(level)\" w:semiHidden=\"1\" w:uiPriority=\"39\" w:unhideWhenUsed=\"1\"/>" }
        out += "</w:latentStyles>"

        out += role(.body, "Normal", next: nil, priority: 0)
        out += "<w:style w:type=\"character\" w:default=\"1\" w:styleId=\"DefaultParagraphFont\"><w:name w:val=\"Default Paragraph Font\"/><w:uiPriority w:val=\"1\"/><w:semiHidden/><w:unhideWhenUsed/></w:style>"
        out += "<w:style w:type=\"table\" w:default=\"1\" w:styleId=\"TableNormal\"><w:name w:val=\"Normal Table\"/><w:uiPriority w:val=\"99\"/><w:semiHidden/><w:unhideWhenUsed/><w:tblPr><w:tblInd w:w=\"0\" w:type=\"dxa\"/><w:tblCellMar><w:top w:w=\"0\" w:type=\"dxa\"/><w:left w:w=\"108\" w:type=\"dxa\"/><w:bottom w:w=\"0\" w:type=\"dxa\"/><w:right w:w=\"108\" w:type=\"dxa\"/></w:tblCellMar></w:tblPr></w:style>"
        out += "<w:style w:type=\"numbering\" w:default=\"1\" w:styleId=\"NoList\"><w:name w:val=\"No List\"/><w:uiPriority w:val=\"99\"/><w:semiHidden/><w:unhideWhenUsed/></w:style>"
        out += role(.title, "Title", next: "Normal", priority: 10)
        out += role(.subtitle, "Subtitle", next: "Normal", priority: 11)
        for (index, heading) in [PaperRole.heading1, .heading2, .heading3].enumerated() { out += role(heading, "heading \(index + 1)", next: "Normal", priority: 9, outline: index) }
        out += role(.quote, "Quote", next: "Normal", priority: 29)
        out += role(.caption, "caption", next: "Normal", priority: 35)
        out += role(.code, "Code", next: nil, priority: 36)
        out += role(.callout, "Callout", next: "Normal", priority: 37)

        let none = "<w:ind w:left=\"0\" w:right=\"0\" w:firstLine=\"0\"/>", tight = "<w:spacing w:before=\"0\" w:after=\"0\" w:line=\"264\" w:lineRule=\"auto\"/>"
        out += paragraph(Docx.list, "List Paragraph", priority: 34, "<w:ind w:left=\"\(Docx.step)\" w:firstLine=\"0\"/>", "")
        out += paragraph(Docx.cell, "Table Text", priority: 38, tight + none + align(.left), "")
        out += paragraph(Docx.figure, "Figure", next: "Normal", priority: 38, "<w:spacing w:before=\"80\" w:after=\"160\" w:line=\"240\" w:lineRule=\"auto\"/>" + none + align(.center), "")
        out += paragraph(Docx.equation, "Equation", next: "Normal", priority: 38, "<w:spacing w:before=\"80\" w:after=\"160\" w:line=\"240\" w:lineRule=\"auto\"/>" + none + align(.center), "")
        out += paragraph(Docx.rule, "Horizontal Line", next: "Normal", priority: 38, ruleBorder + "<w:spacing w:before=\"0\" w:after=\"240\" w:line=\"240\" w:lineRule=\"auto\"/>" + none, "")
        out += paragraph(Docx.gap, "Gap", next: "Normal", priority: 39, isInGallery: false, "<w:spacing w:before=\"0\" w:after=\"0\" w:line=\"192\" w:lineRule=\"auto\"/>" + none, "")
        for level in 1...3 {
            out += paragraph("TOC\(level)", "toc \(level)", next: "Normal", priority: 39, isInGallery: false,
                             "<w:tabs><w:tab w:val=\"right\" w:leader=\"dot\" w:pos=\"\(twips(room.width))\"/></w:tabs><w:spacing w:before=\"\(level == 1 ? 80 : 0)\" w:after=\"60\" w:line=\"264\" w:lineRule=\"auto\"/><w:ind w:left=\"\((level - 1) * 360)\" w:right=\"0\" w:firstLine=\"0\"/>" + align(.left), "")
        }
        let small = "<w:color w:val=\"\(OfficeXML.hex(caption.color))\"/>" + size(caption.size)
        for name in ["Header", "Footer"] { out += paragraph(name, name.lowercased(), priority: 99, isInGallery: false, "<w:spacing w:before=\"0\" w:after=\"0\" w:line=\"240\" w:lineRule=\"auto\"/>" + none + align(.left), small) }
        out += "<w:style w:type=\"character\" w:styleId=\"Hyperlink\"><w:name w:val=\"Hyperlink\"/><w:basedOn w:val=\"DefaultParagraphFont\"/><w:uiPriority w:val=\"99\"/><w:unhideWhenUsed/><w:rPr><w:color w:val=\"\(OfficeXML.hex(Docx.inks[.blue] ?? 0))\"/><w:u w:val=\"single\"/></w:rPr></w:style>"
        let border = "w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"\(OfficeXML.hex(Docx.line))\"/>"
        out += "<w:style w:type=\"table\" w:styleId=\"TableGrid\"><w:name w:val=\"Table Grid\"/><w:basedOn w:val=\"TableNormal\"/><w:uiPriority w:val=\"39\"/><w:tblPr><w:tblBorders>"
            + ["top", "left", "bottom", "right", "insideH", "insideV"].map { "<w:\($0) \(border)" }.joined() + "</w:tblBorders></w:tblPr></w:style>"
        return out + "</w:styles>"
    }

    /// Without the last ones, Word opens the file as one of 2007's, with its old ways of laying out.
    private static let settings = open("settings") + "<w:zoom w:percent=\"100\"/><w:defaultTabStop w:val=\"720\"/><w:characterSpacingControl w:val=\"doNotCompress\"/><w:compat>"
        + ["compatibilityMode": "15", "overrideTableStyleFontSizeAndJustification": "1", "enableOpenTypeFeatures": "1", "doNotFlipMirrorIndents": "1", "differentiateMultirowTableHeaders": "1"].sorted { $0.key < $1.key }
            .map { "<w:compatSetting w:name=\"\($0.key)\" w:uri=\"http://schemas.microsoft.com/office/word\" w:val=\"\($0.value)\"/>" }.joined()
        + "</w:compat><w:decimalSymbol w:val=\".\"/><w:listSeparator w:val=\",\"/></w:settings>"

    /// The faces used, each with what to put in its place where it isn't: Windows has no Helvetica
    /// Neue, Avenir or Baskerville, and Word would pick any other.
    private static func fonts(_ faces: Set<PaperFace>) -> String {
        open("fonts") + faces.sorted { $0.rawValue < $1.rawValue }.map { face in
            let instead: String? = switch face {
            case .helvetica: "Arial"
            case .avenir: "Segoe UI"
            case .baskerville: "Baskerville Old Face"
            case .palatino: "Book Antiqua"
            case .gillSans: "Gill Sans"
            case .aptos: "Calibri"
            default: nil
            }
            let isFixed = face == .courier
            return "<w:font w:name=\"\(face.name)\">" + (instead.map { "<w:altName w:val=\"\($0)\"/>" } ?? "")
                + "<w:charset w:val=\"00\"/><w:family w:val=\"\(isFixed ? "modern" : face.isSerif ? "roman" : "swiss")\"/><w:pitch w:val=\"\(isFixed ? "fixed" : "variable")\"/></w:font>"
        }.joined() + "</w:fonts>"
    }

    // MARK: - Lists

    /// Which of Word's lists each numbered paragraph goes in, and the level each list starts at.
    ///
    /// The app counts by what comes before; Word, by list. So a paragraph goes in the list it's in
    /// only if Word would give it there the same number, and starts one of its own if not. The
    /// first two are the bullets and the toggles.
    private static func lists(_ parts: [PaperPart]) -> (lists: [Int: Int], levels: [Int]) {
        let shapes = parts.map { part in
            if case .paragraph(let paragraph) = part { BlockEditing.Shape(paragraph.type, indent: min(max(paragraph.indent, 0), BlockEditing.maxIndent)) } else { BlockEditing.Shape(.divider, indent: 0) }
        }
        var lists: [Int: Int] = [:], levels: [Int] = [], open: [Int: Int] = [:], counts: [Int: [Int: Int]] = [:]
        for (index, number) in BlockEditing.listNumbers(shapes).enumerated() {
            let level = shapes[index].indent
            open = open.filter { $0.key <= level }
            guard let number else { open[level] = nil; continue }
            var list = number > 1 ? open[level] : open.filter { $0.key < level }.max { $0.key < $1.key }?.value
            if let known = list, (counts[known]?[level] ?? 0) + 1 != number { list = nil }
            let chosen = list ?? {
                levels.append(level)
                return levels.count + 2
            }()
            counts[chosen] = (counts[chosen] ?? [:]).filter { $0.key < level }.merging([level: number]) { $1 }
            open[level] = chosen
            lists[index] = chosen
        }
        return (lists, levels)
    }

    /// Each list is of a kind of its own, besides saying where it starts over: with one kind for
    /// all, Quick Look and others go on counting from one list to the next. Past a few hundred
    /// they share the last one, since Word only takes so many.
    private static func numbering(levels: [Int]) -> String {
        func kind(_ id: Int, _ format: String, _ text: (Int) -> String) -> String {
            "<w:abstractNum w:abstractNumId=\"\(id)\"><w:nsid w:val=\"\(String(format: "%08X", 0x4A0F_0000 + id))\"/><w:multiLevelType w:val=\"multilevel\"/><w:tmpl w:val=\"\(String(format: "%08X", 0x4B0F_0000 + id))\"/>" + (0..<9).map { level in
                "<w:lvl w:ilvl=\"\(level)\"><w:start w:val=\"1\"/><w:numFmt w:val=\"\(format)\"/><w:lvlText w:val=\"\(text(level))\"/><w:lvlJc w:val=\"left\"/><w:pPr><w:ind w:left=\"\((level + 1) * Docx.step)\" w:hanging=\"\(Docx.step)\"/></w:pPr></w:lvl>"
            }.joined() + "</w:abstractNum>"
        }
        var out = open("numbering") + kind(0, "bullet") { $0 % 2 == 0 ? "•" : "◦" } + kind(1, "bullet") { _ in "▸" }
        let most = min(levels.count, 400)
        for index in 0..<most { out += kind(index + 2, "decimal") { "%\($0 + 1)." } }
        out += "<w:num w:numId=\"1\"><w:abstractNumId w:val=\"0\"/></w:num><w:num w:numId=\"2\"><w:abstractNumId w:val=\"1\"/></w:num>"
        for (index, level) in levels.enumerated() {
            out += "<w:num w:numId=\"\(index + 3)\"><w:abstractNumId w:val=\"\(min(index, most - 1) + 2)\"/>" + (level...BlockEditing.maxIndent).map { "<w:lvlOverride w:ilvl=\"\($0)\"><w:startOverride w:val=\"1\"/></w:lvlOverride>" }.joined() + "</w:num>"
        }
        return out + "</w:numbering>"
    }
}
