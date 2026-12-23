import Foundation

// What a PowerPoint file is made of, before knowing what it says: its parts, its themes and its colors.

/// The parts of the file, by their path. A file can come from anywhere: none's opened that says it
/// takes more than a deck needs, nor all together more than a phone can hold.
final class PptxParts {
    private let zip: ZipReader
    private let inflate: ZipReader.Inflate
    private let places: [String: ZipReader.Entry]
    private var room = 700_000_000

    init?(_ data: Data, inflate: @escaping ZipReader.Inflate) {
        guard let zip = try? ZipReader(data: data), zip.entries.count < 60_000 else { return nil }
        self.zip = zip
        self.inflate = inflate
        places = Dictionary(zip.files.map { ($0.path.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
    }

    func data(_ path: String, most: Int = 120_000_000) -> Data? {
        // Deflate can't do better than a thousand to one: who says so is lying about its size.
        guard let entry = places[path.lowercased()], entry.size <= most, entry.size <= room, entry.method == 0 || entry.size / 1100 <= entry.compressedSize else { return nil }
        guard let data = try? zip.contents(of: entry, inflate: inflate), data.count <= most else { return nil }
        room -= data.count
        return data
    }

    func xml(_ path: String) -> XMLNodes? { data(path, most: 40_000_000).flatMap { XMLNodes($0) } }

    /// What a part points at, by the name it calls it.
    func relations(of path: String) -> [String: OfficeFile.Relation] {
        let way = path.split(separator: "/").map(String.init), folder = Array(way.dropLast())
        let file = (folder + ["_rels", (way.last ?? "") + ".rels"]).joined(separator: "/")
        return Dictionary((xml(file)?.root.children ?? []).compactMap { node -> (String, OfficeFile.Relation)? in
            guard node.name == "Relationship", let id = node["Id"], let target = node["Target"] else { return nil }
            let isExternal = node["TargetMode"] == "External", type = node["Type"]?.split(separator: "/").last.map(String.init) ?? ""
            return (id, OfficeFile.Relation(id: id, type: type, target: isExternal ? target : Self.whole(target, from: folder), isExternal: isExternal))
        }, uniquingKeysWith: { first, _ in first })
    }

    private static func whole(_ target: String, from folder: [String]) -> String {
        var way = target.hasPrefix("/") ? [] : folder
        for part in (target.removingPercentEncoding ?? target).split(separator: "/").map(String.init) where part != "." {
            if part == ".." { _ = way.popLast() } else { way.append(part) }
        }
        return way.joined(separator: "/")
    }
}

extension XMLNodes.Node {
    /// An attribute that points at another part ("r:id", whatever its file calls `r`).
    func link(_ name: String) -> String? { attributes.first { $0.key.hasSuffix(":" + name) }?.value }

    func number(_ name: String) -> Double? {
        // Some percentages are written "50%", and others in thousandths.
        guard let text = self[name] else { return nil }
        let value = text.hasSuffix("%") ? Double(text.dropLast()).map { $0 * 1000 } : Double(text)
        return value.flatMap { $0.isFinite && abs($0) < 1e13 ? $0 : nil }
    }

    func flag(_ name: String) -> Bool? { self[name].map { ["1", "true", "on"].contains($0) } }

    /// The one that has a color in it, of those a color can be.
    var tint: XMLNodes.Node? { children.first { $0.name.hasSuffix("Clr") } }
}

/// Where something was read: what it points at, and what its colors mean there.
struct PptxPart {
    var relations: [String: OfficeFile.Relation] = [:]
    var colors: PptxColors
}

// MARK: - Themes

struct PptxTheme {
    var name = ""
    /// `dk1`, `lt1`… `folHlink`.
    var colors: [String: UInt32] = [
        "dk1": 0, "lt1": 0xFFFFFF, "dk2": 0x44546A, "lt2": 0xE7E6E6, "accent1": 0x4472C4, "accent2": 0xED7D31, "accent3": 0xA5A5A5, "accent4": 0xFFC000, "accent5": 0x5B9BD5, "accent6": 0x70AD47,
        "hlink": 0x0563C1, "folHlink": 0x954F72,
    ]
    var heads = ""
    var bodies = ""
    /// How its shapes are filled and drawn, by number.
    var fills: [XMLNodes.Node] = []
    var backs: [XMLNodes.Node] = []
    var lines: [XMLNodes.Node] = []
    var relations: [String: OfficeFile.Relation] = [:]

    init() {}

    init(_ root: XMLNodes?, relations: [String: OfficeFile.Relation]) {
        self.relations = relations
        name = root?.rootAttributes["name"] ?? ""
        guard let all = root?.root.child("themeElements") else { return }
        for node in all.child("clrScheme")?.children ?? [] { if let color = PptxColors.plain(node.tint) { colors[node.name] = color } }
        heads = all.child("fontScheme", "majorFont", "latin")?["typeface"] ?? ""
        bodies = all.child("fontScheme", "minorFont", "latin")?["typeface"] ?? ""
        fills = all.child("fmtScheme", "fillStyleLst")?.children ?? []
        backs = all.child("fmtScheme", "bgFillStyleLst")?.children ?? []
        lines = all.child("fmtScheme", "lnStyleLst")?.children ?? []
    }

    /// A face by its name; "+mj-lt" is the theme's own for titles.
    func face(_ name: String) -> String { name.hasPrefix("+mj") ? heads : name.hasPrefix("+mn") ? bodies : name }
}

// MARK: - Colors

/// A color in the end, how much of it there is, and the theme's name for it, when it's one as it is.
struct PptxTone: Hashable {
    var value: UInt32
    var alpha = 1.0
    var slot: SlidePaint.Slot?

    /// As an item of a file of ours has it: a name of the theme's is that and nothing else, and one
    /// that this slide changes (`turned`) is known by its color. `nil` when it's what `usual` gives.
    func paint(_ turned: [SlidePaint.Slot], _ palette: DeckPalette, over usual: SlidePaint? = nil) -> SlidePaint? {
        if let slot { return .theme(slot) == usual ? nil : .theme(slot) }
        if !turned.isEmpty, let usual, usual.value(palette) == value { return nil }
        let paint = turned.first { palette[$0] == value }.map { SlidePaint.theme($0) } ?? .hex(value)
        return paint == usual ? nil : paint
    }
}

/// What colors mean in a place of the file: its theme's, through the map its master gives and the
/// one a slide can put over it.
struct PptxColors {
    var theme: PptxTheme
    /// The master's map: which of the theme's is `bg1`, which `tx1`…
    var map: [String: String]
    /// The slide's or the layout's own, over it.
    var over: [String: String]?

    static let usual = ["bg1": "lt1", "tx1": "dk1", "bg2": "lt2", "tx2": "dk2"]

    static func map(_ node: XMLNodes.Node?) -> [String: String]? { node.map { $0.attributes.filter { !$0.key.contains(":") } } }

    /// One of the theme's by the name shapes call it.
    func named(_ name: String) -> PptxTone? {
        let map = over ?? map
        guard let value = theme.colors[map[name] ?? Self.usual[name] ?? name] else { return nil }
        if let slot = Pptx.slots.first(where: { $0.value == name })?.key { return PptxTone(value: value, slot: name.hasPrefix("accent") && map[name] ?? name != name ? nil : slot) }
        // Called straight, it's what its master takes it for.
        let mapped = self.map.first { $0.value == name && ["bg1", "tx1", "bg2", "tx2"].contains($0.key) }?.key
        return PptxTone(value: value, slot: Pptx.slots.first { $0.value == mapped }?.key)
    }

    /// The color in a node, with what's done to it. `own` is what a theme's style leaves to be said.
    func tone(in node: XMLNodes.Node?, own: PptxTone? = nil) -> PptxTone? { node?.tint.flatMap { tone($0, own: own) } }

    func tone(_ node: XMLNodes.Node, own: PptxTone? = nil) -> PptxTone? {
        let base: PptxTone? = node.name == "schemeClr" ? (node["val"] == "phClr" ? own : named(node["val"] ?? "")) : Self.plain(node).map { PptxTone(value: $0) }
        guard var tone = base else { return nil }
        for change in node.children {
            guard let amount = change.number("val").map({ $0 / 100_000 }) else {
                if change.name == "inv" { tone.value ^= 0xFFFFFF; tone.slot = nil }
                if change.name == "gray" { tone.value = Self.hue(tone.value) { $0.s = 0 }; tone.slot = nil }
                continue
            }
            switch change.name {
            case "alpha": tone.alpha = min(max(amount, 0), 1); continue
            case "alphaMod": tone.alpha = min(max(tone.alpha * amount, 0), 1); continue
            case "alphaOff": tone.alpha = min(max(tone.alpha + amount, 0), 1); continue
            case "lumMod": tone.value = Self.hue(tone.value) { $0.l *= amount }
            case "lumOff": tone.value = Self.hue(tone.value) { $0.l += amount }
            case "lum": tone.value = Self.hue(tone.value) { $0.l = amount }
            case "satMod": tone.value = Self.hue(tone.value) { $0.s *= amount }
            case "satOff": tone.value = Self.hue(tone.value) { $0.s += amount }
            case "sat": tone.value = Self.hue(tone.value) { $0.s = amount }
            case "hueMod": tone.value = Self.hue(tone.value) { $0.h *= amount }
            case "hueOff": tone.value = Self.hue(tone.value) { $0.h += amount * 100_000 / 21_600_000 }
            case "shade": tone.value = Self.light(tone.value) { $0 * amount }
            case "tint": tone.value = Self.light(tone.value) { $0 * amount + 1 - amount }
            default: continue
            }
            tone.slot = nil
        }
        return tone
    }

    /// A color that doesn't need a theme to be known.
    static func plain(_ node: XMLNodes.Node?) -> UInt32? {
        guard let node else { return nil }
        switch node.name {
        case "srgbClr": return node["val"].flatMap { $0.count == 6 ? UInt32($0, radix: 16) : nil }
        case "sysClr": return node["lastClr"].flatMap { $0.count == 6 ? UInt32($0, radix: 16) : nil } ?? (node["val"] == "windowText" ? 0 : 0xFFFFFF)
        case "prstClr": return names[node["val"] ?? ""] ?? 0x808080
        case "scrgbClr":
            func part(_ name: String) -> Double { min(max((node.number(name) ?? 0) / 100_000, 0), 1) }
            return pack(curve(part("r")), curve(part("g")), curve(part("b")))
        case "hslClr": return from(h: (node.number("hue") ?? 0) / 21_600_000, s: (node.number("sat") ?? 0) / 100_000, l: (node.number("lum") ?? 0) / 100_000)
        default: return nil
        }
    }

    private static let names: [String: UInt32] = [
        "black": 0, "white": 0xFFFFFF, "red": 0xFF0000, "green": 0x008000, "blue": 0x0000FF, "yellow": 0xFFFF00, "orange": 0xFFA500, "purple": 0x800080, "gray": 0x808080, "grey": 0x808080,
        "lightGray": 0xD3D3D3, "ltGray": 0xD3D3D3, "darkGray": 0xA9A9A9, "dkGray": 0xA9A9A9, "dimGray": 0x696969, "silver": 0xC0C0C0, "whiteSmoke": 0xF5F5F5, "navy": 0x000080, "dkBlue": 0x00008B, "darkBlue": 0x00008B,
        "ltBlue": 0xADD8E6, "lightBlue": 0xADD8E6, "teal": 0x008080, "cyan": 0x00FFFF, "aqua": 0x00FFFF, "magenta": 0xFF00FF, "lime": 0x00FF00, "maroon": 0x800000, "olive": 0x808000, "brown": 0xA52A2A,
        "pink": 0xFFC0CB, "gold": 0xFFD700, "beige": 0xF5F5DC, "ivory": 0xFFFFF0, "dkGreen": 0x006400, "darkGreen": 0x006400, "dkRed": 0x8B0000, "darkRed": 0x8B0000, "crimson": 0xDC143C, "coral": 0xFF7F50, "tomato": 0xFF6347,
    ]

    // MARK: Fills

    /// What a shape's painted with.
    enum Fill {
        /// It says it has none.
        case none
        case tone(PptxTone)
        case picture(XMLNodes.Node, [String: OfficeFile.Relation])
        /// Whatever its group has.
        case group
    }

    /// The fill in a node; `nil` when it doesn't say.
    func fill(in node: XMLNodes.Node?, _ relations: [String: OfficeFile.Relation], own: PptxTone? = nil) -> Fill? {
        for child in node?.children ?? [] {
            if let fill = fill(child, relations, own: own) { return fill }
        }
        return nil
    }

    func fill(_ node: XMLNodes.Node, _ relations: [String: OfficeFile.Relation], own: PptxTone? = nil) -> Fill? {
        switch node.name {
        case "noFill": return Fill.none
        case "solidFill": return tone(in: node, own: own).map { .tone($0) }
        case "gradFill":
            // One color, between those it goes through.
            let stops = (node.child("gsLst")?.children ?? []).compactMap { tone(in: $0, own: own) }
            guard !stops.isEmpty else { return nil }
            func mean(_ shift: UInt32) -> Double { stops.reduce(0) { $0 + Double(($1.value >> shift) & 0xFF) } / Double(stops.count) / 255 }
            return .tone(PptxTone(value: Self.pack(mean(16), mean(8), mean(0)), alpha: stops.reduce(0) { $0 + $1.alpha } / Double(stops.count)))
        case "pattFill":
            guard let front = tone(in: node.child("fgClr"), own: own) else { return nil }
            return .tone(PptxTone(value: Pptx.mix(front.value, tone(in: node.child("bgClr"), own: own)?.value ?? 0xFFFFFF, 0.4)))
        case "blipFill": return .picture(node, relations)
        case "grpFill": return .group
        default: return nil
        }
    }

    // MARK: Light

    private struct Hue { var h: Double, s: Double, l: Double }

    private static func hue(_ value: UInt32, _ change: (inout Hue) -> Void) -> UInt32 {
        let r = Double((value >> 16) & 0xFF) / 255, g = Double((value >> 8) & 0xFF) / 255, b = Double(value & 0xFF) / 255
        let most = max(r, g, b), least = min(r, g, b), span = most - least
        var hue = Hue(h: 0, s: 0, l: (most + least) / 2)
        if span > 0 {
            hue.s = span / (1 - abs(2 * hue.l - 1))
            hue.h = (most == r ? (g - b) / span : most == g ? (b - r) / span + 2 : (r - g) / span + 4) / 6
            if hue.h < 0 { hue.h += 1 }
        }
        change(&hue)
        return from(h: hue.h, s: hue.s, l: hue.l)
    }

    private static func from(h: Double, s: Double, l: Double) -> UInt32 {
        let s = min(max(s, 0), 1), l = min(max(l, 0), 1), h = (h - h.rounded(.down)) * 6
        let c = (1 - abs(2 * l - 1)) * s, x = c * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)), m = l - c / 2
        let (r, g, b) = h < 1 ? (c, x, 0) : h < 2 ? (x, c, 0) : h < 3 ? (0, c, x) : h < 4 ? (0, x, c) : h < 5 ? (x, 0, c) : (c, 0, x)
        return pack(r + m, g + m, b + m)
    }

    private static func pack(_ r: Double, _ g: Double, _ b: Double) -> UInt32 {
        func byte(_ part: Double) -> UInt32 { UInt32((min(max(part, 0), 1) * 255).rounded()) }
        return byte(r) << 16 | byte(g) << 8 | byte(b)
    }

    /// Light as it is, to and from what's kept.
    private static func curve(_ light: Double) -> Double { light <= 0.0031308 ? light * 12.92 : 1.055 * pow(light, 1 / 2.4) - 0.055 }

    private static func light(_ value: UInt32, _ change: (Double) -> Double) -> UInt32 {
        func part(_ shift: UInt32) -> Double {
            let c = Double((value >> shift) & 0xFF) / 255
            return curve(min(max(change(c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)), 0), 1))
        }
        return pack(part(16), part(8), part(0))
    }
}
