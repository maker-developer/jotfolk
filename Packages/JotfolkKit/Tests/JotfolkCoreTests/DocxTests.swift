import Foundation
import Testing
@testable import JotfolkCore

/// Word's files. What we write is checked against the rules Word is strict about, and what we read,
/// against XML as Word, Google Docs, LibreOffice and textutil really write it.
struct DocxTests {
    // MARK: - Help

    /// Office files are compressed; ours aren't.
    static let inflate: ZipReader.Inflate = { data, _ in try (data as NSData).decompressed(using: .zlib) as Data }

    func read(_ data: Data) throws -> PaperDocument { try PaperDocument(docx: data, inflate: Self.inflate) }

    /// A plain picture that really is a PNG, so every reader shows it.
    static func png(_ width: Int, _ height: Int, _ color: (UInt8, UInt8, UInt8) = (0x25, 0x52, 0xA5)) -> Data {
        func big(_ value: Int) -> [UInt8] { [24, 16, 8, 0].map { UInt8(value >> $0 & 0xFF) } }
        func chunk(_ name: String, _ body: [UInt8]) -> [UInt8] {
            let whole = Array(name.utf8) + body
            return big(body.count) + whole + big(Int(ZipWriter.crc32(Data(whole))))
        }
        let row = [UInt8(0)] + (0..<width).flatMap { _ in [color.0, color.1, color.2] }
        let raw = Data((0..<height).flatMap { _ in row })
        let packed = [UInt8]((try? (raw as NSData).compressed(using: .zlib) as Data) ?? Data())
        var a = 1, b = 0
        for byte in raw { a = (a + Int(byte)) % 65521; b = (b + a) % 65521 }
        return Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] + chunk("IHDR", big(width) + big(height) + [8, 2, 0, 0, 0]) + chunk("IDAT", [0x78, 0x9C] + packed + big(b << 16 | a)) + chunk("IEND", []))
    }

    static let word = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
    static let spaces = "xmlns:w=\"\(word)\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\" xmlns:mc=\"http://schemas.openxmlformats.org/markup-compatibility/2006\" xmlns:w14=\"http://schemas.microsoft.com/office/word/2010/wordml\" xmlns:m=\"http://schemas.openxmlformats.org/officeDocument/2006/math\" xmlns:wp=\"http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing\" xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" xmlns:pic=\"http://schemas.openxmlformats.org/drawingml/2006/picture\" xmlns:wps=\"http://schemas.microsoft.com/office/word/2010/wordprocessingShape\" xmlns:v=\"urn:schemas-microsoft-com:vml\" xmlns:o=\"urn:schemas-microsoft-com:office:office\""

    /// A file made by somebody else, with only the parts given.
    static func file(_ body: String, styles: String = "", numbering: String = "", links: [(id: String, type: String, target: String)] = [], more: [String: Data] = [:]) -> Data {
        var zip = ZipWriter(listsFolders: false)
        let office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        zip.add("[Content_Types].xml", text: "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"/>")
        zip.add("_rels/.rels", text: "<Relationships><Relationship Id=\"rId1\" Type=\"\(office)/officeDocument\" Target=\"word/document.xml\"/></Relationships>")
        zip.add("word/document.xml", text: "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:document \(spaces)><w:body>\(body)</w:body></w:document>")
        if !styles.isEmpty { zip.add("word/styles.xml", text: "<w:styles \(spaces)>\(styles)</w:styles>") }
        if !numbering.isEmpty { zip.add("word/numbering.xml", text: "<w:numbering \(spaces)>\(numbering)</w:numbering>") }
        zip.add("word/_rels/document.xml.rels", text: "<Relationships>" + links.map { "<Relationship Id=\"\($0.id)\" Type=\"\(office)/\($0.type)\" Target=\"\($0.target)\"\($0.type == "hyperlink" ? " TargetMode=\"External\"" : "")/>" }.joined() + "</Relationships>")
        for (path, data) in more { zip.add(path, data) }
        return zip.archive()
    }

    static func p(_ text: String, _ facts: String = "", run: String = "") -> String {
        "<w:p>\(facts.isEmpty ? "" : "<w:pPr>\(facts)</w:pPr>")<w:r>\(run.isEmpty ? "" : "<w:rPr>\(run)</w:rPr>")<w:t xml:space=\"preserve\">\(text)</w:t></w:r></w:p>"
    }

    /// The styles of a new document of Word's in Spanish: names in English, ids in Spanish.
    static let spanish = """
    <w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:asciiTheme="minorHAnsi" w:eastAsiaTheme="minorHAnsi" w:hAnsiTheme="minorHAnsi" w:cstheme="minorBidi"/><w:sz w:val="22"/><w:szCs w:val="22"/><w:lang w:val="es-ES" w:eastAsia="en-US" w:bidi="ar-SA"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after="160" w:line="259" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults>
    <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>
    <w:style w:type="paragraph" w:styleId="Ttulo1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:link w:val="Ttulo1Car"/><w:uiPriority w:val="9"/><w:qFormat/><w:pPr><w:keepNext/><w:keepLines/><w:spacing w:before="240" w:after="0"/><w:outlineLvl w:val="0"/></w:pPr><w:rPr><w:rFonts w:asciiTheme="majorHAnsi" w:hAnsiTheme="majorHAnsi"/><w:color w:val="2F5496" w:themeColor="accent1" w:themeShade="BF"/><w:sz w:val="32"/><w:szCs w:val="32"/></w:rPr></w:style>
    <w:style w:type="paragraph" w:styleId="Ttulo2"><w:name w:val="heading 2"/><w:basedOn w:val="Normal"/><w:pPr><w:keepNext/><w:spacing w:before="40" w:after="0"/><w:outlineLvl w:val="1"/></w:pPr><w:rPr><w:rFonts w:asciiTheme="majorHAnsi" w:hAnsiTheme="majorHAnsi"/><w:color w:val="2F5496"/><w:sz w:val="26"/></w:rPr></w:style>
    <w:style w:type="paragraph" w:styleId="Puesto"><w:name w:val="Title"/><w:basedOn w:val="Normal"/><w:pPr><w:spacing w:after="0" w:line="240" w:lineRule="auto"/><w:contextualSpacing/></w:pPr><w:rPr><w:rFonts w:asciiTheme="majorHAnsi" w:hAnsiTheme="majorHAnsi"/><w:spacing w:val="-10"/><w:kern w:val="28"/><w:sz w:val="56"/></w:rPr></w:style>
    <w:style w:type="paragraph" w:styleId="Prrafodelista"><w:name w:val="List Paragraph"/><w:basedOn w:val="Normal"/><w:pPr><w:ind w:left="720"/><w:contextualSpacing/></w:pPr></w:style>
    <w:style w:type="paragraph" w:styleId="Descripcin"><w:name w:val="caption"/><w:basedOn w:val="Normal"/><w:rPr><w:i/><w:sz w:val="18"/></w:rPr></w:style>
    <w:style w:type="character" w:default="1" w:styleId="Fuentedeprrafopredeter"><w:name w:val="Default Paragraph Font"/></w:style>
    <w:style w:type="character" w:styleId="Hipervnculo"><w:name w:val="Hyperlink"/><w:rPr><w:color w:val="0563C1"/><w:u w:val="single"/></w:rPr></w:style>
    <w:style w:type="character" w:styleId="Textoennegrita"><w:name w:val="Strong"/><w:rPr><w:b/><w:bCs/></w:rPr></w:style>
    <w:style w:type="table" w:styleId="Tablaconcuadrcula"><w:name w:val="Table Grid"/></w:style>
    <w:style w:type="table" w:styleId="Tabladelista"><w:name w:val="List Table 3"/><w:tblStylePr w:type="firstRow"><w:rPr><w:b/></w:rPr></w:tblStylePr></w:style>
    """

    static let theme = Data("<a:theme xmlns:a=\"x\"><a:themeElements><a:fontScheme name=\"Office\"><a:majorFont><a:latin typeface=\"Calibri Light\"/></a:majorFont><a:minorFont><a:latin typeface=\"Calibri\"/></a:minorFont></a:fontScheme></a:themeElements></a:theme>".utf8)

    static func spanishFile(_ body: String, numbering: String = "", links: [(id: String, type: String, target: String)] = [], more: [String: Data] = [:]) -> Data {
        file(body, styles: spanish, numbering: numbering, links: links, more: more.merging(["word/theme/theme1.xml": theme]) { $1 })
    }

    static func texts(_ document: PaperDocument) -> [String] {
        document.parts.map {
            switch $0 {
            case .paragraph(let paragraph): paragraph.text
            case .table: "[table]"
            case .picture(let picture): "[picture \(picture.words)]"
            case .rule: "[rule]"
            case .contents: "[contents]"
            case .equation(let formula, _): "[\(formula)]"
            }
        }
    }

    static func paragraphs(_ document: PaperDocument) -> [PaperParagraph] { document.parts.compactMap { if case .paragraph(let paragraph) = $0 { paragraph } else { nil } } }

    // MARK: - There and back

    /// One of each thing a document can hold.
    static let everything: PaperDocument = {
        func marked(_ text: String, _ marks: [(String, TextMarks)]) -> RichText {
            var each = Array(repeating: TextMarks(), count: text.utf16.count)
            for (part, mark) in marks {
                let range = (text as NSString).range(of: part)
                for place in range.location..<(range.location + range.length) { each[place].formUnion(mark) }
            }
            return RichText(perUnit: each)
        }
        let styled = "Negrita, cursiva, tachado, subrayado, H2O, m2, marcador, tinta y fondo, Georgia a 15,5 y todo junto 😀🇪🇸."
        let all = TextMarks([.bold, .italic, .strikethrough, .underline, .highlight, .superscript]).with(.red, background: false).with(.blue, background: true).with(size: 9.5).with(face: .courier)
        let rich = marked(styled, [("Negrita", .bold), ("cursiva", .italic), ("tachado", .strikethrough), ("subrayado", .underline), ("2O", .subscript), ("m2", .superscript), ("marcador", .highlight),
                                   ("tinta", TextMarks().with(.purple, background: false)), ("fondo", TextMarks().with(.green, background: true)), ("Georgia a 15,5", TextMarks().with(size: 15.5).with(face: .georgia)), ("todo junto 😀", all)])
        let link = "Mira https://jotfolk.app/ayuda?a=1&b=2, (http://es.wikipedia.org/wiki/Corazón_(órgano)) o escribe a hola@jotfolk.app."
        let photo = png(300, 200), drawing = png(40, 400, (0x9A, 0x30, 0x2A))
        var parts: [PaperPart] = [
            .paragraph(PaperParagraph(.paragraph, "El corazón & sus <partes>", look: ParagraphLook(role: .title))),
            .paragraph(PaperParagraph(.paragraph, "Un repaso", look: ParagraphLook(role: .subtitle))),
            .contents,
            .paragraph(PaperParagraph(.heading1, "Qué es", look: ParagraphLook(breaksPage: true))),
            .paragraph(PaperParagraph(.paragraph, styled, rich: rich)),
            .paragraph(PaperParagraph(.paragraph, link, rich: marked(link, [("ayuda", .bold), ("escribe", .italic)]))),
            .paragraph(PaperParagraph(.paragraph, "Dos líneas\ny una\ttabulación,  dos espacios ", look: ParagraphLook(align: .justify, line: 1.5, before: 6, after: 12, firstLine: 18))),
            .paragraph(PaperParagraph(.paragraph, "Sangría francesa", indent: 2, look: ParagraphLook(align: .right, firstLine: -24, breaksPage: false))),
            .paragraph(PaperParagraph(.paragraph, "")),
            .paragraph(PaperParagraph(.heading2, "Las cavidades", rich: marked("Las cavidades", [("Las", .bold)]), look: ParagraphLook(align: .center))),
        ]
        for (type, text, indent) in [(BlockType.numbered, "Uno", 0), (.numbered, "Uno y uno", 1), (.numbered, "Uno y dos", 1), (.numbered, "Dos", 0), (.numbered, "Dos y uno", 1), (.bulleted, "Un punto", 0), (.numbered, "Dentro del punto", 1),
                                     (.bulleted, "Otro punto", 0), (.numbered, "Vuelve a empezar", 1), (.bulleted, "Muy adentro", 6), (.numbered, "Otra lista", 0), (.numbered, "Que sigue", 0), (.toggle, "Un desplegable", 0), (.paragraph, "Lo que guarda", 1)] {
            parts.append(.paragraph(PaperParagraph(type, text, indent: indent)))
        }
        parts += [
            .paragraph(PaperParagraph(.numbered, "Con aire", rich: marked("Con aire", [("aire", .bold)]), look: ParagraphLook(line: 2, after: 3, firstLine: 6))),
            .paragraph(PaperParagraph(.todo, "Repasar", isChecked: true)),
            .paragraph(PaperParagraph(.todo, "Dormir 8 horas", indent: 2)),
            .paragraph(PaperParagraph(.heading3, "Citas")),
            .paragraph(PaperParagraph(.quote, "Late cien mil veces al día.")),
            .paragraph(PaperParagraph(.callout, "Ojo: no es el latido.")),
            .paragraph(PaperParagraph(.callout, "Y otro aviso.\nCon dos líneas.")),
            .paragraph(PaperParagraph(.code, "let pulso = 72\n\tprint(\"<\\(pulso)>\")")),
            .rule,
            .table(TableContent(rows: [["Cavidad", "Presión", "Notas"], ["Aurícula", "5", "Varias\nlíneas"], ["Ventrículo", "120", ""]], hasHeaderRow: true, hasHeaderColumn: true)),
            .table(TableContent(rows: [["a", "b"]], hasHeaderRow: false)),
            .paragraph(PaperParagraph(.paragraph, "Tabla 1. Las presiones", look: ParagraphLook(role: .caption))),
            .picture(PaperPicture(data: photo, mime: "image/png", width: 300, height: 200, words: "Una \"foto\"\nen dos líneas")),
            .picture(PaperPicture(data: photo, mime: "image/png", width: 300, height: 200, share: 0.3333, align: .right)),
            .picture(PaperPicture(data: drawing, mime: "image/png", width: 40, height: 400, share: 1, align: .left)),
            .equation("\\frac{-b \\pm \\sqrt{b^2-4ac}}{2a}", PaperPicture(data: png(150, 60, (0, 0, 0)), mime: "image/png", width: 50, height: 20)),
            .equation("E = mc^2", nil),
            .table(TableContent(rows: [["", ""], ["", "último"]])),
        ]
        var setup = PaperSetup(size: .letter, isLandscape: true, margins: PaperMargins(top: 60, bottom: 50.5, left: 90, right: 36), look: .editorial, accent: 0x2C6A3B, face: .georgia, bodySize: 12, line: 1.4,
                               header: "Informe & notas", footer: "Jotfolk", number: .footerRight, skipsFirst: true)
        setup.header += " 2026"
        return PaperDocument(title: "Corazón <1>", setup: setup, parts: parts)
    }()

    /// What goes out comes back the same, but for this: a date (`.date` marks) is plain text in
    /// Word; a page break said to be off is kept, though nothing asks for it; and what a setup says
    /// over its look that the look already says comes back as not said. None of it is seen.
    @Test func everythingGoesThereAndBack() throws {
        let document = Self.everything
        let back = try read(document.docx())
        #expect(back.title == document.title)
        #expect(back.setup == document.setup)
        #expect(back.parts.count == document.parts.count)
        for (ours, theirs) in zip(document.parts, back.parts) { #expect(ours == theirs) }
        // And once more, from what was read.
        #expect(try read(back.docx()) == document)
    }

    @Test func everyLookAndSetupGoesThereAndBack() throws {
        var setups = PaperLook.allCases.map { PaperSetup(look: $0) }
        for look in PaperLook.allCases {
            for face in [PaperFace.times, .calibri, .avenir] where look.style(.body).face != face || look == .editorial { setups.append(PaperSetup(size: .a5, look: look, accent: 0x9A302A, face: face, bodySize: 13.5, line: 1.2, number: .headerRight)) }
            setups.append(PaperSetup(size: .legal, margins: .narrow, look: look, line: 3, header: "Arriba", number: .headerRight))
            setups.append(PaperSetup(isLandscape: true, margins: .wide, look: look, bodySize: 8, footer: "Abajo\nen dos", number: .footerCenter, skipsFirst: true))
            setups.append(PaperSetup(look: look, header: "Sin número", number: .footerCenter))
            setups.append(PaperSetup(look: look, skipsFirst: true))
        }
        for setup in setups {
            let document = PaperDocument(setup: setup, parts: [.paragraph(PaperParagraph(.paragraph, "Hola"))]), back = try read(document.docx())
            #expect(back == document, "\(setup)\n\(back.setup)")
        }
    }

    @Test func everyMarkGoesThereAndBack() throws {
        var parts: [PaperPart] = []
        for color in OptionColor.allCases {
            parts.append(.paragraph(PaperParagraph(.paragraph, "tinta", rich: RichText(perUnit: Array(repeating: TextMarks().with(color, background: false), count: 5)))))
            parts.append(.paragraph(PaperParagraph(.paragraph, "fondo", rich: RichText(perUnit: Array(repeating: TextMarks().with(color, background: true), count: 5)))))
        }
        for face in PaperFace.allCases { parts.append(.paragraph(PaperParagraph(.heading1, "letra", rich: RichText(perUnit: Array(repeating: TextMarks().with(face: face).with(size: Double(face.rawValue) * 4.5), count: 5))))) }
        let document = PaperDocument(parts: parts)
        #expect(try read(document.docx()) == document)
    }

    @Test func aFormatCutInTheMiddleOfAnEmojiKeepsIt() throws {
        let text = "a😀b"
        let document = PaperDocument(parts: [.paragraph(PaperParagraph(.paragraph, text, rich: RichText(runs: [.init(location: 0, length: 2, marks: .bold)])))])
        let back = Self.paragraphs(try read(document.docx()))[0]
        #expect(back.text == text)
        #expect(back.rich == RichText(runs: [.init(location: 0, length: 3, marks: .bold)]))
    }

    @Test func whatXMLCantHoldIsLeftOut() throws {
        let document = PaperDocument(title: "a\u{1}b", parts: [.paragraph(PaperParagraph(.paragraph, "uno\u{B}dos\u{0}tres"))])
        let back = try read(document.docx())
        #expect(back.title == "ab" && Self.texts(back) == ["unodostres"])
    }

    @Test func nothingIsAnEmptyDocument() throws {
        #expect(try read(PaperDocument().docx()) == PaperDocument())
    }

    @Test func aPictureNoWordShowsIsNamed() throws {
        let webp = Data("RIFF____WEBPVP8 ______".utf8), heic = Data([0, 0, 0, 24] + Array("ftypheic____".utf8))
        let document = PaperDocument(parts: [.picture(PaperPicture(data: webp, mime: "image/webp", width: 10, height: 10, words: "Un gato")), .picture(PaperPicture(data: heic, mime: "image/heic", width: 10, height: 10)), .equation("x^2", PaperPicture(data: webp, mime: "image/webp", width: 1, height: 1))])
        let data = document.docx()
        #expect(try ZipReader(data: data).files.allSatisfy { !$0.path.contains("media") })
        #expect(try Self.texts(read(data)).first == "Un gato")
        #expect(try read(data).parts.last == .equation("x^2", nil))
    }

    // MARK: - What Word is strict about

    /// Every element whose children have an order in Word's schema, and the order.
    static let orders: [String: [String]] = [
        "pPr": "pStyle keepNext keepLines pageBreakBefore framePr widowControl numPr suppressLineNumbers pBdr shd tabs suppressAutoHyphens kinsoku wordWrap overflowPunct topLinePunct autoSpaceDE autoSpaceDN bidi adjustRightInd snapToGrid spacing ind contextualSpacing mirrorIndents suppressOverlap jc textDirection textAlignment textboxTightWrap outlineLvl divId cnfStyle rPr sectPr pPrChange",
        "rPr": "rStyle rFonts b bCs i iCs caps smallCaps strike dstrike outline shadow emboss imprint noProof snapToGrid vanish webHidden color spacing w kern position sz szCs highlight u effect bdr shd fitText vertAlign rtl cs em lang eastAsianLayout specVanish oMath",
        "tblPr": "tblStyle tblpPr tblOverlap bidiVisual tblStyleRowBandSize tblStyleColBandSize tblW jc tblCellSpacing tblInd tblBorders shd tblLayout tblCellMar tblLook tblCaption tblDescription",
        "tcPr": "cnfStyle tcW gridSpan hMerge vMerge tcBorders shd noWrap tcMar textDirection tcFitText vAlign hideMark",
        "sectPr": "headerReference footerReference footnotePr endnotePr type pgSz pgMar paperSrc pgBorders lnNumType pgNumType cols formProt vAlign noEndnote titlePg textDirection bidi rtlGutter docGrid printerSettings",
        "lvl": "start numFmt lvlRestart pStyle isLgl suff lvlText lvlPicBulletId legacy lvlJc pPr rPr",
        "abstractNum": "nsid multiLevelType tmpl name styleLink numStyleLink lvl",
        "num": "abstractNumId lvlOverride",
        "numbering": "numPicBullet abstractNum num numIdMacAtCleanup",
        "style": "name aliases basedOn next link autoRedefine hidden uiPriority semiHidden unhideWhenUsed qFormat locked personal personalCompose personalReply rsid pPr rPr tblPr trPr tcPr tblStylePr",
        "styles": "docDefaults latentStyles style",
        "settings": "writeProtection view zoom removePersonalInformation mirrorMargins defaultTabStop autoHyphenation evenAndOddHeaders characterSpacingControl footnotePr endnotePr compat docVars rsids mathPr themeFontLang clrSchemeMapping decimalSymbol listSeparator",
        "inline": "extent effectExtent docPr cNvGraphicFramePr graphic",
        "pBdr": "top left bottom right between bar", "tblBorders": "top left bottom right insideH insideV", "tblCellMar": "top left bottom right",
        "tbl": "tblPr tblGrid tr", "tr": "tblPrEx trPr tc", "sdt": "sdtPr sdtEndPr sdtContent", "font": "altName panose1 charset family notTrueType pitch sig",
        "p": "pPr *", "tc": "tcPr *", "r": "rPr *", "body": "* sectPr",
    ].mapValues { $0.split(separator: " ").map(String.init) }

    /// Reads a file of ours as Word would, and says what it would complain about.
    static func complaints(_ data: Data) throws -> [String] {
        var out: [String] = []
        let zip = try ZipReader(data: data), names = zip.files.map(\.path)
        func part(_ path: String) -> Data? { zip.files.first { $0.path == path }.flatMap { try? zip.contents(of: $0, inflate: inflate) } }
        if Set(names).count != names.count { out.append("a part twice") }
        if names.first != "[Content_Types].xml" { out.append("the types don't come first") }
        guard let types = part("[Content_Types].xml").flatMap({ XMLNodes($0) }) else { return ["no types"] }
        let defaults = Set(types.root.all("Default").compactMap { $0["Extension"] }), overrides = Set(types.root.all("Override").compactMap { $0["PartName"] })
        for name in names where name != "[Content_Types].xml" {
            if !overrides.contains("/" + name), !defaults.contains(String(name.split(separator: ".").last ?? "")) || name.hasSuffix(".xml") { out.append("\(name) has no type") }
        }
        for name in overrides where !names.contains(String(name.dropFirst())) { out.append("\(name) is declared and isn't there") }

        var ids: [String: Set<String>] = [:]
        for name in names where name.hasSuffix(".xml") || name.hasSuffix(".rels") {
            guard let data = part(name), let tree = XMLNodes(data) else { out.append("\(name) isn't XML"); continue }
            let folder = name.split(separator: "/").dropLast().joined(separator: "/"), file = name.split(separator: "/").last ?? ""
            let links = part("\(folder)/_rels/\(file).rels").flatMap { XMLNodes($0) }?.root.all("Relationship") ?? []
            let known = Set(links.compactMap { $0["Id"] })
            if known.count != links.count { out.append("\(name) repeats a relationship") }
            for link in links {
                if link["TargetMode"] == "External" { if URL(string: link["Target"] ?? "") == nil { out.append("an address nobody can read") } }
                else if !names.contains(folder + "/" + (link["Target"] ?? "")) { out.append("\(name) points at \(link["Target"] ?? "nothing")") }
            }
            func visit(_ node: XMLNodes.Node, _ way: String) {
                for (key, value) in node.attributes where key.hasPrefix("r:") { if !known.contains(value) { out.append("\(way) uses \(value), which isn't there") } }
                if let order = orders[node.name] {
                    var place = 0
                    for child in node.children {
                        let rest = order.firstIndex(of: child.name)
                        if let rest { if rest < place { out.append("\(name): \(child.name) goes before in \(node.name)") } else { place = rest } } else if let star = order.firstIndex(of: "*") { place = max(place, star) } else { out.append("\(name): \(child.name) isn't of \(node.name)") }
                    }
                    let single = node.children.map(\.name).filter { !["tr", "tc", "lvl", "lvlOverride", "num", "abstractNum", "style", "headerReference", "footerReference", "compatSetting"].contains($0) && order.contains($0) }
                    if Set(single).count != single.count { out.append("\(name): something twice in \(node.name)") }
                }
                // Drawings, boxes and bookmarks: each its number.
                let kind = node.name == "docPr" ? "docPr" : node.name == "bookmarkStart" ? "bookmark" : ""
                if !kind.isEmpty, let id = node["id"] ?? node["w:id"], !ids[kind, default: []].insert(id).inserted { out.append("\(kind) \(id) twice") }
                if node.name == "sdtPr", let id = node.child("id")?["w:val"], !ids["sdt", default: []].insert(id).inserted { out.append("sdt \(id) twice") }
                if node.name == "tc", node.children.last?.name != "p" { out.append("a cell that doesn't end in a paragraph") }
                if node.name == "body" {
                    let names = node.children.map(\.name)
                    if names.last != "sectPr" { out.append("the body has no section") }
                    for (one, next) in zip2(names) where one == "tbl" && next != "p" && next != "sdt" { out.append("a table with nothing after it") }
                }
                if node.name == "tr", let table = node.children.first(where: { $0.name == "tc" }), table.children.isEmpty { out.append("an empty cell") }
                node.children.forEach { visit($0, name) }
            }
            visit(tree.root, name)
            if name == "word/styles.xml" {
                let styles = Set(tree.root.children.compactMap { $0["w:styleId"] })
                for path in names where path.hasPrefix("word/") && path.hasSuffix(".xml") {
                    for use in part(path).flatMap({ XMLNodes($0) }).map({ tree in ["pStyle", "rStyle", "tblStyle", "basedOn", "next"].flatMap { tree.root.all($0) } }) ?? [] where !styles.contains(use["w:val"] ?? "") { out.append("\(path) uses the style \(use["w:val"] ?? ""), which isn't there") }
                }
            }
        }
        return out
    }

    private static func zip2(_ names: [String]) -> Zip2Sequence<[String], ArraySlice<String>> { zip(names, names.dropFirst()) }

    @Test func wordHasNothingToComplainAbout() throws {
        #expect(try Self.complaints(Self.everything.docx()) == [])
        for look in PaperLook.allCases { #expect(try Self.complaints(PaperDocument(setup: PaperSetup(look: look, header: "a", number: .footerCenter), parts: Self.everything.parts).docx()) == []) }
        #expect(try Self.complaints(PaperDocument().docx()) == [])
        #expect(try Self.complaints(PaperDocument(parts: [.contents]).docx()) == [])
    }

    #if os(macOS)
    static func run(_ tool: String, _ arguments: [String]) throws -> (output: String, isFine: Bool) {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (String(decoding: data, as: UTF8.self), process.terminationStatus == 0)
    }

    static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("docx-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func anotherReaderOpensIt() throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("todo.docx")
        try Self.everything.docx().write(to: file)
        // To look at it by hand: DOCX_OUT=/some/folder swift test --filter Docx
        if let out = ProcessInfo.processInfo.environment["DOCX_OUT"] { try Self.everything.docx().write(to: URL(fileURLWithPath: out).appendingPathComponent("todo.docx")) }
        let text = try Self.run("/usr/bin/textutil", ["-convert", "txt", "-stdout", file.path])
        #expect(text.isFine)
        for words in ["El corazón & sus <partes>", "todo junto 😀🇪🇸", "Dentro del punto", "Ventrículo", "E = mc^2", "https://jotfolk.app/ayuda?a=1&b=2"] { #expect(text.output.contains(words), "\(words)") }
        let zip = try ZipReader(data: Self.everything.docx())
        for entry in zip.files where entry.path.hasSuffix(".xml") || entry.path.hasSuffix(".rels") {
            let part = folder.appendingPathComponent("part.xml")
            try zip.contents(of: entry, inflate: Self.inflate).write(to: part)
            let lint = try Self.run("/usr/bin/xmllint", ["--noout", part.path])
            #expect(lint.isFine, "\(entry.path): \(lint.output)")
        }
    }

    /// textutil writes no styles at all: a heading is only bigger and bold.
    @Test func whatTextutilWritesComesInClean() throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let html = folder.appendingPathComponent("a.html"), docx = folder.appendingPathComponent("a.docx")
        try Data("""
        <html><head><meta charset="utf-8"></head><body style="font-family: Georgia; font-size: 12pt"><h1>Primero</h1><p>Un párrafo largo con <b>algo</b> de <i>formato</i> y 😀 para ver qué pasa cuando llega de fuera.</p><h2>Segundo</h2><p>Otro párrafo.</p>
        <ul><li>Uno</li><li>Dos</li></ul><ol><li>Primero</li><li>Segundo</li></ol><p>Fin.</p></body></html>
        """.utf8).write(to: html)
        #expect(try Self.run("/usr/bin/textutil", ["-convert", "docx", "-output", docx.path, html.path]).isFine)
        let document = try read(Data(contentsOf: docx)), paragraphs = Self.paragraphs(document)
        #expect(document.setup.face == .georgia || document.setup.look == .classic)
        #expect(paragraphs.first { $0.text == "Primero" }?.type == .heading1)
        #expect(paragraphs.first { $0.text == "Segundo" }?.type == .heading2)
        let long = try #require(paragraphs.first { $0.text.contains("largo") })
        #expect(long.rich.segments(of: long.text).filter { !$0.marks.isEmpty }.map(\.text) == ["algo", "formato"])
        #expect(paragraphs.first { $0.text == "Uno" }?.type == .bulleted && paragraphs.last { $0.text == "Segundo" }?.type == .numbered)
        #expect(!paragraphs.contains { !$0.look.isEmpty })
    }
    #endif

    @Test func eachListCountsAsInTheApp() throws {
        let shapes: [(BlockType, Int)] = [(.numbered, 0), (.numbered, 0), (.paragraph, 0), (.numbered, 0), (.numbered, 1), (.numbered, 2), (.numbered, 1), (.numbered, 0), (.bulleted, 0), (.numbered, 1), (.numbered, 1), (.bulleted, 0), (.numbered, 1),
                                          (.numbered, 3), (.bulleted, 2), (.numbered, 3), (.numbered, 0), (.paragraph, 1), (.numbered, 0), (.heading1, 0), (.numbered, 5), (.numbered, 0), (.numbered, 6), (.numbered, 6)]
        let parts = shapes.map { PaperPart.paragraph(PaperParagraph($0.0, "x", indent: $0.1)) }
        let data = PaperDocument(parts: parts).docx()
        let file = try #require(OfficeFile(data, inflate: Self.inflate))
        var numbering = DocxNumbering(file.xml("word/numbering.xml")?.root, styles: DocxStyles(file.xml("word/styles.xml")?.root, theme: nil))
        let paragraphs = file.xml("word/document.xml")!.root.child("body")!.children.filter { $0.name == "p" }
        // As Word would count them, following the file.
        let counted = zip(paragraphs, shapes).map { node, shape -> Int? in
            guard let list = node.child("pPr", "numPr") else { return nil }
            let next = numbering.next(list.child("numId")!["w:val"]!, list.child("ilvl")!.wInt()!)
            return shape.0 == .numbered ? next?.number : nil
        }
        #expect(counted == BlockEditing.listNumbers(shapes.map { BlockEditing.Shape($0.0, indent: $0.1) }))
    }

    @Test func aPictureNeverGoesOutOfTheSheet() {
        let room = PaperSetup().room
        let wide = PaperPicture(data: Data(), mime: "", width: 4000, height: 1000).drawn(in: room), tall = PaperPicture(data: Data(), mime: "", width: 1000, height: 9000, share: 1).drawn(in: room), small = PaperPicture(data: Data(), mime: "", width: 100, height: 40).drawn(in: room)
        #expect(abs(wide.width - room.width) < 0.01 && abs(wide.height - room.width / 4) < 0.01)
        #expect(tall.height < room.height && abs(tall.width * 9 - tall.height) < 0.01)
        #expect(small == (75, 30))
        let broken = PaperPicture(data: Data(), mime: "", width: .nan, height: 0).drawn(in: room)
        #expect(broken.width.isFinite && broken.height > 0)
    }
}
