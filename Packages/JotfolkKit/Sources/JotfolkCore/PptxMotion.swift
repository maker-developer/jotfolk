import Foundation

/// What moves: how a slide comes in, and what on it waits for a touch.
enum PptxMotion {
    // MARK: Transitions, writing

    static func transition(_ kind: SlideTransition) -> String {
        /// The newer ones go in a choice: who doesn't know them takes the fade, or the box that opens.
        func choice(_ name: String, _ space: String, _ inside: String, speed: String, else fallback: String) -> String {
            "<mc:AlternateContent xmlns:mc=\"\(Pptx.compatibility)\"><mc:Choice xmlns:\(name)=\"\(space)\" Requires=\"\(name)\"><p:transition spd=\"\(speed)\">\(inside)</p:transition></mc:Choice><mc:Fallback><p:transition spd=\"\(speed)\">\(fallback)</p:transition></mc:Fallback></mc:AlternateContent>"
        }
        return switch kind {
        case .none: ""
        case .dissolve: "<p:transition spd=\"med\"><p:fade/></p:transition>"
        case .push: "<p:transition spd=\"med\"><p:push dir=\"l\"/></p:transition>"
        case .cover: "<p:transition spd=\"med\"><p:cover dir=\"l\"/></p:transition>"
        // What PowerPoint calls Zoom since 2010; before, the nearest was a box that opens.
        case .zoom: choice("p14", "http://schemas.microsoft.com/office/powerpoint/2010/main", "<p14:warp dir=\"in\"/>", speed: "med", else: "<p:zoom dir=\"in\"/>")
        case .morph: choice("p159", "http://schemas.microsoft.com/office/powerpoint/2015/09/main", "<p159:morph option=\"byObject\"/>", speed: "slow", else: "<p:fade/>")
        }
    }

    // MARK: Transitions, reading

    /// The transition of a slide or of a master; `nil`, when it says nothing of one.
    static func transition(of root: XMLNodes.Node) -> SlideTransition? {
        for child in root.children {
            if child.name == "transition" { return kind(child) }
            guard child.name == "AlternateContent" else { continue }
            let ways = child.children.filter { $0.name == "Choice" } + child.children.filter { $0.name == "Fallback" }
            if let found = ways.compactMap({ $0.child("transition") }).first { return kind(found) }
        }
        return nil
    }

    /// The nearest we have to each of PowerPoint's.
    private static func kind(_ node: XMLNodes.Node) -> SlideTransition {
        guard let name = node.children.first(where: { !["sndAc", "extLst"].contains($0.name) })?.name else { return .none }
        return switch name {
        case "cut": .none
        case "morph": .morph
        case "push", "pan", "conveyor", "gallery", "ferris", "prism", "switch", "flip", "comb": .push
        case "cover", "pull", "wipe", "reveal", "strips", "prstTrans": .cover
        case "zoom", "warp", "flythrough", "box", "circle", "diamond", "plus", "newsflash", "window", "doors", "vortex": .zoom
        default: .dissolve
        }
    }

    // MARK: Steps, writing

    /// Something that comes in with a touch.
    struct Mover {
        enum Kind { case words(isPainted: Bool), chart, thing }
        var shape: Int
        var step: Int
        var kind: Kind
        /// The paragraphs that come one by one, by where they are, and how deep the deepest is.
        var lines: [Int] = []
        var depth = 1

        init(_ item: SlideItem, shape: Int, step: Int) {
            self.shape = shape
            self.step = step
            switch item.kind {
            case .text, .shape:
                kind = .words(isPainted: item.fill != nil || (item.stroke != nil && item.strokeWidth > 0))
                // A line with nothing on it isn't waited for: PowerPoint doesn't either.
                if item.stepsLines, item.paragraphs.count > 1 {
                    lines = item.paragraphs.indices.filter { !item.paragraphs[$0].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                    depth = min(max((item.paragraphs.map(\.level).max() ?? 0) + 1, 1), 5)
                }
            case .chart: kind = .chart
            case .line, .picture, .table: kind = .thing
            }
        }
    }

    /// The slide's animations as PowerPoint writes them: a root, a main sequence, and in it one
    /// group for each touch, with everything that comes in with it. What it doesn't recognize to
    /// the letter it takes away, so there's nothing here that it doesn't write itself.
    static func timing(_ movers: [Mover]) -> String {
        struct Entrance { var target: String; var isBuilt: Bool }
        var touches: [Int: [Entrance]] = [:], builds = ""
        for mover in movers {
            let spot = "<p:spTgt spid=\"\(mover.shape)\"/>"
            var isBuilt = false
            switch mover.kind {
            case .words(let isPainted):
                isBuilt = true
                let back = isPainted ? " animBg=\"1\"" : "", deep = mover.depth > 1 ? " bldLvl=\"\(mover.depth)\"" : ""
                builds += "<p:bldP spid=\"\(mover.shape)\" grpId=\"0\"\(mover.lines.isEmpty ? "" : " build=\"p\"\(deep)")\(back)/>"
                guard mover.lines.isEmpty else {
                    if isPainted { touches[mover.step, default: []].append(Entrance(target: "<p:spTgt spid=\"\(mover.shape)\"><p:bg/></p:spTgt>", isBuilt: true)) }
                    for (index, line) in mover.lines.enumerated() {
                        touches[mover.step + index, default: []].append(Entrance(target: "<p:spTgt spid=\"\(mover.shape)\"><p:txEl><p:pRg st=\"\(line)\" end=\"\(line)\"/></p:txEl></p:spTgt>", isBuilt: true))
                    }
                    continue
                }
            case .chart:
                isBuilt = true
                builds += "<p:bldGraphic spid=\"\(mover.shape)\" grpId=\"0\"><p:bldAsOne/></p:bldGraphic>"
            case .thing: break
            }
            touches[mover.step, default: []].append(Entrance(target: spot, isBuilt: isBuilt))
        }
        guard !touches.isEmpty else { return "" }

        var id = 2
        func next() -> Int { id += 1; return id }
        let groups = touches.keys.sorted().map { step -> String in
            let outer = next(), inner = next()
            let effects = touches[step]!.enumerated().map { index, one -> String in
                let effect = next(), shows = next(), fades = next(), target = "<p:tgtEl>\(one.target)</p:tgtEl>"
                return "<p:par><p:cTn id=\"\(effect)\" presetID=\"10\" presetClass=\"entr\" presetSubtype=\"0\" fill=\"hold\"\(one.isBuilt ? " grpId=\"0\"" : "") nodeType=\"\(index == 0 ? "clickEffect" : "withEffect")\"><p:stCondLst><p:cond delay=\"0\"/></p:stCondLst><p:childTnLst>"
                    + "<p:set><p:cBhvr><p:cTn id=\"\(shows)\" dur=\"1\" fill=\"hold\"><p:stCondLst><p:cond delay=\"0\"/></p:stCondLst></p:cTn>\(target)<p:attrNameLst><p:attrName>style.visibility</p:attrName></p:attrNameLst></p:cBhvr><p:to><p:strVal val=\"visible\"/></p:to></p:set>"
                    + "<p:animEffect transition=\"in\" filter=\"fade\"><p:cBhvr><p:cTn id=\"\(fades)\" dur=\"500\"/>\(target)</p:cBhvr></p:animEffect></p:childTnLst></p:cTn></p:par>"
            }.joined()
            return "<p:par><p:cTn id=\"\(outer)\" fill=\"hold\"><p:stCondLst><p:cond delay=\"indefinite\"/></p:stCondLst><p:childTnLst><p:par><p:cTn id=\"\(inner)\" fill=\"hold\"><p:stCondLst><p:cond delay=\"0\"/></p:stCondLst><p:childTnLst>\(effects)</p:childTnLst></p:cTn></p:par></p:childTnLst></p:cTn></p:par>"
        }.joined()
        return "<p:timing><p:tnLst><p:par><p:cTn id=\"1\" dur=\"indefinite\" restart=\"never\" nodeType=\"tmRoot\"><p:childTnLst><p:seq concurrent=\"1\" nextAc=\"seek\"><p:cTn id=\"2\" dur=\"indefinite\" nodeType=\"mainSeq\"><p:childTnLst>\(groups)</p:childTnLst></p:cTn>"
            + "<p:prevCondLst><p:cond evt=\"onPrev\" delay=\"0\"><p:tgtEl><p:sldTgt/></p:tgtEl></p:cond></p:prevCondLst><p:nextCondLst><p:cond evt=\"onNext\" delay=\"0\"><p:tgtEl><p:sldTgt/></p:tgtEl></p:cond></p:nextCondLst></p:seq></p:childTnLst></p:cTn></p:par></p:tnLst>\(builds.isEmpty ? "" : "<p:bldLst>\(builds)</p:bldLst>")</p:timing>"
    }

    // MARK: Steps, reading

    /// When a shape comes in, and whether its lines do one by one.
    struct Entrance {
        var step: Int
        /// The touch each paragraph waits for, when they're told apart.
        var lines: [Int: Int] = [:]
        var stepsLines: Bool { Set(lines.values).count > 1 }
    }

    /// What comes in with a touch, by the number of its shape. Only what comes in: what's stressed or
    /// goes away has no place here, and what starts by itself is there with the slide.
    static func entrances(in root: XMLNodes.Node) -> [String: Entrance] {
        guard let timing = root.child("timing") ?? root.first(["timing"]),
              let main = timing.all("cTn").first(where: { $0["nodeType"] == "mainSeq" })?.child("childTnLst") else { return [:] }
        var all: [String: Entrance] = [:], step = 0
        for group in main.children where group.name == "par" {
            let effects = group.all("cTn").filter { $0["presetClass"] != nil }
            // A group that opens by itself, after the slide or with it, isn't a touch.
            let isTouch = effects.contains { $0["nodeType"] == "clickEffect" || $0["nodeType"] == "clickPar" } || effects.isEmpty
            if isTouch { step += 1 }
            guard step > 0 else { continue }
            for effect in effects where effect["presetClass"] == "entr" {
                for target in effect.all("spTgt") {
                    guard let shape = target["spid"] else { continue }
                    if let range = target.child("txEl", "pRg"), let from = range["st"].flatMap({ Int($0) }), let to = range["end"].flatMap({ Int($0) }), from >= 0, from <= to, to - from < 200 {
                        var one = all[shape] ?? Entrance(step: step)
                        for line in from...to where one.lines[line] == nil { one.lines[line] = step }
                        all[shape] = one
                    } else if all[shape] == nil {
                        all[shape] = Entrance(step: step)
                    }
                }
            }
        }
        return all
    }
}
