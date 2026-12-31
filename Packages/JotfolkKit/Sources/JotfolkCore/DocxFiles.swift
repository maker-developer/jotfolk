import Foundation

// Word's own files, in and out. `DocxWriter` writes them and `DocxReader` reads anyone's; here is
// what both have to agree on, so that a document goes out and comes back the same.

extension PaperDocument {
    /// The document as a Word file.
    public func docx() -> Data {
        var writer = DocxWriter(self)
        return writer.file()
    }

    /// Reads a Word file: Word's own, Google Docs', Pages', LibreOffice's…
    public init(docx data: Data, inflate: @escaping ZipReader.Inflate) throws {
        guard let reader = DocxReader(data, inflate: inflate), let document = reader.document() else { throw FileProblem.notADocument }
        self = document
    }
}

extension PaperPicture {
    /// How big it goes on paper, in points: its share of the text's width or, without one, its own
    /// size (96 pixels an inch, as Word takes them) up to all of it. Never taller than a sheet has room for.
    public func drawn(in room: (width: Double, height: Double)) -> (width: Double, height: Double) {
        let isKnown = width.isFinite && height.isFinite && width >= 1 && height >= 1
        let shape = isKnown ? height / width : 0.75
        var across = share.map { min(max($0, 0.02), 1) * room.width } ?? min(isKnown ? width * 0.75 : room.width / 2, room.width)
        // Room for the line it stands on, or a full sheet of it would jump to the next one.
        across = min(across, max(36, room.height - 24) / shape)
        return (max(across, 1), max(across * shape, 1))
    }
}

enum Docx {
    typealias Node = XMLNodes.Node

    /// Who made the file, in its properties. What we wrote is read to the letter; what others
    /// wrote (or saved after us) is read for what it means.
    static let maker = "Jotfolk"
    /// Each level of a list goes in 24 points, as in the app.
    static let step = 480
    /// What a formula's picture says of itself, to be a formula again.
    static let formula = "LaTeX: "

    // MARK: Styles

    /// The style each kind of paragraph has: Word's own ids where it has them, so its navigation
    /// pane, its gallery and its table of contents know them.
    static func style(_ role: PaperRole) -> String {
        switch role {
        case .title: "Title"
        case .subtitle: "Subtitle"
        case .heading1: "Heading1"
        case .heading2: "Heading2"
        case .heading3: "Heading3"
        case .body: "Normal"
        case .quote: "Quote"
        case .caption: "Caption"
        case .code: "Code"
        case .callout: "Callout"
        }
    }

    static let list = "ListParagraph", figure = "Figure", equation = "Equation", rule = "HorizontalLine", cell = "TableText"
    /// An empty line Word needs after a table, and between two boxes that would become one.
    static let gap = "Gap"

    /// Which of Word's ready-made pieces a box of content is ("table of contents").
    static func gallery(_ node: Node) -> String { node.child("sdtPr", "docPartObj", "docPartGallery")?.w()?.lowercased() ?? "" }

    // MARK: Colors

    static let markerFill: UInt32 = 0xF8E7A2
    static let boxFill: UInt32 = 0xF3F1EC
    static let line: UInt32 = 0xE4E1D9

    /// The light-mode colours of text and backgrounds: the same as `PageExporter.inkHex` and
    /// `.fillHex`, which live where this can't see them.
    static let inks: [OptionColor: UInt32] = [
        .gray: 0x7A766E, .brown: 0x6E4E39, .orange: 0x8A4A15, .yellow: 0x9A7A0C, .green: 0x2C6A3B,
        .blue: 0x24519E, .purple: 0x5F3A8E, .pink: 0x8E2F5E, .red: 0x9A302A,
    ]
    static let fills: [OptionColor: UInt32] = [
        .gray: 0xECEAE6, .brown: 0xF0E5DC, .orange: 0xFBE3CF, .yellow: 0xF8EDC3, .green: 0xDCEEDF,
        .blue: 0xDCE7FA, .purple: 0xEADFF7, .pink: 0xF8DDEA, .red: 0xF9DCD8,
    ]

    /// The nearest of our colors, only when it clearly is one: black, white and what's almost
    /// either are how text and paper already are.
    static func color(_ value: UInt32, isFill: Bool) -> OptionColor? {
        if let known = (isFill ? fills : inks).first(where: { $0.value == value })?.key { return known }
        let red = Double(value >> 16 & 0xFF) / 255, green = Double(value >> 8 & 0xFF) / 255, blue = Double(value & 0xFF) / 255
        let high = max(red, green, blue), low = min(red, green, blue), spread = high - low
        if spread < (isFill ? 0.04 : 0.12) { return (isFill ? high < 0.97 : (0.35...0.8).contains(high)) ? .gray : nil }
        if !isFill, high < 0.25 { return nil }
        var hue = high == red ? (green - blue) / spread : high == green ? (blue - red) / spread + 2 : (red - green) / spread + 4
        hue = (hue < 0 ? hue + 6 : hue) * 60
        switch hue {
        case 15..<48 where high < 0.62 && !isFill: return .brown
        case 15..<43: return .orange
        case 43..<68: return .yellow
        case 68..<170: return .green
        case 170..<255: return .blue
        case 255..<290: return .purple
        case 290..<342: return .pink
        default: return .red
        }
    }

    // MARK: Pictures

    /// What a picture's bytes say it is; the name it came with can be wrong.
    static func mime(of data: Data) -> String? {
        let head = [UInt8](data.prefix(16))
        func has(_ bytes: [UInt8], at place: Int = 0) -> Bool { head.dropFirst(place).starts(with: bytes) }
        if has([0x89, 0x50, 0x4E, 0x47]) { return "image/png" }
        if has([0xFF, 0xD8, 0xFF]) { return "image/jpeg" }
        if has(Array("GIF8".utf8)) { return "image/gif" }
        if has(Array("RIFF".utf8)), has(Array("WEBP".utf8), at: 8) { return "image/webp" }
        if has(Array("ftyp".utf8), at: 4) { return "image/heic" }
        if has([0x49, 0x49, 0x2A, 0]) || has([0x4D, 0x4D, 0, 0x2A]) { return "image/tiff" }
        if has(Array("BM".utf8)), head.count == 16 { return "image/bmp" }
        return nil
    }

    /// How many pixels a PNG, a JPEG, a GIF or a BMP has, from its first bytes.
    static func pixels(of data: Data) -> (width: Double, height: Double)? {
        let start = data.startIndex
        func byte(_ place: Int) -> Int { place >= 0 && place < data.count ? Int(data[start + place]) : 0 }
        func big(_ place: Int) -> Int { byte(place) << 8 | byte(place + 1) }
        func little(_ place: Int) -> Int { byte(place + 1) << 8 | byte(place) }
        var found = (0, 0)
        switch mime(of: data) {
        case "image/png": found = (big(16) << 16 | big(18), big(20) << 16 | big(22))
        case "image/gif": found = (little(6), little(8))
        case "image/bmp": found = (little(18), little(22))
        case "image/jpeg":
            // From mark to mark until the one that opens the picture itself.
            var place = 2
            while place + 9 < data.count, byte(place) == 0xFF {
                let mark = byte(place + 1)
                if mark == 0xFF { place += 1; continue }
                if (0xC0...0xCF).contains(mark), ![0xC4, 0xC8, 0xCC].contains(mark) { found = (big(place + 7), big(place + 5)); break }
                place += 2 + max(big(place + 2), 2)
            }
        default: return nil
        }
        return found.0 > 0 && found.1 > 0 ? (Double(found.0), Double(found.1)) : nil
    }

    // MARK: Addresses

    private static let addressPattern = try? NSRegularExpression(pattern: #"https?://[^\s<>"“”]+|[A-Z0-9][A-Z0-9._%+-]*@[A-Z0-9-]+(\.[A-Z0-9-]+)*\.[A-Z]{2,}"#, options: .caseInsensitive)

    /// The web and mail addresses in a text, measured in UTF-16 units, each with where it goes.
    static func addresses(in text: String) -> [(range: Range<Int>, target: String)] {
        // Most paragraphs have none, and this is much quicker than looking for them.
        guard text.utf8.contains(where: { $0 == UInt8(ascii: "@") }) || text.contains("://"), let addressPattern else { return [] }
        let whole = text as NSString
        return addressPattern.matches(in: text, range: NSRange(location: 0, length: whole.length)).compactMap { match in
            var found = whole.substring(with: match.range)
            // The sentence's own full stop isn't part of it, nor a bracket that it didn't open.
            while let last = found.last {
                let opens: Character? = last == ")" ? "(" : last == "]" ? "[" : nil
                guard ".,;:!?'’»*".contains(last) || opens.map({ open in found.count { $0 == open } < found.count { $0 == last } }) == true else { break }
                found.removeLast()
            }
            let isWeb = found.lowercased().hasPrefix("http")
            // Word says the whole file is damaged over one address it can't read.
            guard !found.isEmpty, let url = URL(string: isWeb ? found : "mailto:" + found), !isWeb || url.host()?.isEmpty == false else { return nil }
            return (match.range.location..<(match.range.location + found.utf16.count), url.absoluteString)
        }
    }
}

extension XMLNodes.Node {
    /// One of Word's attributes, whatever prefix the file gives it ("w:val", "val", "ns0:val").
    func w(_ name: String = "val") -> String? {
        if let usual = attributes["w:" + name] ?? attributes[name] { return usual }
        guard !attributes.isEmpty else { return nil }
        let end = ":" + name
        return attributes.first { $0.key.hasSuffix(end) }?.value
    }

    convenience init(_ name: String, _ attributes: [String: String], _ children: [XMLNodes.Node], _ text: String = "") {
        self.init(name, attributes)
        self.children = children
        self.text = text
    }

    /// Something that's on by being there, unless it says otherwise.
    var wIsOn: Bool { !["0", "false", "off", "none"].contains(w() ?? "1") }

    /// A measure in points: twentieths of a point, or a number with its unit.
    func wPoints(_ name: String) -> Double? {
        guard let text = w(name)?.trimmingCharacters(in: .whitespaces) else { return nil }
        let units: [(String, Double)] = [("pt", 1), ("in", 72), ("cm", 72 / 2.54), ("mm", 72 / 25.4), ("pc", 12), ("pi", 12), ("", 0.05)]
        for (unit, scale) in units where text.hasSuffix(unit) {
            guard let number = Double(text.dropLast(unit.count)), number.isFinite, abs(number) < 1e7 else { return nil }
            return (number * scale * 100).rounded() / 100
        }
        return nil
    }

    func wInt(_ name: String = "val") -> Int? { w(name).flatMap { Double($0) }.flatMap { abs($0) < 1e9 ? Int($0) : nil } }
}
