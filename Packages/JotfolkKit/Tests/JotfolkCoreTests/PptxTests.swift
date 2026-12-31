import Compression
import Foundation
import Testing
@testable import JotfolkCore

/// PowerPoint's files, in and out. With `PPTX_OUT=<folder>` the decks are left there too, to be looked at.
struct PptxTests {
    // MARK: Decks to try

    /// A picture of one color with a darker corner, so it's seen which way up it is and where it's cut.
    static func png(_ width: Int, _ height: Int, _ color: UInt32 = 0x3E7CB1) -> Data {
        var rows = Data()
        for y in 0..<height {
            rows.append(0)
            for x in 0..<width {
                let isCorner = x < width / 4 && y < height / 4, value = isCorner ? 0x222222 : (x / max(width / 10, 1) + y / max(height / 10, 1)).isMultiple(of: 2) ? color : color ^ 0x181818
                rows.append(contentsOf: [UInt8((value >> 16) & 0xFF), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)])
            }
        }
        func big(_ value: UInt32) -> Data { Data([24, 16, 8, 0].map { UInt8((value >> $0) & 0xFF) }) }
        func chunk(_ name: String, _ body: Data) -> Data { let all = Data(name.utf8) + body; return big(UInt32(body.count)) + all + big(ZipWriter.crc32(all)) }
        // Deflate without squeezing: blocks as they are.
        var packed = Data([0x78, 0x01]), at = 0, a: UInt32 = 1, b: UInt32 = 0
        while at < rows.count {
            let size = min(65_535, rows.count - at), isLast = at + size >= rows.count
            packed.append(contentsOf: [isLast ? 1 : 0, UInt8(size & 0xFF), UInt8(size >> 8), UInt8(~size & 0xFF), UInt8((~size >> 8) & 0xFF)])
            packed.append(rows[at..<(at + size)])
            at += size
        }
        for byte in rows { a = (a + UInt32(byte)) % 65_521; b = (b + a) % 65_521 }
        packed.append(big(b << 16 | a))
        return Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) + chunk("IHDR", big(UInt32(width)) + big(UInt32(height)) + Data([8, 2, 0, 0, 0])) + chunk("IDAT", packed) + chunk("IEND", Data())
    }

    static let wide = png(160, 90), tall = png(60, 120, 0xD2603F)

    static func item(_ kind: SlideItemKind, _ x: Double, _ y: Double, _ width: Double, _ height: Double, _ set: (inout SlideItem) -> Void = { _ in }) -> SlideItem {
        var item = SlideItem(kind, frame: BoardRect(x: x, y: y, width: width, height: height))
        set(&item)
        return item
    }

    static let table = TableContent(rows: [["Mes", "Ventas", "Cambio"], ["Enero", "1.240 €", "+4 %"], ["Febrero", "1.310 €", "+6 %"], ["Marzo, con una nota larga que ocupa", "980 €", "−25 %"]])
    static func chart(_ kind: SlideChart.Kind, series: Int = 1, showsValues: Bool = true) -> SlideChart {
        let all = [SlideChart.Series(name: "Este año", values: [12, 18.5, nil, 26]), SlideChart.Series(name: "El anterior", values: [9, 14, 17, 21]), SlideChart.Series(name: "Meta & más", values: [10, 15, 20, 25])]
        return SlideChart(kind: kind, labels: ["2023", "2024", "2025 <T1>", "2026"], series: Array(all.prefix(series)), showsValues: showsValues)
    }

    /// A slide of a layout with something in each of its places.
    static func filled(_ layout: SlideLayout) -> Presentation.Page {
        var slide = Slide(layout: layout), pictures: [String: Data] = [:]
        for index in slide.items.indices {
            switch slide.items[index].role! {
            case .title: slide.items[index].paragraphs = [SlideParagraph(layout == .number ? "Lo que más creció" : "El corazón late cien mil veces")]
            case .subtitle: slide.items[index].paragraphs = [SlideParagraph("Fisiología para quien empieza, clase de otoño")]
            case .body, .left, .right:
                slide.items[index].paragraphs = [
                    SlideParagraph("Una idea por línea, en pocas palabras", marker: .bullet), SlideParagraph("Lo que la sostiene, más adentro", level: 1, marker: .bullet), SlideParagraph("Y un detalle", level: 2, marker: .bullet),
                    SlideParagraph("Otra idea", marker: .bullet),
                ]
            case .leftTitle: slide.items[index].paragraphs = [SlideParagraph("Antes")]
            case .rightTitle: slide.items[index].paragraphs = [SlideParagraph("Después")]
            case .number: slide.items[index].paragraphs = [SlideParagraph("86 %")]
            case .caption: slide.items[index].paragraphs = [SlideParagraph("de los pacientes mejora en tres meses")]
            case .quote: slide.items[index].paragraphs = [SlideParagraph("La medicina es el arte de acompañar con ciencia.")]
            case .author: slide.items[index].paragraphs = [SlideParagraph("Alguien que sabía")]
            case .picture:
                slide.items[index].picture = "foto"
                slide.items[index].paragraphs = [SlideParagraph("Una foto con <signos> & \"comillas\"")]
                pictures["foto"] = layout == .pictureFull ? wide : tall
            case .table: slide.items[index].table = table
            case .chart: slide.items[index].chart = chart(.columns)
            }
        }
        return Presentation.Page(slide, pictures: pictures)
    }

    static func layouts(_ setup: DeckSetup) -> Presentation { Presentation(title: "Todo \(setup.theme.rawValue)", setup: setup, pages: SlideLayout.allCases.map(filled)) }

    /// Every kind of thing, away from the layouts' places and with everything it can have.
    static func things(_ setup: DeckSetup) -> Presentation {
        var pages: [Presentation.Page] = []
        func rich(_ parts: [(String, TextMarks)]) -> SlideParagraph {
            SlideParagraph(parts.map(\.0).joined(), rich: RichText(perUnit: parts.flatMap { Array(repeating: $0.1, count: $0.0.utf16.count) }))
        }

        let shapes = BoardShape.allCases.enumerated().map { index, shape in
            item(.shape, 40 + Double(index % 3) * 300, 40 + Double(index / 3) * 240, 260, 200) {
                $0.shape = shape
                $0.fill = [.theme(.accent), .theme(.second), .theme(.third), .theme(.surface), .hex(0x123456), nil][index]
                $0.stroke = index.isMultiple(of: 2) ? .theme(.ink) : nil
                $0.strokeWidth = index.isMultiple(of: 2) ? 2.5 : 0
                $0.isDashed = index == 2
                $0.corner = shape == .rectangle ? 18 : 0
                $0.angle = index == 4 ? 0.2 : 0
                $0.opacity = index == 1 ? 0.5 : 1
                $0.paragraphs = [SlideParagraph("Forma \(index)")]
            }
        }
        pages.append(Presentation.Page(Slide(layout: .blank, items: shapes)))

        let lines = [(false, false), (true, true), (false, true), (true, false)].enumerated().map { index, way in
            item(.line, 60 + Double(index) * 220, 60, 160, 120) { $0.isRising = way.0; $0.hasHead = way.1; $0.stroke = .theme(.accent); $0.strokeWidth = 1.5 + Double(index); $0.isDashed = index > 1; $0.angle = index == 3 ? -0.3 : 0 }
        } + [item(.line, 60, 250, 0, 120) { $0.stroke = .theme(.second); $0.strokeWidth = 3; $0.hasHead = true }, item(.line, 120, 300, 400, 0) { $0.stroke = .hex(0xAA0000); $0.strokeWidth = 1 }]
        pages.append(Presentation.Page(Slide(layout: .blank, items: lines)))

        let words = [
            item(.text, 60, 40, 400, 200) {
                $0.paragraphs = [
                    rich([("Negrita", .bold), (" y ", []), ("cursiva", .italic), (", ", []), ("subrayado", .underline), (" y ", []), ("tachado", .strikethrough)]),
                    rich([("Agua: H", []), ("2", .subscript), ("O, y x", []), ("2", .superscript)]),
                    rich([("Rojo", TextMarks().with(.red, background: false)), (", ", []), ("azul", TextMarks().with(.blue, background: false)), (", ", []), ("resaltado", .highlight), (" y ", []), ("en verde", TextMarks().with(.green, background: true)), (" y hoy", .date)]),
                    rich([("Grande", TextMarks().with(size: 36)), (" y ", []), ("en Georgia", TextMarks().with(face: .times))]),
                    SlideParagraph("Primera línea\nsegunda del mismo párrafo"), SlideParagraph(""), SlideParagraph("Emoji 👩🏽‍⚕️ y tab\tfin"),
                ]
            },
            item(.text, 500, 40, 400, 300) {
                $0.paragraphs = [SlideParagraph("Uno", marker: .number), SlideParagraph("Dos", marker: .number), SlideParagraph("Dentro", level: 1, marker: .bullet), SlideParagraph("Tres", marker: .number)]
                $0.size = 28; $0.face = .verdana; $0.isBold = true; $0.paint = .theme(.second); $0.align = .right; $0.anchor = .bottom
                $0.fill = .theme(.surface); $0.stroke = .theme(.soft); $0.strokeWidth = 1; $0.corner = 16
            },
            item(.text, 60, 320, 400, 80) { $0.paragraphs = [SlideParagraph("Girado y medio transparente")]; $0.angle = -0.14; $0.opacity = 0.6; $0.align = .justify; $0.size = 40 },
        ]
        pages.append(Presentation.Page(Slide(layout: .blank, items: words, notes: "Decir esto\n\ny esto <otro> & más\n")))

        let photos = [
            item(.picture, 40, 40, 200, 200) { $0.picture = "a" },
            item(.picture, 280, 40, 200, 200) { $0.picture = "a"; $0.fits = true; $0.corner = 12 },
            item(.picture, 520, 40, 160, 90) { $0.picture = "a"; $0.corner = 20; $0.stroke = .theme(.accent); $0.strokeWidth = 3; $0.opacity = 0.7 },
            item(.picture, 520, 200, 200, 120) { $0.picture = "b"; $0.angle = 0.3; $0.paragraphs = [SlideParagraph("Uno"), SlideParagraph("y dos")] },
        ]
        pages.append(Presentation.Page(Slide(layout: .blank, items: photos), pictures: ["a": wide, "b": tall]))

        let more = [
            item(.table, 40, 40, 420, 200) { $0.table = TableContent(rows: [["a", "b"], ["1\n2", "x"]], hasHeaderRow: false, hasHeaderColumn: true); $0.size = 20; $0.paint = .theme(.second); $0.fill = .theme(.surface); $0.align = .center },
            item(.chart, 500, 40, 420, 220) { $0.chart = chart(.donut); $0.size = 12 },
            item(.chart, 500, 40, 420, 220) { $0.chart = chart(.pie, series: 2); $0.paint = .theme(.ink) },
            item(.table, 40, 300, 420, 60) { $0.table = table; $0.face = .georgia },
            item(.chart, 500, 280, 420, 220) { $0.chart = chart(.area, series: 2) },
        ]
        pages.append(Presentation.Page(Slide(layout: .blank, items: more)))
        for kind in SlideChart.Kind.allCases { pages.append(Presentation.Page(Slide(layout: .chart, items: [
            { var one = SlideItem.place(.title); one.paragraphs = [SlideParagraph("Gráfico de \(kind.rawValue)")]; return one }(),
            { var one = SlideItem.place(.chart); one.chart = chart(kind, series: kind == .pie || kind == .donut ? 1 : 3, showsValues: kind != .columns); return one }(),
        ]))) }
        return Presentation(title: "Cosas <\(setup.theme.rawValue)> & más", setup: setup, pages: pages)
    }

    /// What slides have beside what's on them, and places with looks of their own.
    static func ways(_ setup: DeckSetup) -> Presentation {
        func page(_ layout: SlideLayout, _ set: (inout Slide) -> Void) -> Presentation.Page { var page = filled(layout); set(&page.slide); return page }
        return Presentation(title: "Maneras", setup: setup, pages: [
            page(.content) { $0.background = .theme(.surface); $0.transition = .push },
            page(.content) { $0.background = .hex(0x101418); $0.isHidden = true },
            page(.twoColumns) { $0.background = .hex(0xFFFDF5); $0.transition = SlideTransition.none },
            page(.title) { $0.background = .theme(.ink); $0.transition = .cover },
            page(.pictureFull) { $0.background = .theme(.surface); $0.items.append(item(.shape, 700, 40, 200, 100) { $0.fill = .theme(.surface); $0.stroke = .theme(.accent); $0.strokeWidth = 2; $0.paragraphs = [SlideParagraph("Encima")] }) },
            page(.section) { $0.background = .hex(0xF4F4F4) },
            page(.content) {
                $0.items[0].frame = BoardRect(x: 80, y: 60, width: 500, height: 90); $0.items[0].size = 48; $0.items[0].align = .center; $0.items[0].anchor = .top; $0.items[0].isBold = !setup.theme.hasBoldHeads
                $0.items[1].paint = .theme(.soft); $0.items[1].face = .courier; $0.items[1].size = 18; $0.items[1].fill = .theme(.surface); $0.items[1].corner = 10
                $0.items[1].paragraphs = [SlideParagraph("Sin viñeta"), SlideParagraph("Dentro, sin viñeta", level: 1), SlideParagraph("Con número", marker: .number), SlideParagraph("Con viñeta", marker: .bullet)]
                $0.transition = .zoom
            },
            page(.content) { $0.items[0].angle = 0.1; $0.items[0].step = 1; $0.items[1].step = 2; $0.items[1].stepsLines = true; $0.transition = .morph },
            page(.pictureRight) { $0.items[2].step = 1; $0.items[0].step = 1; $0.items[1].step = 2; $0.items[2].fits = true },
            page(.chart) { $0.items[1].step = 1; $0.items.append(item(.shape, 600, 400, 120, 60) { $0.fill = .theme(.accent); $0.step = 2; $0.paragraphs = [SlideParagraph("Uno"), SlideParagraph("Dos")]; $0.stepsLines = true }); $0.items.append(item(.line, 20, 20, 100, 0) { $0.stroke = .theme(.ink); $0.strokeWidth = 2; $0.step = 4 }) },
            page(.table) { $0.items[1].step = 1 },
            Presentation.Page(Slide(layout: .content)), Presentation.Page(Slide(layout: .pictureLeft)), Presentation.Page(Slide(layout: .table)), Presentation.Page(Slide(layout: .chart)), Presentation.Page(Slide(layout: .title)),
        ])
    }

    static func deck(_ kind: Int, _ setup: DeckSetup) -> Presentation { kind == 0 ? layouts(setup) : kind == 1 ? things(setup) : ways(setup) }

    static let inflate: ZipReader.Inflate = { compressed, size in
        var output = Data(count: size)
        let written = output.withUnsafeMutableBytes { out in compressed.withUnsafeBytes { compression_decode_buffer(out.bindMemory(to: UInt8.self).baseAddress!, size, $0.bindMemory(to: UInt8.self).baseAddress!, compressed.count, nil, COMPRESSION_ZLIB) } }
        guard written == size else { throw ZipReader.Failure.damaged("") }
        return output
    }

    private func read(_ data: Data) throws -> Presentation { try Presentation(pptx: data, inflate: Self.inflate) }

    // MARK: There and back

    /// What two presentations have to have the same: places to a hundredth of a point, turns to a
    /// ten-thousandth of a radian, and photos by what's in them, since each file gives them its names.
    /// A slide's own transition that's the deck's is the deck's, and what an item says that its place
    /// says already isn't said.
    private static func plain(_ deck: Presentation) -> Presentation {
        var deck = deck
        for index in deck.pages.indices {
            let pictures = deck.pages[index].pictures
            if deck.pages[index].slide.transition == deck.setup.transition { deck.pages[index].slide.transition = nil }
            deck.pages[index].pictures = Dictionary(pictures.values.map { ("\($0.hashValue)", $0) }, uniquingKeysWith: { first, _ in first })
            for place in deck.pages[index].slide.items.indices {
                func near(_ value: Double) -> Double { (value * 100).rounded() / 100 }
                deck.pages[index].slide.items[place].frame = deck.pages[index].slide.items[place].frame.map { BoardRect(x: near($0.x), y: near($0.y), width: near($0.width), height: near($0.height)) }
                deck.pages[index].slide.items[place].angle = (deck.pages[index].slide.items[place].angle * 10_000).rounded() / 10_000
                let item = deck.pages[index].slide.items[place]
                var bare = item
                bare.size = nil; bare.face = nil; bare.isBold = nil; bare.paint = nil; bare.align = nil; bare.anchor = nil
                let style = deck.setup.style(of: bare, in: deck.pages[index].slide.layout)
                if item.size == style.size { deck.pages[index].slide.items[place].size = nil }
                if item.face == style.face { deck.pages[index].slide.items[place].face = nil }
                if item.isBold == style.isBold { deck.pages[index].slide.items[place].isBold = nil }
                if item.align == style.align { deck.pages[index].slide.items[place].align = nil }
                if item.anchor == style.anchor { deck.pages[index].slide.items[place].anchor = nil }
                if item.paint == style.paint, item.kind != .table { deck.pages[index].slide.items[place].paint = nil }
                deck.pages[index].slide.items[place].picture = deck.pages[index].slide.items[place].picture.flatMap { pictures[$0] }.map { "\($0.hashValue)" }
            }
        }
        return deck
    }

    private func expectSame(_ a: Presentation, _ b: Presentation, _ name: String) {
        let a = Self.plain(a), b = Self.plain(b)
        #expect(a.title == b.title && a.setup == b.setup, "\(name): \(a.setup) \(b.setup)")
        #expect(a.pages.count == b.pages.count, "\(name)")
        for (index, (one, other)) in zip(a.pages, b.pages).enumerated() where one != other {
            var why = "\(name), slide \(index + 1), \(one.slide.layout):"
            if one.slide.layout != other.slide.layout { why += " layout \(other.slide.layout)" }
            if one.slide.background != other.slide.background || one.slide.transition != other.slide.transition || one.slide.isHidden != other.slide.isHidden { why += " \(one.slide.background as Any) \(other.slide.background as Any) \(one.slide.transition as Any) \(other.slide.transition as Any)" }
            if one.slide.notes != other.slide.notes { why += " notes \(other.slide.notes.debugDescription)" }
            if one.pictures != other.pictures { why += " pictures" }
            if one.slide.items.map(\.id) != other.slide.items.map(\.id) { why += " items \(one.slide.items.count) \(other.slide.items.count)" }
            for (first, second) in zip(one.slide.items, other.slide.items) where first != second {
                why += "\n  \(first.kindRaw) \(first.role.map(\.rawValue) ?? "")"
                for (left, right) in zip(Mirror(reflecting: first).children, Mirror(reflecting: second).children) where "\(left.value)" != "\(right.value)" { why += "\n    \(left.label!): \(left.value)\n    -> \(right.value)" }
            }
            Issue.record(Comment(rawValue: why))
        }
    }

    @Test(arguments: DeckTheme.allCases) func whatIsWrittenComesBackTheSame(_ theme: DeckTheme) throws {
        for (index, setup) in [
            DeckSetup(theme: theme), DeckSetup(theme: theme, shape: .classic, accent: 0x7A2E8E, transition: .morph, showsNumbers: true, footer: "Pie & <página>"),
            DeckSetup(theme: theme, accent: 0xF2C14E, transition: .none),
        ].enumerated() {
            for kind in 0..<3 {
                let deck = Self.deck(kind, setup)
                expectSame(deck, try read(deck.pptx()), "\(theme.rawValue) \(index) \(kind)")
            }
        }
    }

    // MARK: Looking at them

    @Test(.enabled(if: ProcessInfo.processInfo.environment["PPTX_OUT"] != nil)) func leavesThemToBeSeen() throws {
        let folder = URL(filePath: ProcessInfo.processInfo.environment["PPTX_OUT"]!)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for theme in DeckTheme.allCases {
            let setup = DeckSetup(theme: theme, showsNumbers: true, footer: "Clase de otoño")
            for kind in 0..<3 where kind == 0 || [.paper, .night].contains(theme) { try Self.deck(kind, setup).pptx().write(to: folder.appending(path: "\(theme.rawValue)-\(kind).pptx")) }
        }
        // Quick Look mixes up the drawings of one slide and another: alone, each is itself.
        for (name, deck) in [("night-1", Self.things(DeckSetup(theme: .night))), ("paper-1", Self.things(DeckSetup())), ("paper-2", Self.ways(DeckSetup())), ("ocean-2", Self.ways(DeckSetup(theme: .ocean, accent: 0x2E8B57)))] {
            for index in deck.pages.indices {
                var one = deck
                one.pages = [deck.pages[index]]
                one.pages[0].slide.isHidden = false
                try FileManager.default.createDirectory(at: folder.appending(path: "one"), withIntermediateDirectories: true)
                try one.pptx().write(to: folder.appending(path: "one/\(name)-\(String(format: "%02d", index + 1)).pptx"))
            }
        }
        try Self.layouts(DeckSetup(theme: .swiss, shape: .classic, accent: 0x1F6F54, showsNumbers: true)).pptx().write(to: folder.appending(path: "classic.pptx"))
    }

    /// Reads any files in a folder, to see what others write.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PPTX_IN"] != nil)) func readsWhatOthersWrote() throws {
        let folder = URL(filePath: ProcessInfo.processInfo.environment["PPTX_IN"]!)
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where file.pathExtension == "pptx" {
            let deck = try read(Data(contentsOf: file))
            print("== \(file.lastPathComponent): \(deck.title), \(deck.setup)")
            for (index, page) in deck.pages.enumerated() {
                print("-- \(index + 1) \(page.slide.layout) bg:\(page.slide.background?.text ?? "-") \(page.slide.transition.map(\.rawValue) ?? "-") pictures:\(page.pictures.count) notes:\(page.slide.notes.prefix(40))")
                for item in page.slide.items {
                    let f = item.frame.map { "[\(Int($0.x)) \(Int($0.y)) \(Int($0.width)) \(Int($0.height))]" } ?? "[-]"
                    print("   \(item.kindRaw) \(item.role?.rawValue ?? "") \(f) \(item.kind == .shape ? item.shape.rawValue : "") fill:\(item.fill?.text ?? "-") st:\(item.stroke?.text ?? "-")/\(item.strokeWidth) z:\(item.size ?? 0) b:\(item.isBold.map(String.init) ?? "-") ink:\(item.paint?.text ?? "-") o:\(item.opacity) \(item.align?.rawValue ?? "") \(item.anchor?.rawValue ?? "") |\(item.text.replacingOccurrences(of: "\n", with: "/").prefix(60))|")
                }
            }
            try deck.pptx().write(to: folder.appending(path: "again/\(file.lastPathComponent)"))
        }
    }
}

// MARK: - As PowerPoint wants them

/// PowerPoint repairs, or refuses, what isn't as its schema says. These look at that: the order of
/// what's inside each element, that nothing points nowhere, and that every number is its own.
struct PptxStructureTests {
    /// What each element can have inside, in order. `|` is one or another.
    private static let orders: [String: String] = [
        "presentation": "sldMasterIdLst notesMasterIdLst handoutMasterIdLst sldIdLst sldSz notesSz custShowLst defaultTextStyle modifyVerifier extLst",
        "sldMaster": "cSld clrMap sldLayoutIdLst transition|AlternateContent timing hf txStyles extLst", "sldLayout": "cSld clrMapOvr transition timing hf extLst",
        "sld": "cSld clrMapOvr transition|AlternateContent timing extLst", "notes": "cSld clrMapOvr extLst", "notesMaster": "cSld clrMap hf notesStyle extLst", "txStyles": "titleStyle bodyStyle otherStyle extLst",
        "cSld": "bg spTree custDataLst controls extLst", "sp": "nvSpPr spPr style txBody extLst", "cxnSp": "nvCxnSpPr spPr style extLst", "pic": "nvPicPr blipFill spPr style extLst", "graphicFrame": "nvGraphicFramePr xfrm graphic extLst",
        "nvSpPr": "cNvPr cNvSpPr nvPr", "nvPicPr": "cNvPr cNvPicPr nvPr", "nvCxnSpPr": "cNvPr cNvCxnSpPr nvPr", "nvGraphicFramePr": "cNvPr cNvGraphicFramePr nvPr",
        "spPr": "xfrm custGeom|prstGeom noFill|solidFill|gradFill|blipFill|pattFill|grpFill ln effectLst scene3d sp3d extLst", "xfrm": "off ext chOff chExt", "blipFill": "blip srcRect tile|stretch",
        "ln": "noFill|solidFill|gradFill|pattFill prstDash|custDash round|bevel|miter headEnd tailEnd extLst", "txBody": "bodyPr lstStyle p*", "bodyPr": "prstTxWarp noAutofit|normAutofit|spAutoFit scene3d extLst",
        "lstStyle": "defPPr lvl1pPr lvl2pPr lvl3pPr lvl4pPr lvl5pPr lvl6pPr lvl7pPr lvl8pPr lvl9pPr extLst", "p": "pPr r|br|fld* endParaRPr", "r": "rPr t", "fld": "rPr pPr t", "br": "rPr",
        "pPr": "lnSpc spcBef spcAft buClrTx|buClr buSzTx|buSzPct|buSzPts buFontTx|buFont buNone|buAutoNum|buChar|buBlip tabLst defRPr extLst",
        "rPr": "ln noFill|solidFill|gradFill effectLst highlight uLnTx|uLn uFillTx|uFill latin ea cs sym hlinkClick hlinkMouseOver rtl extLst",
        "tbl": "tblPr tblGrid tr*", "tc": "txBody tcPr extLst", "tcPr": "lnL lnR lnT lnB lnTlToBr lnBlToTr cell3D noFill|solidFill|gradFill headers extLst",
        "chartSpace": "date1904 lang roundedCorners AlternateContent style clrMapOvr pivotSource protection chart spPr txPr externalData printSettings userShapes extLst",
        "chart": "title autoTitleDeleted pivotFmts view3D floor sideWall backWall plotArea legend plotVisOnly dispBlanksAs showDLblsOverMax extLst", "legend": "legendPos legendEntry layout overlay spPr txPr extLst",
        "barChart": "barDir grouping varyColors ser* dLbls gapWidth overlap serLines axId* extLst", "lineChart": "grouping varyColors ser* dLbls dropLines hiLowLines upDownBars marker smooth axId* extLst",
        "areaChart": "grouping varyColors ser* dLbls dropLines axId* extLst", "pieChart": "varyColors ser* dLbls firstSliceAng extLst", "doughnutChart": "varyColors ser* dLbls firstSliceAng holeSize extLst",
        "ser": "idx order tx spPr invertIfNegative marker explosion dPt* dLbls trendline* errBars cat val smooth shape extLst", "dPt": "idx invertIfNegative marker bubble3D explosion spPr extLst",
        "dLbls": "dLbl* numFmt spPr txPr dLblPos showLegendKey showVal showCatName showSerName showPercent showBubbleSize separator showLeaderLines leaderLines extLst",
        "dLbl": "idx layout tx numFmt spPr txPr dLblPos showLegendKey showVal showCatName showSerName showPercent showBubbleSize separator extLst",
        "catAx": "axId scaling delete axPos majorGridlines minorGridlines title numFmt majorTickMark minorTickMark tickLblPos spPr txPr crossAx crosses|crossesAt auto lblAlgn lblOffset tickLblSkip tickMarkSkip noMultiLvlLbl extLst",
        "valAx": "axId scaling delete axPos majorGridlines minorGridlines title numFmt majorTickMark minorTickMark tickLblPos spPr txPr crossAx crosses|crossesAt crossBetween majorUnit minorUnit dispUnits extLst",
        "timing": "tnLst bldLst extLst", "seq": "cTn prevCondLst nextCondLst", "cTn": "stCondLst endCondLst endSync iterate childTnLst subTnLst", "cBhvr": "cTn tgtEl attrNameLst", "set": "cBhvr to", "animEffect": "cBhvr progress",
        "themeElements": "clrScheme fontScheme fmtScheme extLst", "theme": "themeElements objectDefaults extraClrSchemeLst custClrLst extLst",
        "clrScheme": "dk1 lt1 dk2 lt2 accent1 accent2 accent3 accent4 accent5 accent6 hlink folHlink extLst",
    ]

    /// What's out of its place in an element, and in everything inside it.
    private func faults(_ node: XMLNodes.Node, _ name: String) -> [String] {
        var all: [String] = []
        // The levels of a list are paragraphs' looks too, and an axis's `spPr` is as any other.
        let kind = name.hasPrefix("lvl") || name == "defPPr" ? "pPr" : ["defRPr", "endParaRPr"].contains(name) ? "rPr" : ["titleStyle", "bodyStyle", "otherStyle", "defaultTextStyle", "notesStyle"].contains(name) ? "lstStyle" : ["lnL", "lnR", "lnT", "lnB"].contains(name) ? "ln" : name
        if let order = Self.orders[kind], !(name == "marker" || node.children.isEmpty) {
            let places = order.split(separator: " ").map { part in (names: Set(part.replacingOccurrences(of: "*", with: "").split(separator: "|").map(String.init)), isMany: part.hasSuffix("*")) }
            var at = 0, used = false
            for child in node.children {
                guard let place = places.indices.first(where: { $0 >= at && places[$0].names.contains(child.name) }), !(place == at && used && !places[place].isMany) else { all.append("\(child.name) out of place in \(name)"); break }
                at = place
                used = true
            }
        }
        return all + node.children.flatMap { faults($0, $0.name) }
    }

    @Test(arguments: [DeckTheme.paper, .night, .swiss]) func everyPartIsAsItsSchemaSays(_ theme: DeckTheme) throws {
        for kind in 0..<3 {
            let deck = PptxTests.deck(kind, DeckSetup(theme: theme, transition: .morph, showsNumbers: true, footer: "Pie"))
            let zip = try ZipReader(data: deck.pptx()), names = zip.files.map(\.path)
            func text(_ path: String) throws -> Data { try zip.contents(of: #require(zip.files.first { $0.path == path }), inflate: PptxTests.inflate) }
            func root(_ path: String) throws -> XMLNodes { try #require(XMLNodes(text(path)), "\(path)") }
            #expect(Set(names).count == names.count && names.first == "[Content_Types].xml")

            let types = try root("[Content_Types].xml").root.children
            let declared = Set(types.compactMap { $0["PartName"].map { String($0.dropFirst()) } }), endings = Set(types.compactMap { $0["Extension"] })
            #expect(declared.isSubset(of: Set(names)))
            var reached: Set<String> = ["[Content_Types].xml"]
            var numbers = Set<String>()
            for name in names where name.hasSuffix(".xml") || name.hasSuffix(".rels") {
                let part = try root(name)
                if name.hasSuffix(".xml"), name != "[Content_Types].xml" { #expect(declared.contains(name), "\(name)") }
                let top = String((name.split(separator: "/").last ?? "").prefix { $0.isLetter || $0 == "_" })
                let element = ["slide": "sld", "slideLayout": "sldLayout", "slideMaster": "sldMaster", "notesSlide": "notes", "notesMaster": "notesMaster", "presentation": "presentation", "chart": "chartSpace", "theme": "theme"][top]
                if let element, !name.hasSuffix(".rels") {
                    let faults = faults(part.root, element)
                    #expect(faults.isEmpty, "\(name): \(faults.prefix(3))")
                    // Every relationship it uses is one it has.
                    let way = name.split(separator: "/").map(String.init), file = (way.dropLast() + ["_rels", way.last! + ".rels"]).joined(separator: "/")
                    let relations = names.contains(file) ? try root(file).root.children : []
                    #expect(Set(relations.compactMap { $0["Id"] }).count == relations.count)
                    var used = Set<String>(), shapes: [String] = [], animated = Set<String>()
                    func walk(_ node: XMLNodes.Node) {
                        for (key, value) in node.attributes where key.hasPrefix("r:") { used.insert(value) }
                        if node.name == "cNvPr" { shapes.append(node["id"] ?? "") }
                        if let shape = node["spid"] { animated.insert(shape) }
                        if ["sldMasterId", "sldLayoutId"].contains(node.name), let id = node["id"] { #expect(Int(id)! >= 2_147_483_648 && numbers.insert(id).inserted, "\(name) \(id)") }
                        node.children.forEach(walk)
                    }
                    walk(part.root)
                    #expect(used.isSubset(of: Set(relations.compactMap { $0["Id"] })), "\(name)")
                    #expect(Set(shapes).count == shapes.count && animated.isSubset(of: Set(shapes)), "\(name)")
                } else if name.hasSuffix(".rels") {
                    let folder = name.split(separator: "/").map(String.init).dropLast(2)
                    for relation in part.root.children {
                        var way = Array(folder)
                        for step in relation["Target"]!.split(separator: "/") { if step == ".." { way.removeLast() } else { way.append(String(step)) } }
                        #expect(names.contains(way.joined(separator: "/")), "\(name) \(relation["Target"]!)")
                        reached.insert(way.joined(separator: "/"))
                    }
                    reached.insert(name)
                }
            }
            for name in names where !name.hasSuffix(".xml") { #expect(endings.contains(String(name.split(separator: ".").last!)), "\(name)") }
            #expect(Set(names).subtracting(reached).isEmpty)

            // Masters have their layouts and layouts say who's their master; and each master its own theme.
            var themes = Set<String>(), count = 0
            for number in 1...2 {
                let relations = try root("ppt/slideMasters/_rels/slideMaster\(number).xml.rels").root.children, listed = try root("ppt/slideMasters/slideMaster\(number).xml").root.child("sldLayoutIdLst")!.children
                themes.insert(relations.first { $0["Type"]!.hasSuffix("/theme") }!["Target"]!)
                for layout in listed {
                    let target = relations.first { $0["Id"] == layout["r:id"] }!["Target"]!, file = target.split(separator: "/").last!
                    #expect(try root("ppt/slideLayouts/_rels/\(file).rels").root.children.contains { $0["Target"] == "../slideMasters/slideMaster\(number).xml" })
                    count += 1
                }
            }
            #expect(themes.count == 2 && count == SlideLayout.allCases.count)
        }
    }

    @Test func aPhotoInManySlidesIsInTheFileOnce() throws {
        let page = PptxTests.filled(.pictureRight), deck = Presentation(pages: Array(repeating: page, count: 12) + [PptxTests.filled(.pictureFull)])
        let media = try ZipReader(data: deck.pptx()).files.filter { $0.path.hasPrefix("ppt/media/") }
        // Two photos, and the shade.
        #expect(media.count == 3)
    }

    @Test func chartsHaveTheWorkbookTheirNumbersComeFrom() throws {
        let deck = PptxTests.things(DeckSetup()), zip = try ZipReader(data: deck.pptx())
        let books = zip.files.filter { $0.path.hasSuffix(".xlsx") }
        #expect(books.count == deck.pages.flatMap(\.slide.items).filter { $0.chart != nil }.count)
        let bars = try #require(books.first { $0.path.hasSuffix("Sheet5.xlsx") })
        let book = try Workbook(xlsx: zip.contents(of: bars, inflate: PptxTests.inflate), inflate: PptxTests.inflate), sheet = book.sheets[0]
        #expect(sheet.name == "Sheet1" && sheet.cells["B1"]?.input == "Este año" && sheet.cells["A3"]?.input == "2024" && sheet.cells["B3"]?.input == "18.5" && sheet.cells["B4"] == nil && sheet.cells["D5"]?.input == "25")
        let chart = try String(decoding: zip.contents(of: #require(zip.files.first { $0.path == "ppt/charts/chart5.xml" }), inflate: PptxTests.inflate), as: UTF8.self)
        #expect(chart.contains("<c:f>Sheet1!$A$2:$A$5</c:f>") && chart.contains("<c:f>Sheet1!$D$1</c:f>") && chart.contains("<c:f>Sheet1!$C$2:$C$5</c:f>") && chart.contains("2025 &lt;T1&gt;"))
    }

    /// The words of a part of what's written.
    private func part(_ deck: Presentation, _ path: String) throws -> String {
        let zip = try ZipReader(data: deck.pptx())
        return String(decoding: try zip.contents(of: #require(zip.files.first { $0.path == path }), inflate: PptxTests.inflate), as: UTF8.self)
    }

    @Test func whatFollowsItsLayoutSaysNothingOfItself() throws {
        let deck = Presentation(pages: [PptxTests.filled(.content)]), xml = try part(deck, "ppt/slides/slide1.xml")
        #expect(xml.components(separatedBy: "<p:spPr/>").count == 3 && !xml.contains("sz=") && xml.contains("<p:ph type=\"title\"/>") && xml.contains("<p:ph idx=\"1\"/>"))
        var moved = deck
        moved.pages[0].slide.items[0].frame = BoardRect(x: 10, y: 20, width: 300, height: 40)
        moved.pages[0].slide.items[0].size = 20
        let other = try part(moved, "ppt/slides/slide1.xml")
        #expect(other.contains("<a:off x=\"127000\" y=\"254000\"/><a:ext cx=\"3810000\" cy=\"508000\"/>") && other.contains("sz=\"2000\"") && other.components(separatedBy: "<p:spPr/>").count == 2)
    }

    /// Numbers as wild as a model could hold: what's written is still what PowerPoint takes.
    @Test func numbersStayWithinWhatTheFileCanSay() throws {
        let wild = [
            PptxTests.item(.text, 1e9, -1e9, -5, 1e12) { $0.size = 0; $0.paragraphs = [SlideParagraph("a", level: 9, marker: .bullet)]; $0.angle = 1e6; $0.opacity = 7 },
            PptxTests.item(.shape, .nan, 0, .infinity, 10) { $0.size = 1e6; $0.corner = 1e9; $0.stroke = .theme(.ink); $0.strokeWidth = 1e7; $0.paragraphs = [SlideParagraph("b", marker: .number)]; $0.opacity = -1; $0.fill = .theme(.accent) },
            PptxTests.item(.line, 0, 0, 0, 0) { $0.strokeWidth = -3; $0.angle = .nan }, PptxTests.item(.table, 0, 0, -10, 0) { $0.table = TableContent(rows: [["a", "b"]]) }, PptxTests.item(.chart, 0, 0, 0, 0) { $0.chart = SlideChart(kind: .bars, labels: ["a"], series: [.init(name: "", values: [.infinity, 1, 2])]) },
        ]
        let deck = Presentation(pages: [.init(Slide(layout: .blank, items: wild))]), xml = try part(deck, "ppt/slides/slide1.xml")
        func all(_ name: String) -> [Int] { xml.components(separatedBy: " \(name)=\"").dropFirst().compactMap { Int($0.prefix { $0 != "\"" }) } }
        #expect(all("sz").allSatisfy { (100...400_000).contains($0) } && all("cx").allSatisfy { $0 >= 0 && $0 < Int32.max } && all("x").allSatisfy { abs($0) < Int32.max } && all("rot").allSatisfy { (0..<21_600_000).contains($0) } && all("marL").allSatisfy { (0...51_206_400).contains($0) } && all("val").allSatisfy { (0...400_000).contains($0) })
        #expect(!xml.contains("nan") && !xml.contains("inf"))
        #expect(try Presentation(pptx: deck.pptx(), inflate: PptxTests.inflate).pages[0].slide.items.count == 5)
    }

    @Test func whatDoesNotFitGoesSmallerFromTheStart() throws {
        var page = PptxTests.filled(.content)
        #expect(try part(Presentation(pages: [page]), "ppt/slides/slide1.xml").components(separatedBy: "<a:normAutofit/>").count == 3)
        page.slide.items[1].paragraphs = (0..<14).map { SlideParagraph("La idea número \($0), que se explica con bastantes más palabras de las que caben en una línea", marker: .bullet) }
        let deck = Presentation(pages: [page]), xml = try part(deck, "ppt/slides/slide1.xml")
        let scale = try #require(xml.split(separator: "fontScale=\"").last.flatMap { Int($0.prefix { $0.isNumber }) })
        #expect((50_000..<80_000).contains(scale), "\(scale)")
        // Here it's worked out again: it comes back at its own size.
        #expect(try Presentation(pptx: deck.pptx(), inflate: PptxTests.inflate).pages[0].slide.items[1].size == nil)
    }

    @Test func stepsAreClicksInOrder() throws {
        let xml = try part(PptxTests.ways(DeckSetup()), "ppt/slides/slide8.xml")
        #expect(xml.components(separatedBy: "nodeType=\"clickEffect\"").count == 6 && xml.contains("<p:bldP spid=\"3\" grpId=\"0\" build=\"p\" bldLvl=\"3\"/>") && xml.contains("<p:pRg st=\"3\" end=\"3\"/>"))
        #expect(xml.contains("Requires=\"p159\"") && xml.contains("<p159:morph option=\"byObject\"/>") && xml.contains("<mc:Fallback>"))
        let chart = try part(PptxTests.ways(DeckSetup()), "ppt/slides/slide10.xml")
        #expect(chart.contains("<p:bldGraphic spid=\"3\" grpId=\"0\"><p:bldAsOne/></p:bldGraphic>") && chart.contains("build=\"p\" animBg=\"1\"") && chart.contains("<p:bg/>"))
    }

    @Test func whatTravelsWithMorphIsCalledTheSame() throws {
        var first = PptxTests.filled(.content), second = first
        first.slide.items.append(PptxTests.item(.shape, 10, 10, 50, 50) { $0.fill = .theme(.accent) })
        second.slide.items[1].frame = BoardRect(x: 0, y: 0, width: 100, height: 100)
        second.slide.transition = .morph
        let deck = Presentation(pages: [first, second])
        let one = try part(deck, "ppt/slides/slide1.xml"), two = try part(deck, "ppt/slides/slide2.xml"), name = "!!Content Placeholder \(first.slide.items[1].id.uuidString.prefix(8))"
        #expect(one.contains(name) && two.contains(name) && one.components(separatedBy: "!!").count == 3)
        #expect(two.contains("{\(first.slide.items[1].id.uuidString)}"))
    }

    @Test func aPhotoTakenSidewaysIsTurnedByItsShape() throws {
        // The first bytes of a camera's: 400 by 300, to be turned to the right.
        let exif = Data("Exif\0\0".utf8) + Data([0x4D, 0x4D, 0, 0x2A, 0, 0, 0, 8, 0, 1, 0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, 6, 0, 0, 0, 0, 0, 0])
        let photo = Data([0xFF, 0xD8, 0xFF, 0xE1, 0, UInt8(exif.count + 2)]) + exif + Data([0xFF, 0xC0, 0, 17, 8, 1, 0x2C, 1, 0x90, 3, 1, 0x22, 0, 2, 0x11, 1, 3, 0x11, 1, 0xFF, 0xD9])
        let read = try #require(PptxPicture(photo))
        #expect(read.mime == "image/jpeg" && read.width == 400 && read.height == 300 && read.turn == 6 && read.seen == (300, 400))
        var page = Presentation.Page(Slide(layout: .blank, items: [PptxTests.item(.picture, 100, 100, 300, 200) { $0.picture = "a" }]), pictures: ["a": photo])
        let xml = try part(Presentation(pages: [page]), "ppt/slides/slide1.xml")
        // It lies on a frame of 200 by 300, around the same middle, and it's cut along what will be its height.
        #expect(xml.contains("rot=\"5400000\"") && xml.contains("<a:off x=\"1905000\" y=\"635000\"/><a:ext cx=\"2540000\" cy=\"3810000\"/>") && xml.contains("<a:srcRect l=\"25000\" t=\"0\" r=\"25000\" b=\"0\"/>"))
        let back = try Presentation(pptx: Presentation(pages: [page]).pptx(), inflate: PptxTests.inflate).pages[0].slide.items[0]
        #expect(back.frame == page.slide.items[0].frame && back.angle == 0 && !back.fits)
        page.slide.items[0].fits = true
        #expect(try Presentation(pptx: Presentation(pages: [page]).pptx(), inflate: PptxTests.inflate).pages[0].slide.items[0].frame == page.slide.items[0].frame)
    }

    @Test func pictureSizesAreReadFromTheirFirstBytes() {
        #expect(PptxPicture(PptxTests.wide)?.seen ?? (0, 0) == (160, 90))
        let gif = PptxPicture(Data("GIF89a".utf8) + Data([0x40, 1, 0xF0, 0, 0]))
        #expect(gif?.width == 320 && gif?.height == 240)
        let webp = PptxPicture(Data("RIFF\0\0\0\0WEBPVP8X".utf8) + Data([10, 0, 0, 0, 0, 0, 0, 0, 0x7F, 2, 0, 0xDF, 1, 0]))
        #expect(webp?.width == 640 && webp?.height == 480 && webp?.mime == "image/webp")
        #expect(PptxPicture(Data([1, 2, 3])) == nil && PptxPicture(Data()) == nil && PptxPicture(Data([0xFF, 0xD8, 0xFF])) != nil)
    }

    /// What can't come back the same, and how it does.
    @Test func whatTheFileHasNoPlaceForComesBackAsItsNearest() throws {
        func back(_ item: SlideItem, _ pictures: [String: Data] = [:]) throws -> SlideItem? { try Presentation(pptx: Presentation(pages: [.init(Slide(layout: .blank, items: [item]), pictures: pictures)]).pptx(), inflate: PptxTests.inflate).pages[0].slide.items.first }
        // A line that says nothing of its color or its width comes back saying them.
        let line = try #require(try back(PptxTests.item(.line, 0, 0, 100, 50)))
        #expect(line.stroke == .theme(.ink) && line.strokeWidth == 3)
        // Loose places with nothing in them aren't there.
        #expect(try back(PptxTests.item(.picture, 0, 0, 100, 50)) == nil && back(PptxTests.item(.table, 0, 0, 100, 50)) == nil)
        // Only what's said over the place's own is said.
        let plain = try #require(try back(PptxTests.item(.text, 0, 0, 100, 50) { $0.paragraphs = [SlideParagraph("a")]; $0.size = DeckSetup().style(nil, in: .blank).size; $0.isBold = false }))
        #expect(plain.size == nil && plain.isBold == nil)
        // Ink drawn by hand is a picture on top.
        let ink = try Presentation(pptx: Presentation(pages: [.init(Slide(layout: .blank, items: []), ink: PptxTests.wide)]).pptx(), inflate: PptxTests.inflate).pages[0]
        #expect(ink.slide.items.count == 1 && ink.slide.items[0].kind == .picture && ink.slide.items[0].frame == BoardRect(x: 0, y: 0, width: 960, height: 540) && ink.pictures.values.first == PptxTests.wide)
    }
}

// MARK: - What others write

/// Files as PowerPoint, Google Slides, Keynote and others write them, by hand: no more than what
/// each one's known for.
struct PptxForeignTests {
    private static let names = "xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\" xmlns:p=\"http://schemas.openxmlformats.org/presentationml/2006/main\" xmlns:mc=\"http://schemas.openxmlformats.org/markup-compatibility/2006\""
    private static let head = "<p:nvGrpSpPr><p:cNvPr id=\"1\" name=\"\"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>"

    /// A place of a master or a layout, or a shape on a slide.
    private static func sp(_ id: Int, _ place: String? = nil, box: (Int, Int, Int, Int)? = nil, props: String = "", body: String = "<a:bodyPr/>", list: String = "", isBox: Bool = false, _ words: String = "<a:p><a:endParaRPr/></a:p>") -> String {
        let spot = box.map { "<a:xfrm><a:off x=\"\($0.0)\" y=\"\($0.1)\"/><a:ext cx=\"\($0.2)\" cy=\"\($0.3)\"/></a:xfrm>" } ?? ""
        return "<p:sp><p:nvSpPr><p:cNvPr id=\"\(id)\" name=\"Shape \(id)\"/><p:cNvSpPr\(isBox ? " txBox=\"1\"" : "")/><p:nvPr>\(place.map { "<p:ph \($0)/>" } ?? "")</p:nvPr></p:nvSpPr><p:spPr>\(spot)\(props)</p:spPr><p:txBody>\(body)<a:lstStyle>\(list)</a:lstStyle>\(words)</p:txBody></p:sp>"
    }
    private static func say(_ text: String, _ look: String = "", _ inside: String = "", para: String = "") -> String { "<a:p>\(para)<a:r><a:rPr\(look)>\(inside)</a:rPr><a:t>\(text)</a:t></a:r></a:p>" }

    private static let theme = "<a:theme \(names) name=\"Office Theme\"><a:themeElements><a:clrScheme name=\"Office\"><a:dk1><a:sysClr val=\"windowText\" lastClr=\"000000\"/></a:dk1><a:lt1><a:sysClr val=\"window\" lastClr=\"FFFFFF\"/></a:lt1><a:dk2><a:srgbClr val=\"44546A\"/></a:dk2><a:lt2><a:srgbClr val=\"E7E6E6\"/></a:lt2><a:accent1><a:srgbClr val=\"4472C4\"/></a:accent1><a:accent2><a:srgbClr val=\"ED7D31\"/></a:accent2><a:accent3><a:srgbClr val=\"A5A5A5\"/></a:accent3><a:accent4><a:srgbClr val=\"FFC000\"/></a:accent4><a:accent5><a:srgbClr val=\"5B9BD5\"/></a:accent5><a:accent6><a:srgbClr val=\"70AD47\"/></a:accent6><a:hlink><a:srgbClr val=\"0563C1\"/></a:hlink><a:folHlink><a:srgbClr val=\"954F72\"/></a:folHlink></a:clrScheme>"
        + "<a:fontScheme name=\"Office\"><a:majorFont><a:latin typeface=\"Georgia\"/></a:majorFont><a:minorFont><a:latin typeface=\"Calibri\"/></a:minorFont></a:fontScheme><a:fmtScheme name=\"Office\"><a:fillStyleLst><a:solidFill><a:schemeClr val=\"phClr\"/></a:solidFill></a:fillStyleLst><a:lnStyleLst><a:ln w=\"6350\"><a:solidFill><a:schemeClr val=\"phClr\"/></a:solidFill></a:ln><a:ln w=\"12700\"><a:solidFill><a:schemeClr val=\"phClr\"/></a:solidFill></a:ln></a:lnStyleLst><a:effectStyleLst/><a:bgFillStyleLst><a:solidFill><a:schemeClr val=\"phClr\"/></a:solidFill></a:bgFillStyleLst></a:fmtScheme></a:themeElements></a:theme>"
    private static let map = "<p:clrMap bg1=\"lt1\" tx1=\"dk1\" bg2=\"lt2\" tx2=\"dk2\" accent1=\"accent1\" accent2=\"accent2\" accent3=\"accent3\" accent4=\"accent4\" accent5=\"accent5\" accent6=\"accent6\" hlink=\"hlink\" folHlink=\"folHlink\"/>"
    private static func level(_ number: Int, _ size: Int, _ bullet: String = "<a:buChar char=\"•\"/>", ink: String = "tx1") -> String {
        "<a:lvl\(number)pPr marL=\"\(228_600 * number)\" indent=\"-228600\" algn=\"l\">\(bullet)<a:defRPr sz=\"\(size)\"><a:solidFill><a:schemeClr val=\"\(ink)\"/></a:solidFill><a:latin typeface=\"+mn-lt\"/></a:defRPr></a:lvl\(number)pPr>"
    }
    /// The look of PowerPoint's own master: a title at 44 and a body whose levels have bullets.
    private static func master(_ extra: String = "", back: String = "<p:bg><p:bgRef idx=\"1001\"><a:schemeClr val=\"bg1\"/></p:bgRef></p:bg>") -> String {
        "<p:sldMaster \(names)><p:cSld>\(back)<p:spTree>\(head)\(sp(2, "type=\"title\"", box: (838_200, 365_125, 10_515_600, 1_325_563), body: "<a:bodyPr anchor=\"ctr\"/>"))\(sp(3, "type=\"body\" idx=\"1\"", box: (838_200, 1_825_625, 10_515_600, 4_351_338)))\(extra)</p:spTree></p:cSld>\(map)<p:txStyles><p:titleStyle><a:lvl1pPr algn=\"l\"><a:buNone/><a:defRPr sz=\"4400\"><a:solidFill><a:schemeClr val=\"tx1\"/></a:solidFill><a:latin typeface=\"+mj-lt\"/></a:defRPr></a:lvl1pPr></p:titleStyle><p:bodyStyle>\(level(1, 2800))\(level(2, 2400))\(level(3, 2000))</p:bodyStyle><p:otherStyle/></p:txStyles></p:sldMaster>"
    }

    private static func layout(_ type: String?, _ shapes: String, marks: String = "") -> String { "<p:sldLayout \(names)\(type.map { " type=\"\($0)\"" } ?? "")\(marks)><p:cSld name=\"One\"><p:spTree>\(head)\(shapes)</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>" }
    private static func slide(_ shapes: String, back: String = "", after: String = "<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr>", marks: String = "") -> String { "<p:sld \(names)\(marks)><p:cSld>\(back)<p:spTree>\(head)\(shapes)</p:spTree></p:cSld>\(after)</p:sld>" }

    /// A file with these slides, each on the layout of its number.
    private static func file(_ slides: [(xml: String, layout: Int)], layouts: [String], master: String = master(), size: (Int, Int) = (12_192_000, 6_858_000), more: [String: Data] = [:], relations: [Int: String] = [:]) -> Data {
        var zip = ZipWriter(listsFolders: false)
        func rels(_ list: String) -> String { "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">\(list)</Relationships>" }
        func rel(_ id: String, _ type: String, _ target: String) -> String { "<Relationship Id=\"\(id)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/\(type)\" Target=\"\(target)\"/>" }
        zip.add("[Content_Types].xml", text: "<Types/>")
        zip.add("_rels/.rels", text: rels(rel("rId1", "officeDocument", "/ppt/presentation.xml")))
        // The slides' files are numbered backwards: the order is the presentation's.
        zip.add("ppt/presentation.xml", text: "<p:presentation \(names)><p:sldMasterIdLst><p:sldMasterId id=\"2147483648\" r:id=\"rIdM\"/></p:sldMasterIdLst><p:sldIdLst>\(slides.indices.map { "<p:sldId id=\"\(256 + $0)\" r:id=\"rId\($0)\"/>" }.joined())</p:sldIdLst><p:sldSz cx=\"\(size.0)\" cy=\"\(size.1)\"/><p:notesSz cx=\"1\" cy=\"1\"/></p:presentation>")
        zip.add("ppt/_rels/presentation.xml.rels", text: rels(rel("rIdM", "slideMaster", "slideMasters/slideMaster1.xml") + slides.indices.map { rel("rId\($0)", "slide", "slides/slide\(slides.count - $0).xml") }.joined()))
        zip.add("ppt/theme/theme1.xml", text: theme)
        zip.add("ppt/slideMasters/slideMaster1.xml", text: master)
        zip.add("ppt/slideMasters/_rels/slideMaster1.xml.rels", text: rels(rel("rId1", "theme", "../theme/theme1.xml") + rel("rId2", "image", "../media/logo.png")))
        for (index, layout) in layouts.enumerated() {
            zip.add("ppt/slideLayouts/slideLayout\(index + 1).xml", text: layout)
            zip.add("ppt/slideLayouts/_rels/slideLayout\(index + 1).xml.rels", text: rels(rel("rId1", "slideMaster", "../slideMasters/slideMaster1.xml")))
        }
        for (index, slide) in slides.enumerated() {
            zip.add("ppt/slides/slide\(slides.count - index).xml", text: slide.xml)
            zip.add("ppt/slides/_rels/slide\(slides.count - index).xml.rels", text: rels(rel("rId1", "slideLayout", "../slideLayouts/slideLayout\(slide.layout).xml") + (relations[index] ?? "")))
        }
        for (path, data) in more { zip.add(path, data) }
        return zip.archive()
    }
    private static func link(_ id: String, _ type: String, _ target: String) -> String { "<Relationship Id=\"\(id)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/\(type)\" Target=\"\(target)\"/>" }

    private func read(_ data: Data) throws -> Presentation { try Presentation(pptx: data, inflate: PptxTests.inflate) }

    // MARK: PowerPoint

    @Test func powerPointsPlacesAreInheritedThroughLayoutAndMaster() throws {
        let cover = Self.layout("title", Self.sp(2, "type=\"ctrTitle\"", box: (1_524_000, 1_122_363, 9_144_000, 2_387_600), body: "<a:bodyPr anchor=\"b\"/>", list: "<a:lvl1pPr algn=\"ctr\"><a:defRPr sz=\"6000\"/></a:lvl1pPr>") + Self.sp(3, "type=\"subTitle\" idx=\"1\"", box: (1_524_000, 3_602_038, 9_144_000, 1_655_762), list: "<a:lvl1pPr marL=\"0\" indent=\"0\" algn=\"ctr\"><a:buNone/><a:defRPr sz=\"2400\"/></a:lvl1pPr>"))
        let content = Self.layout("obj", Self.sp(2, "type=\"title\"") + Self.sp(3, "idx=\"1\""))
        let deck = try read(Self.file([
            (Self.slide(Self.sp(2, "type=\"ctrTitle\"", Self.say("Anatomía")) + Self.sp(3, "type=\"subTitle\" idx=\"1\"", Self.say("Clase 1"))), 1),
            (Self.slide(Self.sp(2, "type=\"title\"", Self.say("El corazón")) + Self.sp(3, "idx=\"1\"", body: "<a:bodyPr><a:normAutofit fontScale=\"50000\" lnSpcReduction=\"20000\"/></a:bodyPr>",
                Self.say("Uno") + Self.say("Dos", para: "<a:pPr lvl=\"1\"/>") + Self.say("Tres", para: "<a:pPr marL=\"0\" indent=\"0\"><a:buNone/></a:pPr>") + Self.say("Cuatro", para: "<a:pPr marL=\"514350\" indent=\"-514350\"><a:buFont typeface=\"+mj-lt\"/><a:buAutoNum type=\"arabicPeriod\"/></a:pPr>"))
                + Self.sp(4, "type=\"sldNum\" sz=\"quarter\" idx=\"12\"", "<a:p><a:fld id=\"{0}\" type=\"slidenum\"><a:rPr/><a:t>2</a:t></a:fld></a:p>") + Self.sp(5, "type=\"ftr\" sz=\"quarter\" idx=\"11\"", Self.say("Pie")), marks: " show=\"0\""), 2),
        ], layouts: [cover, content]))
        #expect(deck.setup.theme == .swiss && deck.setup.accent == 0x4472C4 && deck.setup.shape == .wide && deck.setup.showsNumbers && deck.setup.footer == "Pie" && deck.setup.transition == .none)
        let first = deck.pages[0].slide, second = deck.pages[1].slide
        #expect(first.layout == .title && first.items.map(\.role) == [.title, .subtitle] && first.background == .hex(0xFFFFFF))
        // Black on white, where the cover here would have it white on its accent: it's said.
        let title = first.items[0]
        #expect(title.text == "Anatomía" && title.size == 60 && title.align == .center && title.anchor == nil && title.paint == nil && title.face == .georgia && title.isBold == false)
        let frame = try #require(title.frame)
        #expect(abs(frame.x - 127.2) < 0.01 && abs(frame.y - 91.98) < 0.01 && abs(frame.width - 705.6) < 0.01, "its layout's, without the air of its box")
        #expect(second.layout == .content && second.isHidden && second.items.map(\.role) == [.title, .body] && second.background == nil)
        #expect(second.items[0].anchor == .middle && second.items[0].size == 44)
        let body = second.items[1]
        #expect(body.paragraphs.map(\.marker) == [.bullet, .bullet, .none, .number] && body.paragraphs.map(\.level) == [0, 1, 0, 0] && body.face == .calibri)
        #expect(body.size == 14 && body.paragraphs[1].rich.marks(at: 0).size == nil, "shrunk to half by PowerPoint, and the second level about as small as ours")
    }

    @Test func colorsGoThroughTheMapAndWhatIsDoneToThem() throws {
        func box(_ id: Int, _ color: String) -> String { Self.sp(id, box: (id * 100_000, 0, 1_000_000, 500_000), props: "<a:prstGeom prst=\"rect\"/><a:solidFill>\(color)</a:solidFill>", Self.say("a")) }
        let shapes = [
            "<a:schemeClr val=\"accent1\"><a:lumMod val=\"75000\"/></a:schemeClr>", "<a:schemeClr val=\"accent1\"><a:lumMod val=\"40000\"/><a:lumOff val=\"60000\"/></a:schemeClr>", "<a:schemeClr val=\"accent1\"/>",
            "<a:prstClr val=\"white\"/>", "<a:srgbClr val=\"FF0000\"><a:shade val=\"50000\"/></a:srgbClr>", "<a:hslClr hue=\"7200000\" sat=\"100000\" lum=\"50000\"/>", "<a:schemeClr val=\"bg1\"/>",
        ].enumerated().map { box($0 + 2, $1) }.joined()
        let turned = "<p:clrMapOvr><a:overrideClrMapping bg1=\"dk1\" tx1=\"lt1\" bg2=\"dk2\" tx2=\"lt2\" accent1=\"accent2\" accent2=\"accent2\" accent3=\"accent3\" accent4=\"accent4\" accent5=\"accent5\" accent6=\"accent6\" hlink=\"hlink\" folHlink=\"folHlink\"/></p:clrMapOvr>"
        let dark = "<p:bg><p:bgPr><a:solidFill><a:schemeClr val=\"bg1\"/></a:solidFill><a:effectLst/></p:bgPr></p:bg>"
        let deck = try read(Self.file([(Self.slide(shapes), 1), (Self.slide(Self.sp(2, box: (0, 0, 5_000_000, 900_000), isBox: true, Self.say("Claro sobre oscuro")) + box(3, "<a:schemeClr val=\"accent1\"/>"), back: dark, after: turned), 1)], layouts: [Self.layout("blank", "")]))
        let fills = deck.pages[0].slide.items.map(\.fill)
        func near(_ paint: SlidePaint?, _ value: UInt32) -> Bool { if case .hex(let own)? = paint { Pptx.distance(own, value) < 8 } else { false } }
        #expect(near(fills[0], 0x2F5597) && near(fills[1], 0xB4C7E7) && fills[2] == .theme(.accent) && fills[4].map { if case .hex(let value) = $0 { value >> 16 == 0xBC } else { false } } == true && near(fills[5], 0x00FF00), "\(fills)")
        #expect(fills[6] == .theme(.background))
        let slide = deck.pages[1].slide
        #expect(slide.background == .hex(0) && slide.items[0].paint == nil && slide.items[1].fill == .hex(0xED7D31), "\(slide.items.map(\.paint)) \(slide.items.map(\.fill))")
    }

    @Test func groupsComeApartWhereTheyWere() throws {
        // A group twice as wide as it's measured, turned a quarter; in it, another in a mirror.
        let inner = "<p:grpSp><p:nvGrpSpPr><p:cNvPr id=\"9\" name=\"\"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm flipH=\"1\"><a:off x=\"0\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"1270000\"/><a:chOff x=\"0\" y=\"0\"/><a:chExt cx=\"1270000\" cy=\"1270000\"/></a:xfrm></p:grpSpPr>\(Self.sp(4, box: (0, 0, 127_000, 254_000), props: "<a:prstGeom prst=\"ellipse\"/><a:grpFill/>"))</p:grpSp>"
        let group = "<p:grpSp><p:nvGrpSpPr><p:cNvPr id=\"8\" name=\"\"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm rot=\"5400000\"><a:off x=\"2540000\" y=\"2540000\"/><a:ext cx=\"2540000\" cy=\"1270000\"/><a:chOff x=\"0\" y=\"0\"/><a:chExt cx=\"1270000\" cy=\"1270000\"/></a:xfrm><a:solidFill><a:srgbClr val=\"112233\"/></a:solidFill></p:grpSpPr>\(inner)</p:grpSp>"
        let item = try #require(try read(Self.file([(Self.slide(group), 1)], layouts: [Self.layout("blank", "")])).pages[0].slide.items.first)
        // In its group it's 10 by 20 at the top right, in the mirror; twice as wide, at 280…300 across and 200…220 down;
        // and round the group's middle (300, 250), a quarter.
        #expect(item.shape == .ellipse && item.fill == .hex(0x112233))
        let middle = try #require(item.frame?.center)
        #expect(abs(middle.x - 340) < 0.01 && abs(middle.y - 340) < 0.01 && abs(item.frame!.width - 20) < 0.01 && abs(item.frame!.height - 20) < 0.01 && abs(item.angle - .pi / 2) < 1e-4, "\(middle) \(item.frame!) \(item.angle)")
    }

    @Test func whatTheMasterPaintsIsBehindEverySlide() throws {
        let logo = "<p:pic><p:nvPicPr><p:cNvPr id=\"9\" name=\"Logo\"/><p:cNvPicPr/><p:nvPr userDrawn=\"1\"/></p:nvPicPr><p:blipFill><a:blip r:embed=\"rId2\"/><a:stretch><a:fillRect/></a:stretch></p:blipFill><p:spPr><a:xfrm><a:off x=\"10160000\" y=\"127000\"/><a:ext cx=\"1422400\" cy=\"800100\"/></a:xfrm><a:prstGeom prst=\"rect\"/></p:spPr></p:pic>"
        let band = Self.sp(7, box: (0, 6_350_000, 12_192_000, 508_000), props: "<a:prstGeom prst=\"rect\"/><a:solidFill><a:schemeClr val=\"accent2\"/></a:solidFill>")
        let photo = "<p:bg><p:bgPr><a:blipFill><a:blip r:embed=\"rId7\"/><a:stretch/></a:blipFill><a:effectLst/></p:bgPr></p:bg>"
        let deck = try read(Self.file([(Self.slide(Self.sp(2, "type=\"title\"", Self.say("Uno"))), 1), (Self.slide(Self.sp(2, "type=\"title\"", Self.say("Dos"))), 1), (Self.slide(Self.sp(2, "type=\"title\"", Self.say("Tres")), back: photo, marks: " showMasterSp=\"0\""), 1)],
                                      layouts: [Self.layout("titleOnly", Self.sp(2, "type=\"title\"") + band)], master: Self.master(logo), more: ["ppt/media/logo.png": PptxTests.wide, "ppt/media/back.png": PptxTests.tall], relations: [2: Self.link("rId7", "image", "../media/back.png")]))
        let items = deck.pages[0].slide.items
        #expect(items.map(\.kind) == [.picture, .shape, .text] && items[0].fits && items[1].fill == .hex(0xED7D31) && items[2].role == .title && deck.pages[0].pictures[items[0].picture!] == PptxTests.wide)
        // The same thing in both, so it stays still between them.
        #expect(deck.pages[1].slide.items[0].id == items[0].id)
        let last = deck.pages[2]
        #expect(last.slide.items.map(\.kind) == [.picture, .text] && last.slide.items[0].frame == BoardRect(x: 0, y: 0, width: 960, height: 540) && last.pictures.values.first == PptxTests.tall)
    }

    @Test func croppedPhotosFillTheirFrameAndTheRestAreSeenWhole() throws {
        func pic(_ id: Int, _ crop: String, _ width: Int, _ height: Int, turn: String = "") -> String { "<p:pic><p:nvPicPr><p:cNvPr id=\"\(id)\" name=\"\" descr=\"Una foto&#10;grande\"/><p:cNvPicPr/><p:nvPr/></p:nvPicPr><p:blipFill><a:blip r:embed=\"rId5\"><a:alphaModFix amt=\"40000\"/></a:blip>\(crop)<a:stretch><a:fillRect/></a:stretch></p:blipFill><p:spPr><a:xfrm\(turn)><a:off x=\"0\" y=\"0\"/><a:ext cx=\"\(width)\" cy=\"\(height)\"/></a:xfrm><a:prstGeom prst=\"roundRect\"><a:avLst><a:gd name=\"adj\" fmla=\"val 10000\"/></a:avLst></a:prstGeom></p:spPr></p:pic>" }
        let shapes = pic(2, "<a:srcRect l=\"10000\" r=\"33750\"/>", 1_270_000, 1_270_000) + pic(3, "<a:srcRect/>", 1_270_000, 714_375) + pic(4, "<a:srcRect t=\"-20000\" b=\"-20000\"/>", 1_270_000, 1_000_000)
            + pic(5, "", 1_270_000, 850_000) + pic(6, "", 2_540_000, 635_000) + pic(7, "", 1_270_000, 714_375).replacingOccurrences(of: "rId5", with: "rId6")
        let page = try read(Self.file([(Self.slide(shapes), 1)], layouts: [Self.layout("blank", "")], more: ["ppt/media/a.png": PptxTests.wide, "ppt/media/b.emf": Data([1, 0, 0, 0, 9, 9])], relations: [0: Self.link("rId5", "image", "../media/a.png") + Self.link("rId6", "image", "../media/b.emf")])).pages[0]
        // The one drawn in Windows' own way can't be shown.
        #expect(page.slide.items.map(\.fits) == [false, true, true, false, true] && page.pictures.count == 1)
        #expect(page.slide.items[0].corner == 10 && page.slide.items[0].opacity == 0.4 && page.slide.items[0].text == "Una foto\ngrande")
    }

    @Test func linesGoTheWayTheyWent() throws {
        func line(_ id: Int, _ marks: String, _ ends: String, height: Int = 1_270_000) -> String { "<p:cxnSp><p:nvCxnSpPr><p:cNvPr id=\"\(id)\" name=\"\"/><p:cNvCxnSpPr/><p:nvPr/></p:nvCxnSpPr><p:spPr><a:xfrm\(marks)><a:off x=\"1270000\" y=\"1270000\"/><a:ext cx=\"2540000\" cy=\"\(height)\"/></a:xfrm><a:prstGeom prst=\"straightConnector1\"><a:avLst/></a:prstGeom><a:ln>\(ends)</a:ln></p:spPr><p:style><a:lnRef idx=\"2\"><a:schemeClr val=\"accent1\"/></a:lnRef><a:fillRef idx=\"0\"><a:schemeClr val=\"accent1\"/></a:fillRef><a:effectRef idx=\"0\"><a:schemeClr val=\"accent1\"/></a:effectRef><a:fontRef idx=\"minor\"><a:schemeClr val=\"tx1\"/></a:fontRef></p:style></p:cxnSp>" }
        let arrow = "<a:tailEnd type=\"triangle\"/>", tail = "<a:headEnd type=\"arrow\"/>"
        let items = try read(Self.file([(Self.slide(line(2, "", arrow) + line(3, " flipV=\"1\"", arrow) + line(4, " flipH=\"1\"", arrow) + line(5, "", tail) + line(6, " flipH=\"1\"", "<a:prstDash val=\"sysDash\"/>") + line(7, "", "<a:noFill/>")), 1)], layouts: [Self.layout("blank", "")])).pages[0].slide.items
        /// Where its head is.
        func end(_ item: SlideItem) -> (Double, Double) {
            let frame = item.frame!, x = frame.width / 2, y = item.isRising ? -frame.height / 2 : frame.height / 2
            return ((frame.center.x + x * cos(item.angle) - y * sin(item.angle)).rounded(), (frame.center.y + x * sin(item.angle) + y * cos(item.angle)).rounded())
        }
        #expect(items.count == 5 && items.allSatisfy { $0.kind == .line && $0.stroke == .theme(.accent) && $0.strokeWidth == 1 })
        #expect(end(items[0]) == (300, 200) && end(items[1]) == (300, 100) && end(items[2]) == (100, 200) && end(items[3]) == (100, 100))
        #expect(items[4].isRising && !items[4].hasHead && items[4].isDashed && items[4].angle == 0)
    }

    @Test func shapesAreTheNearestOfOurs() throws {
        func form(_ id: Int, _ name: String, _ words: String = "<a:p><a:endParaRPr/></a:p>") -> String { Self.sp(id, box: (0, 0, 1_270_000, 635_000), props: "<a:prstGeom prst=\"\(name)\"><a:avLst/></a:prstGeom><a:solidFill><a:srgbClr val=\"445566\"/></a:solidFill>", words) }
        let down = form(41, "triangle").replacingOccurrences(of: "<a:xfrm>", with: "<a:xfrm flipV=\"1\">")
        #expect(try read(Self.file([(Self.slide(down + form(42, "flowChartMerge")), 1)], layouts: [Self.layout("blank", "")])).pages[0].slide.items.allSatisfy { $0.shape == .triangle && abs(abs($0.angle) - .pi) < 1e-4 })
        let names = ["rect", "roundRect", "flowChartTerminator", "flowChartDecision", "star8", "rtTriangle", "hexagon", "rightArrow", "leftBrace", "donut", "cloud"]
        let items = try read(Self.file([(Self.slide(names.enumerated().map { form($0 + 2, $1) }.joined() + form(40, "leftBrace", Self.say("Con palabras"))), 1)], layouts: [Self.layout("blank", "")])).pages[0].slide.items
        #expect(items.map(\.kind) == [.shape, .shape, .shape, .shape, .shape, .shape, .shape, .line, .shape, .shape, .shape])
        #expect(items.filter { $0.kind == .shape }.map(\.shape) == [.rectangle, .rectangle, .pill, .diamond, .star, .triangle, .rectangle, .ellipse, .ellipse, .rectangle])
        #expect(abs(items[1].corner - 8.33) < 0.01 && items[7].hasHead && items[7].stroke == .hex(0x445566) && items[8].fill == nil && items[8].strokeWidth == 12.5 && items[10].text == "Con palabras")
    }

    @Test func whatOnlyNewerOnesKnowHasAWayAround() throws {
        // Ink, a chart of the new kinds and a formula: a choice nobody here understands, and what's shown instead.
        let ink = "<mc:AlternateContent><mc:Choice Requires=\"p14\"><p:contentPart r:id=\"rId9\"/></mc:Choice><mc:Fallback>\(Self.sp(5, box: (0, 0, 1_270_000, 635_000), props: "<a:prstGeom prst=\"rect\"/><a:solidFill><a:srgbClr val=\"010203\"/></a:solidFill>"))</mc:Fallback></mc:AlternateContent>"
        let known = "<mc:AlternateContent><mc:Choice Requires=\"a14\">\(Self.sp(6, box: (0, 0, 1_270_000, 635_000), isBox: true, Self.say("La primera")))</mc:Choice><mc:Fallback>\(Self.sp(6, box: (0, 0, 1_270_000, 635_000), isBox: true, Self.say("La otra")))</mc:Fallback></mc:AlternateContent>"
        let after = "<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr><mc:AlternateContent><mc:Choice xmlns:p159=\"x\" Requires=\"p159\"><p:transition spd=\"slow\"><p159:morph option=\"byObject\"/></p:transition></mc:Choice><mc:Fallback><p:transition spd=\"slow\"><p:fade/></p:transition></mc:Fallback></mc:AlternateContent>"
        let plain = "<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr><p:transition><p:push/></p:transition>", newer = "<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr><mc:AlternateContent><mc:Choice xmlns:p14=\"x\" Requires=\"p14\"><p:transition p14:dur=\"1200\"><p14:warp dir=\"in\"/></p:transition></mc:Choice><mc:Fallback><p:transition><p:fade/></p:transition></mc:Fallback></mc:AlternateContent>"
        let deck = try read(Self.file([(Self.slide(ink + known, after: after), 1), (Self.slide("", after: plain), 1), (Self.slide("", after: plain), 1), (Self.slide("", after: newer), 1), (Self.slide(""), 1)], layouts: [Self.layout("blank", "")]))
        #expect(deck.pages[0].slide.items.map(\.fill) == [.hex(0x010203), nil] && deck.pages[0].slide.items[1].text == "La primera")
        // The deck's is what most have.
        #expect(deck.setup.transition == .push && deck.pages.map(\.slide.transition) == [.morph, nil, nil, .zoom, SlideTransition.none])
    }

    @Test func aDiagramIsItsShapesOrItsWords() throws {
        let frame = "<p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id=\"4\" name=\"Diagram\"/><p:cNvGraphicFramePr/><p:nvPr/></p:nvGraphicFramePr><p:xfrm><a:off x=\"1270000\" y=\"1270000\"/><a:ext cx=\"5080000\" cy=\"2540000\"/></p:xfrm><a:graphic><a:graphicData uri=\"http://schemas.openxmlformats.org/drawingml/2006/diagram\"><dgm:relIds xmlns:dgm=\"d\" r:dm=\"rId5\" r:lo=\"rId6\"/></a:graphicData></a:graphic></p:graphicFrame>"
        let data = "<dgm:dataModel xmlns:dgm=\"d\" \(Self.names)><dgm:ptLst><dgm:pt modelId=\"1\" type=\"doc\"/><dgm:pt modelId=\"2\"><dgm:t><a:bodyPr/><a:p><a:r><a:t>Uno</a:t></a:r></a:p></dgm:t></dgm:pt><dgm:pt modelId=\"3\"><dgm:t><a:bodyPr/><a:p><a:r><a:t>Dos</a:t></a:r></a:p></dgm:t></dgm:pt></dgm:ptLst><dgm:extLst><a:ext uri=\"x\"><dsp:dataModelExt xmlns:dsp=\"s\" relId=\"rId9\"/></a:ext></dgm:extLst></dgm:dataModel>"
        let drawing = "<dsp:drawing xmlns:dsp=\"s\" \(Self.names)><dsp:spTree><dsp:nvGrpSpPr/><dsp:grpSpPr/><dsp:sp modelId=\"{1}\"><dsp:nvSpPr><dsp:cNvPr id=\"0\" name=\"\"/><dsp:cNvSpPr/></dsp:nvSpPr><dsp:spPr><a:xfrm><a:off x=\"127000\" y=\"0\"/><a:ext cx=\"1270000\" cy=\"635000\"/></a:xfrm><a:prstGeom prst=\"roundRect\"/><a:solidFill><a:schemeClr val=\"accent1\"/></a:solidFill></dsp:spPr><dsp:style><a:lnRef idx=\"0\"><a:schemeClr val=\"accent1\"/></a:lnRef><a:fontRef idx=\"minor\"><a:schemeClr val=\"lt1\"/></a:fontRef></dsp:style><dsp:txBody><a:bodyPr anchor=\"ctr\"/><a:p><a:pPr algn=\"ctr\"/><a:r><a:rPr sz=\"2000\"/><a:t>Uno</a:t></a:r></a:p></dsp:txBody></dsp:sp></dsp:spTree></dsp:drawing>"
        let links = Self.link("rId5", "diagramData", "../diagrams/data1.xml") + "<Relationship Id=\"rId9\" Type=\"http://schemas.microsoft.com/office/2007/relationships/diagramDrawing\" Target=\"../diagrams/drawing1.xml\"/>"
        let drawn = try read(Self.file([(Self.slide(frame), 1)], layouts: [Self.layout("blank", "")], more: ["ppt/diagrams/data1.xml": Data(data.utf8), "ppt/diagrams/drawing1.xml": Data(drawing.utf8)], relations: [0: links])).pages[0].slide.items
        #expect(drawn.count == 1 && drawn[0].kind == .shape && drawn[0].text == "Uno" && drawn[0].frame == BoardRect(x: 110, y: 100, width: 100, height: 50) && drawn[0].fill == .theme(.accent) && drawn[0].size == 20 && drawn[0].paint == nil, "white over the accent, as ours")
        let told = try read(Self.file([(Self.slide(frame), 1)], layouts: [Self.layout("blank", "")], more: ["ppt/diagrams/data1.xml": Data(data.utf8)], relations: [0: Self.link("rId5", "diagramData", "../diagrams/data1.xml")])).pages[0].slide.items
        #expect(told.map(\.text) == ["Uno\nDos"])
    }

    @Test func tablesAndChartsKeepTheirNumbers() throws {
        func frame(_ id: Int, _ place: String, _ inside: String, _ kind: String) -> String { "<p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id=\"\(id)\" name=\"\"/><p:cNvGraphicFramePr/><p:nvPr>\(place)</p:nvPr></p:nvGraphicFramePr><p:xfrm><a:off x=\"838200\" y=\"1825625\"/><a:ext cx=\"10515600\" cy=\"4351338\"/></p:xfrm><a:graphic><a:graphicData uri=\"http://schemas.openxmlformats.org/drawingml/2006/\(kind)\">\(inside)</a:graphicData></a:graphic></p:graphicFrame>" }
        func cell(_ text: String, _ marks: String = "") -> String { "<a:tc\(marks)><a:txBody><a:bodyPr/><a:lstStyle/>\(Self.say(text, " sz=\"1200\""))</a:txBody><a:tcPr/></a:tc>" }
        let table = "<a:tbl><a:tblPr firstRow=\"1\" bandRow=\"1\"/><a:tblGrid><a:gridCol w=\"100\"/><a:gridCol w=\"100\"/><a:gridCol w=\"100\"/></a:tblGrid><a:tr h=\"10\">\(cell("Ancha", " gridSpan=\"2\""))\(cell("no", " hMerge=\"1\""))\(cell("C"))</a:tr><a:tr h=\"10\">\(cell("1"))\(cell("2"))\(cell("3"))</a:tr></a:tbl>"
        func ser(_ index: Int, _ name: String, _ values: [Int: String], _ cat: String) -> String { "<c:ser><c:idx val=\"\(index)\"/><c:order val=\"\(index)\"/><c:tx><c:strRef><c:f>Hoja1!$B$1</c:f><c:strCache><c:ptCount val=\"1\"/><c:pt idx=\"0\"><c:v>\(name)</c:v></c:pt></c:strCache></c:strRef></c:tx>\(cat)<c:val><c:numRef><c:f>x</c:f><c:numCache><c:formatCode>General</c:formatCode><c:ptCount val=\"3\"/>\(values.sorted { $0.key < $1.key }.map { "<c:pt idx=\"\($0.key)\"><c:v>\($0.value)</c:v></c:pt>" }.joined())</c:numCache></c:numRef></c:val></c:ser>" }
        let days = "<c:cat><c:numRef><c:f>x</c:f><c:numCache><c:formatCode>m/d/yyyy</c:formatCode><c:ptCount val=\"3\"/><c:pt idx=\"0\"><c:v>45292</c:v></c:pt><c:pt idx=\"1\"><c:v>45323</c:v></c:pt></c:numCache></c:numRef></c:cat>"
        let both = "<c:chartSpace xmlns:c=\"c\" \(Self.names)><mc:AlternateContent><mc:Choice Requires=\"c14\"/><mc:Fallback/></mc:AlternateContent><c:chart><c:plotArea><c:barChart><c:barDir val=\"col\"/>\(ser(0, "Ventas", [0: "1.5", 2: "4E1"], days))<c:dLbls><c:showVal val=\"1\"/></c:dLbls></c:barChart><c:lineChart>\(ser(1, "Meta", [0: "2", 1: "3", 2: "nada"], days))</c:lineChart></c:plotArea></c:chart></c:chartSpace>"
        let layout = Self.layout("obj", Self.sp(2, "type=\"title\"") + Self.sp(3, "idx=\"1\""))
        let deck = try read(Self.file([
            (Self.slide(Self.sp(2, "type=\"title\"", Self.say("Tabla")) + frame(4, "<p:ph idx=\"1\"/>", table, "table")), 1),
            (Self.slide(Self.sp(2, "type=\"title\"", Self.say("Gráfico")) + frame(4, "<p:ph idx=\"1\"/>", "<c:chart xmlns:c=\"c\" r:id=\"rId8\"/>", "chart")), 1),
        ], layouts: [layout], more: ["ppt/charts/chart1.xml": Data(both.utf8)], relations: [1: Self.link("rId8", "chart", "../charts/chart1.xml")]))
        #expect(deck.pages.map(\.slide.layout) == [.table, .chart] && deck.pages[0].slide.items[1].role == .table && deck.pages[1].slide.items[1].role == .chart)
        #expect(deck.pages[0].slide.items[1].table == TableContent(rows: [["Ancha", "", "C"], ["1", "2", "3"]], hasHeaderRow: true) && deck.pages[0].slide.items[1].size == 12)
        let chart = try #require(deck.pages[1].slide.items[1].chart)
        #expect(chart.kind == .columns && chart.showsValues && chart.labels == ["2024-01-01", "2024-02-01", ""] && chart.series == [.init(name: "Ventas", values: [1.5, nil, 40]), .init(name: "Meta", values: [2, 3, nil])])
    }

    @Test func clicksAreSteps() throws {
        func effect(_ target: String, _ node: String, _ kind: String = "entr") -> String { "<p:par><p:cTn id=\"5\" presetID=\"1\" presetClass=\"\(kind)\" nodeType=\"\(node)\"><p:childTnLst><p:set><p:cBhvr><p:cTn id=\"6\" dur=\"1\"/><p:tgtEl>\(target)</p:tgtEl></p:cBhvr></p:set></p:childTnLst></p:cTn></p:par>" }
        func touch(_ effects: String) -> String { "<p:par><p:cTn id=\"3\" fill=\"hold\"><p:childTnLst><p:par><p:cTn id=\"4\" fill=\"hold\"><p:childTnLst>\(effects)</p:childTnLst></p:cTn></p:par></p:childTnLst></p:cTn></p:par>" }
        func shape(_ id: Int) -> String { "<p:spTgt spid=\"\(id)\"/>" }
        func line(_ id: Int, _ from: Int, _ to: Int) -> String { "<p:spTgt spid=\"\(id)\"><p:txEl><p:pRg st=\"\(from)\" end=\"\(to)\"/></p:txEl></p:spTgt>" }
        let timing = "<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr><p:timing><p:tnLst><p:par><p:cTn id=\"1\" nodeType=\"tmRoot\"><p:childTnLst><p:seq><p:cTn id=\"2\" nodeType=\"mainSeq\"><p:childTnLst>\(touch(effect(shape(2), "withEffect")))\(touch(effect(shape(3), "clickEffect") + effect(shape(4), "withEffect")))\(touch(effect(shape(3), "clickEffect", "emph")))\(touch(effect(line(5, 0, 0), "clickEffect")))\(touch(effect(line(5, 1, 2), "clickEffect")))</p:childTnLst></p:cTn></p:seq></p:childTnLst></p:cTn></p:par></p:tnLst></p:timing>"
        let boxes = (2...5).map { Self.sp($0, box: (0, $0 * 600_000, 2_000_000, 500_000), isBox: true, Self.say("Uno") + Self.say("Dos") + Self.say("Tres")) }.joined()
        let items = try read(Self.file([(Self.slide(boxes, after: timing), 1)], layouts: [Self.layout("blank", "")])).pages[0].slide.items
        #expect(items.map(\.step) == [nil, 1, 1, 3] && items.map(\.stepsLines) == [false, false, false, true])
    }

    // MARK: Google Slides, Keynote and the rest

    @Test func googlesSmallerSlidesGrowToOurs() throws {
        // 10 by 5.6 inches, its own names for its layouts, and everything said on each run.
        let layout = Self.layout("twoColTx", Self.sp(2, "type=\"title\"", box: (311_700, 445_025, 8_520_600, 572_700), body: "<a:bodyPr lIns=\"91425\" tIns=\"91425\" rIns=\"91425\" bIns=\"91425\" anchor=\"t\"><a:normAutofit/></a:bodyPr>") + Self.sp(3, "idx=\"1\" type=\"body\"", box: (311_700, 1_152_475, 3_999_900, 3_416_400)) + Self.sp(4, "idx=\"2\" type=\"body\"", box: (4_832_400, 1_152_475, 3_999_900, 3_416_400)))
        let run = "<a:solidFill><a:srgbClr val=\"CC0000\"/></a:solidFill><a:latin typeface=\"Montserrat\"/>"
        let page = try read(Self.file([(Self.slide(Self.sp(2, "type=\"title\"", Self.say("Hola", " lang=\"es\" sz=\"2800\" b=\"1\"", run)) + Self.sp(3, "idx=\"1\" type=\"body\"", Self.say("Izquierda", " sz=\"1400\"")) + Self.sp(4, "idx=\"2\" type=\"body\"", "<a:p><a:r><a:rPr sz=\"1400\"/><a:t>A la </a:t></a:r><a:r><a:rPr sz=\"2100\" b=\"1\" u=\"sng\"/><a:t>der</a:t></a:r></a:p>")), 1)], layouts: [layout], size: (9_144_000, 5_143_500))).pages[0]
        let items = page.slide.items
        #expect(page.slide.layout == .twoColumns && items.map(\.role) == [.title, .left, .right])
        #expect(items[0].size == 37.33 && items[0].paint == .hex(0xCC0000) && items[0].face == .avenir && items[0].isBold == nil, "a third bigger, as the slide")
        #expect(abs(items[0].frame!.x - (24.5433 + 7.1988) * 4 / 3) < 0.01 && abs(items[0].frame!.y - (35.0413 + 7.1988) * 4 / 3) < 0.01)
        let marks = items[2].paragraphs[0].rich
        #expect(items[2].size == 18.67 && marks.marks(at: 0).isEmpty && marks.marks(at: 5).size == 28 && marks.marks(at: 5).styles == [.bold, .underline])
    }

    @Test func keynotesOwnDrawingIsKnownByItsCorners() throws {
        func custom(_ id: Int, _ path: String) -> String { Self.sp(id, box: (0, 0, 2_540_000, 2_540_000), props: "<a:custGeom><a:avLst/><a:pathLst><a:path w=\"21600\" h=\"21600\">\(path)</a:path></a:pathLst></a:custGeom><a:solidFill><a:srgbClr val=\"00A2FF\"/></a:solidFill>") }
        func to(_ x: Int, _ y: Int, _ name: String = "lnTo") -> String { "<a:\(name)><a:pt x=\"\(x)\" y=\"\(y)\"/></a:\(name)>" }
        func curve(_ x: Int, _ y: Int) -> String { "<a:cubicBezTo><a:pt x=\"1\" y=\"1\"/><a:pt x=\"2\" y=\"2\"/><a:pt x=\"\(x)\" y=\"\(y)\"/></a:cubicBezTo>" }
        let circle = to(21_600, 10_800, "moveTo") + curve(10_800, 21_600) + curve(0, 10_800) + curve(10_800, 0) + curve(21_600, 10_800) + "<a:close/>"
        let round = to(2160, 0, "moveTo") + to(19_440, 0) + curve(21_600, 2160) + to(21_600, 19_440) + curve(19_440, 21_600) + to(2160, 21_600) + curve(0, 19_440) + to(0, 2160) + curve(2160, 0) + "<a:close/>"
        let triangle = to(0, 21_600, "moveTo") + to(10_800, 0) + to(21_600, 21_600) + "<a:close/>", drawing = to(0, 0, "moveTo") + (1...30).map { curve($0 * 700, ($0 * 5000) % 21_600) }.joined()
        // One from the foot to the top, and a wave with a flat foot, which is none of ours.
        let rising = custom(6, to(0, 21_600, "moveTo") + to(21_600, 0)).replacingOccurrences(of: "</p:spPr>", with: "<a:ln w=\"25400\"><a:solidFill><a:srgbClr val=\"FF0000\"/></a:solidFill></a:ln></p:spPr>")
        let wave = to(0, 3000, "moveTo") + curve(5000, 6000) + curve(10_000, 3000) + curve(15_000, 6000) + curve(21_600, 3000) + to(21_600, 21_600) + to(0, 21_600) + "<a:close/>"
        let others = try read(Self.file([(Self.slide(rising + custom(7, wave)), 1)], layouts: [Self.layout(nil, "")])).pages[0].slide.items
        #expect(others.count == 1 && others[0].kind == .line && others[0].isRising && others[0].strokeWidth == 2)
        let items = try read(Self.file([(Self.slide(custom(2, circle) + custom(3, round) + custom(4, triangle) + custom(5, drawing)), 1)], layouts: [Self.layout(nil, "")], size: (24_384_000, 13_716_000))).pages[0].slide.items
        #expect(items.map(\.shape) == [.ellipse, .rectangle, .triangle] && abs(items[1].corner - 10) < 0.2 && items[0].frame == BoardRect(x: 0, y: 0, width: 100, height: 100))
    }

    @Test func aBackgroundMadeOfARectangleIsTheBackground() throws {
        let deck = try read(Self.file([(Self.slide(Self.sp(2, box: (0, 0, 12_192_000, 6_858_000), props: "<a:prstGeom prst=\"rect\"/><a:solidFill><a:srgbClr val=\"0F1218\"/></a:solidFill>") + Self.sp(3, box: (0, 0, 3_000_000, 900_000), isBox: true, Self.say("Blanco", "", "<a:solidFill><a:srgbClr val=\"FFFFFF\"/></a:solidFill>"))), 1)], layouts: [Self.layout("title", "")]))
        #expect(deck.setup.theme == .night && deck.pages[0].slide.layout == .blank && deck.pages[0].slide.background == nil && deck.pages[0].slide.items.map(\.text) == ["Blanco"] && deck.pages[0].slide.items[0].paint == nil)
    }

    @Test func emptyPlacesStayOnlyWhereOursHasThem() throws {
        let layout = Self.layout("picTx", Self.sp(2, "type=\"title\"") + Self.sp(3, "type=\"pic\" idx=\"1\"", box: (7_000_000, 0, 5_000_000, 6_858_000)) + Self.sp(4, "type=\"body\" idx=\"2\"", box: (838_200, 1_825_625, 5_000_000, 4_351_338)) + Self.sp(5, "type=\"body\" idx=\"13\"", box: (0, 0, 1_000_000, 1_000_000)))
        let slide = try read(Self.file([(Self.slide(Self.sp(2, "type=\"title\"", Self.say("Hola")) + Self.sp(3, "type=\"pic\" idx=\"1\"") + Self.sp(4, "type=\"body\" idx=\"2\"") + Self.sp(5, "type=\"body\" idx=\"13\"")), 1)], layouts: [layout])).pages[0].slide
        #expect(slide.layout == .pictureRight && slide.items.map(\.role) == [.title, .picture, .body] && slide.items[1].kind == .picture && slide.items[1].isEmpty)
    }

    @Test func namesOfNamespacesDoNotMatter() throws {
        let data = Self.file([(Self.slide(Self.sp(2, "type=\"title\"", Self.say("Estricto"))), 1)], layouts: [Self.layout("titleOnly", Self.sp(2, "type=\"title\""))])
        var zip = ZipWriter(listsFolders: false)
        let reader = try ZipReader(data: data)
        for entry in reader.files {
            var text = String(decoding: try reader.contents(of: entry, inflate: PptxTests.inflate), as: UTF8.self)
            for (from, to) in [("p:", "pres:"), ("a:", "draw:"), ("r:id", "rel:id"), ("xmlns:p=", "xmlns:pres="), ("xmlns:a=", "xmlns:draw="), ("xmlns:r=", "xmlns:rel="), ("http://schemas.openxmlformats.org/officeDocument/2006", "http://purl.oclc.org/ooxml/officeDocument"), ("http://schemas.openxmlformats.org/drawingml/2006/main", "http://purl.oclc.org/ooxml/drawingml/main")] {
                text = text.replacingOccurrences(of: from == "p:" || from == "a:" ? "<\(from)" : from, with: from == "p:" || from == "a:" ? "<\(to)" : to)
                if from == "p:" || from == "a:" { text = text.replacingOccurrences(of: "</\(from)", with: "</\(to)") }
            }
            zip.add(entry.path, text: text)
        }
        #expect(try read(zip.archive()).pages[0].slide[.title]?.text == "Estricto")
    }

    // MARK: Files that aren't

    @Test func whatIsNotAPresentationSaysSo() {
        var word = ZipWriter()
        word.add("word/document.xml", text: "<w:document xmlns:w=\"w\"/>")
        var broken = ZipWriter()
        broken.add("ppt/presentation.xml", text: "<p:presentation")
        // An old .ppt, or a new one with a password, starts like this.
        let old = Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]) + Data(count: 2000)
        for data in [Data(), Data("hola".utf8), old, word.archive(), broken.archive(), PptxTests.wide] { #expect(throws: Presentation.FileProblem.notAPresentation) { try read(data) } }
    }

    @Test func partsThatAreMissingAreDoneWithout() throws {
        var zip = ZipWriter()
        zip.add("ppt/presentation.xml", text: "<p:presentation \(Self.names)><p:sldIdLst><p:sldId id=\"256\" r:id=\"a\"/><p:sldId id=\"257\" r:id=\"b\"/><p:sldId id=\"258\" r:id=\"c\"/></p:sldIdLst></p:presentation>")
        zip.add("ppt/_rels/presentation.xml.rels", text: "<Relationships>\(Self.link("a", "slide", "slides/slide1.xml"))\(Self.link("b", "slide", "slides/slide2.xml"))</Relationships>")
        zip.add("ppt/slides/slide1.xml", text: Self.slide(Self.sp(2, "type=\"title\"", box: (0, 0, 1_270_000, 1_270_000), Self.say("Sola")) + Self.sp(3, "type=\"body\"", Self.say("Sin sitio")) + "<p:pic><p:blipFill><a:blip r:embed=\"nada\"/></p:blipFill></p:pic><p:graphicFrame/><p:grpSp/><p:sp/>"))
        let deck = try read(zip.archive())
        #expect(deck.pages.count == 1 && deck.pages[0].slide.items.map(\.text) == ["Sola"])
    }

    @Test func aHostileFileIsReadWithoutHarm() throws {
        // As deep as a well, a group inside another; numbers that aren't; and a layout that's its own master.
        let deep = String(repeating: "<p:grpSp>", count: 60_000) + String(repeating: "</p:grpSp>", count: 60_000)
        #expect(try read(Self.file([(Self.slide(deep), 1)], layouts: [Self.layout("blank", "")])).pages.allSatisfy(\.slide.items.isEmpty))
        let nested = String(repeating: "<p:grpSp>", count: 100) + Self.sp(2, box: (0, 0, 9, 9), Self.say("x")) + String(repeating: "</p:grpSp>", count: 100)
        #expect(try read(Self.file([(Self.slide(nested), 1)], layouts: [Self.layout("blank", "")])).pages[0].slide.items.isEmpty)
        var wild = Self.slide(Self.sp(2, box: (1, 2, 3, 4), props: "<a:prstGeom prst=\"roundRect\"><a:avLst><a:gd name=\"adj\" fmla=\"val NaN\"/></a:avLst></a:prstGeom><a:solidFill><a:srgbClr val=\"GGGGGG\"/></a:solidFill><a:ln w=\"99999999999999999999999\"/>", Self.say("x", " sz=\"-5\" baseline=\"inf\"", para: "<a:pPr lvl=\"999999999999999999999\"/>")))
        for (from, to) in [("cx=\"3\"", "cx=\"1e308\""), ("x=\"1\"", "x=\"nan\""), ("cy=\"4\"", "cy=\"-9223372036854775808\"")] { wild = wild.replacingOccurrences(of: from, with: to) }
        let deck = try read(Self.file([(wild, 1)], layouts: [Self.layout("blank", "")], size: (0, -5)))
        _ = deck.pptx()
        #expect(deck.pages.count == 1)
    }

    /// Any byte can be wrong, and any piece missing: it's read or it isn't, but nothing falls.
    @Test func damageNeverBringsItDown() throws {
        let whole = PptxTests.ways(DeckSetup(showsNumbers: true)).pptx()
        for part in 1..<40 { _ = try? read(whole.prefix(whole.count * part / 40)) }
        var seed: UInt64 = 42
        func next(_ most: Int) -> Int { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int((seed >> 33) % UInt64(most)) }
        for _ in 0..<120 {
            var data = whole
            for _ in 0..<(1 + next(30)) { data[next(data.count)] = UInt8(next(256)) }
            _ = try? read(data)
        }
        // The list of what's in it is at the end: wrong sizes and places are the ones that hurt.
        for _ in 0..<200 {
            var data = whole
            for _ in 0..<(1 + next(6)) { data[data.count - 1 - next(9000)] = [0, 0xFF, UInt8(next(256))][next(3)] }
            _ = try? read(data)
        }
    }
}
