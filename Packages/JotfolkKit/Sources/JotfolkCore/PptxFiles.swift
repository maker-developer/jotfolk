import Foundation

// PowerPoint's own files, in and out. What a deck is there: a master for the slides and another for
// the covers, each with the theme's colors and faces; a layout for each of ours, with real places;
// and slides that say only what they change. So a deck taken to PowerPoint goes on being restyled in
// one place, and one that comes back is read by the same way.
//
// `PptxWriter` and its extensions write; `PptxReader` and its own read. This file is what both know.

extension Presentation {
    /// The presentation as a PowerPoint file.
    public func pptx() -> Data { PptxWriter(self).file() }

    /// Reads a PowerPoint file: PowerPoint's own, or one by Google Slides, Keynote or LibreOffice.
    public init(pptx data: Data, inflate: @escaping ZipReader.Inflate) throws {
        guard let reader = PptxReader(data, inflate: inflate) else { throw FileProblem.notAPresentation }
        self = reader.presentation()
    }
}

enum Pptx {
    static let main = "http://schemas.openxmlformats.org/presentationml/2006/main"
    static let chart = "http://schemas.openxmlformats.org/drawingml/2006/chart"
    static let table = "http://schemas.openxmlformats.org/drawingml/2006/table"
    static let compatibility = "http://schemas.openxmlformats.org/markup-compatibility/2006"
    static let names = "xmlns:a=\"\(OfficeXML.drawing)\" xmlns:r=\"\(OfficeXML.office)\" xmlns:p=\"\(main)\""

    /// The file measures in English Metric Units: 12,700 to a point.
    static let unit = 12_700.0

    /// Never past what PowerPoint keeps in 32 bits, nor something that isn't a number.
    static func emu(_ points: Double) -> Int {
        guard points.isFinite else { return 0 }
        return Int((min(max(points, -150_000), 150_000) * unit).rounded())
    }

    /// Hundredths of a point, for sizes and spaces.
    static func hundredths(_ points: Double) -> Int { points.isFinite ? Int((min(max(points, -4000), 4000) * 100).rounded()) : 0 }

    /// A size of type: PowerPoint takes from 1 point to 4,000.
    static func size(_ points: Double) -> Int { min(max(hundredths(points), 100), 400_000) }

    /// How far in a paragraph goes, and how thick a line is: no more than the file can say.
    static func inset(_ points: Double) -> Int { min(max(emu(points), -51_206_400), 51_206_400) }
    static func thickness(_ points: Double) -> Int { min(max(emu(points), 0), 20_116_800) }

    /// Text in an attribute: a new line has to be spelled out, or it reads as a space.
    static func attribute(_ text: String) -> String { OfficeXML.escaped(text).replacingOccurrences(of: "\n", with: "&#10;").replacingOccurrences(of: "\t", with: "&#9;") }

    // MARK: Colors

    /// A theme's color, by the name shapes call it. `tx1` and `bg1` go through the master's map.
    static let slots: [SlidePaint.Slot: String] = [.background: "bg1", .ink: "tx1", .surface: "bg2", .soft: "tx2", .accent: "accent1", .second: "accent2", .third: "accent3", .fourth: "accent4"]

    /// Where a color is in its theme, called straight, whatever a slide's map says.
    static func key(_ slot: SlidePaint.Slot) -> String {
        switch slot {
        case .background: "lt1"
        case .surface: "lt2"
        case .ink: "dk1"
        case .soft: "dk2"
        default: slots[slot]!
        }
    }

    /// Which of the theme's is each of a slide's, plainly; or turned round, for a slide whose own
    /// background turns light into dark.
    static func map(_ tag: String, isTurned: Bool = false) -> String {
        let (ink, paper) = isTurned ? ("lt", "dk") : ("dk", "lt")
        return "<\(tag) bg1=\"\(paper)1\" tx1=\"\(ink)1\" bg2=\"\(paper)2\" tx2=\"\(ink)2\" accent1=\"accent1\" accent2=\"accent2\" accent3=\"accent3\" accent4=\"accent4\" accent5=\"accent5\" accent6=\"accent6\" hlink=\"hlink\" folHlink=\"folHlink\"/>"
    }

    /// A chart's series in order, as `DeckPalette.series`.
    static let series: [SlidePaint.Slot] = [.accent, .second, .third, .fourth, .soft, .ink]

    /// The study highlighter, on light and on dark.
    static let marker: (light: UInt32, dark: UInt32) = (0xF8E7A2, 0x6A5A1E)

    /// A color words are written in, as it's read on a light slide or on a dark one.
    static func words(_ color: OptionColor, onDark: Bool) -> UInt32 {
        switch color {
        case .gray: onDark ? 0xB9BCC2 : 0x6B6E75
        case .brown: onDark ? 0xE2C7B3 : 0x7A5236
        case .orange: onDark ? 0xF7B27C : 0xB9581A
        case .yellow: onDark ? 0xF2D769 : 0x927108
        case .green: onDark ? 0x9BDDA9 : 0x2C7A41
        case .blue: onDark ? 0x9DBEF7 : 0x2458B0
        case .purple: onDark ? 0xD1B8F0 : 0x6A3FA0
        case .pink: onDark ? 0xF3AFD0 : 0xA8326D
        case .red: onDark ? 0xF6A79E : 0xB6342C
        }
    }

    /// The same behind words.
    static func behind(_ color: OptionColor, onDark: Bool) -> UInt32 {
        switch color {
        case .gray: onDark ? 0x44464B : 0xE6E6E8
        case .brown: onDark ? 0x54402F : 0xF0E0D2
        case .orange: onDark ? 0x63401F : 0xFBDDC2
        case .yellow: onDark ? 0x5E511B : 0xF8E9A8
        case .green: onDark ? 0x26503A : 0xD2ECD8
        case .blue: onDark ? 0x27406E : 0xD3E2FB
        case .purple: onDark ? 0x47326A : 0xE6D9F7
        case .pink: onDark ? 0x5F2E48 : 0xF9D5E6
        case .red: onDark ? 0x63302C : 0xFAD4CF
        }
    }

    static func isDark(_ color: UInt32) -> Bool { SlideInk.over(color) == 0xFFFFFF }

    /// How far a color is from another, weighed as the eye does.
    static func distance(_ a: UInt32, _ b: UInt32) -> Double {
        func part(_ shift: UInt32) -> Double { Double((a >> shift) & 0xFF) - Double((b >> shift) & 0xFF) }
        let middle = (Double((a >> 16) & 0xFF) + Double((b >> 16) & 0xFF)) / 2
        let r = part(16), g = part(8), b = part(0)
        return ((2 + middle / 256) * r * r + 4 * g * g + (2 + (255 - middle) / 256) * b * b).squareRoot()
    }

    /// Whether nobody would tell two colors of words apart: near enough, or both as good as black, or as white.
    static func isAlike(_ a: UInt32, _ b: UInt32) -> Bool {
        func all(_ color: UInt32, _ test: (UInt32) -> Bool) -> Bool { [16, 8, 0].allSatisfy { test((color >> $0) & 0xFF) } }
        return distance(a, b) < 48 || all(a) { $0 < 0x28 } && all(b) { $0 < 0x28 } || all(a) { $0 > 0xEC } && all(b) { $0 > 0xEC }
    }

    /// `share` of the first over the second.
    static func mix(_ a: UInt32, _ b: UInt32, _ share: Double) -> UInt32 {
        func part(_ shift: UInt32) -> UInt32 { UInt32((Double((a >> shift) & 0xFF) * share + Double((b >> shift) & 0xFF) * (1 - share)).rounded()) << shift }
        return part(16) | part(8) | part(0)
    }

    // MARK: Lists

    /// Deeper in a list, a little smaller; and how far in each level goes, in times the size of its words.
    static func shrink(_ level: Int) -> Double { level <= 0 ? 1 : level == 1 ? 0.9 : 0.82 }
    static let step = 1.05

    // MARK: Layouts

    /// The name PowerPoint shows for a layout, which is also how it's known when it comes back.
    static func name(_ layout: SlideLayout) -> String {
        switch layout {
        case .title: "Title"
        case .section: "Section"
        case .content: "Title and Content"
        case .twoColumns: "Two Content"
        case .comparison: "Comparison"
        case .pictureRight: "Picture on the Right"
        case .pictureLeft: "Picture on the Left"
        case .pictureFull: "Full Picture"
        case .number: "Big Number"
        case .quote: "Quote"
        case .table: "Title and Table"
        case .chart: "Title and Chart"
        case .titleOnly: "Title Only"
        case .closing: "Closing"
        case .blank: "Blank"
        }
    }

    /// PowerPoint's kind for it, when there's one.
    static func type(_ layout: SlideLayout) -> String? {
        switch layout {
        case .title, .closing: "title"
        case .section: "secHead"
        case .content: "obj"
        case .twoColumns: "twoObj"
        case .comparison: "twoTxTwoObj"
        case .pictureRight, .pictureLeft: "picTx"
        case .table: "tbl"
        case .chart: "chart"
        case .titleOnly: "titleOnly"
        case .blank: "blank"
        case .pictureFull, .number, .quote: nil
        }
    }

    /// What ties a slide's shape to its layout's: a kind, a number, or both.
    struct Place: Hashable {
        var type: String?
        var index: Int?
        var size: String?
    }

    static func place(_ role: SlideRole, in layout: SlideLayout) -> Place? {
        guard layout.roles.contains(role) else { return nil }
        return switch (role, layout) {
        case (.title, .title), (.title, .closing): Place(type: "ctrTitle")
        // A quote is what its slide is about: as a title, it's there in PowerPoint's outline and for VoiceOver.
        case (.title, _), (.quote, _): Place(type: "title")
        case (.subtitle, .section): Place(type: "body", index: 1)
        case (.subtitle, _): Place(type: "subTitle", index: 1)
        case (.body, .pictureRight), (.body, .pictureLeft): Place(type: "body", index: 2, size: "half")
        case (.body, _): Place(index: 1)
        case (.leftTitle, _): Place(type: "body", index: 1)
        case (.left, .comparison): Place(index: 2, size: "half")
        case (.rightTitle, _): Place(type: "body", index: 3, size: "quarter")
        case (.right, .comparison): Place(index: 4, size: "quarter")
        case (.left, _): Place(index: 1, size: "half")
        case (.right, _): Place(index: 2, size: "half")
        case (.picture, _): Place(type: "pic", index: 1)
        case (.table, _): Place(type: "tbl", index: 1)
        case (.chart, _): Place(type: "chart", index: 1)
        case (.number, _), (.author, _): Place(type: "body", index: 13)
        case (.caption, _): Place(type: "body", index: 14)
        }
    }

    static let footer = Place(type: "ftr", index: 11, size: "quarter")
    static let number = Place(type: "sldNum", index: 12, size: "quarter")

    /// A theme of ours by the name it has in the file.
    static let brand = "Jotfolk"
    static func name(_ theme: DeckTheme) -> String { "\(brand) \(theme.rawValue.capitalized)" }
    static func theme(named name: String) -> DeckTheme? {
        guard name.hasPrefix(brand + " ") else { return nil }
        return name.split(separator: " ").dropFirst().first.flatMap { DeckTheme(rawValue: $0.lowercased()) }
    }

    /// What a shape is told apart by, in the file: PowerPoint keeps it when a slide's copied, as `SlideItem.id`.
    static let creation = "{FF2B5EF4-FFF2-40B4-BE49-F238E27FC236}"

    /// What PowerPoint has no word for, kept beside the shape: where a photo seen whole, or a table,
    /// was put, when the file says only how much of it they take. It counts while the shape is where
    /// it was left (`at`): moved in PowerPoint, it's where it is.
    static let own = "{7C1F2B9E-4D53-4A0B-8E66-5A6F74666F6C}"
    static let ownNames = "urn:jotfolk:slides"

    // MARK: One slide's colors

    /// The colors of one slide. On a background of its own that turns light into dark, or the other
    /// way, its words turn too, or they wouldn't be read.
    static func palette(_ setup: DeckSetup, _ slide: Slide) -> DeckPalette {
        var palette = setup.palette(slide.layout)
        guard let background = slide.background else { return palette }
        let wasDark = isDark(palette.background)
        palette.background = background.value(palette)
        let isDark = isDark(palette.background)
        if isDark != wasDark {
            palette.ink = isDark ? 0xFFFFFF : 0x15161A
            palette.soft = isDark ? 0xD5D8DE : 0x565A62
        }
        if palette.accent == palette.background { palette.accent = palette.ink }
        return palette
    }

    /// The colors its master's theme has in the file: there's one for the covers and one for the
    /// rest, whatever each layout does with them.
    static func master(_ setup: DeckSetup, _ layout: SlideLayout) -> DeckPalette { setup.palette(layout.isCover ? .title : .content) }

    /// Whether a slide is dark where its master is light, or the other way: its map of colors is turned round.
    static func isTurned(_ setup: DeckSetup, _ slide: Slide) -> Bool { isDark(palette(setup, slide).background) != isDark(master(setup, slide.layout).background) }

    /// The theme's colors that on this slide aren't the ones its theme has: there they go as they
    /// are, since the theme's name for them would give others.
    static func turned(_ setup: DeckSetup, _ slide: Slide) -> [SlidePaint.Slot] {
        let theme = master(setup, slide.layout), own = palette(setup, slide), isTurned = isTurned(setup, slide)
        // The background last: when it's one of the others too, it's as that one that it's put in a shape.
        return [.ink, .soft, .surface, .accent, .second, .third, .fourth, .background].filter { theme[$0] != own[$0] || isTurned && [.ink, .soft].contains($0) }
    }
}

// MARK: - Pictures

/// What a picture's first bytes say: its kind, its size and which way up it is. Nothing's decoded.
struct PptxPicture {
    var mime: String
    var width = 0.0
    var height = 0.0
    /// As a camera writes it (EXIF): 1 upright, 3 upside down, 6 to be turned right, 8 left; the rest, mirrored.
    var turn = 1

    /// As it's seen, once turned.
    var seen: (width: Double, height: Double) { turn >= 5 ? (height, width) : (width, height) }

    /// How far it's turned to be seen upright, in quarters clockwise, and whether it's mirrored first.
    var quarters: Int { [1: 0, 2: 0, 3: 2, 4: 2, 5: 3, 6: 1, 7: 1, 8: 3][turn] ?? 0 }
    var isMirrored: Bool { [2, 4, 5, 7].contains(turn) }

    init?(_ data: Data) {
        let bytes = Bytes(data)
        if bytes.has([0x89, 0x50, 0x4E, 0x47], at: 0) {
            mime = "image/png"
            width = Double(bytes.big32(16)); height = Double(bytes.big32(20))
        } else if bytes.has([0xFF, 0xD8], at: 0) {
            mime = "image/jpeg"
            readJPEG(bytes)
        } else if bytes.has(Array("GIF8".utf8), at: 0) {
            mime = "image/gif"
            width = Double(bytes.little16(6)); height = Double(bytes.little16(8))
        } else if bytes.has(Array("RIFF".utf8), at: 0), bytes.has(Array("WEBP".utf8), at: 8) {
            mime = "image/webp"
            readWebP(bytes)
        } else if bytes.has(Array("BM".utf8), at: 0), data.count > 26 {
            mime = "image/bmp"
            width = Double(Int32(truncatingIfNeeded: bytes.little32(18)).magnitude); height = Double(Int32(truncatingIfNeeded: bytes.little32(22)).magnitude)
        } else if bytes.has([0x49, 0x49, 0x2A, 0], at: 0) || bytes.has([0x4D, 0x4D, 0, 0x2A], at: 0) {
            mime = "image/tiff"
            readTIFF(bytes)
        } else if bytes.has(Array("ftyp".utf8), at: 4), [Array("heic".utf8), Array("heix".utf8), Array("mif1".utf8), Array("hevc".utf8)].contains(where: { bytes.has($0, at: 8) }) {
            mime = "image/heic"
        } else {
            return nil
        }
    }

    /// A black picture with more or less of it in each dot, for a shade.
    static func png(width: Int, height: Int, _ alpha: (Int, Int) -> UInt8) -> Data {
        func big(_ value: Int) -> Data { Data([24, 16, 8, 0].map { UInt8((value >> $0) & 0xFF) }) }
        func chunk(_ name: String, _ body: Data) -> Data { let all = Data(name.utf8) + body; return big(body.count) + all + big(Int(ZipWriter.crc32(all))) }
        var dots = Data()
        for y in 0..<height {
            dots.append(0)
            for x in 0..<width { dots.append(contentsOf: [0, 0, 0, alpha(x, y)]) }
        }
        // As they are, in one block: they're few.
        let size = min(dots.count, 0xFFFF)
        var a = 1, b = 0
        for dot in dots { a = (a + Int(dot)) % 65_521; b = (b + a) % 65_521 }
        let body = Data([0x78, 0x01, 1, UInt8(size & 0xFF), UInt8(size >> 8), UInt8(~size & 0xFF), UInt8((~size >> 8) & 0xFF)]) + dots.prefix(size) + big(b << 16 | a)
        return Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) + chunk("IHDR", big(width) + big(height) + Data([8, 6, 0, 0, 0])) + chunk("IDAT", body) + chunk("IEND", Data())
    }

    private mutating func readJPEG(_ bytes: Bytes) {
        var at = 2
        // From mark to mark, each saying how long it is, as far as the one with the size.
        while at + 4 <= bytes.count {
            guard bytes[at] == 0xFF else { at += 1; continue }
            let mark = bytes[at + 1]
            if mark == 0xFF { at += 1; continue }
            if mark == 0x01 || (0xD0...0xD8).contains(mark) { at += 2; continue }
            if mark == 0xD9 || mark == 0xDA { return }
            let length = bytes.big16(at + 2)
            guard length >= 2 else { return }
            if (0xC0...0xCF).contains(mark), ![0xC4, 0xC8, 0xCC].contains(mark) {
                height = Double(bytes.big16(at + 5)); width = Double(bytes.big16(at + 7))
                return
            }
            if mark == 0xE1, bytes.has(Array("Exif".utf8), at: at + 4) { turn = bytes.tiff(at + 10, tag: 0x0112).flatMap { (1...8).contains($0) ? $0 : nil } ?? turn }
            at += 2 + length
        }
    }

    private mutating func readWebP(_ bytes: Bytes) {
        if bytes.has(Array("VP8X".utf8), at: 12) {
            width = Double(bytes.little24(24) + 1); height = Double(bytes.little24(27) + 1)
        } else if bytes.has(Array("VP8L".utf8), at: 12) {
            let bits = bytes.little32(21)
            width = Double(bits & 0x3FFF) + 1; height = Double((bits >> 14) & 0x3FFF) + 1
        } else if bytes.has(Array("VP8 ".utf8), at: 12) {
            width = Double(bytes.little16(26) & 0x3FFF); height = Double(bytes.little16(28) & 0x3FFF)
        }
    }

    private mutating func readTIFF(_ bytes: Bytes) {
        width = Double(bytes.tiff(0, tag: 0x0100) ?? 0); height = Double(bytes.tiff(0, tag: 0x0101) ?? 0)
        turn = bytes.tiff(0, tag: 0x0112).flatMap { (1...8).contains($0) ? $0 : nil } ?? 1
    }

    /// Numbers out of a file's bytes; past its end, zeros.
    private struct Bytes {
        let data: Data
        init(_ data: Data) { self.data = data }
        var count: Int { data.count }
        subscript(_ at: Int) -> Int { at >= 0 && at < data.count ? Int(data[data.startIndex + at]) : 0 }
        func has(_ mark: [UInt8], at: Int) -> Bool { mark.indices.allSatisfy { self[at + $0] == Int(mark[$0]) } && at + mark.count <= count }
        func big16(_ at: Int) -> Int { self[at] << 8 | self[at + 1] }
        func big32(_ at: Int) -> Int { big16(at) << 16 | big16(at + 2) }
        func little16(_ at: Int) -> Int { self[at] | self[at + 1] << 8 }
        func little24(_ at: Int) -> Int { little16(at) | self[at + 2] << 16 }
        func little32(_ at: Int) -> Int { little16(at) | little16(at + 2) << 16 }

        /// A number in the first table of a TIFF, which is also what a camera's notes are.
        func tiff(_ start: Int, tag: Int) -> Int? {
            let isLittle = self[start] == 0x49
            func short(_ at: Int) -> Int { isLittle ? little16(at) : big16(at) }
            func long(_ at: Int) -> Int { isLittle ? little32(at) : big32(at) }
            let table = start + long(start + 4)
            guard table + 2 <= count else { return nil }
            for index in 0..<min(short(table), 200) {
                let entry = table + 2 + index * 12
                guard entry + 12 <= count else { return nil }
                if short(entry) == tag { return short(entry + 2) == 4 ? long(entry + 8) : short(entry + 8) }
            }
            return nil
        }
    }
}
