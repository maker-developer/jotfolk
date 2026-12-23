import Foundation

/// Writes a presentation as PowerPoint's: this file, the package with its themes, masters and
/// layouts; `PptxWriterSlides`, what's on each slide; `PptxWords`, text; `PptxCharts` and
/// `PptxMotion`, what they say.
///
/// PowerPoint takes nothing on trust: a part that isn't declared, a relationship that leads nowhere
/// or two children in the wrong order, and it offers to repair the file. So each element is written
/// here in the order its schema has.
final class PptxWriter {
    let deck: Presentation
    var setup: DeckSetup { deck.setup }

    /// In the order they were made, to be zipped at the end behind their list of types.
    private var parts: [(path: String, data: Data)] = []
    private var overrides: [(path: String, type: String)] = []
    private var extensions: [String: String] = ["rels": "application/vnd.openxmlformats-package.relationships+xml", "xml": "application/xml"]
    /// Each photo goes in once, however many slides have it.
    private var media: [Data: String] = [:]
    private(set) var chartCount = 0

    init(_ deck: Presentation) { self.deck = deck }

    /// What a part points at.
    struct Relations {
        private(set) var xml = ""
        private var count = 0
        private var known: [String: String] = [:]

        /// Answers the id to call it by.
        mutating func add(_ type: String, _ target: String) -> String {
            if let id = known[type + target] { return id }
            count += 1
            let id = "rId\(count)"
            known[type + target] = id
            xml += "<Relationship Id=\"\(id)\" Type=\"\(type.hasPrefix("http") ? type : OfficeXML.office + "/" + type)\" Target=\"\(target)\"/>"
            return id
        }
    }

    // MARK: The package

    func add(_ path: String, type: String, _ xml: String, _ relations: Relations = Relations()) {
        parts.append((path, Data((OfficeXML.head + xml).utf8)))
        overrides.append((path, type))
        guard !relations.xml.isEmpty else { return }
        let way = path.split(separator: "/").map(String.init)
        let file = (way.dropLast() + ["_rels", way[way.count - 1] + ".rels"]).joined(separator: "/")
        parts.append((file, Data((OfficeXML.head + "<Relationships xmlns=\"\(OfficeXML.package)/relationships\">\(relations.xml)</Relationships>").utf8)))
    }

    /// Keeps a photo and answers where it is, from a slide.
    func keep(_ picture: Data, mime: String) -> String {
        if let known = media[picture] { return known }
        let ext = mime == "image/heic" ? "heic" : OfficeXML.pictureExtension(mime)
        let name = "image\(media.count + 1).\(ext)"
        media[picture] = "../media/" + name
        extensions[ext] = mime
        parts.append(("ppt/media/" + name, picture))
        return "../media/" + name
    }

    /// Keeps a chart, with the workbook its numbers are changed in, and answers where it is, from a slide.
    func keep(_ chart: SlideChart, _ look: PptxCharts.Look) -> String {
        chartCount += 1
        let number = chartCount
        extensions["xlsx"] = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        parts.append(("ppt/embeddings/Microsoft_Excel_Sheet\(number).xlsx", PptxCharts.workbook(chart).xlsx()))
        var relations = Relations()
        let book = relations.add("package", "../embeddings/Microsoft_Excel_Sheet\(number).xlsx")
        add("ppt/charts/chart\(number).xml", type: "application/vnd.openxmlformats-officedocument.drawingml.chart+xml", PptxCharts.xml(chart, look, workbook: book), relations)
        return "../charts/chart\(number).xml"
    }

    private static let kind = "application/vnd.openxmlformats-officedocument.presentationml"

    func file() -> Data {
        let hasNotes = deck.pages.contains { !$0.slide.notes.isEmpty }
        var relations = Relations()

        // The plain slides and the covers have a master each: a theme has one set of colors, and
        // ours has two.
        let plain = SlideLayout.allCases.filter { !$0.isCover }, covers = SlideLayout.allCases.filter(\.isCover)
        // Masters and layouts are numbered together, from here up.
        var next = 2_147_483_648, places: [SlideLayout: Int] = [:], masters = ""
        for (index, layouts) in [plain, covers].enumerated() {
            let id = next
            next += 1
            var own = Relations(), list = ""
            for layout in layouts {
                let number = places.count + 1
                places[layout] = number
                list += "<p:sldLayoutId id=\"\(next)\" r:id=\"\(own.add("slideLayout", "../slideLayouts/slideLayout\(number).xml"))\"/>"
                next += 1
                var back = Relations()
                _ = back.add("slideMaster", "../slideMasters/slideMaster\(index + 1).xml")
                add("ppt/slideLayouts/slideLayout\(number).xml", type: Self.kind + ".slideLayout+xml", self.layout(layout), back)
            }
            _ = own.add("theme", "../theme/theme\(index + 1).xml")
            add("ppt/slideMasters/slideMaster\(index + 1).xml", type: Self.kind + ".slideMaster+xml", master(isCover: index == 1, layouts: list), own)
            add("ppt/theme/theme\(index + 1).xml", type: Self.theme, theme(Pptx.name(setup.theme) + (index == 1 ? " Covers" : ""), setup.palette(index == 1 ? .title : .content)))
            masters += "<p:sldMasterId id=\"\(id)\" r:id=\"\(relations.add("slideMaster", "slideMasters/slideMaster\(index + 1).xml"))\"/>"
        }

        var slides = ""
        let names = morphNames()
        for (index, page) in deck.pages.enumerated() {
            var own = Relations()
            _ = own.add("slideLayout", "../slideLayouts/slideLayout\(places[page.slide.layout] ?? 1).xml")
            if !page.slide.notes.isEmpty {
                _ = own.add("notesSlide", "../notesSlides/notesSlide\(index + 1).xml")
                var back = Relations()
                _ = back.add("notesMaster", "../notesMasters/notesMaster1.xml")
                _ = back.add("slide", "../slides/slide\(index + 1).xml")
                add("ppt/notesSlides/notesSlide\(index + 1).xml", type: Self.kind + ".notesSlide+xml", notes(page.slide.notes), back)
            }
            let xml = slide(page, number: index + 1, names: names[index], &own)
            add("ppt/slides/slide\(index + 1).xml", type: Self.kind + ".slide+xml", xml, own)
            slides += "<p:sldId id=\"\(256 + index)\" r:id=\"\(relations.add("slide", "slides/slide\(index + 1).xml"))\"/>"
        }

        var notesMaster = ""
        if hasNotes {
            var own = Relations()
            _ = own.add("theme", "../theme/theme3.xml")
            add("ppt/notesMasters/notesMaster1.xml", type: Self.kind + ".notesMaster+xml", self.notesMaster(), own)
            // Notes are printed: they're in ink on white, whatever the slides wear.
            add("ppt/theme/theme3.xml", type: Self.theme, theme("\(Pptx.brand) Notes", DeckTheme.swiss.palette))
            notesMaster = "<p:notesMasterIdLst><p:notesMasterId r:id=\"\(relations.add("notesMaster", "notesMasters/notesMaster1.xml"))\"/></p:notesMasterIdLst>"
        }
        _ = relations.add("presProps", "presProps.xml")
        _ = relations.add("viewProps", "viewProps.xml")
        _ = relations.add("theme", "theme/theme1.xml")
        _ = relations.add("tableStyles", "tableStyles.xml")
        add("ppt/presentation.xml", type: Self.kind + ".presentation.main+xml", "<p:presentation \(Pptx.names) saveSubsetFonts=\"1\" autoCompressPictures=\"0\">"
            + "<p:sldMasterIdLst>\(masters)</p:sldMasterIdLst>\(notesMaster)" + (slides.isEmpty ? "" : "<p:sldIdLst>\(slides)</p:sldIdLst>")
            + "<p:sldSz cx=\"\(Pptx.emu(setup.shape.width))\" cy=\"\(Pptx.emu(setup.shape.height))\"\(setup.shape == .classic ? " type=\"screen4x3\"" : "")/><p:notesSz cx=\"6858000\" cy=\"9144000\"/>"
            + "<p:defaultTextStyle>\(Self.plainLevels)</p:defaultTextStyle></p:presentation>", relations)
        add("ppt/presProps.xml", type: Self.kind + ".presProps+xml", "<p:presentationPr \(Pptx.names)/>")
        add("ppt/viewProps.xml", type: Self.kind + ".viewProps+xml", "<p:viewPr \(Pptx.names)><p:normalViewPr><p:restoredLeft sz=\"15620\"/><p:restoredTop sz=\"94660\"/></p:normalViewPr><p:notesTextViewPr><p:cViewPr><p:scale><a:sx n=\"1\" d=\"1\"/><a:sy n=\"1\" d=\"1\"/></p:scale><p:origin x=\"0\" y=\"0\"/></p:cViewPr></p:notesTextViewPr><p:gridSpacing cx=\"76200\" cy=\"76200\"/></p:viewPr>")
        add("ppt/tableStyles.xml", type: Self.kind + ".tableStyles+xml", "<a:tblStyleLst xmlns:a=\"\(OfficeXML.drawing)\" def=\"{5C22544A-7EE6-4342-B048-85BDC9FD1C3A}\"/>")
        properties()

        var zip = ZipWriter(listsFolders: false)
        zip.add("[Content_Types].xml", text: OfficeXML.head + "<Types xmlns=\"\(OfficeXML.package)/content-types\">"
            + extensions.sorted { $0.key < $1.key }.map { "<Default Extension=\"\($0.key)\" ContentType=\"\($0.value)\"/>" }.joined()
            + overrides.map { "<Override PartName=\"/\($0.path)\" ContentType=\"\($0.type)\"/>" }.joined() + "</Types>")
        for part in parts { zip.add(part.path, part.data) }
        return zip.archive()
    }

    /// Its name, how many slides it has and when it was made.
    private func properties() {
        let now = Date.now.formatted(.iso8601), kind = "application/vnd.openxmlformats"
        add("docProps/core.xml", type: kind + "-package.core-properties+xml", "<cp:coreProperties xmlns:cp=\"\(OfficeXML.package)/metadata/core-properties\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns:dcterms=\"http://purl.org/dc/terms/\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">"
            + "<dc:title>\(OfficeXML.escaped(deck.title))</dc:title><dcterms:created xsi:type=\"dcterms:W3CDTF\">\(now)</dcterms:created><dcterms:modified xsi:type=\"dcterms:W3CDTF\">\(now)</dcterms:modified></cp:coreProperties>")
        add("docProps/app.xml", type: kind + "-officedocument.extended-properties+xml", "<Properties xmlns=\"http://schemas.openxmlformats.org/officeDocument/2006/extended-properties\"><Application>Jotfolk</Application><PresentationFormat>\(setup.shape == .wide ? "Widescreen" : "On-screen Show (4:3)")</PresentationFormat><Slides>\(deck.pages.count)</Slides><Notes>\(deck.pages.count { !$0.slide.notes.isEmpty })</Notes><HiddenSlides>\(deck.pages.count { $0.slide.isHidden })</HiddenSlides></Properties>")
        var relations = Relations()
        _ = relations.add("officeDocument", "ppt/presentation.xml")
        _ = relations.add(OfficeXML.package + "/relationships/metadata/core-properties", "docProps/core.xml")
        _ = relations.add("extended-properties", "docProps/app.xml")
        parts.append(("_rels/.rels", Data((OfficeXML.head + "<Relationships xmlns=\"\(OfficeXML.package)/relationships\">\(relations.xml)</Relationships>").utf8)))
    }

    // MARK: Themes

    private static let theme = "application/vnd.openxmlformats-officedocument.theme+xml"

    /// A palette as a theme. A dark one has its own background in `lt1` and its ink in `dk1`, as
    /// Google's have, and its master maps them plainly. PowerPoint's keep the light one in `lt1` and
    /// turn the map round instead; it takes both, but Quick Look and what's built on it paint the
    /// background without asking the map, and a dark deck would come out light.
    private func theme(_ name: String, _ palette: DeckPalette) -> String {
        let colors: [(String, UInt32)] = [
            ("dk1", palette.ink), ("lt1", palette.background), ("dk2", palette.soft), ("lt2", palette.surface), ("accent1", palette.accent), ("accent2", palette.second), ("accent3", palette.third), ("accent4", palette.fourth),
            ("accent5", Pptx.mix(palette.accent, palette.second, 0.5)), ("accent6", Pptx.mix(palette.third, palette.fourth, 0.5)), ("hlink", palette.accent), ("folHlink", palette.soft),
        ]
        func font(_ tag: String, _ face: PaperFace) -> String { "<a:\(tag)><a:latin typeface=\"\(face.name)\"/><a:ea typeface=\"\"/><a:cs typeface=\"\"/></a:\(tag)>" }
        let own = "<a:schemeClr val=\"phClr\"/>", fill = "<a:solidFill>\(own)</a:solidFill>"
        let lines = [6350, 12700, 19050].map { "<a:ln w=\"\($0)\" cap=\"flat\" cmpd=\"sng\" algn=\"ctr\">\(fill)<a:prstDash val=\"solid\"/><a:miter lim=\"800000\"/></a:ln>" }.joined()
        return "<a:theme xmlns:a=\"\(OfficeXML.drawing)\" name=\"\(name)\"><a:themeElements><a:clrScheme name=\"\(name)\">"
            + colors.map { "<a:\($0.0)><a:srgbClr val=\"\(OfficeXML.hex($0.1))\"/></a:\($0.0)>" }.joined()
            + "</a:clrScheme><a:fontScheme name=\"\(name)\">\(font("majorFont", setup.theme.headFace))\(font("minorFont", setup.theme.bodyFace))</a:fontScheme><a:fmtScheme name=\"\(name)\">"
            + "<a:fillStyleLst>\(fill)\(fill)\(fill)</a:fillStyleLst><a:lnStyleLst>\(lines)</a:lnStyleLst><a:effectStyleLst>\(String(repeating: "<a:effectStyle><a:effectLst/></a:effectStyle>", count: 3))</a:effectStyleLst><a:bgFillStyleLst>\(fill)\(fill)\(fill)</a:bgFillStyleLst>"
            + "</a:fmtScheme></a:themeElements><a:objectDefaults/><a:extraClrSchemeLst/></a:theme>"
    }

    // MARK: Masters and layouts

    static let treeHead = "<p:nvGrpSpPr><p:cNvPr id=\"1\" name=\"\"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"0\" cy=\"0\"/><a:chOff x=\"0\" y=\"0\"/><a:chExt cx=\"0\" cy=\"0\"/></a:xfrm></p:grpSpPr>"

    static func frame(_ rect: BoardRect, angle: Double = 0, flipH: Bool = false, flipV: Bool = false, tag: String = "a:xfrm") -> String {
        // Turns go from 0 up to a whole one, in 60,000ths of a degree.
        let turn = angle.isFinite ? Int((angle * 180 / .pi * 60_000).rounded()) % 21_600_000 : 0
        let marks = (turn == 0 ? "" : " rot=\"\(turn < 0 ? turn + 21_600_000 : turn)\"") + (flipH ? " flipH=\"1\"" : "") + (flipV ? " flipV=\"1\"" : "")
        return "<\(tag)\(marks)><a:off x=\"\(Pptx.emu(rect.x))\" y=\"\(Pptx.emu(rect.y))\"/><a:ext cx=\"\(max(0, Pptx.emu(rect.width)))\" cy=\"\(max(0, Pptx.emu(rect.height)))\"/></\(tag)>"
    }

    static func paint(_ background: String) -> String { "<p:bg><p:bgPr><a:solidFill>\(background)</a:solidFill><a:effectLst/></p:bgPr></p:bg>" }

    private func master(isCover: Bool, layouts: String) -> String {
        let layout: SlideLayout = isCover ? .title : .content, words = PptxWords(setup: setup, slide: Slide(layout: layout, items: []))
        let head = setup.style(.title, in: layout), body = setup.style(.body, in: .content), second: SlideRole = isCover ? .subtitle : .body
        func place(_ id: Int, _ name: String, _ place: String, _ rect: BoardRect, _ anchor: SlideAnchor, _ text: String) -> String {
            "<p:sp><p:nvSpPr><p:cNvPr id=\"\(id)\" name=\"\(name)\"/><p:cNvSpPr><a:spLocks noGrp=\"1\"/></p:cNvSpPr><p:nvPr><p:ph \(place)/></p:nvPr></p:nvSpPr><p:spPr>\(Self.frame(rect))<a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></p:spPr><p:txBody>\(PptxWords.box(anchor))<a:lstStyle/>\(text)</p:txBody></p:sp>"
        }
        let shapes = place(2, "Title Placeholder 1", "type=\"title\"", layout.frame(.title, setup.shape)!, head.anchor, Self.headPrompt)
            + place(3, "Text Placeholder 2", "type=\"body\" idx=\"1\"", layout.frame(second, setup.shape)!, .top, Self.bodyPrompt)
            + foot(4, .footer, words, inMaster: true, saying: setup.footer) + foot(5, .number, words, inMaster: true)
        // The deck's own transition is the master's: it's what a slide added in PowerPoint starts with,
        // and what tells it from a slide's own when the file comes back.
        return "<p:sldMaster \(Pptx.names)><p:cSld>\(Self.paint("<a:schemeClr val=\"bg1\"/>"))<p:spTree>\(Self.treeHead)\(shapes)</p:spTree></p:cSld>\(Pptx.map("p:clrMap"))<p:sldLayoutIdLst>\(layouts)</p:sldLayoutIdLst>\(PptxMotion.transition(setup.transition))"
            + "<p:hf sldNum=\"\(setup.showsNumbers ? 1 : 0)\" hdr=\"0\" ftr=\"\(setup.footer.isEmpty ? 0 : 1)\" dt=\"0\"/><p:txStyles><p:titleStyle>\(words.level(head, 0, isHead: true))</p:titleStyle><p:bodyStyle>\((0..<9).map { words.level(body, min($0, 4), marker: .bullet, number: $0 + 1) }.joined())</p:bodyStyle><p:otherStyle>\(Self.plainLevels)</p:otherStyle></p:txStyles></p:sldMaster>"
    }

    static let headPrompt = "<a:p><a:r><a:rPr/><a:t>Click to edit Master title style</a:t></a:r></a:p>"
    static let bodyPrompt = ["Click to edit Master text styles", "Second level", "Third level", "Fourth level", "Fifth level"].enumerated()
        .map { "<a:p><a:pPr lvl=\"\($0)\"/><a:r><a:rPr/><a:t>\($1)</a:t></a:r></a:p>" }.joined()

    /// The nine levels of words that aren't in a place.
    static let plainLevels = "<a:defPPr><a:defRPr/></a:defPPr>" + (0..<9).map {
        "<a:lvl\($0 + 1)pPr marL=\"\($0 * 457_200)\" algn=\"l\" defTabSz=\"914400\" rtl=\"0\" eaLnBrk=\"1\" latinLnBrk=\"0\" hangingPunct=\"1\"><a:defRPr sz=\"1800\" kern=\"1200\"><a:solidFill><a:schemeClr val=\"tx1\"/></a:solidFill><a:latin typeface=\"+mn-lt\"/><a:ea typeface=\"+mn-ea\"/><a:cs typeface=\"+mn-cs\"/></a:defRPr></a:lvl\($0 + 1)pPr>"
    }.joined()

    enum Foot { case footer, number }

    /// Where the footer or the number goes: in a master and its layouts, how it looks; on a slide, what it says.
    func foot(_ id: Int, _ kind: Foot, _ words: PptxWords, inMaster: Bool = false, saying text: String? = nil) -> String {
        let place = kind == .footer ? Pptx.footer : Pptx.number, name = kind == .footer ? "Footer Placeholder" : "Slide Number Placeholder"
        // What it says is a field, and PowerPoint keeps it right when slides move.
        let said = kind == .number ? "<a:p><a:fld id=\"{B6F15528-21DE-4FAA-801E-634DDDAF4B2B}\" type=\"slidenum\"><a:rPr/><a:t>\(text ?? "‹#›")</a:t></a:fld><a:endParaRPr/></a:p>"
            : text.flatMap { $0.isEmpty ? nil : $0 }.map { "<a:p><a:r><a:rPr/><a:t>\(OfficeXML.escaped($0))</a:t></a:r></a:p>" } ?? "<a:p><a:endParaRPr/></a:p>"
        var look = "<p:spPr/><p:txBody><a:bodyPr/><a:lstStyle/>\(said)</p:txBody>"
        if inMaster {
            let rect = kind == .footer ? SlideLayout.footerFrame(setup.shape) : SlideLayout.numberFrame(setup.shape)
            var style = SlideTextStyle(face: setup.theme.bodyFace, size: PptxWords.footSize)
            style.paint = .theme(.soft); style.align = kind == .footer ? .left : .right; style.anchor = .middle; style.line = 1
            look = "<p:spPr>\(Self.frame(rect))<a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></p:spPr><p:txBody>\(PptxWords.box(.middle, shrinks: false))<a:lstStyle>\(words.level(style, 0))</a:lstStyle>\(said)</p:txBody>"
        }
        return "<p:sp><p:nvSpPr><p:cNvPr id=\"\(id)\" name=\"\(name) \(id - 1)\"/><p:cNvSpPr><a:spLocks noGrp=\"1\"/></p:cNvSpPr><p:nvPr><p:ph type=\"\(place.type!)\" sz=\"\(place.size!)\" idx=\"\(place.index!)\"/></p:nvPr></p:nvSpPr>\(look)</p:sp>"
    }

    private func layout(_ layout: SlideLayout) -> String {
        let bare = Slide(layout: layout, items: []), palette = setup.palette(layout), words = PptxWords(setup: setup, slide: bare)
        // One that wears colors of its own says its background, and gives its words theirs.
        let back = palette.background == Pptx.master(setup, layout).background ? "" : Self.paint("<a:srgbClr val=\"\(OfficeXML.hex(palette.background))\"/>")
        var id = 1, shapes = ""
        for item in setup.theme.decor(layout, setup.shape) {
            id += 1
            shapes += shape(item, id: id, name: "Decor \(id - 1)", layout, words, isDecor: true)
        }
        for role in layout.roles {
            guard let place = Pptx.place(role, in: layout), let rect = layout.frame(role, setup.shape) else { continue }
            id += 1
            let style = setup.style(role, in: layout), isList = SlideItem.marker(role) == .bullet
            // Every place says all there is to say of its words, so a slide only has to say what's its own.
            let levels = (0..<(isList ? 5 : 1)).map { words.level(style, $0, marker: isList ? .bullet : .none, isHead: PptxWords.isHead(role, in: layout)) }.joined()
            let prompt: String = switch place.type {
            case "title", "ctrTitle": Self.headPrompt
            case "pic", "tbl", "chart": "<a:p><a:endParaRPr/></a:p>"
            default: isList ? Self.bodyPrompt : "<a:p><a:pPr lvl=\"0\"/><a:r><a:rPr/><a:t>Click to edit Master text styles</a:t></a:r></a:p>"
            }
            let head = "<p:cNvPr id=\"\(id)\" name=\"\(Self.name(role)) \(id - 1)\"/><p:cNvSpPr><a:spLocks noGrp=\"1\"/></p:cNvSpPr>"
            shapes += "<p:sp><p:nvSpPr>\(head)<p:nvPr>\(Self.mark(place))</p:nvPr></p:nvSpPr><p:spPr>\(Self.frame(rect))<a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom>\(role == .picture ? words.fill(.theme(.surface)) : "")</p:spPr><p:txBody>\(PptxWords.box(style.anchor))<a:lstStyle>\(levels)</a:lstStyle>\(prompt)</p:txBody></p:sp>"
        }
        shapes += foot(id + 1, .footer, words, saying: setup.footer) + foot(id + 2, .number, words)
        return "<p:sldLayout \(Pptx.names)\(Pptx.type(layout).map { " type=\"\($0)\"" } ?? "") preserve=\"1\"\(Pptx.type(layout) == nil ? " userDrawn=\"1\"" : "")><p:cSld name=\"\(Pptx.name(layout))\">\(back)<p:spTree>\(Self.treeHead)\(shapes)</p:spTree></p:cSld>\(Self.map(setup, bare))</p:sldLayout>"
    }

    /// The master's map of colors, or that one turned round.
    static func map(_ setup: DeckSetup, _ slide: Slide) -> String {
        "<p:clrMapOvr>\(Pptx.isTurned(setup, slide) ? Pptx.map("a:overrideClrMapping", isTurned: true) : "<a:masterClrMapping/>")</p:clrMapOvr>"
    }

    static func mark(_ place: Pptx.Place) -> String {
        "<p:ph" + (place.type.map { " type=\"\($0)\"" } ?? "") + (place.size.map { " sz=\"\($0)\"" } ?? "") + (place.index.map { " idx=\"\($0)\"" } ?? "") + "/>"
    }

    /// As PowerPoint calls them in its selection pane.
    static func name(_ role: SlideRole) -> String {
        switch role {
        case .title, .quote: "Title"
        case .subtitle: "Subtitle"
        case .body, .left, .right: "Content Placeholder"
        case .leftTitle, .rightTitle, .number, .caption, .author: "Text Placeholder"
        case .picture: "Picture Placeholder"
        case .table: "Table Placeholder"
        case .chart: "Chart Placeholder"
        }
    }

    // MARK: Notes

    private func notes(_ text: String) -> String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { $0.isEmpty ? "<a:p><a:endParaRPr/></a:p>" : "<a:p><a:r><a:rPr/><a:t>\(OfficeXML.escaped(String($0)))</a:t></a:r></a:p>" }.joined()
        return "<p:notes \(Pptx.names)><p:cSld><p:spTree>\(Self.treeHead)"
            + "<p:sp><p:nvSpPr><p:cNvPr id=\"2\" name=\"Slide Image Placeholder 1\"/><p:cNvSpPr><a:spLocks noGrp=\"1\" noRot=\"1\" noChangeAspect=\"1\"/></p:cNvSpPr><p:nvPr><p:ph type=\"sldImg\"/></p:nvPr></p:nvSpPr><p:spPr/></p:sp>"
            + "<p:sp><p:nvSpPr><p:cNvPr id=\"3\" name=\"Notes Placeholder 2\"/><p:cNvSpPr><a:spLocks noGrp=\"1\"/></p:cNvSpPr><p:nvPr><p:ph type=\"body\" idx=\"1\"/></p:nvPr></p:nvSpPr><p:spPr/><p:txBody><a:bodyPr/><a:lstStyle/>\(lines)</p:txBody></p:sp>"
            + "</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:notes>"
    }

    private func notesMaster() -> String {
        let isWide = setup.shape == .wide
        let picture = "<a:xfrm><a:off x=\"\(isWide ? 685_800 : 1_371_600)\" y=\"1143000\"/><a:ext cx=\"\(isWide ? 5_486_400 : 4_114_800)\" cy=\"3086100\"/></a:xfrm>"
        let levels = (0..<9).map { "<a:lvl\($0 + 1)pPr marL=\"\($0 * 457_200)\" algn=\"l\" defTabSz=\"914400\" rtl=\"0\" eaLnBrk=\"1\" latinLnBrk=\"0\" hangingPunct=\"1\"><a:defRPr sz=\"1200\" kern=\"1200\"><a:solidFill><a:schemeClr val=\"tx1\"/></a:solidFill><a:latin typeface=\"+mn-lt\"/><a:ea typeface=\"+mn-ea\"/><a:cs typeface=\"+mn-cs\"/></a:defRPr></a:lvl\($0 + 1)pPr>" }.joined()
        return "<p:notesMaster \(Pptx.names)><p:cSld>\(Self.paint("<a:schemeClr val=\"bg1\"/>"))<p:spTree>\(Self.treeHead)"
            + "<p:sp><p:nvSpPr><p:cNvPr id=\"2\" name=\"Slide Image Placeholder 1\"/><p:cNvSpPr><a:spLocks noGrp=\"1\" noRot=\"1\" noChangeAspect=\"1\"/></p:cNvSpPr><p:nvPr><p:ph type=\"sldImg\" idx=\"2\"/></p:nvPr></p:nvSpPr><p:spPr>\(picture)<a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom><a:noFill/><a:ln w=\"12700\"><a:solidFill><a:prstClr val=\"black\"/></a:solidFill></a:ln></p:spPr></p:sp>"
            + "<p:sp><p:nvSpPr><p:cNvPr id=\"3\" name=\"Notes Placeholder 2\"/><p:cNvSpPr><a:spLocks noGrp=\"1\"/></p:cNvSpPr><p:nvPr><p:ph type=\"body\" sz=\"quarter\" idx=\"3\"/></p:nvPr></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"685800\" y=\"4400550\"/><a:ext cx=\"5486400\" cy=\"3600450\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></p:spPr><p:txBody><a:bodyPr vert=\"horz\" lIns=\"91440\" tIns=\"45720\" rIns=\"91440\" bIns=\"45720\" rtlCol=\"0\"/><a:lstStyle/>\(Self.bodyPrompt)</p:txBody></p:sp>"
            + "</p:spTree></p:cSld>\(Pptx.map("p:clrMap"))<p:notesStyle>\(levels)</p:notesStyle></p:notesMaster>"
    }
}
