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
        pages.append(Presentation.Page(Slide(layout: .blank, items: words, notes: "Decir esto\n\ny esto <otro> & más")))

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

    private static let inflate: ZipReader.Inflate = { compressed, size in
        var output = Data(count: size)
        let written = output.withUnsafeMutableBytes { out in compressed.withUnsafeBytes { compression_decode_buffer(out.bindMemory(to: UInt8.self).baseAddress!, size, $0.bindMemory(to: UInt8.self).baseAddress!, compressed.count, nil, COMPRESSION_ZLIB) } }
        guard written == size else { throw ZipReader.Failure.damaged("") }
        return output
    }

    private func read(_ data: Data) throws -> Presentation { try Presentation(pptx: data, inflate: Self.inflate) }

    // MARK: There and back

    /// What two presentations have to have the same: places to a hundredth of a point, turns to a
    /// ten-thousandth of a radian, and photos by what's in them, since each file gives them its names.
    /// A slide's own transition that's the deck's is the deck's.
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
