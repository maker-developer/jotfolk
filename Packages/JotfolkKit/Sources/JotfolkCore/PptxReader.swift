import Foundation

/// Reads a PowerPoint file, whoever wrote it: this file, the deck and its masters and layouts;
/// `PptxReaderSlides`, what's on a slide; `PptxReaderWords`, text; `PptxParts`, what they're made of.
///
/// A file of ours comes back as it was: its layouts are known by their names and what follows them
/// goes on doing so. In anyone else's, a slide gets the layout of ours that does the same job, and
/// whatever looks another way there keeps its look as its own.
final class PptxReader {
    let parts: PptxParts
    private let root: XMLNodes.Node
    private let relations: [String: OfficeFile.Relation]
    /// How words look when nothing else says so.
    let usual: XMLNodes.Node?

    /// The slide's size in the file, and how it goes into one of ours: bigger or smaller, and moved
    /// to the middle when the shape isn't quite the same.
    private(set) var shape = DeckShape.wide
    private(set) var zoom = 1.0
    private(set) var shift = (x: 0.0, y: 0.0)

    /// A photo's name here, by its path there: the same one, once.
    var photos: [String: (key: String, data: Data)?] = [:]
    var themes: [String: PptxTheme] = [:]

    init?(_ data: Data, inflate: @escaping ZipReader.Inflate) {
        guard let parts = PptxParts(data, inflate: inflate) else { return nil }
        self.parts = parts
        let path = parts.relations(of: "").values.first { $0.type == "officeDocument" }?.target ?? "ppt/presentation.xml"
        guard let root = parts.xml(path)?.root, ["sldMasterIdLst", "sldIdLst", "sldSz"].contains(where: { root.child($0) != nil }) else { return nil }
        self.root = root
        relations = parts.relations(of: path)
        usual = root.child("defaultTextStyle")
        let size = root.child("sldSz"), wide = max(size?.number("cx") ?? 12_192_000, 12_700), tall = max(size?.number("cy") ?? 6_858_000, 12_700)
        shape = abs(log(wide / tall * 3 / 4)) < abs(log(wide / tall * 9 / 16)) ? .classic : .wide
        zoom = min(shape.width * Pptx.unit / wide, shape.height * Pptx.unit / tall)
        shift = ((shape.width - wide / Pptx.unit * zoom) / 2, (shape.height - tall / Pptx.unit * zoom) / 2)
    }

    // MARK: Masters and layouts

    final class Master {
        let root: XMLNodes.Node
        let part: PptxPart
        /// Which of ours it is, while its colors are still the ones we gave it.
        var theme: DeckTheme?
        init(_ root: XMLNodes.Node, _ part: PptxPart) { self.root = root; self.part = part }

        var tree: XMLNodes.Node? { root.child("cSld", "spTree") }

        /// Its place for a kind of thing: the title's, or the body's for everything else.
        func place(_ type: String) -> XMLNodes.Node? {
            let kind = ["title", "ctrTitle"].contains(type) ? "title" : ["dt", "ftr", "sldNum"].contains(type) ? type : "body"
            return tree?.children.first { $0.place?.type == kind }
        }

        func style(_ type: String) -> XMLNodes.Node? {
            let styles = root.child("txStyles")
            return ["title", "ctrTitle"].contains(type) ? styles?.child("titleStyle") : ["dt", "ftr", "sldNum"].contains(type) ? styles?.child("otherStyle") : styles?.child("bodyStyle")
        }
    }

    final class Layout {
        let root: XMLNodes.Node
        let part: PptxPart
        let master: Master
        let type: String?
        let showsMaster: Bool
        /// Which of ours it is, in a master that's ours.
        let own: SlideLayout?
        /// What it and its master paint behind, once worked out.
        var back: [Found]?

        init(_ root: XMLNodes.Node, _ marks: [String: String], _ part: PptxPart, _ master: Master) {
            self.root = root; self.part = part; self.master = master
            type = marks["type"]
            showsMaster = !["0", "false"].contains(marks["showMasterSp"])
            let name = root.child("cSld")?["name"]
            own = master.theme == nil ? nil : SlideLayout.allCases.first { Pptx.name($0) == name }
        }

        var tree: XMLNodes.Node? { root.child("cSld", "spTree") }

        /// The place a slide's shape follows: the one with its number, or with its kind.
        func place(_ mark: Place) -> XMLNodes.Node? {
            let all = (tree?.children ?? []).compactMap { node in node.place.map { (node, $0) } }
            let isTitle = ["title", "ctrTitle"].contains(mark.type)
            if isTitle { return all.first { ["title", "ctrTitle"].contains($0.1.type) }?.0 }
            return (mark.index.flatMap { index in all.first { $0.1.index == index && !["title", "ctrTitle"].contains($0.1.type) } } ?? all.first { $0.1.type == mark.type && (mark.index == nil || ["dt", "ftr", "sldNum", "subTitle"].contains(mark.type)) })?.0
        }
    }

    struct Place: Hashable { var type: String; var index: Int? }

    private var masters: [String: Master] = [:]
    private var layouts: [String: Layout] = [:]

    private func master(_ path: String) -> Master? {
        if let known = masters[path] { return known }
        guard masters.count < 200, let root = parts.xml(path)?.root else { return nil }
        let relations = parts.relations(of: path)
        let colors = PptxColors(theme: theme(relations.values.first { $0.type == "theme" }?.target), map: PptxColors.map(root.child("clrMap")) ?? PptxColors.usual)
        let master = Master(root, PptxPart(relations: relations, colors: colors))
        if let theme = Pptx.theme(named: colors.theme.name) {
            // In PowerPoint a deck can be given other colors and go on with its theme's name.
            let isCover = colors.theme.name.hasSuffix(" Covers"), palette = isCover ? theme.cover : theme.palette
            let own = [SlidePaint.Slot.ink, .surface, .soft].allSatisfy { slot in colors.theme.colors[Pptx.key(slot)] == palette[slot] }
            if own || isCover { master.theme = theme }
        }
        masters[path] = master
        return master
    }

    func theme(_ path: String?) -> PptxTheme {
        guard let path else { return PptxTheme() }
        if let known = themes[path] { return known }
        let theme = PptxTheme(parts.xml(path), relations: parts.relations(of: path))
        themes[path] = theme
        return theme
    }

    private func layout(_ path: String?) -> Layout? {
        guard let path else { return nil }
        if let known = layouts[path] { return known }
        guard layouts.count < 2000, let file = parts.xml(path) else { return nil }
        let relations = parts.relations(of: path)
        guard let master = relations.values.first(where: { $0.type == "slideMaster" }).flatMap({ self.master($0.target) }) else { return nil }
        var colors = master.part.colors
        colors.over = PptxColors.map(file.root.child("clrMapOvr", "overrideClrMapping"))
        let layout = Layout(file.root, file.rootAttributes, PptxPart(relations: relations, colors: colors), master)
        layouts[path] = layout
        return layout
    }

    // MARK: The deck

    /// A slide of the file, before it's one of ours.
    struct Page {
        var root: XMLNodes.Node
        var isHidden = false
        var showsMaster = true
        var part: PptxPart
        var layout: Layout?
        var background: PptxColors.Fill?
        /// The number of a rectangle that covers all of it, first of all: it's the background it seems.
        var cover: String?
    }

    func presentation() -> Presentation {
        var pages: [Page] = []
        // In the order the presentation has them, whatever their files are called.
        for node in (root.child("sldIdLst")?.children ?? []).prefix(3000) where node.name == "sldId" {
            guard let path = node.link("id").flatMap({ relations[$0] })?.target, let file = parts.xml(path) else { continue }
            let own = parts.relations(of: path)
            let layout = layout(own.values.first { $0.type == "slideLayout" }?.target)
            var colors = layout?.part.colors ?? PptxColors(theme: theme(relations.values.first { $0.type == "theme" }?.target), map: PptxColors.usual)
            if let over = PptxColors.map(file.root.child("clrMapOvr", "overrideClrMapping")) { colors.over = over }
            let part = PptxPart(relations: own, colors: colors)
            func isOff(_ mark: String) -> Bool { ["0", "false"].contains(file.rootAttributes[mark]) }
            var page = Page(root: file.root, isHidden: isOff("show"), showsMaster: !isOff("showMasterSp"), part: part, layout: layout, background: background(file.root, part, layout))
            if layout?.own == nil, let (shape, tone) = cover(file.root, part) { page.cover = shape; page.background = .tone(tone); page.showsMaster = false }
            pages.append(page)
        }

        let setup = setup(pages)
        let made = pages.map { slide($0, setup) }
        var deck = Presentation(title: title(), setup: setup, pages: made)
        for index in deck.pages.indices where deck.pages[index].slide.transition == setup.transition { deck.pages[index].slide.transition = nil }
        return deck
    }

    private func title() -> String {
        let text = parts.xml("docProps/core.xml")?.root.child("title")?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // What PowerPoint puts when nobody's given it one, in its languages.
        return ["powerpoint presentation", "presentación de powerpoint", "apresentação do powerpoint", "présentation powerpoint", "powerpoint-präsentation", "presentazione standard di powerpoint"].contains(text.lowercased()) ? "" : text
    }

    /// The slide's own background, or its layout's, or its master's.
    private func background(_ slide: XMLNodes.Node, _ part: PptxPart, _ layout: Layout?) -> PptxColors.Fill? {
        for (root, part) in [(slide, part)] + (layout.map { [($0.root, $0.part), ($0.master.root, $0.master.part)] } ?? []) {
            guard let back = root.child("cSld", "bg") else { continue }
            if let own = back.child("bgPr") { return part.colors.fill(in: own, part.relations) }
            guard let style = back.child("bgRef"), let number = style.number("idx").map({ Int($0) }), number > 0 else { return nil }
            let theme = part.colors.theme, list = number > 1000 ? theme.backs : theme.fills, index = number > 1000 ? number - 1001 : number - 1
            let tone = part.colors.tone(in: style)
            return list.indices.contains(index) ? part.colors.fill(list[index], theme.relations, own: tone) ?? tone.map { .tone($0) } : tone.map { .tone($0) }
        }
        return nil
    }

    /// The rectangle that some put first, as big as the slide, instead of giving it a background.
    private func cover(_ slide: XMLNodes.Node, _ part: PptxPart) -> (String, PptxTone)? {
        guard let first = slide.child("cSld", "spTree")?.children.first(where: { ["sp", "pic", "grpSp", "graphicFrame", "cxnSp"].contains($0.name) }), first.name == "sp", first.place == nil, words(first).isEmpty,
              let props = first.child("spPr"), props.child("prstGeom")?["prst"] == "rect", let box = PptxBox(props.child("xfrm")), box.angle == 0,
              let tone = Self.tone(part.colors.fill(in: props, part.relations)), tone.alpha > 0.99, let shape = first.hidden?.child("cNvPr")?["id"] else { return nil }
        let by = zoom / Pptx.unit, slack = 3.0
        let left = (box.x - box.width / 2) * by + shift.x, top = (box.y - box.height / 2) * by + shift.y
        return left <= shift.x + slack && top <= shift.y + slack && left + box.width * by >= self.shape.width - shift.x - slack && top + box.height * by >= self.shape.height - shift.y - slack ? (shape, tone) : nil
    }

    static func tone(_ fill: PptxColors.Fill?) -> PptxTone? { if case .tone(let tone)? = fill { tone } else { nil } }

    /// How the deck's set up: the theme it's ours with, or the nearest, and what all its slides share.
    private func setup(_ pages: [Page]) -> DeckSetup {
        let masters = pages.compactMap { $0.layout?.master } + (relations.values.filter { $0.type == "slideMaster" }.sorted { $0.id < $1.id }.compactMap { master($0.target) })
        var setup = DeckSetup(shape: shape)
        let ways = pages.map { PptxMotion.transition(of: $0.root) ?? .none }
        var isExact = false
        if let own = masters.first(where: { $0.theme != nil && !$0.part.colors.theme.name.hasSuffix(" Covers") }) ?? masters.first(where: { $0.theme != nil }), let theme = own.theme {
            isExact = true
            setup.theme = theme
            // The covers' master is painted in the accent sometimes: the other's says which it is.
            let plain = relations.values.filter { $0.type == "slideMaster" }.compactMap { master($0.target) }.first { $0.theme == theme && !$0.part.colors.theme.name.hasSuffix(" Covers") } ?? own
            let accent = plain.part.colors.theme.colors["accent1"]
            setup.accent = accent == theme.palette.accent ? nil : accent
            setup.transition = PptxMotion.transition(of: plain.root) ?? .none
            let shown = plain.root.child("hf")
            setup.showsNumbers = shown?.flag("sldNum") ?? false
            if shown?.flag("ftr") == true { setup.footer = plain.place("ftr").map(words) ?? "" }
        } else if let main = Self.most(masters.map { ObjectIdentifier($0) }).flatMap({ id in masters.first { ObjectIdentifier($0) == id } }) {
            let colors = main.part.colors
            let plain = pages.filter { !["title", "secHead"].contains($0.layout?.type) }
            let paper = Self.most((plain.isEmpty ? pages : plain).compactMap { Self.tone($0.background)?.value }) ?? colors.named("bg1")?.value ?? 0xFFFFFF
            let accent = colors.theme.colors["accent1"] ?? 0x4472C4
            // What's behind weighs by far the most: the accent goes with the deck, whichever it is, but a
            // background that's nearly theirs would have to be said on every slide.
            setup.theme = DeckTheme.allCases.min { a, b in
                func away(_ theme: DeckTheme) -> Double { Pptx.distance(theme.palette.background, paper) * 30 + Pptx.distance(theme.palette.accent, accent) }
                return away(a) < away(b)
            }!
            setup.accent = accent == setup.theme.palette.accent ? nil : accent
            setup.transition = Self.most(zip(pages, ways).filter { !$0.0.isHidden }.map(\.1)) ?? .none
        }

        // Numbers and footers are on the slides that can have them, or they aren't.
        let feet = pages.filter { page in page.layout?.own.map { !$0.isCover && $0 != .pictureFull } ?? !["title", "secHead"].contains(page.layout?.type) }.map { page in
            (page.root.child("cSld", "spTree")?.children ?? []).filter { ["ftr", "sldNum"].contains($0.place?.type) }
        }
        if !feet.isEmpty || !isExact {
            let numbered = feet.filter { $0.contains { $0.place?.type == "sldNum" } }.count
            setup.showsNumbers = numbered > 0 && (isExact || numbered * 2 >= feet.count)
            let said = feet.compactMap { $0.first { $0.place?.type == "ftr" }.map(words) }.filter { !$0.isEmpty }
            setup.footer = said.isEmpty || !isExact && said.count * 2 < feet.count ? "" : Self.most(said) ?? ""
        }
        return setup
    }

    static func most<T: Hashable>(_ all: [T]) -> T? {
        var counts: [T: Int] = [:], order: [T] = []
        for one in all { if counts[one] == nil { order.append(one) }; counts[one, default: 0] += 1 }
        return order.enumerated().max { (counts[$0.element]!, -$0.offset) < (counts[$1.element]!, -$1.offset) }?.element
    }

    /// A shape's words, bare: a line per paragraph.
    private func lines(_ node: XMLNodes.Node) -> String {
        (node.child("txBody")?.children ?? []).filter { $0.name == "p" }.map { line in
            line.children.map { $0.name == "br" ? "\n" : $0.child("t")?.text ?? "" }.joined()
        }.joined(separator: "\n")
    }

    private func words(_ node: XMLNodes.Node) -> String { lines(node).trimmingCharacters(in: .whitespacesAndNewlines) }

    /// What to say about a slide, from its page of notes.
    func notes(_ page: Page) -> String {
        guard let path = page.part.relations.values.first(where: { $0.type == "notesSlide" })?.target, let root = parts.xml(path)?.root else { return "" }
        // Ours are as they were written, with their empty lines.
        return (root.child("cSld", "spTree")?.all("sp") ?? []).filter { $0.place?.type == "body" }.map(page.layout?.own == nil ? words : lines).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// A photo's bytes and the name it has here; `nil` when it's drawn in a way that can't be shown (EMF, WMF).
    func photo(_ path: String) -> (key: String, data: Data)? {
        if let known = photos[path] { return known }
        let found = parts.data(path).flatMap { PptxPicture($0) != nil ? (key: UUID().uuidString, data: $0) : nil }
        photos[path] = .some(found)
        return found
    }
}

extension XMLNodes.Node {
    /// What's not seen of a shape: its number, its name, and the place it fills.
    var hidden: XMLNodes.Node? { children.first { $0.name.hasPrefix("nv") && $0.name.hasSuffix("Pr") } }

    var isHidden: Bool { hidden?.child("cNvPr")?.flag("hidden") ?? false }

    /// The place it fills in its layout, when it fills one. Without a kind, it's for anything.
    var place: PptxReader.Place? {
        hidden?.child("nvPr", "ph").map { PptxReader.Place(type: $0["type"] ?? "obj", index: $0["idx"].flatMap { Int($0) }) }
    }
}
