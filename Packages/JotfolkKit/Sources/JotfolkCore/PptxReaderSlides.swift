import Foundation

// What's on a slide of a PowerPoint file, as items: out of their groups, with the look they inherit,
// and in the places of the layout of ours that does the same job.

/// Where something is, in the file's own units: its middle and its size, how far it's turned
/// (radians, clockwise) and whether it's seen in a mirror.
struct PptxBox {
    var x = 0.0, y = 0.0, width = 0.0, height = 0.0
    var angle = 0.0
    var isFlippedH = false, isFlippedV = false

    init(x: Double, y: Double, width: Double, height: Double) { self.x = x; self.y = y; self.width = width; self.height = height }

    init?(_ node: XMLNodes.Node?) {
        guard let node, let from = node.child("off"), let size = node.child("ext"), let x = from.number("x"), let y = from.number("y"), let width = size.number("cx"), let height = size.number("cy") else { return nil }
        self.init(x: x + width / 2, y: y + height / 2, width: max(0, width), height: max(0, height))
        angle = (node.number("rot") ?? 0) / 60_000 * .pi / 180
        isFlippedH = node.flag("flipH") ?? false
        isFlippedV = node.flag("flipV") ?? false
    }

    /// Whether it lies on its side.
    var isLying: Bool { abs(sin(angle)) > 0.7072 }
}

/// A group: what's in it is measured in units of its own, and turns and shrinks with it.
struct PptxGroup {
    let box: PptxBox
    private let from: (x: Double, y: Double), scale: (x: Double, y: Double)

    init?(_ node: XMLNodes.Node?) {
        guard let node, let box = PptxBox(node) else { return nil }
        self.box = box
        let start = node.child("chOff"), size = node.child("chExt")
        from = (start?.number("x") ?? box.x - box.width / 2, start?.number("y") ?? box.y - box.height / 2)
        let wide = size?.number("cx") ?? box.width, tall = size?.number("cy") ?? box.height
        scale = (wide > 0 && box.width > 0 ? box.width / wide : 1, tall > 0 && box.height > 0 ? box.height / tall : 1)
    }

    /// Something of the group's, where the group itself is measured.
    func out(_ child: PptxBox) -> PptxBox {
        var made = child
        made.x = box.x - box.width / 2 + (child.x - from.x) * scale.x
        made.y = box.y - box.height / 2 + (child.y - from.y) * scale.y
        made.width = child.width * (child.isLying ? scale.y : scale.x)
        made.height = child.height * (child.isLying ? scale.x : scale.y)
        if box.isFlippedH { made.x = 2 * box.x - made.x; made.isFlippedH.toggle(); made.angle = -made.angle }
        if box.isFlippedV { made.y = 2 * box.y - made.y; made.isFlippedV.toggle(); made.angle = -made.angle }
        if box.angle != 0 {
            let dx = made.x - box.x, dy = made.y - box.y
            made.x = box.x + dx * cos(box.angle) - dy * sin(box.angle)
            made.y = box.y + dx * sin(box.angle) + dy * cos(box.angle)
            made.angle += box.angle
        }
        return made
    }
}

extension PptxReader {
    /// Something found on a slide, before it's given a place.
    struct Found {
        var item: SlideItem
        /// Its colors as they are there: which of the theme's they are here depends on the slide's.
        var fill: PptxTone?
        var stroke: PptxTone?
        var text: PptxText?
        /// How a table's words are, or a chart's.
        var look: PptxLook?
        var place: Place?
        /// Its number there, which its animations call it by.
        var shape = ""
        var photo: (key: String, data: Data)?
        /// Where it was put, when its box is only what it takes of it.
        var own: (frame: BoardRect?, scale: Double)?
        /// Only a place, with nothing in it yet.
        var isBlank = false
    }

    /// Where a walk through shapes is.
    private struct Walk {
        var part: PptxPart
        var layout: Layout?
        var groups: [PptxGroup] = []
        /// How many groups and choices it's inside of.
        var depth = 0
        var fill: PptxColors.Fill?
        var isExact = false
        var isBack = false
    }

    // MARK: A slide

    func slide(_ page: Page, _ setup: DeckSetup) -> Presentation.Page {
        let layout = page.layout, own = layout?.own, theme = page.part.colors.theme
        var found: [Found] = []
        walk(page.root.child("cSld", "spTree"), Walk(part: page.part, layout: layout, isExact: own != nil), into: &found)
        found.removeAll { ["ftr", "sldNum", "dt", "hdr"].contains($0.place?.type) }
        if let cover = page.cover, let first = found.first, first.shape == cover { found.removeFirst() }

        var made = Slide(layout: own ?? .blank, items: [], notes: notes(page), isHidden: page.isHidden, transition: PptxMotion.transition(of: page.root) ?? SlideTransition.none)
        var roles: [Int: SlideRole] = [:]
        if let own {
            roles = ours(found, own, layout, setup)
            if let back = page.root.child("cSld", "bg", "bgPr"), let tone = Self.tone(page.part.colors.fill(in: back, [:])) {
                // One that its layout changes was said as it is.
                let mine = setup.palette(own), theme = Pptx.master(setup, own)
                made.background = tone.slot.map { .theme($0) } ?? SlidePaint.Slot.allCases.first { mine[$0] == tone.value && theme[$0] != tone.value }.map { .theme($0) } ?? .hex(tone.value)
            }
        } else {
            (made.layout, roles) = arrange(found, layout?.type, setup)
            // A cover here is painted by its theme, unless its background is its own: and theirs is.
            let paper = setup.palette(made.layout).background, tone = Self.tone(page.background)
            if made.layout.isCover || tone.map({ Pptx.distance($0.value, paper) > 6 }) ?? false { made.background = .hex(tone?.value ?? setup.palette(.content).background) }
        }
        let behind = own == nil ? behind(page) : [], palette = Pptx.palette(setup, made), steps = PptxMotion.entrances(in: page.root), turned = Pptx.turned(setup, made)
        var pictures: [String: Data] = [:], ids = Set<UUID>()
        func add(_ one: Found, _ role: SlideRole?, isExact: Bool) {
            var item = finish(one, role: role, made.layout, setup, palette, theme, turned: isExact ? turned : nil)
            if !ids.insert(item.id).inserted { item.id = UUID(); ids.insert(item.id) }
            if let photo = one.photo { pictures[photo.key] = photo.data }
            if let entrance = steps[one.shape], !one.shape.isEmpty {
                item.step = entrance.lines.values.min() ?? entrance.step
                item.stepsLines = entrance.stepsLines && item.paragraphs.count > 1
            }
            made.items.append(item)
        }
        for one in behind { add(one, nil, isExact: false) }
        // An empty place stays only if there's one like it here.
        for (index, one) in found.enumerated() where !one.isBlank || roles[index] != nil { add(one, roles[index], isExact: own != nil) }
        return Presentation.Page(made, pictures: pictures)
    }

    /// What the layout and its master paint behind, which here is on the slide: ours have no others.
    /// It keeps its ids from slide to slide, so it stays still from one to the next.
    private func behind(_ page: Page) -> [Found] {
        var back: [Found] = []
        if case .picture(let node, let relations)? = page.background, let one = photo(node, relations) {
            var item = SlideItem(.picture, frame: BoardRect(x: 0, y: 0, width: shape.width, height: shape.height))
            item.picture = one.key
            back.append(Found(item: item, photo: one))
        }
        guard let layout = page.layout, page.showsMaster else { return back }
        if let known = layout.back { return back + known }
        var found: [Found] = []
        if layout.showsMaster { walk(layout.master.tree, Walk(part: layout.master.part, isBack: true), into: &found) }
        walk(layout.tree, Walk(part: layout.part, isBack: true), into: &found)
        // They move with nobody's touch, whatever number they have there.
        for index in found.indices { found[index].shape = "" }
        layout.back = found
        return back + found
    }

    // MARK: Shapes

    /// As many as a slide can have before it's no longer one.
    private static let most = 1500

    private func walk(_ tree: XMLNodes.Node?, _ walk: Walk, into found: inout [Found]) {
        guard let tree, walk.depth < 24 else { return }
        var inside = walk
        inside.depth += 1
        for node in tree.children where found.count < Self.most {
            switch node.name {
            case "AlternateContent":
                // The first way that has something we know how to read; the plain one, if there's none. Never both.
                let ways = node.children.filter { $0.name == "Choice" } + node.children.filter { $0.name == "Fallback" }
                for way in ways {
                    let count = found.count
                    self.walk(way, inside, into: &found)
                    if found.count > count { break }
                }
            case "grpSp":
                guard !node.isHidden else { continue }
                var inner = inside
                if let group = PptxGroup(node.child("grpSpPr", "xfrm")) { inner.groups.append(group) }
                inner.fill = walk.part.colors.fill(in: node.child("grpSpPr"), walk.part.relations) ?? walk.fill
                self.walk(node, inner, into: &found)
            case "sp", "cxnSp":
                guard !node.isHidden, !walk.isBack || node.place == nil else { continue }
                found += read(shape: node, walk)
            case "pic":
                guard !node.isHidden, let one = read(picture: node, walk) else { continue }
                found.append(one)
            case "graphicFrame":
                guard !node.isHidden else { continue }
                found += read(frame: node, walk)
            default: break
            }
        }
    }

    /// From the file's units to the slide's points.
    private func place(_ box: PptxBox, _ groups: [PptxGroup]) -> PptxBox {
        var made = groups.reversed().reduce(box) { $1.out($0) }
        let by = zoom / Pptx.unit
        made.x = made.x * by + shift.x; made.y = made.y * by + shift.y
        made.width *= by; made.height *= by
        return made
    }

    /// To a thousandth of a point: what's written comes back the same.
    private static func round(_ value: Double) -> Double { min(max((value * 1000).rounded() / 1000, -1e5), 1e5) }

    private static func frame(_ box: PptxBox) -> BoardRect { BoardRect(x: round(box.x - box.width / 2), y: round(box.y - box.height / 2), width: round(box.width), height: round(box.height)) }

    private static func angle(_ angle: Double) -> Double {
        let turn = angle.truncatingRemainder(dividingBy: 2 * .pi), near = turn > .pi ? turn - 2 * .pi : turn < -.pi ? turn + 2 * .pi : turn
        return abs(near) < 1e-6 ? 0 : (near * 100_000).rounded() / 100_000
    }

    private func start(_ kind: SlideItemKind, _ node: XMLNodes.Node, _ box: PptxBox, place: Place? = nil) -> Found {
        let props = node.hidden?.child("cNvPr")
        let id = props?.first(["creationId"])?["id"].flatMap { UUID(uuidString: $0.trimmingCharacters(in: CharacterSet(charactersIn: "{}"))) }
        var item = SlideItem(id: id ?? UUID(), kind, frame: Self.frame(box))
        item.angle = Self.angle(box.angle)
        return Found(item: item, place: place, shape: props?["id"] ?? "")
    }

    /// The shape of the layout's and of the master's that one on the slide follows.
    private func above(_ place: Place?, _ walk: Walk) -> (layout: XMLNodes.Node?, master: XMLNodes.Node?) {
        guard let place, let layout = walk.layout else { return (nil, nil) }
        let near = layout.place(place)
        return (near, layout.master.place(near?.place?.type ?? place.type))
    }

    private struct Stroke { var tone: PptxTone; var width: Double; var isDashed: Bool; var hasStart = false, hasEnd = false }

    /// A shape's line: what it says, over what its style does.
    private func stroke(_ props: [XMLNodes.Node?], _ style: XMLNodes.Node?, _ part: PptxPart) -> Stroke? {
        let lines = props.compactMap { $0?.child("ln") }, own = lines.first
        let ref = style?.child("lnRef"), number = ref?.number("idx").map { Int($0) } ?? 0, theme = part.colors.theme
        let base = number > 0 && theme.lines.indices.contains(number - 1) ? theme.lines[number - 1] : nil, tint = part.colors.tone(in: ref)
        var tone: PptxTone?
        switch lines.lazy.compactMap({ part.colors.fill(in: $0, part.relations) }).first {
        case .tone(let said)?: tone = said
        case nil: if number > 0 { tone = PptxReader.tone(base.flatMap { part.colors.fill(in: $0, theme.relations, own: tint) }) ?? tint }
        default: return nil
        }
        guard let tone, tone.alpha > 0.02 else { return nil }
        let width = (own?.number("w") ?? base?.number("w") ?? 9525) / Pptx.unit * zoom
        let dash = (own ?? base).flatMap { $0.child("prstDash")?["val"] ?? ($0.child("custDash") == nil ? nil : "dash") } ?? "solid"
        func head(_ name: String) -> Bool { !["none", nil].contains(own?.child(name)?["type"]) }
        return Stroke(tone: tone, width: Self.round(max(width, 0.25)), isDashed: dash != "solid", hasStart: head("headEnd"), hasEnd: head("tailEnd"))
    }

    private func read(shape node: XMLNodes.Node, _ walk: Walk) -> [Found] {
        let part = walk.part, place = node.place, over = above(place, walk), isExact = walk.isExact
        let props = node.child("spPr"), chain = [props, over.layout?.child("spPr"), over.master?.child("spPr")]
        guard let spot = chain.lazy.compactMap({ PptxBox($0?.child("xfrm")) }).first else { return [] }
        let box = self.place(spot, walk.groups), style = node.child("style"), form = PptxForm(props, spot)
        // In a file of ours, what a place inherits is said by its layout here too.
        let said = isExact ? [props] : chain, line = stroke(said, style, part)

        // Lines: there's more than one way to say one.
        if node.name == "cxnSp" || form?.isLine == true {
            guard let line else { return [] }
            return [self.line(node, box, line)]
        }

        // Its fill: its own, its place's, its group's or its style's.
        var fill = said.lazy.compactMap { part.colors.fill(in: $0, part.relations) }.first
        if case .group? = fill { fill = walk.fill }
        if fill == nil, let ref = style?.child("fillRef"), let number = ref.number("idx").map({ Int($0) }), number > 0 {
            let theme = part.colors.theme, tint = part.colors.tone(in: ref)
            fill = (theme.fills.indices.contains(number - 1) ? part.colors.fill(theme.fills[number - 1], theme.relations, own: tint) : nil) ?? tint.map { .tone($0) }
        }
        let body = node.child("txBody")
        let text = PptxText(body, boxes: [body?.child("bodyPr"), over.layout?.child("txBody", "bodyPr"), over.master?.child("txBody", "bodyPr")],
                            lists: [body?.child("lstStyle"), over.layout?.child("txBody", "lstStyle"), over.master?.child("txBody", "lstStyle")] + (place.map { [walk.layout?.master.style($0.type)] } ?? [usual]),
                            ink: part.colors.tone(in: style?.child("fontRef")), isExact: isExact, part)
        let hasWords = !(text?.isEmpty ?? true), tone = Self.tone(fill).flatMap { $0.alpha > 0.02 ? $0 : nil }

        // A photo in the shape of a shape.
        if case .picture(let fill, let relations)? = fill, let one = photo(fill, relations) {
            var found = start(.picture, node, box)
            found.item.picture = one.key
            found.photo = one
            found.item.corner = form?.corner(found.item.frame!) ?? 0
            crop(fill, &found, isExact: false)
            return hasWords ? [found, words(node, box, text!)] : [found]
        }
        if !isExact, place == nil, !hasWords {
            // Nothing to see; or a drawing, which isn't a rectangle.
            guard tone != nil || line != nil, let form else { return [] }
            if let way = form.arrow, let tone { return [arrow(node, box, way, tone)] }
            if let ring = form.ring, let tone {
                var found = start(.shape, node, box)
                let wide = min(box.width, box.height) * ring, frame = found.item.frame!
                found.item.shape = .ellipse
                found.item.frame = BoardRect(x: Self.round(frame.x + wide / 2), y: Self.round(frame.y + wide / 2), width: Self.round(frame.width - wide), height: Self.round(frame.height - wide))
                found.item.strokeWidth = Self.round(wide)
                found.item.opacity = tone.alpha
                found.stroke = tone
                return [found]
            }
        }

        let isBox = node.hidden?.child("cNvSpPr")?.flag("txBox") ?? false, isPlain = tone == nil && line == nil
        let isText = place != nil || isBox && (form?.shape ?? .rectangle) == .rectangle || !isExact && isPlain
        var found = start(isText ? .text : .shape, node, box, place: place)
        if let place, !hasWords, props.flatMap({ part.colors.fill(in: $0, part.relations) }) == nil || Self.kind(place) != .text {
            found.item.kindRaw = Self.kind(place).rawValue
            found.isBlank = true
        }
        if let form {
            if !isText { found.item.shape = form.shape }
            if form.shape == .rectangle { found.item.corner = form.corner(found.item.frame!) }
        }
        found.fill = tone
        found.text = text
        if let line {
            found.stroke = line.tone
            found.item.strokeWidth = line.width
            found.item.isDashed = line.isDashed
        }
        let ink = text?.alpha
        found.item.opacity = tone?.alpha ?? line?.tone.alpha ?? ink ?? 1
        // Under words that are seen whole, what's seen through goes on its own.
        if !isExact, let tone, tone.alpha < 0.95, hasWords, (ink ?? 1) > 0.95 {
            var back = found, front = words(node, box, text!)
            back.text = nil
            back.place = nil
            back.shape = ""
            back.item.id = UUID()
            back.item.kindRaw = SlideItemKind.shape.rawValue
            front.place = place
            return [back, front]
        }
        if isText, isPlain, hasWords {
            let bare = words(node, box, text!)
            found.item.frame = bare.item.frame
            found.item.angle = bare.item.angle
        }
        if isExact, place != nil, PptxBox(props?.child("xfrm")) == nil { found.item.frame = nil }
        return [found]
    }

    /// A line, from its start to its end. The head's at the end: if it has two, one's enough.
    private func line(_ node: XMLNodes.Node, _ box: PptxBox, _ line: Stroke) -> Found {
        var found = start(.line, node, box)
        let hasHead = line.hasStart || line.hasEnd
        var isRight = !box.isFlippedH, isDown = !box.isFlippedV
        if line.hasStart, !line.hasEnd { isRight.toggle(); isDown.toggle() }
        if box.width < 0.01 { isRight = true }
        found.item.isRising = isRight != isDown
        // Ours go to the right: one that goes to the left is the same, turned right round.
        if !isRight, hasHead { found.item.angle = Self.angle(box.angle + .pi) }
        found.item.hasHead = hasHead
        found.stroke = line.tone
        found.item.strokeWidth = line.width
        found.item.isDashed = line.isDashed
        found.item.opacity = line.tone.alpha
        return found
    }

    /// An arrow with nothing written on it is one of our lines, thick. `way` is where it points, in
    /// quarters from the right.
    private func arrow(_ node: XMLNodes.Node, _ box: PptxBox, _ way: Int, _ tone: PptxTone) -> Found {
        let isUpright = way % 2 == 1, isBack = isUpright ? box.isFlippedV : box.isFlippedH
        var long = PptxBox(x: box.x, y: box.y, width: isUpright ? box.height : box.width, height: 0)
        long.angle = box.angle + Double(way) * .pi / 2 + (isBack ? .pi : 0)
        var found = start(.line, node, long)
        found.item.hasHead = true
        found.item.strokeWidth = Self.round(min(max((isUpright ? box.width : box.height) * 0.28, 1), 40))
        found.item.opacity = tone.alpha
        found.stroke = tone
        return found
    }

    private static func kind(_ place: Place) -> SlideItemKind {
        switch place.type { case "pic": .picture; case "tbl": .table; case "chart": .chart; default: .text }
    }

    /// Words with nothing behind, in a frame that's theirs: without the air the box kept around them.
    private func words(_ node: XMLNodes.Node, _ box: PptxBox, _ text: PptxText) -> Found {
        var box = box
        let edges = (left: text.edges.left * zoom, top: text.edges.top * zoom, right: text.edges.right * zoom, bottom: text.edges.bottom * zoom)
        if text.turn != 0 {
            box.angle += Double(text.turn) * .pi / 2
            (box.width, box.height) = (box.height, box.width)
        } else if box.width > edges.left + edges.right + 4, box.height >= edges.top + edges.bottom {
            // The middle moves when one side keeps more than the other; turned, it moves turned.
            let dx = (edges.left - edges.right) / 2, dy = (edges.top - edges.bottom) / 2
            box.x += dx * cos(box.angle) - dy * sin(box.angle)
            box.y += dx * sin(box.angle) + dy * cos(box.angle)
            box.width -= edges.left + edges.right
            box.height -= edges.top + edges.bottom
        }
        // Words that never break have a box cut to them in their own face: in another they'd break.
        if !text.wraps, text.turn == 0 {
            let more = box.width * 0.12 + 6, align = text.lines.first?.align ?? .left
            box.width += more
            if align == .left || align == .justify { box.x += more / 2 * cos(box.angle) } else if align == .right { box.x -= more / 2 * cos(box.angle) }
        }
        if text.turn == 0 { box.angle += box.isFlippedV ? .pi : 0 }
        var found = start(.text, node, box, place: nil)
        found.text = text
        found.item.opacity = text.alpha ?? 1
        return found
    }

    // MARK: Photos

    /// The photo a fill or a picture has.
    private func photo(_ fill: XMLNodes.Node, _ relations: [String: OfficeFile.Relation]) -> (key: String, data: Data)? {
        guard let link = fill.child("blip")?.link("embed"), let file = relations[link], !file.isExternal else { return nil }
        return photo(file.target)
    }

    private func read(picture node: XMLNodes.Node, _ walk: Walk) -> Found? {
        let place = node.place, over = above(place, walk), props = node.child("spPr")
        guard let fill = node.child("blipFill"), let one = photo(fill, walk.part.relations),
              let own = [props, over.layout?.child("spPr"), over.master?.child("spPr")].lazy.compactMap({ PptxBox($0?.child("xfrm")) }).first else { return nil }
        // The shade under a title over a photo is painted by the app itself.
        if walk.isExact, place == nil, walk.layout?.own == .pictureFull, node.hidden?.child("cNvPr")?["name"]?.hasPrefix(PptxWriter.shadeName + " ") == true { return nil }
        var found = start(.picture, node, self.place(own, walk.groups), place: place)
        found.item.picture = one.key
        found.photo = one
        let words = node.hidden?.child("cNvPr")?["descr"] ?? ""
        if !words.isEmpty { found.item.paragraphs = words.split(separator: "\n", omittingEmptySubsequences: false).map { SlideParagraph(String($0)) } }
        turn(&found, one.data)
        crop(fill, &found, isExact: walk.isExact)
        found.item.corner = PptxForm(props, own)?.corner(found.item.frame!) ?? 0
        if let stroke = stroke([props], node.child("style"), walk.part) {
            found.stroke = stroke.tone
            found.item.strokeWidth = stroke.width
            found.item.isDashed = stroke.isDashed
        }
        found.item.opacity = min(max((fill.child("blip", "alphaModFix")?.number("amt") ?? 100_000) / 100_000, 0), 1)
        found.own = kept(node, of: walk)
        if walk.isExact, place != nil, found.own == nil, PptxBox(props?.child("xfrm")) == nil { found.item.frame = nil }
        return found
    }

    /// PowerPoint turns the shape of a photo that was taken sideways; the app turns the photo. Both,
    /// and it'd be on its side again.
    private func turn(_ found: inout Found, _ data: Data) {
        guard let photo = PptxPicture(data), photo.quarters != 0, found.item.angle != 0, let frame = found.item.frame else { return }
        found.item.angle = Self.angle(found.item.angle - Double(photo.quarters) * .pi / 2)
        if photo.quarters % 2 == 1 { found.item.frame = BoardRect(x: Self.round(frame.center.x - frame.height / 2), y: Self.round(frame.center.y - frame.width / 2), width: frame.height, height: frame.width) }
    }

    /// Whether a photo's seen whole or fills its frame. What's cut off more on one side than on the
    /// other is cut the same on both here: the app keeps the middle.
    private func crop(_ fill: XMLNodes.Node, _ found: inout Found, isExact: Bool) {
        let sides = fill.child("srcRect").map { node in ["l", "t", "r", "b"].compactMap { node.number($0) } } ?? []
        if isExact, !sides.isEmpty { found.item.fits = false; return }
        if sides.contains(where: { $0 < -500 }) { found.item.fits = true; return }
        if sides.contains(where: { $0 > 500 }) { found.item.fits = false; return }
        guard let photo = found.photo.flatMap({ PptxPicture($0.data) }), let frame = found.item.frame, photo.seen.height > 0, photo.seen.width > 0, frame.width > 0, frame.height > 0 else { found.item.fits = false; return }
        // Stretched a little, it fills its frame; a lot, it's seen as it is.
        let off = abs(log(photo.seen.width / photo.seen.height * frame.height / frame.width))
        found.item.fits = isExact || off < 0.03 || off > 0.3
    }

    /// Where a photo seen whole, or a table, was put, while it's still where the file left it.
    private func kept(_ node: XMLNodes.Node, of walk: Walk) -> (frame: BoardRect?, scale: Double)? {
        guard walk.isExact, let note = node.hidden?.child("cNvPr")?.first(["extLst"])?.all("place").first, let at = note["at"] else { return nil }
        let box = node.child("xfrm") ?? node.child("spPr", "xfrm")
        let photo = node.name == "pic" ? PptxBox(box) : nil
        var now = [box?.child("off")?["x"], box?.child("off")?["y"], box?.child("ext")?["cx"], box?.child("ext")?["cy"]].map { $0 ?? "" }.joined(separator: " ")
        // A photo that was lying is told by where it's seen.
        if let photo, photo.isLying { now = [photo.x - photo.height / 2, photo.y - photo.width / 2, photo.height, photo.width].map { String(Int($0.rounded())) }.joined(separator: " ") }
        func numbers(_ text: String) -> [Double] { text.split(separator: " ").compactMap { Double($0) } }
        guard zip(numbers(at), numbers(now)).allSatisfy({ abs($0 - $1) < 3 }), numbers(at).count == 4, numbers(now).count == 4 else { return nil }
        let frame = note["frame"].map(numbers).flatMap { $0.count == 4 ? BoardRect(x: Self.round($0[0] / Pptx.unit), y: Self.round($0[1] / Pptx.unit), width: Self.round($0[2] / Pptx.unit), height: Self.round($0[3] / Pptx.unit)) : nil }
        return (frame, note.number("scale") ?? 1)
    }

    // MARK: Tables, charts and diagrams

    private func read(frame node: XMLNodes.Node, _ walk: Walk) -> [Found] {
        let place = node.place, over = above(place, walk)
        guard let content = node.child("graphic", "graphicData"),
              let own = PptxBox(node.child("xfrm")) ?? [over.layout, over.master].lazy.compactMap({ PptxBox($0?.child("spPr", "xfrm")) }).first else { return [] }
        let box = self.place(own, walk.groups)
        if let table = content.child("tbl") {
            var found = start(.table, node, box, place: place)
            (found.item.table, found.look, found.item.align) = read(table: table, walk.part)
            if walk.isExact { found.fill = Self.tone(walk.part.colors.fill(in: table.child("tr", "tc", "tcPr"), [:])) }
            found.item.opacity = walk.isExact ? found.fill?.alpha ?? found.look?.ink?.alpha ?? 1 : 1
            found.own = kept(node, of: walk)
            return [found]
        }
        if let link = content.child("chart")?.link("id"), let file = walk.part.relations[link], let root = parts.xml(file.target)?.root, let chart = PptxCharts.read(root) {
            var found = start(.chart, node, box, place: place)
            found.item.chart = chart
            if let words = root.child("txPr", "p", "pPr", "defRPr") {
                var look = PptxLook()
                look.take(words, walk.part)
                found.look = look
                if walk.isExact { found.item.opacity = look.ink?.alpha ?? 1 }
            }
            return [found]
        }
        if content.child("relIds") != nil || content["uri"]?.hasSuffix("diagram") == true { return read(diagram: content, box: own, walk) }
        // Something from another program leaves a picture of itself.
        if let picture = content.first(["pic"]) {
            var walk = walk
            walk.isExact = false
            return read(picture: picture, walk).map { [$0] } ?? []
        }
        return []
    }

    /// A table's cells, the look of its words, which is that of those that aren't headings, and on
    /// which side they are.
    private func read(table node: XMLNodes.Node, _ part: PptxPart) -> (TableContent, PptxLook?, PaperAlign?) {
        let props = node.child("tblPr"), hasHead = props?.flag("firstRow") ?? false, hasSide = props?.flag("firstCol") ?? false
        var cells: [[String]] = [], plain: PptxLook?, head: PptxLook?, align: PaperAlign?
        for (index, row) in node.children.filter({ $0.name == "tr" }).prefix(TableContent.maxRows).enumerated() {
            cells.append(row.children.filter { $0.name == "tc" }.prefix(TableContent.maxColumns).enumerated().map { column, cell in
                let body = cell.child("txBody")
                if index == 0, column == 0 { align = body?.child("p", "pPr")?["algn"].flatMap { ["l": .left, "ctr": .center, "r": .right, "just": .justify][$0] } }
                // What's under a cell that takes more than its own is hidden by it.
                guard cell.flag("hMerge") != true, cell.flag("vMerge") != true, let text = PptxText(body, boxes: [body?.child("bodyPr")], lists: [body?.child("lstStyle"), usual], part) else { return "" }
                if let look = text.lines.lazy.flatMap(\.runs).first?.look {
                    if index == 0 && hasHead || column == 0 && hasSide { if head == nil { head = look; head?.isBold = false } } else if plain == nil { plain = look }
                }
                return text.lines.map(\.text).joined(separator: "\n")
            })
        }
        if hasHead { plain?.head = head?.ink }
        return (TableContent(rows: cells, hasHeaderRow: hasHead, hasHeaderColumn: hasSide), plain ?? head, align)
    }

    /// A diagram's shapes, as PowerPoint last drew them; without its drawing, its words in a list.
    private func read(diagram content: XMLNodes.Node, box: PptxBox, _ walk: Walk) -> [Found] {
        let relations = walk.part.relations, data = content.child("relIds")?.link("dm").flatMap { relations[$0] }.flatMap { parts.xml($0.target) }?.root
        let link = data?.first(["dataModelExt"])?["relId"]
        var drawing = link.flatMap { relations[$0] }
        if drawing == nil, let file = content.child("relIds")?.link("dm").flatMap({ relations[$0]?.target }) {
            // The drawing goes by the number of its data, when nothing else ties them.
            let number = file.filter(\.isNumber)
            drawing = relations.values.first { $0.type == "diagramDrawing" && $0.target.filter(\.isNumber) == number }
        }
        if let drawing, let tree = parts.xml(drawing.target)?.root.child("spTree") {
            var inner = walk
            inner.depth += 1
            inner.isExact = false
            inner.layout = nil
            inner.part.relations = parts.relations(of: drawing.target)
            // It's measured from the corner of its frame.
            let frame = XMLNodes.Node("xfrm", [:]), at = ["x": String(box.x - box.width / 2), "y": String(box.y - box.height / 2)], size = ["cx": String(box.width), "cy": String(box.height)]
            frame.children = [XMLNodes.Node("off", at), XMLNodes.Node("ext", size), XMLNodes.Node("chOff", ["x": "0", "y": "0"]), XMLNodes.Node("chExt", size)]
            if let group = PptxGroup(frame) { inner.groups.append(group) }
            var found: [Found] = []
            self.walk(tree, inner, into: &found)
            if !found.isEmpty { return found }
        }
        let lines = (data?.all("pt") ?? []).filter { ["node", nil].contains($0["type"]) }.compactMap { $0.child("t") }.compactMap { PptxText($0, boxes: [], lists: [nil, usual], walk.part) }.flatMap(\.lines).filter { !$0.runs.isEmpty }
        guard !lines.isEmpty else { return [] }
        var found = start(.text, XMLNodes.Node("sp", [:]), place(box, walk.groups))
        found.text = PptxText(lines: lines)
        return [found]
    }

    // MARK: Places

    /// Which place of a layout of ours each thing has: they're tied by the same numbers they were written with.
    private func ours(_ found: [Found], _ own: SlideLayout, _ layout: Layout?, _ setup: DeckSetup) -> [Int: SlideRole] {
        var roles: [Int: SlideRole] = [:], free = own.roles
        for (index, one) in found.enumerated() {
            guard let place = one.place else { continue }
            let isHead = ["title", "ctrTitle"].contains(place.type)
            func isRight(_ role: SlideRole) -> Bool { SlideItem.place(role).kind == one.item.kind || one.isBlank }
            var role = free.first { role in
                guard let there = Pptx.place(role, in: own) else { return false }
                return isHead ? ["title", "ctrTitle"].contains(there.type) : there.index != nil && there.index == place.index
            }
            // A file that's been through another program can have other numbers: the nearest place, then.
            if role == nil, let box = layout?.place(place).flatMap({ PptxBox($0.child("spPr", "xfrm")) }) {
                let spot = self.place(box, [])
                func away(_ role: SlideRole) -> Double { own.frame(role, setup.shape).map { hypot($0.center.x - spot.x, $0.center.y - spot.y) } ?? .infinity }
                role = free.filter(isRight).min { away($0) < away($1) }.flatMap { away($0) < 40 ? $0 : nil }
            }
            guard let role, isRight(role) else { continue }
            roles[index] = role
            free.removeAll { $0 == role }
        }
        return roles
    }

    /// The layout of ours that does the job of one of theirs, by what it's called and what's in it,
    /// and which of its places each thing has.
    private func arrange(_ found: [Found], _ type: String?, _ setup: DeckSetup) -> (SlideLayout, [Int: SlideRole]) {
        func all(_ types: Set<String>, blank: Bool = false) -> [Int] { found.indices.filter { found[$0].place.map { types.contains($0.type) } ?? false && found[$0].isBlank == blank } }
        let title = all(["title", "ctrTitle"]).first, subtitles = all(["subTitle"])
        let bodies = all(["body", "obj", "subTitle"]).filter { found[$0].item.kind == .text }
        let photos = found.indices.filter { found[$0].place != nil && found[$0].item.kind == .picture && found[$0].photo != nil }
        let tables = found.indices.filter { found[$0].item.table != nil }, charts = found.indices.filter { found[$0].item.chart != nil }
        func spot(_ index: Int) -> BoardRect { found[index].item.frame ?? BoardRect(x: 0, y: 0, width: 0, height: 0) }

        // Some call their only layout a title's and put nothing in it: a cover has a title.
        let heads = found.filter { ["title", "ctrTitle", "subTitle"].contains($0.place?.type) }
        let isCover = type == "title" && !heads.isEmpty || heads.contains { $0.place?.type == "ctrTitle" }
        let asked: SlideLayout? = switch type {
        case "secHead": .section
        case "titleOnly": .titleOnly
        case "blank": .blank
        case "twoObj", "twoColTx", "txAndObj", "objAndTx", "twoObjAndTx", "objAndTwoObj", "twoObjAndObj", "twoObjOverTx": .twoColumns
        case "twoTxTwoObj": .comparison
        case "picTx", "clipArtAndTx", "txAndClipArt": .pictureRight
        case "tbl": .table
        case "chart", "txAndChart", "chartAndTx": .chart
        case nil: nil
        default: .content
        }

        var layout: SlideLayout
        if isCover { layout = .title } else if type == "secHead", !heads.isEmpty { layout = .section } else {
            let shown = bodies.count
            if shown == 0, tables.count == 1, charts.isEmpty { layout = .table }
            else if shown == 0, charts.count == 1, tables.isEmpty { layout = .chart }
            else if shown >= 4, asked == .comparison { layout = .comparison }
            else if shown >= 2, Self.areBeside(spot(bodies[0]), spot(bodies[1])) { layout = .twoColumns }
            else if shown >= 1, let photo = photos.first { layout = spot(photo).center.x >= setup.shape.width / 2 ? .pictureRight : .pictureLeft }
            else if shown >= 1 { layout = asked == .twoColumns ? .twoColumns : .content }
            // With nothing written yet, it's for what it says it's for.
            else if photos.isEmpty, tables.isEmpty, charts.isEmpty, !all(["body", "obj", "subTitle"], blank: true).isEmpty { layout = asked ?? .content }
            else { layout = title != nil || !all(["title", "ctrTitle"], blank: true).isEmpty ? .titleOnly : .blank }
        }

        var roles: [Int: SlideRole] = [:]
        if let title, layout.roles.contains(.title) { roles[title] = .title }
        switch layout {
        case .title, .section: if let first = subtitles.first ?? bodies.first { roles[first] = .subtitle }
        case .content, .pictureRight, .pictureLeft: if let first = bodies.first { roles[first] = .body }
        case .twoColumns:
            let two = bodies.prefix(2).sorted { spot($0).x < spot($1).x }
            if two.count == 2 { roles[two[0]] = .left; roles[two[1]] = .right } else if let one = two.first { roles[one] = spot(one).center.x < setup.shape.width / 2 ? .left : .right }
        case .comparison:
            let four = bodies.prefix(4).sorted { spot($0).center.x < spot($1).center.x }
            let left = four.prefix(2).sorted { spot($0).y < spot($1).y }, right = four.dropFirst(2).sorted { spot($0).y < spot($1).y }
            for (index, role) in zip(left + right, [SlideRole.leftTitle, .left, .rightTitle, .right]) { roles[index] = role }
        case .table: roles[tables[0]] = .table
        case .chart: if let first = charts.first { roles[first] = .chart }
        default: break
        }
        if [.pictureRight, .pictureLeft].contains(layout), let photo = photos.first { roles[photo] = .picture }
        // Places left empty are kept where there's one like them.
        for index in found.indices where found[index].isBlank {
            let ways: [SlideRole] = switch found[index].place!.type {
            case "title", "ctrTitle": [.title]
            case "subTitle": [.subtitle]
            case "pic": [.picture]
            case "tbl": [.table]
            case "chart": [.chart]
            case "body", "obj": [.body, .left, .right, .subtitle]
            default: []
            }
            if let role = ways.first(where: { layout.roles.contains($0) && !roles.values.contains($0) && SlideItem.place($0).kind == found[index].item.kind }) { roles[index] = role }
        }
        return (layout, roles)
    }

    private static func areBeside(_ a: BoardRect, _ b: BoardRect) -> Bool {
        let (left, right) = a.x < b.x ? (a, b) : (b, a)
        return right.x >= left.maxX - left.width * 0.25 && min(a.maxY, b.maxY) - max(a.y, b.y) > min(a.height, b.height) * 0.4
    }

    // MARK: The end

    /// What was found, as an item of a slide of ours: in its place if it has one, and saying only
    /// what the place doesn't.
    private func finish(_ found: Found, role: SlideRole?, _ layout: SlideLayout, _ setup: DeckSetup, _ palette: DeckPalette, _ theme: PptxTheme, turned: [SlidePaint.Slot]?) -> SlideItem {
        let isExact = turned != nil
        func paint(_ tone: PptxTone, over usual: SlidePaint? = nil) -> SlidePaint? {
            if let turned { return tone.paint(turned, palette, over: usual) }
            // Anyone else's is ours by name only while it's the same color.
            return tone.slot.flatMap { palette[$0] == tone.value ? .theme($0) : nil } ?? .hex(tone.value)
        }
        var item = found.item
        item.role = role
        if let role, found.isBlank { item.kindRaw = SlideItem.place(role).kindRaw }
        item.fill = found.fill.flatMap { paint($0) }
        item.stroke = found.stroke.flatMap { paint($0) }

        if let own = found.own { item.frame = own.frame ?? (role == nil ? item.frame : nil) } else if let frame = item.frame, let usual = role.flatMap({ layout.frame($0, setup.shape) }) {
            // A few points off is where it was meant to be.
            let slack = isExact ? 0.02 : 4.0
            if [frame.x - usual.x, frame.y - usual.y, frame.width - usual.width, frame.height - usual.height].allSatisfy({ abs($0) <= slack }) { item.frame = nil }
        }
        if item.frame == nil, role == nil { item.frame = setup.frame(of: item, in: layout) }

        var bare = item
        bare.align = nil
        var style = setup.style(of: bare, in: layout)
        if item.kind == .shape, let fill = item.fill { style.paint = .hex(SlideInk.over(fill.value(palette))) }
        if let text = found.text, item.kind == .text || item.kind == .shape {
            text.give(to: &item, style: style, palette: palette, theme: theme, zoom: zoom, turned: turned)
        } else if let look = found.look {
            let size = (look.size * zoom / (found.own?.scale ?? 1) * 100).rounded() / 100
            if abs(size - style.size) > 0.06 { item.size = isExact ? size : min(max(size, 9), 60) }
            if let face = PaperFace(named: theme.face(look.face)), face != style.face { item.face = face }
            if item.align == style.align { item.align = nil }
            // Theirs have colors for each row that we don't: ours are read on any slide.
            if isExact, let ink = look.ink {
                item.paint = paint(ink, over: style.paint)
                // A heading in the ink is one that was asked to be: by itself, it's in the accent.
                if item.paint == nil, let head = look.head, head.value == palette.ink, palette.ink != palette.accent { item.paint = style.paint }
            }
            if isExact, look.isBold != style.isBold { item.isBold = look.isBold }
        }
        return item
    }
}

// MARK: - Outlines

/// Which of our shapes one of PowerPoint's is, of its two hundred, or one drawn point by point.
struct PptxForm {
    var shape = BoardShape.rectangle
    /// How round its corners are, in times its short side.
    var round = 0.0
    var isLine = false
    /// Where an arrow points, in quarters clockwise from the right.
    var arrow: Int?
    /// A ring, and how thick it is in times its short side.
    var ring: Double?

    func corner(_ rect: BoardRect) -> Double {
        let small = min(rect.width, rect.height)
        return shape == .ellipse ? small / 2 : round == 0 ? 0 : (round * small * 100).rounded() / 100
    }

    /// `nil` for a drawing that's none of them. With no outline at all, it's a rectangle.
    init?(_ props: XMLNodes.Node?, _ box: PptxBox) {
        if let custom = props?.child("custGeom") {
            guard take(custom, box) else { return nil }
            return
        }
        guard let node = props?.child("prstGeom"), let name = node["prst"] else { return }
        func adjust(_ usual: Double) -> Double {
            (node.child("avLst")?.children.first?["fmla"]?.split(separator: " ").last.flatMap { Double($0) } ?? usual) / 100_000
        }
        switch name {
        case "line", "lineInv": isLine = true
        case _ where name.contains("Connector") && !name.hasPrefix("flowChart"): isLine = true
        case "roundRect":
            round = min(max(adjust(16_667), 0), 0.5)
            if round >= 0.49999 { shape = .pill }
        case "round1Rect", "round2SameRect", "round2DiagRect", "flowChartAlternateProcess", "wedgeRoundRectCallout", "snipRoundRect", "plaque": round = 0.1667
        case "flowChartTerminator": shape = .pill
        case "ellipse", "flowChartConnector", "flowChartOr", "flowChartSummingJunction", "wedgeEllipseCallout", "cloud", "cloudCallout", "teardrop", "pie", "chord", "smileyFace", "sun", "gear6", "gear9", "heart", "flowChartDelay": shape = .ellipse
        case "donut", "noSmoking": shape = .ellipse; ring = min(max(adjust(25_000), 0.01), 0.5)
        case "diamond", "flowChartDecision", "flowChartSort": shape = .diamond
        case "triangle", "rtTriangle", "flowChartExtract", "flowChartMerge": shape = .triangle
        case "irregularSeal1", "irregularSeal2": shape = .star
        case _ where name.hasPrefix("star"): shape = .star
        case "rightArrow", "notchedRightArrow", "stripedRightArrow", "leftRightArrow", "rightArrowCallout": arrow = 0
        case "downArrow", "downArrowCallout", "upDownArrow": arrow = 1
        case "leftArrow", "leftArrowCallout": arrow = 2
        case "upArrow", "upArrowCallout": arrow = 3
        case "arc", "bracketPair", "bracePair", "leftBrace", "rightBrace", "leftBracket", "rightBracket", "halfFrame", "corner", "diagStripe", "moon", "lightningBolt", "funnel", "frame", "blockArc", "curvedRightArrow",
             "curvedLeftArrow", "curvedUpArrow", "curvedDownArrow", "circularArrow", "leftCircularArrow", "swooshArrow", "bentArrow", "bentUpArrow", "uturnArrow", "quadArrow", "leftUpArrow": return nil
        case _ where name.hasPrefix("math"): return nil
        default: break
        }
    }

    /// One drawn point by point, as Keynote and Google write even the plainest: told by its corners and its curves.
    private mutating func take(_ node: XMLNodes.Node, _ box: PptxBox) -> Bool {
        guard let paths = node.child("pathLst")?.children, paths.count == 1, let path = paths.first else { return false }
        let wide = path.number("w").flatMap { $0 > 0 ? $0 : nil } ?? box.width, tall = path.number("h").flatMap { $0 > 0 ? $0 : nil } ?? box.height
        var corners: [(x: Double, y: Double)] = [], curves = 0, lines = 0, starts = 0
        for step in path.children {
            switch step.name {
            case "moveTo": starts += 1
            case "lnTo": lines += 1
            case "cubicBezTo", "quadBezTo", "arcTo": curves += 1
            default: continue
            }
            guard step.name != "arcTo" else { continue }
            guard let last = step.children.last, let x = last.number("x"), let y = last.number("y") else { return false }
            let point = (x: wide > 0 ? x / wide : 0, y: tall > 0 ? y / tall : 0)
            if !corners.contains(where: { abs($0.x - point.x) < 0.02 && abs($0.y - point.y) < 0.02 }) { corners.append(point) }
        }
        guard starts == 1 else { return false }
        func isAt(_ value: Double, _ ends: [Double]) -> Bool { ends.contains { abs(value - $0) < 0.04 } }
        if curves == 0 {
            switch corners.count {
            case 2: isLine = true
            case 3: shape = .triangle
            case 4 where corners.allSatisfy { isAt($0.x, [0.5]) && isAt($0.y, [0, 1]) || isAt($0.y, [0.5]) && isAt($0.x, [0, 1]) }: shape = .diamond
            case 4: break
            case 10: shape = .star
            default: return false
            }
        } else if curves <= 8, lines <= 1 || corners.count <= 4 && corners.allSatisfy({ isAt($0.x, [0.5]) || isAt($0.y, [0.5]) }) {
            shape = .ellipse
        } else if (4...8).contains(curves), lines <= 5 {
            // A rectangle with round corners: how far the first straight side is from its corner.
            let short = min(wide, tall)
            func gap(_ point: (x: Double, y: Double)) -> [Double] { [point.x * wide, (1 - point.x) * wide, point.y * tall, (1 - point.y) * tall] }
            let gaps: [Double] = corners.flatMap(gap).filter { $0 > short * 0.01 }
            round = min((gaps.min() ?? 0) / max(short, 1), 0.5)
            if round > 0.48 { shape = .pill }
        } else {
            return false
        }
        return true
    }
}
