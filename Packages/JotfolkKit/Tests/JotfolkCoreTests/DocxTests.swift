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

    /// Ours, saved again by another program that doesn't say it was ours.
    @Test func whatSomebodyElseSavedAgainIsStillItself() throws {
        var file = ZipWriter(listsFolders: false)
        let ours = try ZipReader(data: Self.everything.docx())
        for entry in ours.files where entry.path != "docProps/app.xml" { file.add(entry.path, try ours.contents(of: entry, inflate: Self.inflate)) }
        let back = try read(file.archive())
        #expect(back.setup == Self.everything.setup)
        #expect(Self.texts(back) == Self.texts(Self.everything))
        // What was said twice is said once: Georgia in a text in Georgia, bold in a bold heading. And
        // a picture as tall as the sheet is as wide as it looks, not all of the width it asked for.
        let changed = zip(Self.everything.parts, back.parts).filter { $0 != $1 }.map { Self.texts(PaperDocument(parts: [$0.0]))[0].prefix(16) }
        #expect(Set(changed).subtracting(["Negrita, cursiva", "Sangría francesa", "Las cavidades", "Con aire", "[picture ]"]).isEmpty && changed.count <= 6, "\(changed)")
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

// MARK: - What others write

/// Files by Word, Google Docs, LibreOffice and older or stranger programs.
struct DocxReadingTests {
    typealias T = DocxTests

    func read(_ data: Data) throws -> PaperDocument { try PaperDocument(docx: data, inflate: T.inflate) }
    func marks(_ paragraph: PaperParagraph) -> [String] { paragraph.rich.segments(of: paragraph.text).filter { !$0.marks.isEmpty }.map(\.text) }

    static let numbering = """
    <w:abstractNum w:abstractNumId="0"><w:multiLevelType w:val="hybridMultilevel"/><w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="bullet"/><w:lvlText w:val="\u{F0B7}"/><w:pPr><w:ind w:left="720" w:hanging="360"/></w:pPr><w:rPr><w:rFonts w:ascii="Symbol" w:hAnsi="Symbol" w:hint="default"/></w:rPr></w:lvl><w:lvl w:ilvl="1"><w:numFmt w:val="bullet"/><w:lvlText w:val="o"/><w:pPr><w:ind w:left="1440" w:hanging="360"/></w:pPr></w:lvl></w:abstractNum>
    <w:abstractNum w:abstractNumId="1"><w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="decimal"/><w:lvlText w:val="%1."/><w:pPr><w:ind w:left="720" w:hanging="360"/></w:pPr></w:lvl><w:lvl w:ilvl="1"><w:start w:val="1"/><w:numFmt w:val="lowerLetter"/><w:lvlText w:val="%2."/><w:pPr><w:ind w:left="1440" w:hanging="360"/></w:pPr></w:lvl></w:abstractNum>
    <w:abstractNum w:abstractNumId="2"><w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="lowerLetter"/><w:lvlText w:val="%1)"/><w:pPr><w:ind w:left="1080" w:hanging="360"/></w:pPr></w:lvl></w:abstractNum>
    <w:abstractNum w:abstractNumId="3"><w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="decimal"/><w:pStyle w:val="Ttulo1"/><w:lvlText w:val="%1"/></w:lvl><w:lvl w:ilvl="1"><w:start w:val="1"/><w:numFmt w:val="decimal"/><w:pStyle w:val="Ttulo2"/><w:lvlText w:val="%1.%2"/></w:lvl></w:abstractNum>
    <w:abstractNum w:abstractNumId="4"><w:lvl w:ilvl="0"><w:numFmt w:val="bullet"/><w:lvlText w:val="☐"/></w:lvl></w:abstractNum>
    <w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num><w:num w:numId="2"><w:abstractNumId w:val="1"/></w:num><w:num w:numId="3"><w:abstractNumId w:val="2"/></w:num><w:num w:numId="4"><w:abstractNumId w:val="3"/></w:num><w:num w:numId="5"><w:abstractNumId w:val="4"/></w:num>
    <w:num w:numId="6"><w:abstractNumId w:val="1"/><w:lvlOverride w:ilvl="0"><w:startOverride w:val="1"/></w:lvlOverride></w:num><w:num w:numId="7"><w:abstractNumId w:val="2"/><w:lvlOverride w:ilvl="0"><w:startOverride w:val="1"/></w:lvlOverride></w:num>
    """

    static func item(_ text: String, _ list: Int, _ level: Int = 0, _ more: String = "") -> String { T.p(text, "<w:pStyle w:val=\"Prrafodelista\"/><w:numPr><w:ilvl w:val=\"\(level)\"/><w:numId w:val=\"\(list)\"/></w:numPr>\(more)") }

    // MARK: Styles

    @Test func anOrdinaryDocumentComesInClean() throws {
        let noise = """
        <w:p w:rsidR="00A77B3E" w:rsidRDefault="00C4"><w:pPr><w:pStyle w:val="Puesto"/><w:rPr><w:lang w:val="es-ES"/></w:rPr></w:pPr><w:bookmarkStart w:id="0" w:name="_GoBack"/><w:bookmarkEnd w:id="0"/><w:proofErr w:type="spellStart"/><w:r w:rsidRPr="00C4"><w:rPr><w:lang w:val="es-ES"/></w:rPr><w:t>El cora</w:t></w:r><w:r w:rsidRPr="00D1"><w:rPr><w:lang w:val="es-ES"/></w:rPr><w:t>zón</w:t></w:r><w:proofErr w:type="spellEnd"/></w:p>
        \(T.p("Introducción", "<w:pStyle w:val=\"Ttulo1\"/>"))
        <w:p><w:r><w:t xml:space="preserve">El corazón es un </w:t></w:r><w:proofErr w:type="gramStart"/><w:r w:rsidR="009"><w:t>músculo</w:t></w:r><w:r><w:lastRenderedPageBreak/><w:t xml:space="preserve"> que late </w:t></w:r><w:r><w:rPr><w:rStyle w:val="Textoennegrita"/></w:rPr><w:t>siempre</w:t></w:r><w:r><w:t>.</w:t></w:r></w:p>
        \(T.p("Detalle", "<w:pStyle w:val=\"Ttulo2\"/>"))
        \(Self.item("Uno", 1))\(Self.item("Dentro", 1, 1))
        <w:p/>
        <w:sectPr w:rsidR="00A"><w:pgSz w:w="12240" w:h="15840"/><w:pgMar w:top="1417" w:right="1701" w:bottom="1417" w:left="1701" w:header="708" w:footer="708" w:gutter="0"/><w:cols w:space="708"/></w:sectPr>
        """
        let document = try read(T.spanishFile(noise, numbering: Self.numbering))
        let paragraphs = T.paragraphs(document)
        #expect(paragraphs.map(\.text) == ["El corazón", "Introducción", "El corazón es un músculo que late siempre.", "Detalle", "Uno", "Dentro"])
        #expect(paragraphs.map(\.type) == [.paragraph, .heading1, .paragraph, .heading2, .bulleted, .bulleted])
        #expect(paragraphs[0].look == ParagraphLook(role: .title))
        #expect(paragraphs.dropFirst().allSatisfy { $0.look.isEmpty })
        #expect(paragraphs.map(\.indent) == [0, 0, 0, 0, 0, 1])
        #expect(marks(paragraphs[2]) == ["siempre"] && paragraphs[2].rich.runs.first?.marks == .bold)
        #expect(paragraphs.enumerated().allSatisfy { $0 == 2 || $1.rich.isEmpty })
        let setup = document.setup
        #expect(setup.size == .letter && !setup.isLandscape && setup.margins == PaperMargins(top: 70.85, bottom: 70.85, left: 85.05, right: 85.05))
        #expect(setup.style(.body).face == .calibri && setup.style(.body).size == 11 && setup.style(.body).line == 1.08)
        #expect(setup.style(.heading1).color == 0x2F5496)
        #expect(setup.style(.body).align == .left && setup.style(.body).firstLine == 0)
    }

    @Test func whatWasDoneByHandIsKept() throws {
        let body = T.p("Un párrafo como todos los demás, que es lo que más hay aquí.") + T.p("Otro igual de largo para que se vea qué es lo usual en el documento.")
            + "<w:p><w:pPr><w:pageBreakBefore/><w:spacing w:before=\"240\" w:after=\"0\" w:line=\"480\" w:lineRule=\"auto\"/><w:ind w:firstLine=\"708\"/><w:jc w:val=\"both\"/></w:pPr>"
            + [("grande", "<w:sz w:val=\"40\"/>"), ("Georgia", "<w:rFonts w:ascii=\"Georgia\" w:hAnsi=\"Georgia\"/>"), ("roja", "<w:color w:val=\"FF0000\"/>"), ("negra", "<w:color w:val=\"000000\"/>"), ("normal", "<w:b w:val=\"0\"/><w:color w:val=\"auto\"/><w:u w:val=\"none\"/>"),
               ("marcada", "<w:highlight w:val=\"yellow\"/>"), ("verde", "<w:highlight w:val=\"green\"/>"), ("sombra", "<w:shd w:val=\"clear\" w:color=\"auto\" w:fill=\"DEEAF6\"/>"), ("alto", "<w:vertAlign w:val=\"superscript\"/>"), ("bajo", "<w:vertAlign w:val=\"subscript\"/>"),
               ("raya", "<w:u w:val=\"double\"/>"), ("fuera", "<w:dstrike/>"), ("mayus", "<w:caps/>"), ("nada", "<w:vanish/>")].map { "<w:r><w:rPr>\($0.1)</w:rPr><w:t xml:space=\"preserve\">\($0.0) </w:t></w:r>" }.joined() + "</w:p>"
            + T.p("Título a mano", "<w:pStyle w:val=\"Ttulo1\"/><w:jc w:val=\"center\"/>", run: "<w:color w:val=\"C00000\"/>")
        let paragraphs = T.paragraphs(try read(T.spanishFile(body))), hand = paragraphs[2]
        #expect(hand.look == ParagraphLook(align: .justify, line: 2, before: 12, after: 0, firstLine: 35.4, breaksPage: true))
        let found = Dictionary(uniqueKeysWithValues: hand.rich.segments(of: hand.text).filter { !$0.marks.isEmpty }.map { ($0.text.trimmingCharacters(in: .whitespaces), $0.marks) })
        #expect(found == ["grande": TextMarks().with(size: 20), "Georgia": TextMarks().with(face: .georgia), "roja": TextMarks().with(.red, background: false), "marcada": .highlight, "verde": TextMarks().with(.green, background: true),
                          "sombra": TextMarks().with(.blue, background: true), "alto": .superscript, "bajo": .subscript, "raya": .underline, "fuera": .strikethrough])
        #expect(hand.text.hasSuffix("fuera MAYUS "))
        #expect(paragraphs[0].look.isEmpty && paragraphs[0].rich.isEmpty)
        #expect(paragraphs[3].look == ParagraphLook(align: .center) && paragraphs[3].rich.runs.first?.marks == TextMarks().with(.red, background: false))
    }

    /// The whole text selected, and put in Times 12, justified and with lines and a half.
    @Test func aThesisInTimesIsSetInTimes() throws {
        let facts = "<w:spacing w:after=\"0\" w:line=\"360\" w:lineRule=\"auto\"/><w:jc w:val=\"both\"/>", run = "<w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:sz w:val=\"24\"/><w:szCs w:val=\"24\"/>"
        let body = T.p("Capítulo", "<w:pStyle w:val=\"Ttulo1\"/>" + facts, run: run.replacingOccurrences(of: "24", with: "28")) + (0..<6).map { T.p("Párrafo \($0) de una tesis entera escrita en el estilo Normal.", facts, run: run) }.joined()
            + "<w:p><w:pPr>\(facts)</w:pPr><w:r><w:rPr>\(run)</w:rPr><w:t xml:space=\"preserve\">Con una palabra </w:t></w:r><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\"/><w:i/><w:sz w:val=\"24\"/></w:rPr><w:t>cursiva</w:t></w:r></w:p>"
        let document = try read(T.spanishFile(body)), paragraphs = T.paragraphs(document)
        #expect(document.setup.style(.body).face == .times && document.setup.style(.body).size == 12 && document.setup.style(.body).line == 1.5)
        #expect(document.setup.style(.body).align == .justify)
        #expect(paragraphs.dropFirst().allSatisfy { $0.look.isEmpty })
        #expect(paragraphs.dropFirst().flatMap(marks) == ["cursiva"])
    }

    /// Twelve points, two spaces and an indent: that's APA, and there's a look for it.
    @Test func anAPAPaperGetsTheAcademicLook() throws {
        let styles = "<w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\"/><w:sz w:val=\"24\"/></w:rPr></w:rPrDefault></w:docDefaults><w:style w:type=\"paragraph\" w:default=\"1\" w:styleId=\"Normal\"><w:name w:val=\"Normal\"/><w:pPr><w:spacing w:line=\"480\" w:lineRule=\"auto\"/><w:ind w:firstLine=\"720\"/></w:pPr></w:style>"
            + "<w:style w:type=\"paragraph\" w:styleId=\"Heading1\"><w:name w:val=\"heading 1\"/><w:basedOn w:val=\"Normal\"/><w:pPr><w:ind w:firstLine=\"0\"/><w:jc w:val=\"center\"/><w:outlineLvl w:val=\"0\"/></w:pPr><w:rPr><w:b/></w:rPr></w:style>"
        let document = try read(T.file(T.p("Method", "<w:pStyle w:val=\"Heading1\"/>") + T.p("Forty students took part.") + T.p("Smith, J. (2020). A title.", "<w:ind w:left=\"720\" w:hanging=\"720\"/>"), styles: styles))
        #expect(document.setup.look == .academic && document.setup.face == nil && document.setup.bodySize == nil && document.setup.line == nil && document.setup.accent == nil)
        #expect(T.paragraphs(document)[1].look.isEmpty)
        let reference = T.paragraphs(document)[2]
        #expect(reference.indent == 1 && reference.look.firstLine == -24)
    }

    /// Google Docs says everything everywhere, even what's as usual.
    @Test func googleDocsComesInClean() throws {
        let styles = "<w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii=\"Arial\" w:cs=\"Arial\" w:eastAsia=\"Arial\" w:hAnsi=\"Arial\"/><w:sz w:val=\"22\"/><w:szCs w:val=\"22\"/><w:lang w:val=\"es\"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:line=\"276\" w:lineRule=\"auto\"/></w:pPr></w:pPrDefault></w:docDefaults><w:style w:type=\"paragraph\" w:styleId=\"Normal\" w:default=\"1\"><w:name w:val=\"normal\"/></w:style>"
            + "<w:style w:type=\"paragraph\" w:styleId=\"Heading1\"><w:name w:val=\"heading 1\"/><w:basedOn w:val=\"Normal\"/><w:next w:val=\"Normal\"/><w:pPr><w:keepNext w:val=\"1\"/><w:keepLines w:val=\"1\"/><w:pageBreakBefore w:val=\"0\"/><w:spacing w:after=\"120\" w:before=\"400\" w:lineRule=\"auto\"/></w:pPr><w:rPr><w:sz w:val=\"40\"/><w:szCs w:val=\"40\"/></w:rPr></w:style>"
        let full = "<w:pageBreakBefore w:val=\"0\"/><w:spacing w:after=\"0\" w:before=\"0\" w:line=\"276\" w:lineRule=\"auto\"/><w:ind w:left=\"0\" w:right=\"0\" w:firstLine=\"0\"/><w:jc w:val=\"left\"/><w:rPr/>"
        let run = "<w:b w:val=\"0\"/><w:i w:val=\"0\"/><w:smallCaps w:val=\"0\"/><w:strike w:val=\"0\"/><w:color w:val=\"000000\"/><w:sz w:val=\"22\"/><w:szCs w:val=\"22\"/><w:u w:val=\"none\"/><w:shd w:fill=\"auto\" w:val=\"clear\"/><w:vertAlign w:val=\"baseline\"/><w:rtl w:val=\"0\"/>"
        let body = T.p("Título", "<w:pStyle w:val=\"Heading1\"/><w:pageBreakBefore w:val=\"0\"/><w:rPr/>", run: "<w:rtl w:val=\"0\"/>") + T.p("Un párrafo de Google con todo dicho.", full, run: run)
            + "<w:p><w:pPr>\(full)</w:pPr><w:r><w:t xml:space=\"preserve\">Con un </w:t></w:r><w:hyperlink r:id=\"rId7\"><w:r><w:rPr><w:color w:val=\"1155cc\"/><w:u w:val=\"single\"/><w:rtl w:val=\"0\"/></w:rPr><w:t>enlace</w:t></w:r></w:hyperlink><w:r><w:rPr><w:rtl w:val=\"0\"/></w:rPr><w:t xml:space=\"preserve\"> dentro.</w:t></w:r></w:p>"
        let document = try read(T.file(body, styles: styles, links: [("rId7", "hyperlink", "https://example.com/a?b=1&amp;c=2")])), paragraphs = T.paragraphs(document)
        #expect(paragraphs.map(\.text) == ["Título", "Un párrafo de Google con todo dicho.", "Con un enlace (https://example.com/a?b=1&c=2) dentro."])
        #expect(paragraphs.map(\.type) == [.heading1, .paragraph, .paragraph])
        #expect(paragraphs.allSatisfy { $0.look.isEmpty && $0.rich.isEmpty })
        #expect(document.setup.style(.body).face == .arial && document.setup.style(.body).size == 11 && document.setup.style(.body).line == 1.15)
    }

    /// LibreOffice's own names, and most of the text in a style that isn't the first one.
    @Test func libreOfficeComesInClean() throws {
        let styles = "<w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii=\"Liberation Serif\" w:hAnsi=\"Liberation Serif\"/><w:sz w:val=\"24\"/></w:rPr></w:rPrDefault></w:docDefaults><w:style w:type=\"paragraph\" w:default=\"1\" w:styleId=\"Normal\"><w:name w:val=\"Normal\"/></w:style>"
            + "<w:style w:type=\"paragraph\" w:styleId=\"Encabezado1\"><w:name w:val=\"Título 1\"/><w:basedOn w:val=\"Ttulo\"/><w:rPr><w:b/><w:sz w:val=\"36\"/></w:rPr></w:style><w:style w:type=\"paragraph\" w:styleId=\"Ttulo\"><w:name w:val=\"Título\"/><w:basedOn w:val=\"Normal\"/></w:style>"
            + "<w:style w:type=\"paragraph\" w:styleId=\"TextBody\"><w:name w:val=\"Body Text\"/><w:basedOn w:val=\"Normal\"/><w:pPr><w:spacing w:lineRule=\"auto\" w:line=\"276\" w:before=\"0\" w:after=\"140\"/></w:pPr></w:style><w:style w:type=\"paragraph\" w:styleId=\"HorizontalLine\"><w:name w:val=\"Horizontal Line\"/><w:basedOn w:val=\"Normal\"/></w:style>"
            + "<w:style w:type=\"paragraph\" w:styleId=\"PreformattedText\"><w:name w:val=\"Preformatted Text\"/><w:rPr><w:rFonts w:ascii=\"Liberation Mono\"/><w:sz w:val=\"20\"/></w:rPr></w:style><w:style w:type=\"paragraph\" w:styleId=\"Quotations\"><w:name w:val=\"Quotations\"/><w:pPr><w:ind w:left=\"567\" w:right=\"567\"/></w:pPr></w:style>"
        let text = "<w:pStyle w:val=\"TextBody\"/><w:rPr></w:rPr>"
        let document = try read(T.file(T.p("Capítulo", "<w:pStyle w:val=\"Encabezado1\"/>") + T.p("El cuerpo del texto va en su propio estilo.", text) + T.p("Y sigue en el mismo.", text) + T.p("Una cita", "<w:pStyle w:val=\"Quotations\"/>") + "<w:p><w:pPr><w:pStyle w:val=\"HorizontalLine\"/></w:pPr><w:r><w:rPr/></w:r></w:p>"
            + T.p("ls -la", "<w:pStyle w:val=\"PreformattedText\"/>") + T.p("cd ..", "<w:pStyle w:val=\"PreformattedText\"/>"), styles: styles))
        #expect(T.texts(document) == ["Capítulo", "El cuerpo del texto va en su propio estilo.", "Y sigue en el mismo.", "Una cita", "[rule]", "ls -la\ncd .."])
        #expect(T.paragraphs(document).map(\.type) == [.heading1, .paragraph, .paragraph, .quote, .code])
        #expect(T.paragraphs(document).allSatisfy { $0.look.isEmpty && $0.rich.isEmpty })
        #expect(document.setup.style(.body).line == 1.15 && document.setup.style(.body).size == 12 && document.setup.style(.body).face.isSerif)
    }

    @Test func headingsAreKnownInAnyLanguage() {
        for (name, role) in [("heading 1", PaperRole.heading1), ("Título 1", .heading1), ("Titre 2", .heading2), ("Überschrift 3", .heading3), ("Titolo 1", .heading1), ("Kop 2", .heading2), ("Rubrik 1", .heading1), ("Nagłówek 2", .heading2), ("Заголовок 1", .heading1), ("标题 1", .heading1), ("見出し 2", .heading2),
                             ("Heading 6", .heading3), ("Title", .title), ("Título", .title), ("Puesto", .title), ("Titre", .title), ("Titel", .title), ("Subtítulo", .subtitle), ("Sous-titre", .subtitle), ("Untertitel", .subtitle), ("Cita", .quote), ("Cita destacada", .quote), ("Intense Quote", .quote), ("Epígrafe", .caption), ("Descripción", .caption), ("Légende", .caption), ("HTML Preformatted", .code)] {
            #expect(DocxStyles.role(named: DocxStyles.plain(name)) == role, "\(name)")
        }
        for name in ["Normal", "Body Text", "Heading", "No Spacing", "toc 1", "Table 1", "List Paragraph", "Header"] { #expect(DocxStyles.role(named: DocxStyles.plain(name)) == nil, "\(name)") }
    }

    @Test func aStyleBasedOnAHeadingIsOneAndRoundsAreNoTrap() throws {
        let styles = T.spanish + "<w:style w:type=\"paragraph\" w:styleId=\"Mio\"><w:name w:val=\"Capítulo mío\"/><w:basedOn w:val=\"Ttulo1\"/></w:style><w:style w:type=\"paragraph\" w:styleId=\"A\"><w:name w:val=\"A\"/><w:basedOn w:val=\"B\"/></w:style><w:style w:type=\"paragraph\" w:styleId=\"B\"><w:name w:val=\"B\"/><w:basedOn w:val=\"A\"/></w:style>"
        let document = try read(T.file(T.p("Uno", "<w:pStyle w:val=\"Mio\"/>") + T.p("Dos", "<w:pStyle w:val=\"A\"/>") + T.p("Tres", "<w:outlineLvl w:val=\"1\"/>") + T.p("Cuatro", "<w:pStyle w:val=\"NoExiste\"/>"), styles: styles))
        #expect(T.paragraphs(document).map(\.type) == [.heading1, .paragraph, .heading2, .paragraph])
    }

    @Test func bigBoldLinesAreHeadingsWhenThereAreNone() throws {
        let body = T.p("Mi trabajo", run: "<w:b/><w:sz w:val=\"36\"/>") + T.p("Un texto normal, con todas sus palabras.") + T.p("Una parte", run: "<w:b/><w:sz w:val=\"28\"/>") + T.p("Más texto normal de los que hacen bulto.") + T.p("Importante", run: "<w:b/>") + T.p("Grande pero fina", run: "<w:sz w:val=\"36\"/>")
        let paragraphs = T.paragraphs(try read(T.file(body, styles: T.spanish)))
        #expect(paragraphs.map(\.type) == [.heading1, .paragraph, .heading2, .paragraph, .paragraph, .paragraph])
        #expect(paragraphs[0].rich.isEmpty && paragraphs[0].look.isEmpty && marks(paragraphs[4]) == ["Importante"])
        // With headings of its own, a big bold line is only that.
        let own = T.paragraphs(try read(T.file(T.p("Uno", "<w:pStyle w:val=\"Ttulo1\"/>") + body, styles: T.spanish)))
        #expect(own[1].type == .paragraph && own[1].rich.runs.first?.marks == TextMarks.bold.with(size: 18))
    }

    // MARK: Lists

    @Test func listsAreListsAndTheirNumbersAreWords() throws {
        let i = Self.item
        func shapes(_ body: String) throws -> [String] { T.paragraphs(try read(T.spanishFile(body, numbering: Self.numbering))).map { "\($0.type.rawValue.prefix(2))\($0.indent) \($0.text)" } }
        // Options in a list of their own, further in: inside their question.
        let found1 = try shapes(i("Q1", 2, 0, "") + i("a", 3, 0, "") + i("b", 3, 0, "") + i("Q2", 2, 0, "") + i("c", 7, 0, ""))
        #expect(found1 == ["nu0 Q1", "nu1 a", "nu1 b", "nu0 Q2", "nu1 c"])
        // A line between two items goes with the first one, so that the count goes on.
        let found2 = try shapes(i("Uno", 2, 0, "") + T.p("Que es así.") + i("Dos", 2, 0, "") + T.p("Fin."))
        #expect(found2 == ["nu0 Uno", "pa1 Que es así.", "nu0 Dos", "pa0 Fin."])
        // After a heading there's no way to go on counting: the number stays as words.
        let found3 = try shapes(i("Uno", 2, 0, "") + T.p("Parte", "<w:pStyle w:val=\"Ttulo1\"/>") + i("Dos", 2, 0, "") + i("Tres", 2, 0, "") + i("Otra", 6, 0, ""))
        #expect(found3 == ["nu0 Uno", "he0 Parte", "pa0 2. Dos", "pa0 3. Tres", "nu0 Otra"])
        // Numbered headings have theirs in the text, by the style that names the list.
        let styles = T.spanish.replacingOccurrences(of: "<w:keepNext/><w:keepLines/>", with: "<w:keepNext/><w:numPr><w:numId w:val=\"4\"/></w:numPr>").replacingOccurrences(of: "<w:pPr><w:keepNext/><w:spacing w:before=\"40\"", with: "<w:pPr><w:keepNext/><w:numPr><w:numId w:val=\"4\"/></w:numPr><w:spacing w:before=\"40\"")
        let h = { (text: String, level: Int) in T.p(text, "<w:pStyle w:val=\"Ttulo\(level)\"/>") }
        let numbered = try read(T.file(h("Uno", 1) + h("Dentro", 2) + h("Más", 2) + h("Dos", 1) + h("Otro", 2) + T.p("Sin número", "<w:pStyle w:val=\"Ttulo1\"/><w:numPr><w:numId w:val=\"0\"/></w:numPr>"), styles: styles, numbering: Self.numbering))
        #expect(T.texts(numbered) == ["1 Uno", "1.1 Dentro", "1.2 Más", "2 Dos", "2.1 Otro", "Sin número"])
    }

    @Test func boxesToTick() throws {
        let box = { (isOn: Int) in "<w:sdt><w:sdtPr><w:rPr><w:rFonts w:ascii=\"MS Gothic\"/></w:rPr><w:id w:val=\"-123\"/><w14:checkbox><w14:checked w14:val=\"\(isOn)\"/><w14:checkedState w14:val=\"2612\" w14:font=\"MS Gothic\"/></w14:checkbox></w:sdtPr><w:sdtContent><w:r><w:t>\(isOn == 1 ? "☒" : "☐")</w:t></w:r></w:sdtContent></w:sdt>" }
        let text = { (words: String) in "<w:r><w:t xml:space=\"preserve\">\(words)</w:t></w:r>" }
        let legacy = "<w:p><w:r><w:fldChar w:fldCharType=\"begin\"><w:ffData><w:name w:val=\"Casilla1\"/><w:checkBox><w:sizeAuto/><w:default w:val=\"1\"/></w:checkBox></w:ffData></w:fldChar></w:r><w:r><w:instrText xml:space=\"preserve\"> FORMCHECKBOX </w:instrText></w:r><w:r><w:fldChar w:fldCharType=\"end\"/></w:r>\(text(" Vieja"))</w:p>"
        let body = "<w:p>\(box(1))\(text(" Hecho"))</w:p><w:p>\(box(0))<w:r><w:tab/></w:r>\(text("Por hacer"))</w:p>" + T.p("☑ Con letras") + T.p("☐\u{A0}Sin marcar") + "<w:p>\(text("Sí "))\(box(1))\(text(" No "))\(box(0))</w:p>" + Self.item("De lista", 5) + legacy
        let paragraphs = T.paragraphs(try read(T.spanishFile(body, numbering: Self.numbering)))
        #expect(paragraphs.map(\.text) == ["Hecho", "Por hacer", "Con letras", "Sin marcar", "Sí ☑ No ☐", "De lista", "Vieja"])
        #expect(paragraphs.map(\.type) == [.todo, .todo, .todo, .todo, .paragraph, .todo, .todo])
        #expect(paragraphs.map(\.isChecked) == [true, false, true, false, false, false, true])
    }

    // MARK: Runs

    @Test func changesAreTakenAsAccepted() throws {
        let del = { (text: String) in "<w:del w:id=\"1\" w:author=\"A\"><w:r><w:delText xml:space=\"preserve\">\(text)</w:delText></w:r></w:del>" }, r = { (text: String) in "<w:r><w:t xml:space=\"preserve\">\(text)</w:t></w:r>" }
        let body = "<w:p>\(r("Era "))\(del("malo"))<w:ins w:id=\"2\"><w:r><w:t>bueno</w:t></w:r></w:ins><w:moveFrom w:id=\"3\">\(r("ido"))</w:moveFrom><w:moveTo w:id=\"4\">\(r(", llegado"))</w:moveTo></w:p>"
            + "<w:p><w:pPr><w:rPr><w:del w:id=\"5\"/></w:rPr></w:pPr>\(r("Uno "))</w:p><w:p>\(r("y dos"))</w:p>" + "<w:p><w:pPr><w:rPr><w:del w:id=\"6\"/></w:rPr></w:pPr>\(del("Entero"))</w:p><w:ins w:id=\"9\">\(T.p("Nuevo"))</w:ins>"
            + "<w:tbl><w:tr><w:tc><w:p>\(r("a"))</w:p></w:tc><w:tc><w:p>\(r("b"))</w:p></w:tc></w:tr><w:tr><w:trPr><w:del w:id=\"7\"/></w:trPr><w:tc><w:p>\(del("c"))</w:p></w:tc><w:tc><w:p/></w:tc></w:tr></w:tbl>"
        let document = try read(T.file(body))
        #expect(document.parts == ["Era bueno, llegado", "Uno y dos", "Nuevo"].map { .paragraph(PaperParagraph(.paragraph, $0)) } + [.table(TableContent(rows: [["a", "b"]], hasHeaderRow: false))])
    }

    @Test func fieldsKeepWhatTheySay() throws {
        let f = { (code: String, result: String) in "<w:r><w:fldChar w:fldCharType=\"begin\"/></w:r><w:r><w:instrText xml:space=\"preserve\"> \(code.prefix(3))</w:instrText></w:r><w:r><w:instrText>\(code.dropFirst(3)) </w:instrText></w:r><w:r><w:fldChar w:fldCharType=\"separate\"/></w:r>\(result)<w:r><w:fldChar w:fldCharType=\"end\"/></w:r>" }, r = { (text: String) in "<w:r><w:t xml:space=\"preserve\">\(text)</w:t></w:r>" }
        let body = "<w:p>\(r("Figura "))<w:fldSimple w:instr=\" SEQ Figura \\* ARABIC \">\(r("3"))</w:fldSimple>\(r(", ver "))\(f("HYPERLINK \"https://a.es/x\"", r("aquí")))\(r(", "))\(f("REF _Ref1 \\h", r("la ") + f("PAGEREF _x", r("7"))))\(r(" y ")) \(f("HYPERLINK \\l \"dentro\"", r("abajo")))</w:p>"
            + "<w:p>\(r("Escribe a "))<w:hyperlink r:id=\"m\">\(r("Ana"))</w:hyperlink>\(r(" o mira "))<w:hyperlink r:id=\"w\">\(r("www.a.es"))</w:hyperlink>\(r(" o "))<w:hyperlink w:anchor=\"x\">\(r("esto"))</w:hyperlink></w:p>"
            + "<w:p>\(r("A"))<w:r><w:noBreakHyphen/><w:t>B</w:t><w:softHyphen/><w:t>C</w:t><w:tab/><w:t>D</w:t><w:br/><w:t>E</w:t><w:cr/><w:t>F</w:t><w:sym w:font=\"Wingdings\" w:char=\"F0FC\"/><w:sym w:font=\"Symbol\" w:char=\"F061\"/><w:sym w:font=\"Wingdings\" w:char=\"F0E0\"/></w:r><w:r><w:rPr><w:rFonts w:ascii=\"Symbol\" w:hAnsi=\"Symbol\"/></w:rPr><w:t>\u{F062}</w:t></w:r></w:p>"
        let document = try read(T.file(body, links: [("m", "hyperlink", "mailto:ana@a.es?subject=Hola"), ("w", "hyperlink", "http://www.a.es/")]))
        #expect(T.texts(document) == ["Figura 3, ver aquí (https://a.es/x), la 7 y abajo", "Escribe a Ana (ana@a.es) o mira www.a.es o esto", "A\u{2011}B\u{AD}C\tD\nE\nF✓α→β"])
    }

    @Test func aTableOfContentsIsOnePart() throws {
        let r = { (text: String) in "<w:r><w:t xml:space=\"preserve\">\(text)</w:t></w:r>" }, begin = "<w:r><w:fldChar w:fldCharType=\"begin\"/></w:r><w:r><w:instrText xml:space=\"preserve\"> TOC \\o \"1-3\" \\h \\z \\u </w:instrText></w:r><w:r><w:fldChar w:fldCharType=\"separate\"/></w:r>"
        let line = { (text: String, start: String) in "<w:p><w:pPr><w:pStyle w:val=\"TDC1\"/></w:pPr>\(start)<w:hyperlink w:anchor=\"_Toc1\"><w:r><w:t>\(text)</w:t></w:r><w:r><w:tab/></w:r><w:r><w:fldChar w:fldCharType=\"begin\"/></w:r><w:r><w:instrText> PAGEREF _Toc1 \\h </w:instrText></w:r><w:r><w:fldChar w:fldCharType=\"separate\"/></w:r>\(r("2"))<w:r><w:fldChar w:fldCharType=\"end\"/></w:r></w:hyperlink></w:p>" }
        let end = "<w:p><w:r><w:fldChar w:fldCharType=\"end\"/></w:r></w:p>", styles = T.spanish + "<w:style w:type=\"paragraph\" w:styleId=\"TtuloTDC\"><w:name w:val=\"TOC Heading\"/><w:basedOn w:val=\"Ttulo1\"/><w:pPr><w:outlineLvl w:val=\"9\"/></w:pPr></w:style>"
        let lines = line("Uno", begin) + line("Dos", "") + end
        let boxed = "<w:sdt><w:sdtPr><w:docPartObj><w:docPartGallery w:val=\"Table of Contents\"/><w:docPartUnique/></w:docPartObj></w:sdtPr><w:sdtContent>\(T.p("Contenido", "<w:pStyle w:val=\"TtuloTDC\"/>"))\(lines)</w:sdtContent></w:sdt>"
        for (body, before) in [(lines, [String]()), (boxed, ["Contenido"])] {
            let document = try read(T.file(body + T.p("Uno", "<w:pStyle w:val=\"Ttulo1\"/>") + T.p("Texto"), styles: styles))
            #expect(T.texts(document) == before + ["[contents]", "Uno", "Texto"])
            #expect(T.paragraphs(document).map(\.type).suffix(2) == [.heading1, .paragraph] && T.paragraphs(document).filter { $0.text == "Contenido" }.allSatisfy { $0.type == .paragraph })
        }
        // One that somebody left open doesn't take the document with it.
        #expect(T.texts(try read(T.file(line("Uno", begin) + T.p("Uno", "<w:pStyle w:val=\"Ttulo1\"/>") + T.p("Texto"), styles: styles))) == ["[contents]", "Uno", "Texto"])
    }

    @Test func textBoxesAreReadOnce() throws {
        let inside = "<w:txbxContent>\(T.p("En la caja"))</w:txbxContent>"
        let body = "<w:p><w:r><w:t>Antes</w:t></w:r><w:r><mc:AlternateContent><mc:Choice Requires=\"wps\"><w:drawing><wp:anchor><wp:extent cx=\"100\" cy=\"100\"/><wp:docPr id=\"1\" name=\"Cuadro\"/><a:graphic><a:graphicData uri=\"x\"><wps:wsp><wps:txbx>\(inside)</wps:txbx></wps:wsp></a:graphicData></a:graphic></wp:anchor></w:drawing></mc:Choice><mc:Fallback><w:pict><v:shape style=\"width:1pt\"><v:textbox>\(inside)</v:textbox></v:shape></w:pict></mc:Fallback></mc:AlternateContent></w:r></w:p>"
            + "<w:p><w:r><mc:AlternateContent><mc:Choice Requires=\"w16se\"/><mc:Fallback><w:t>😊</w:t></mc:Fallback></mc:AlternateContent></w:r><w:r><w:t xml:space=\"preserve\"> bien</w:t></w:r></w:p>"
            + "<w:p><w:r><w:pict><v:rect style=\"width:0;height:1.5pt\" o:hralign=\"center\" o:hrstd=\"t\" o:hr=\"t\"/></w:pict></w:r></w:p>" + "<w:sdt><w:sdtPr/><w:sdtContent><w:sdt><w:sdtContent>\(T.p("Muy adentro"))</w:sdtContent></w:sdt></w:sdtContent></w:sdt>"
        #expect(T.texts(try read(T.file(body))) == ["Antes", "En la caja", "😊 bien", "[rule]", "Muy adentro"])
    }

    @Test func pagesBreakWhereTheyBreak() throws {
        let br = "<w:r><w:br w:type=\"page\"/></w:r>"
        let body = T.p("Portada") + "<w:p>\(br)</w:p>" + T.p("Dos") + "<w:p><w:r><w:t>Antes</w:t></w:r>\(br)<w:r><w:t>Después</w:t></w:r></w:p>" + "<w:p>\(br)</w:p><w:tbl><w:tr><w:tc>\(T.p("a"))</w:tc><w:tc>\(T.p("b"))</w:tc></w:tr></w:tbl>"
        let document = try read(T.file(body))
        #expect(T.texts(document) == ["Portada", "Dos", "Antes", "Después", "", "[table]"])
        #expect(T.paragraphs(document).map { $0.look.breaksPage == true } == [false, true, false, true, true])
    }

    // MARK: Tables

    @Test func tablesBecomePlainOnes() throws {
        func cell(_ inside: String, _ facts: String = "") -> String { "<w:tc><w:tcPr>\(facts)</w:tcPr>\(inside)</w:tc>" }
        let bold = "<w:b/>"
        let merged = "<w:tbl><w:tblPr><w:tblStyle w:val=\"Tablaconcuadrcula\"/><w:tblLook w:val=\"04A0\" w:firstRow=\"1\" w:firstColumn=\"1\"/></w:tblPr><w:tr>\(cell(T.p("Ancha", run: bold), "<w:gridSpan w:val=\"2\"/>"))\(cell(T.p("C", run: bold)))</w:tr><w:tr>\(cell(T.p("Alta"), "<w:vMerge w:val=\"restart\"/>"))\(cell(T.p("1") + T.p("2")))\(cell("<w:tbl><w:tr>\(cell(T.p("x")))\(cell(T.p("y")))</w:tr></w:tbl><w:p/>"))</w:tr><w:tr>\(cell("<w:p/>", "<w:vMerge/>"))\(cell(Self.item("punto", 1)))\(cell("<w:p/>"))</w:tr></w:tbl>"
        let styled = "<w:tbl><w:tblPr><w:tblStyle w:val=\"Tabladelista\"/><w:tblLook w:val=\"0420\"/></w:tblPr><w:tr>\(cell(T.p("A")))\(cell(T.p("B")))</w:tr><w:tr>\(cell(T.p("1")))\(cell(T.p("2")))</w:tr></w:tbl>"
        let plain = styled.replacingOccurrences(of: "Tabladelista", with: "Tablaconcuadrcula")
        let document = try read(T.spanishFile(merged + "<w:p/>" + styled + "<w:p/>" + plain, numbering: Self.numbering))
        let tables = document.parts.compactMap { if case .table(let table) = $0 { table } else { nil } }
        #expect(tables == [TableContent(rows: [["Ancha", "", "C"], ["Alta", "1\n2", "x · y"], ["", "• punto", ""]], hasHeaderRow: true), TableContent(rows: [["A", "B"], ["1", "2"]], hasHeaderRow: true), TableContent(rows: [["A", "B"], ["1", "2"]], hasHeaderRow: false)])
    }

    @Test func aLongTableGoesOnInOthersAndABoxIsACallout() throws {
        let row = { (text: String, facts: String) in "<w:tr><w:trPr>\(facts)</w:trPr><w:tc>\(T.p(text))</w:tc><w:tc>\(T.p("x"))</w:tc></w:tr>" }
        let long = "<w:tbl>\(row("Cabeza", "<w:tblHeader/>"))\((1...450).map { row("\($0)", "") }.joined())</w:tbl>"
        let wide = "<w:tbl><w:tr>\((1...45).map { "<w:tc>\(T.p("\($0)"))</w:tc>" }.joined())</w:tr></w:tbl>"
        let box = "<w:tbl><w:tr><w:tc><w:tcPr><w:shd w:val=\"clear\" w:fill=\"FFF2CC\"/></w:tcPr>\(T.p("Ojo", run: "<w:b/>"))\(T.p("Con esto."))</w:tc></w:tr></w:tbl>"
        let document = try read(T.file(long + "<w:p/>" + wide + "<w:p/>" + box + T.p("Sombreado", "<w:shd w:val=\"clear\" w:color=\"auto\" w:fill=\"DEEAF6\"/>")))
        let tables = document.parts.compactMap { if case .table(let table) = $0 { table } else { nil } }
        #expect(tables.map(\.rowCount) == [200, 200, 53, 1, 1, 1] && tables.map(\.columnCount) == [2, 2, 2, 20, 20, 5])
        #expect(tables.prefix(3).allSatisfy { $0[0, 0] == "Cabeza" && $0.hasHeaderRow } && tables[1][1, 0] == "200" && tables[2][52, 0] == "450" && tables[5][0, 4] == "45")
        let boxes = T.paragraphs(document).filter { $0.type == .callout }
        #expect(boxes.map(\.text) == ["Ojo\nCon esto.", "Sombreado"] && marks(boxes[0]) == ["Ojo"])
    }

    // MARK: Pictures

    @Test func picturesOfEveryKind() throws {
        func drawing(_ id: String, _ cx: Int, _ cy: Int, _ descr: String, isAnchored: Bool = false) -> String {
            let inside = "<wp:extent cx=\"\(cx)\" cy=\"\(cy)\"/><wp:docPr id=\"1\" name=\"Imagen 1\" descr=\"\(descr)\"/><a:graphic><a:graphicData uri=\"p\"><pic:pic><pic:nvPicPr><pic:cNvPr id=\"0\" name=\"a.png\"/></pic:nvPicPr><pic:blipFill><a:blip r:embed=\"\(id)\"/></pic:blipFill></pic:pic></a:graphicData></a:graphic>"
            return "<w:r><w:drawing>" + (isAnchored ? "<wp:anchor behindDoc=\"0\"><wp:positionH relativeFrom=\"column\"><wp:align>right</wp:align></wp:positionH>\(inside)</wp:anchor>" : "<wp:inline>\(inside)</wp:inline>") + "</w:drawing></w:r>"
        }
        let png = T.png(200, 100), jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0, 4, 1, 1, 0xFF, 0xC0, 0, 11, 8, 0, 60, 0, 90, 3, 1, 1, 1, 1, 1, 1, 0xFF, 0xD9])
        let text = { (words: String) in "<w:r><w:t xml:space=\"preserve\">\(words)</w:t></w:r>" }
        let body = "<w:p><w:pPr><w:jc w:val=\"center\"/></w:pPr>\(drawing("p", 1_905_000, 952_500, "Un cuadro"))</w:p>" + "<w:p>\(text("Una frase con "))\(drawing("j", 2_867_025, 1_911_350, ""))\(text("una foto en medio."))</w:p>" + "<w:p>\(drawing("p", 952_500, 476_250, "", isAnchored: true))</w:p>"
            + "<w:p>\(drawing("e", 1000, 1000, "Un gráfico viejo"))</w:p>" + "<w:p><w:r><w:pict><v:shape id=\"x\" style=\"width:75pt;height:37.5pt\" alt=\"Vieja\"><v:imagedata r:id=\"p\" o:title=\"t\"/></v:shape></w:pict></w:r></w:p>"
        let document = try read(T.file(body + "<w:sectPr><w:pgSz w:w=\"11906\" w:h=\"16838\"/><w:pgMar w:top=\"1440\" w:right=\"1440\" w:bottom=\"1440\" w:left=\"1440\"/></w:sectPr>", links: [("p", "image", "media/a.png"), ("j", "image", "media/b.jpg"), ("e", "image", "media/c.emf")], more: ["word/media/a.png": png, "word/media/b.jpg": jpeg, "word/media/c.emf": Data([1, 0, 0, 0, 5, 5])]))
        let expected: [PaperPart] = [
            .picture(PaperPicture(data: png, mime: "image/png", width: 200, height: 100, align: .center, words: "Un cuadro")),
            .paragraph(PaperParagraph(.paragraph, "Una frase con una foto en medio.")),
            .picture(PaperPicture(data: jpeg, mime: "image/jpeg", width: 90, height: 60, share: 0.5002, align: .left)),
            .picture(PaperPicture(data: png, mime: "image/png", width: 200, height: 100, share: 0.1662, align: .right)),
            .paragraph(PaperParagraph(.paragraph, "Un gráfico viejo", look: ParagraphLook(align: .center))),
            .picture(PaperPicture(data: png, mime: "image/png", width: 200, height: 100, share: 0.1662, align: .left, words: "Vieja")),
        ]
        #expect(document.parts.count == expected.count)
        for (found, one) in zip(document.parts, expected) { #expect(found == one) }
    }

    // MARK: Formulas

    @Test func formulasBecomeLatex() throws {
        func r(_ text: String) -> String { "<m:r><w:rPr><w:rFonts w:ascii=\"Cambria Math\"/></w:rPr><m:t>\(text)</m:t></m:r>" }
        func e(_ inside: String, _ name: String = "e") -> String { "<m:\(name)>\(inside)</m:\(name)>" }
        let root = "<m:rad><m:radPr><m:degHide m:val=\"1\"/></m:radPr><m:deg/>\(e("<m:sSup>\(e(r("b")))\(e(r("2"), "sup"))</m:sSup>" + r("-4ac")))</m:rad>"
        let cases: [(String, String, String)] = [
            (r("x=") + "<m:f>\(e(r("-b±") + root, "num"))\(e(r("2a"), "den"))</m:f>", "x=\\frac{-b\\pm\\sqrt{b^2-4ac}}{2a}", "x=(-b±√(b²-4ac))/2a"),
            ("<m:nary><m:naryPr><m:chr m:val=\"∑\"/><m:limLoc m:val=\"undOvr\"/></m:naryPr>\(e(r("i=1"), "sub"))\(e(r("n"), "sup"))\(e("<m:sSub>\(e(r("a")))\(e(r("i"), "sub"))</m:sSub>"))</m:nary>", "\\sum_{i=1}^n a_i", "∑ᵢ₌₁ⁿ aᵢ"),
            ("<m:nary>\(e(r("0"), "sub"))\(e(r("∞"), "sup"))\(e("<m:sSup>\(e(r("e")))\(e(r("-x"), "sup"))</m:sSup>" + r("dx")))</m:nary>", "\\int_0^{\\infty} e^{-x}dx", "∫₀^∞ e⁻ˣdx"),
            ("<m:d><m:dPr><m:begChr m:val=\"[\"/><m:endChr m:val=\"]\"/></m:dPr>\(e("<m:m><m:mr>\(e(r("1")))\(e(r("0")))</m:mr><m:mr>\(e(r("0")))\(e(r("1")))</m:mr></m:m>"))</m:d>", "\\begin{bmatrix} 1 & 0 \\\\ 0 & 1 \\end{bmatrix}", "[[1, 0; 0, 1]]"),
            (r("𝛼𝛽≤𝑥") + "<m:rad>\(e(r("3"), "deg"))\(e(r("y")))</m:rad>", "\\alpha\\beta\\leq x\\sqrt[3]{y}", "αβ≤x³√y"),
            ("<m:func>\(e("<m:limLow>\(e(r("lim")))\(e(r("x→0"), "lim"))</m:limLow>", "fName"))\(e("<m:f>\(e("<m:func>\(e(r("sin"), "fName"))\(e(r("x")))</m:func>", "num"))\(e(r("x"), "den"))</m:f>"))</m:func>", "\\lim_{x\\to0} \\frac{\\sin x}{x}", "lim_(x→0) (sin x)/x"),
            ("<m:d>\(e(r("a+b")))</m:d><m:acc><m:accPr><m:chr m:val=\"\u{20D7}\"/></m:accPr>\(e(r("v")))</m:acc>", "(a+b)\\vec{v}", "(a+b)v\u{20D7}"),
        ]
        for (xml, latex, plain) in cases {
            let alone = T.texts(try read(T.file("<w:p><m:oMathPara><m:oMath>\(xml)</m:oMath></m:oMathPara></w:p>")))
            #expect(alone == ["[\(latex)]"])
            let inline = T.texts(try read(T.file("<w:p><w:r><w:t xml:space=\"preserve\">Sea </w:t></w:r><m:oMath>\(xml)</m:oMath><w:r><w:t>.</w:t></w:r></w:p>")))
            #expect(inline == ["Sea \(plain)."])
        }
        #expect(try read(T.file("<w:p><m:oMath>\(r("a"))</m:oMath><w:r><w:tab/><w:t>(2.1)</w:t></w:r></w:p>")).parts == [.equation("a \\qquad (2.1)", nil)])
        // With its number in a table around both, and one among other cells.
        let framed = try read(T.file("<w:tbl><w:tr><w:tc><w:p/></w:tc><w:tc><w:p><m:oMathPara><m:oMath>\(r("π"))</m:oMath></m:oMathPara></w:p></w:tc><w:tc>\(T.p("(3)"))</w:tc></w:tr></w:tbl><w:tbl><w:tr><w:tc>\(T.p("Área"))</w:tc><w:tc><w:p><m:oMath>\(r("π"))<m:sSup>\(e(r("r")))\(e(r("2"), "sup"))</m:sSup></m:oMath></w:p></w:tc></w:tr></w:tbl>"))
        #expect(framed.parts == [.equation("\\pi \\qquad (3)", nil), .table(TableContent(rows: [["Área", "πr²"]], hasHeaderRow: false))])
    }

    // MARK: Notes, headers and sheets

    @Test func notesGoAtTheEnd() throws {
        let note = { (kind: String, id: Int) in "<w:r><w:rPr><w:rStyle w:val=\"Refdenotaalpie\"/></w:rPr><w:\(kind)Reference w:id=\"\(id)\"/></w:r>" }
        let body = "<w:p><w:r><w:t>Uno</w:t></w:r>\(note("footnote", 2))<w:r><w:t xml:space=\"preserve\"> y dos</w:t></w:r>\(note("endnote", 5))</w:p>"
        let notes = { (kind: String, id: Int, text: String) in Data("<w:\(kind)s \(T.spaces)><w:\(kind) w:type=\"separator\" w:id=\"-1\"><w:p><w:r><w:separator/></w:r></w:p></w:\(kind)><w:\(kind) w:id=\"\(id)\"><w:p><w:r><w:\(kind)Ref/></w:r><w:r><w:t xml:space=\"preserve\"> \(text)</w:t></w:r></w:p></w:\(kind)></w:\(kind)s>".utf8) }
        let document = try read(T.spanishFile(body, links: [("n", "footnotes", "footnotes.xml"), ("m", "endnotes", "endnotes.xml")], more: ["word/footnotes.xml": notes("footnote", 2, "Al pie."), "word/endnotes.xml": notes("endnote", 5, "Al final.")]))
        #expect(T.texts(document) == ["Uno1 y dos2", "[rule]", "1 Al pie.", "2 Al final."])
        for paragraph in T.paragraphs(document) { #expect(paragraph.rich.runs.allSatisfy { $0.marks == .superscript && $0.length == 1 } && !paragraph.rich.isEmpty) }
    }

    @Test func headersAndTheirNumbers() throws {
        let page = "<w:r><w:fldChar w:fldCharType=\"begin\"/></w:r><w:r><w:instrText>PAGE   \\* MERGEFORMAT</w:instrText></w:r><w:r><w:fldChar w:fldCharType=\"separate\"/></w:r><w:r><w:t>2</w:t></w:r><w:r><w:fldChar w:fldCharType=\"end\"/></w:r>"
        func part(_ kind: String, _ inside: String) -> Data { Data("<w:\(kind) \(T.spaces)>\(inside)</w:\(kind)>".utf8) }
        let section = { (more: String) in "<w:sectPr><w:headerReference w:type=\"default\" r:id=\"h\"/><w:footerReference w:type=\"default\" r:id=\"f\"/><w:footerReference w:type=\"first\" r:id=\"g\"/><w:pgSz w:w=\"16838\" w:h=\"11906\" w:orient=\"landscape\"/><w:pgMar w:top=\"-1440\" w:right=\"720\" w:bottom=\"1440\" w:left=\"720\"/>\(more)</w:sectPr>" }
        let numbered = "<w:sdt><w:sdtPr><w:docPartObj><w:docPartGallery w:val=\"Page Numbers (Bottom of Page)\"/></w:docPartObj></w:sdtPr><w:sdtContent><w:p><w:pPr><w:jc w:val=\"right\"/></w:pPr><w:r><w:t xml:space=\"preserve\">Página </w:t></w:r>\(page)<w:r><w:t xml:space=\"preserve\"> de </w:t></w:r><w:fldSimple w:instr=\" NUMPAGES \"><w:r><w:t>9</w:t></w:r></w:fldSimple></w:p></w:sdtContent></w:sdt>"
        let links = [(id: "h", type: "header", target: "header1.xml"), (id: "f", type: "footer", target: "footer1.xml"), (id: "g", type: "footer", target: "footer2.xml")]
        func read(_ header: String, _ footer: String, _ more: String = "") throws -> PaperSetup { try self.read(T.file(T.p("Hola") + section(more), links: links, more: ["word/header1.xml": part("hdr", header), "word/footer1.xml": part("ftr", footer), "word/footer2.xml": part("ftr", T.p("Otra cosa"))])).setup }
        let first = try read(T.p("Informe anual"), numbered, "<w:titlePg/>")
        #expect(first.header == "Informe anual" && first.footer.isEmpty && first.number == .footerRight && first.skipsFirst)
        #expect(first.size == .a4 && first.isLandscape && first.margins == PaperMargins(top: 72, bottom: 72, left: 36, right: 36))
        let second = try read("<w:p><w:r><w:t>Notas</w:t></w:r><w:r><w:tab/></w:r><w:r><w:t>2026</w:t></w:r><w:r><w:tab/></w:r>\(page)</w:p>", "<w:p/>")
        #expect(second.header == "Notas · 2026" && second.number == .headerRight && !second.skipsFirst && second.footer.isEmpty)
        #expect(try read("<w:p/>", "<w:p><w:pPr><w:jc w:val=\"center\"/></w:pPr><w:r><w:t>- </w:t></w:r>\(page)<w:r><w:t> -</w:t></w:r></w:p>").number == .footerCenter)
        #expect(try read("<w:p/>", "<w:p><w:r><w:tab/></w:r>\(page)</w:p>").number == .footerCenter)
    }

    @Test func theSheetIsTheOneOfMostOfTheDocument() throws {
        let cover = "<w:p><w:pPr><w:sectPr><w:pgSz w:w=\"16838\" w:h=\"11906\"/><w:pgMar w:top=\"0\" w:right=\"0\" w:bottom=\"0\" w:left=\"0\"/></w:sectPr></w:pPr><w:r><w:t>Portada</w:t></w:r></w:p>"
        let body = cover + (0..<9).map { T.p("\($0)") }.joined() + "<w:sectPr><w:pgSz w:w=\"12240\" w:h=\"20160\"/><w:pgMar w:top=\"1440\" w:right=\"1440\" w:bottom=\"1440\" w:left=\"1440\"/></w:sectPr>"
        let document = try read(T.file(body))
        #expect(document.setup.size == .legal && !document.setup.isLandscape && document.setup.margins == .normal && !document.setup.skipsFirst)
        #expect(T.paragraphs(document).map(\.look.breaksPage) == [nil, true] + Array(repeating: nil, count: 8))
        let same = body.replacingOccurrences(of: "<w:pgSz w:w=\"12240\"", with: "<w:type w:val=\"continuous\"/><w:pgSz w:w=\"12240\"")
        #expect(T.paragraphs(try read(T.file(same))).allSatisfy { $0.look.isEmpty })
    }

    @Test func otherNamesForTheSameThings() throws {
        // Strict files have other namespaces and units; some programs, other prefixes.
        let strict = T.file(T.p("Uno", "<w:spacing w:before=\"12pt\"/><w:jc w:val=\"end\"/>") + "<w:sectPr><w:pgSz w:w=\"21cm\" w:h=\"29.7cm\"/><w:pgMar w:top=\"1in\" w:right=\"72pt\" w:bottom=\"25.4mm\" w:left=\"2.54cm\"/></w:sectPr>")
        let document = try read(strict)
        #expect(document.setup.size == .a4 && document.setup.margins == .normal && T.paragraphs(document)[0].look.align == .right)
        var zip = ZipWriter(listsFolders: false)
        zip.add("_rels/.rels", text: "<ns0:Relationships xmlns:ns0=\"x\"><ns0:Relationship Id=\"a\" Type=\"http://purl.oclc.org/ooxml/officeDocument/relationships/officeDocument\" Target=\"/word/otro.xml\"/></ns0:Relationships>")
        zip.add("word/otro.xml", text: "<ns0:document xmlns:ns0=\"http://purl.oclc.org/ooxml/wordprocessingml/main\"><ns0:body><ns0:p><ns0:pPr><ns0:outlineLvl ns0:val=\"0\"/></ns0:pPr><ns0:r><ns0:t>Hola</ns0:t></ns0:r></ns0:p></ns0:body></ns0:document>")
        #expect(T.paragraphs(try read(zip.archive())).map(\.type) == [.heading1])
    }

    // MARK: Damage

    @Test func whatIsntADocumentIsSaidToBeSo() throws {
        let old = Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1] + Array(repeating: 0, count: 4096))
        var other = ZipWriter()
        other.add("hola.txt", text: "hola")
        for data in [Data(), Data("no".utf8), old, other.archive(), Workbook(sheets: [Sheet(name: "a")]).xlsx(), T.file("<w:p>").dropLast(40)] {
            #expect(throws: PaperDocument.FileProblem.notADocument) { try PaperDocument(docx: Data(data), inflate: T.inflate) }
        }
    }

    @Test func aHarmfulFileDoesNone() throws {
        let deep = { (open: String, close: String, count: Int) in String(repeating: open, count: count) + String(repeating: close, count: count) }
        for (open, close) in [("<w:sdt><w:sdtContent>", "</w:sdtContent></w:sdt>"), ("<w:tbl><w:tr><w:tc>", "</w:tc></w:tr></w:tbl>"), ("<w:p><w:r><w:pict><v:shape><v:textbox><w:txbxContent>", "</w:txbxContent></v:textbox></v:shape></w:pict></w:r></w:p>"), ("<w:p><m:oMath>" + deep("<m:e>", "", 40), deep("", "</m:e>", 40) + "</m:oMath></w:p>")] {
            #expect(T.texts(try read(T.file(T.p("a") + deep(open, close, 40_000) + T.p("b")))).last == "b")
            _ = try? read(T.file(T.p("a") + deep(open, close, 60)))
        }
        // Fields that never close, numbers past any measure, relationships to nowhere.
        let begin = "<w:r><w:fldChar w:fldCharType=\"begin\"/></w:r>"
        let odd = "<w:p>\(String(repeating: begin, count: 20_000))</w:p>" + T.p("sigue") + T.p("aún") + T.p("vive") + T.p("x", "<w:spacing w:before=\"99999999999999999999\" w:line=\"-5\"/><w:ind w:left=\"NaN\" w:hanging=\"inf\"/><w:numPr><w:ilvl w:val=\"99999999999\"/><w:numId w:val=\"77\"/></w:numPr><w:outlineLvl w:val=\"-3\"/>", run: "<w:sz w:val=\"1e300\"/><w:color w:val=\"zzzzzz\"/>")
            + "<w:tbl><w:tr><w:tc><w:tcPr><w:gridSpan w:val=\"2000000000\"/></w:tcPr>\(T.p("a"))</w:tc></w:tr></w:tbl><w:p><w:r><w:drawing><wp:inline><wp:extent cx=\"-9e99\" cy=\"nan\"/><a:graphic><a:graphicData><pic:pic><pic:blipFill><a:blip r:embed=\"no\"/></pic:blipFill></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p><w:sectPr><w:pgSz w:w=\"0\" w:h=\"-1\"/><w:pgMar w:left=\"1e9\"/></w:sectPr>"
        let document = try read(T.file(odd))
        #expect(T.texts(document).contains("vive"))
        // Thousands of lines of code, one after another, in a blink.
        let clock = ContinuousClock(), code = (0..<8_000).map { T.p("línea \($0)", run: "<w:rFonts w:ascii=\"Consolas\"/>") }.joined() + String(repeating: T.p("Un texto cualquiera, bastante más largo que todo lo demás de este documento."), count: 2_500)
        let took = try clock.measure { _ = try read(T.file(code)) }
        #expect(took < .seconds(30))
    }

    /// A file with some of its bytes changed opens or doesn't, and that's all.
    @Test func damagedFilesNeverCloseTheApp() throws {
        var seed: UInt64 = 7
        func random(_ most: Int) -> Int { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int(seed >> 33) % max(most, 1) }
        let whole = T.everything.docx()
        for turn in 0..<250 {
            var data = whole
            for _ in 0..<(1 + random(6)) { data[random(data.count)] = UInt8(random(256)) }
            if turn % 5 == 0 { data = data.prefix(random(data.count)) }
            // The places the archive says things are at, the ones that hurt most.
            if turn % 3 == 0 { for place in 0..<4 { data[max(0, data.count - 22 + random(22 - place))] = 0xFF } }
            _ = try? read(Data(data))
        }
        // An archive that says it has more than there is in the world.
        var zip = [UInt8](repeating: 0, count: 200)
        zip.replaceSubrange(0..<4, with: [0x50, 0x4B, 6, 6]); zip.replaceSubrange(32..<56, with: Array(repeating: 0xFF, count: 24))
        zip.replaceSubrange(158..<162, with: [0x50, 0x4B, 6, 7]); zip.replaceSubrange(178..<182, with: [0x50, 0x4B, 5, 6]); zip.replaceSubrange(188..<198, with: Array(repeating: 0xFF, count: 10))
        #expect(throws: PaperDocument.FileProblem.notADocument) { try read(Data(zip)) }
    }
}
