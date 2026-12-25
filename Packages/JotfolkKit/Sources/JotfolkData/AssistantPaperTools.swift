import Foundation
import SwiftData
import JotfolkCore

// Jot's hands on documents (like Word's) and presentations (like PowerPoint's). It says what goes
// where; the looks, the themes and the layouts make it well made. A document's words are blocks
// like any page's, so everything that edits a page edits it too.

extension AssistantTools {
    /// Changing slides, in the calls and in the app's words for them.
    nonisolated public static let documentTool = "make_document", paperTool = "set_paper", deckTool = "make_presentation", slidesTool = "edit_slides"
    nonisolated static let maxSlides = 80

    // MARK: Documents

    func makeDocument(_ args: JSONValue) -> Outcome {
        trying {
            let title = (args["title"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { throw ToolFailure("A title is needed.") }
            let parent = try parentPage(args)
            try refuseTwin(of: title, in: parent)
            let setup = try paperSetup(args, over: PaperSetup(size: Self.usualPaper, number: .footerCenter))
            var parts: [PaperPart] = []
            for (key, role) in [("heading", PaperRole.title), ("subtitle", .subtitle)] {
                let words = (args[key]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !words.isEmpty { parts.append(.paragraph(PaperParagraph(.paragraph, words, look: ParagraphLook(role: role)))) }
            }
            parts += paperParts(args["content"]?.stringValue ?? "")
            guard parts.count <= 3000 else { throw ToolFailure("That's too long for one call: write the first part, and the rest with add_blocks.") }
            let page = repository.makePaper(title: String(title.prefix(200)), parent: parent, setup: setup, parts: parts)
            let blocks = page.orderedBlocks.filter { $0.type != .paper }
            var response: [String: JSONValue] = [
                "created_page_id": .string(page.uuid.uuidString),
                "path": .string(path(of: page)),
                "paper": .string(Self.describe(setup)),
                "blocks": .number(Double(blocks.count)),
                "words": .number(Double(Self.words(page.plainTextCache))),
            ]
            if parts.isEmpty { response["note"] = "It's empty. Write it with add_blocks: Markdown, a long part per call." }
            return Outcome(response: .object(response), change: AssistantChange(
                kind: .createdPage, pageID: page.uuid, pageTitle: page.title, detail: String(blocks.count), createdPageIDs: [page.uuid]
            ), written: Self.worded(blocks))
        }
    }

    /// Changes a document's paper, or lays an ordinary page on it.
    func setPaper(_ args: JSONValue) -> Outcome {
        editing(args) { page in
            guard page.deckBlock == nil else { throw ToolFailure("That's a presentation: change it with edit_slides.") }
            let isNew = page.paperBlock == nil
            guard !isNew || page.kind == .document, repository.fileType(of: page) == nil, !repository.isProjectRoot(page) else { throw ToolFailure("Only a page can be laid on paper.") }
            let block = page.paperBlock ?? repository.layOnPaper(page, setup: PaperSetup(size: Self.usualPaper))
            let setup = try paperSetup(args, over: block.paperSetup)
            repository.setPaper(block, setup)
            return ["paper": .string(Self.describe(setup))].merging(isNew ? ["now_a_document": true] : [:]) { $1 }
        }
    }

    /// Letter in the Americas that use it; A4 everywhere else.
    static var usualPaper: PaperSize {
        ["US", "CA", "MX", "CO", "VE", "CL", "PH", "GT", "CR", "PR", "DO", "SV", "NI", "PA", "HN", "CU"].contains(Locale.current.region?.identifier ?? "") ? .letter : .a4
    }

    private func paperSetup(_ args: JSONValue, over setup: PaperSetup) throws -> PaperSetup {
        var setup = setup
        func choice<T: RawRepresentable & CaseIterable>(_ key: String, _ type: T.Type) throws -> T? where T.RawValue == String {
            guard let text = args[key]?.stringValue, !text.isEmpty else { return nil }
            guard let found = T.allCases.first(where: { $0.rawValue.lowercased() == text.lowercased() }) else {
                throw ToolFailure("\(key) must be one of: \(T.allCases.map(\.rawValue).joined(separator: ", ")).")
            }
            return found
        }
        setup.look = try choice("look", PaperLook.self) ?? setup.look
        setup.size = try choice("size", PaperSize.self) ?? setup.size
        if let wide = args["landscape"]?.boolValue { setup.isLandscape = wide }
        switch args["margins"]?.stringValue {
        case "narrow": setup.margins = .narrow
        case "wide": setup.margins = .wide
        case "normal": setup.margins = .normal
        default: break
        }
        if let text = args["header"]?.stringValue { setup.header = String(text.prefix(200)) }
        if let text = args["footer"]?.stringValue { setup.footer = String(text.prefix(200)) }
        if let numbers = args["page_numbers"]?.boolValue { setup.number = numbers ? (setup.number == .none ? .footerCenter : setup.number) : .none }
        if let cover = args["cover"]?.boolValue { setup.skipsFirst = cover }
        if let name = args["font"]?.stringValue, !name.isEmpty {
            guard let face = PaperFace(named: name) else { throw ToolFailure("No font is called “\(name)”. There are: \(PaperFace.offered.map(\.name).joined(separator: ", ")).") }
            setup.face = face
        }
        if let size = args["font_size"]?.numberValue { setup.bodySize = min(max(size, 6), 36) }
        if let line = args["line_spacing"]?.numberValue { setup.line = min(max(line, 0.8), 3) }
        if let accent = args["accent"]?.stringValue, !accent.isEmpty { setup.accent = try Self.color(accent) }
        return setup
    }

    static func color(_ text: String) throws -> UInt32 {
        guard case .hex(let value)? = SlidePaint(text.hasPrefix("#") ? text : "#" + text) else { throw ToolFailure("A color is written like #2F5FB3.") }
        return value
    }

    /// A document's paper in a line, for the model.
    static func describe(_ setup: PaperSetup) -> String {
        var words = ["look \(setup.look.rawValue)", setup.size.rawValue + (setup.isLandscape ? " landscape" : "")]
        if let face = setup.face { words.append("font \(face.name)") }
        if let size = setup.bodySize { words.append("\(size.formatted()) pt") }
        if let line = setup.line { words.append("line spacing \(line.formatted())") }
        if !setup.header.isEmpty { words.append("header “\(setup.header)”") }
        if !setup.footer.isEmpty { words.append("footer “\(setup.footer)”") }
        if setup.number != .none { words.append("page numbers") }
        if setup.skipsFirst { words.append("first page is a cover") }
        return words.joined(separator: " · ")
    }

    static func words(_ text: String) -> Int { text.split { $0.isWhitespace }.count }

    // MARK: Presentations

    func makePresentation(_ args: JSONValue) -> Outcome {
        trying {
            let title = (args["title"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { throw ToolFailure("A title is needed.") }
            let parent = try parentPage(args)
            try refuseTwin(of: title, in: parent)
            let specs = args["slides"]?.arrayValue ?? []
            guard !specs.isEmpty else { throw ToolFailure("Give its slides, in order.") }
            guard specs.count <= Self.maxSlides else { throw ToolFailure("At most \(Self.maxSlides) slides at a time.") }
            let setup = try deckSetup(args, over: DeckSetup(theme: .paper, showsNumbers: specs.count > 6))
            // Read whole first, so nothing is made halfway.
            let said = try specs.enumerated().map { try slide($1, over: nil, number: $0 + 1, setup: setup) }
            let slides = said.flatMap { one in one.isApart ? [(one.slide, nil), (Self.pictureAlone, one.image)] : [(one.slide, one.image)] }
            let page = repository.makeDeck(title: String(title.prefix(200)), parent: parent, setup: setup, slides: slides.map(\.0))
            for (block, made) in zip(page.slideBlocks, slides) { place(made.1, on: block) }
            var response = deckAnswer(page, touched: Set(page.slideBlocks.map(\.uuid)), fitted: said.compactMap(\.fitted))
            response["created_page_id"] = .string(page.uuid.uuidString)
            response["path"] = .string(path(of: page))
            return Outcome(response: .object(response), change: AssistantChange(
                kind: .createdPage, pageID: page.uuid, pageTitle: page.title, detail: String(slides.count), createdPageIDs: [page.uuid]
            ), written: page.slideBlocks.map(\.uuid))
        }
    }

    func editSlides(_ args: JSONValue) -> Outcome {
        editing(args, slides: true) { page in
            guard let deck = page.deckBlock else { throw ToolFailure("“\(page.title)” isn't a presentation. make_presentation makes one.") }
            let setup = try deckSetup(args, over: deck.deckSetup)
            let blocks = page.slideBlocks
            func at(_ value: JSONValue?, _ what: String) throws -> Block {
                guard let number = value?.intValue ?? value?.stringValue.flatMap({ Int($0) }), blocks.indices.contains(number - 1) else {
                    throw ToolFailure("\(what) must be a slide's number, 1 to \(blocks.count).")
                }
                return blocks[number - 1]
            }
            let specs = args["slides"]?.arrayValue ?? []
            let removed = try (args["remove"]?.arrayValue ?? []).map { try at($0, "remove") }
            let order = try (args["order"]?.arrayValue ?? []).map { try at($0, "order") }
            guard !specs.isEmpty || !removed.isEmpty || !order.isEmpty || setup != deck.deckSetup else { throw ToolFailure("Nothing to change: give slides, remove, order or the theme.") }
            guard removed.count < blocks.count || specs.contains(where: { $0["slide"] == nil }) else { throw ToolFailure("A presentation keeps one slide at least. To throw it away, trash_page.") }
            guard blocks.count + specs.count <= 300 else { throw ToolFailure("That would be too many slides.") }
            // Read whole first: a mistake in the last one doesn't leave the rest changed. New ones that
            // follow the same slide keep their order.
            let changes = try specs.enumerated().map { index, spec -> (at: Block?, isNew: Bool, said: SaidSlide) in
                if let number = spec["slide"], number != .null {
                    let block = try at(number, "slide")
                    return (block, false, try slide(spec, over: block.slide, number: number.intValue ?? index + 1, setup: setup))
                }
                let after = spec["after"]
                let made = try slide(spec, over: nil, number: index + 1, setup: setup)
                let isFirst = after?.intValue == 0 || after?.stringValue == "0"
                return (isFirst ? page.deckBlock : after == nil || after == .null ? blocks.last : try at(after, "after"), true, made)
            }
            repository.setDeck(deck, setup)
            var touched: Set<UUID> = [], tails: [UUID: Block] = [:]
            for change in changes {
                guard let anchor = change.at else { continue }
                var block = anchor
                @MainActor func add(_ slide: Slide) {
                    block = repository.insertSlide(in: page, after: tails[anchor.uuid] ?? anchor, slide)
                    tails[anchor.uuid] = block
                }
                if change.isNew { add(change.said.slide) } else { repository.setSlide(anchor, change.said.slide) }
                touched.insert(block.uuid)
                if change.said.isApart { add(Self.pictureAlone) }
                place(change.said.image, on: block)
                touched.insert(block.uuid)
            }
            if !order.isEmpty {
                // The ones named first, in that order; the rest follow as they were.
                let named = Set(order.map(\.uuid))
                for (index, block) in (order + page.slideBlocks.filter { !named.contains($0.uuid) }).enumerated() { repository.moveSlide(block, to: index) }
            }
            for block in removed { repository.deleteBlock(block) }
            return deckAnswer(page, touched: touched, fitted: changes.compactMap(\.said.fitted))
        }
    }

    private func deckSetup(_ args: JSONValue, over setup: DeckSetup) throws -> DeckSetup {
        var setup = setup
        if let name = args["theme"]?.stringValue, !name.isEmpty {
            guard let theme = DeckTheme(rawValue: name.lowercased()) else { throw ToolFailure("theme must be one of: \(DeckTheme.allCases.map(\.rawValue).joined(separator: ", ")).") }
            setup.theme = theme
        }
        if let accent = args["accent"]?.stringValue, !accent.isEmpty { setup.accent = try Self.color(accent) }
        if let name = args["transition"]?.stringValue, !name.isEmpty {
            guard let transition = SlideTransition(rawValue: name.lowercased()) else { throw ToolFailure("transition must be one of: \(SlideTransition.allCases.map(\.rawValue).joined(separator: ", ")).") }
            setup.transition = transition
        }
        if let numbers = args["slide_numbers"]?.boolValue { setup.showsNumbers = numbers }
        if let footer = args["footer"]?.stringValue { setup.footer = String(footer.prefix(120)) }
        return setup
    }

    /// The words of each place, by the name the model gives it.
    nonisolated static let slideWords: [(key: String, role: SlideRole)] = [
        ("title", .title), ("subtitle", .subtitle), ("text", .body), ("left_title", .leftTitle), ("left", .left), ("right_title", .rightTitle), ("right", .right),
        ("number", .number), ("caption", .caption), ("quote", .quote), ("author", .author),
    ]

    /// A slide as it was said, with its picture.
    private struct SaidSlide {
        var slide: Slide
        var image: UUID?
        /// Its layout has no place for the picture, which gets a slide of its own right after.
        var isApart = false
        /// What was changed to fit it, for the model to know.
        var fitted: String?
    }

    private static var pictureAlone: Slide { Slide(layout: .pictureFull, items: [.place(.picture)]) }

    /// The layout most like this one that has a place for a picture; none for those full of something else.
    nonisolated static func withPicture(_ layout: SlideLayout, hasWords: Bool) -> SlideLayout? {
        switch layout {
        case _ where layout.roles.contains(.picture): layout
        case .content, .title, .section, .closing: hasWords ? .pictureRight : .pictureFull
        case .titleOnly, .blank: .pictureFull
        default: nil
        }
    }

    /// A slide as the model describes it, new or over the one there was: only what it names changes.
    private func slide(_ spec: JSONValue, over old: Slide?, number: Int, setup: DeckSetup) throws -> SaidSlide {
        func has(_ key: String) -> Bool { !(spec[key]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        var layout: SlideLayout
        if let name = spec["layout"]?.stringValue, !name.isEmpty {
            guard let known = SlideLayout.allCases.first(where: { $0.rawValue.lowercased() == name.replacingOccurrences(of: "_", with: "").lowercased() }) else {
                throw ToolFailure("Slide \(number): layout must be one of: \(SlideLayout.allCases.map(\.rawValue).joined(separator: ", ")).")
            }
            layout = known
        } else if let old { layout = old.layout } else {
            // Said by what it brings.
            layout = spec["chart"]?.objectValue != nil ? .chart : has("table") ? .table : has("quote") ? .quote : has("number") ? .number : has("image") && !has("left") && !has("right") ? (has("text") ? .pictureRight : .pictureFull)
                : has("left_title") || has("right_title") ? .comparison : has("left") || has("right") ? .twoColumns : has("text") ? .content : number == 1 && old == nil ? .title : .titleOnly
        }
        let image = spec["image"]?.stringValue.flatMap(UUID.init(uuidString:)).flatMap { GeneratedImageStore.data($0) == nil ? nil : $0 }
        guard image != nil || !has("image") else { throw ToolFailure("Slide \(number): there's no such picture on this device. Say in draw what it should show, or use another.") }
        var isApart = false, fitted: String?
        if layout == .pictureFull, has("text") || has("subtitle") {
            fitted = "Slide \(number) is pictureRight now: pictureFull has no place for words but the title."
            layout = .pictureRight
        }
        if image != nil, !layout.roles.contains(.picture) {
            let hasWords = has("text") || has("subtitle") || old?.items.contains { [.body, .subtitle].contains($0.role) && !$0.isEmpty } == true
            if let fit = Self.withPicture(layout, hasWords: hasWords) {
                fitted = "Slide \(number) is \(fit.rawValue) now: \(layout.rawValue) has no place for a picture."
                layout = fit
            } else {
                fitted = "The picture of slide \(number) has a slide of its own after it: \(layout.rawValue) has no place for one."
                isApart = true
            }
        }
        var slide = old ?? Slide(layout: layout)
        slide.relayout(layout, setup.shape)
        func put(_ role: SlideRole, _ change: (inout SlideItem) -> Void) throws {
            if let index = slide.items.firstIndex(where: { $0.role == role }) { change(&slide.items[index]); return }
            guard layout.roles.contains(role) else {
                throw ToolFailure("Slide \(number): the layout \(layout.rawValue) has no place for \(Self.slideWords.first { $0.role == role }?.key ?? role.rawValue). It has: \(Self.places(layout)).")
            }
            var item = SlideItem.place(role)
            change(&item)
            slide.items.append(item)
        }
        // What's under the title, in a layout that has words but no subtitle, goes over them.
        var lead: [SlideParagraph] = []
        for (key, role) in Self.slideWords {
            guard let text = spec[key]?.stringValue else { continue }
            var lines = Self.paragraphs(text, in: role)
            if role == .subtitle, !lines.isEmpty, !layout.roles.contains(.subtitle), layout.roles.contains(.body) {
                lead = lines
                if has("text") { continue }
            }
            if role == .body { lines = lead + lines }
            // A field left empty for a place this layout doesn't have isn't a mistake.
            if lines.isEmpty, slide[role] == nil { continue }
            // `text` is wherever this layout keeps its words.
            let place = role == .body && !layout.roles.contains(.body) ? layout.roles.first { [.left, .caption, .subtitle, .author].contains($0) } ?? role
                : role == .subtitle && !lead.isEmpty ? .body : role
            try put(place) { $0.paragraphs = lines }
        }
        if let text = spec["table"]?.stringValue, !text.isEmpty {
            guard let table = TableContent(markdown: text) else { throw ToolFailure("Slide \(number): write the table in Markdown, its first row the headings.") }
            try put(.table) { $0.table = table }
        }
        if let chart = spec["chart"], chart != .null {
            let drawn = try Self.chart(chart, slide: number)
            try put(.chart) { $0.chart = drawn }
        }
        if let notes = spec["notes"]?.stringValue { slide.notes = notes }
        if let hidden = spec["hidden"]?.boolValue { slide.isHidden = hidden }
        if let oneByOne = spec["one_by_one"]?.boolValue {
            var step = 1
            for index in slide.items.indices where [.body, .left, .right].contains(slide.items[index].role) && !slide.items[index].isEmpty {
                slide.items[index].step = oneByOne ? step : nil
                slide.items[index].stepsLines = oneByOne
                step += max(slide.items[index].paragraphs.count, 1)
            }
        }
        return SaidSlide(slide: slide, image: image, isApart: isApart, fitted: fitted)
    }

    private func place(_ image: UUID?, on block: Block) {
        guard let image, let data = GeneratedImageStore.data(image) else { return }
        var slide = block.slide
        guard let index = slide.items.firstIndex(where: { $0.role == .picture }) else { return }
        slide.items[index].picture = repository.addSlidePicture(data, to: block)
        repository.setSlide(block, slide)
    }

    /// Markdown as a slide's lines: bullets, numbers, levels and what's in bold.
    static func paragraphs(_ text: String, in role: SlideRole) -> [SlideParagraph] {
        let lines = MarkdownBlocks.lines(text).filter { $0.type != .table && !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
        return lines.map { line in
            var rich = line.rich
            if [.heading1, .heading2, .heading3].contains(line.type), role != .title { rich = RichText(runs: [.init(location: 0, length: line.text.utf16.count, marks: .bold)]) }
            let marker: SlideParagraph.Marker = switch line.type {
            case .bulleted, .todo, .toggle: SlideItem.marker(role) == .none ? .none : .bullet
            case .numbered: SlideItem.marker(role) == .none ? .none : .number
            default: .none
            }
            return SlideParagraph(line.text, rich: rich, level: marker == .none ? 0 : min(line.indent, 4), marker: marker)
        }
    }

    static func chart(_ spec: JSONValue, slide: Int) throws -> SlideChart {
        let kinds = SlideChart.Kind.allCases
        guard let kind = SlideChart.Kind(rawValue: (spec["kind"]?.stringValue ?? "columns").lowercased()) else {
            throw ToolFailure("Slide \(slide): a chart's kind must be one of: \(kinds.map(\.rawValue).joined(separator: ", ")).")
        }
        func number(_ value: JSONValue) -> Double? {
            value.numberValue ?? value.stringValue.flatMap { Double($0.replacingOccurrences(of: ",", with: ".")) }
        }
        let labels: [String] = (spec["labels"]?.arrayValue ?? []).map { value in
            value.stringValue ?? value.numberValue.map { $0.formatted(.number.grouping(.never)) } ?? ""
        }
        let series: [SlideChart.Series] = (spec["series"]?.arrayValue ?? []).map { one in
            let values: [Double?] = (one["values"]?.arrayValue ?? []).map(number)
            return SlideChart.Series(name: one["name"]?.stringValue ?? "", values: values)
        }
        let chart = SlideChart(kind: kind, labels: labels, series: series)
        guard !chart.isEmpty else { throw ToolFailure("Slide \(slide): a chart needs labels and at least one series of numbers.") }
        guard series.allSatisfy({ $0.values.count == labels.count }) else { throw ToolFailure("Slide \(slide): each series needs one number per label (\(labels.count)).") }
        return chart
    }

    private static func places(_ layout: SlideLayout) -> String {
        let names = layout.roles.map { role in slideWords.first { $0.role == role }?.key ?? (role == .picture ? "image" : role.rawValue) }
        return names.isEmpty ? "none" : names.joined(separator: ", ")
    }

    /// The slides as they are, and what a good presenter would mend in the ones just written.
    private func deckAnswer(_ page: Page, touched: Set<UUID>, fitted: [String] = []) -> [String: JSONValue] {
        let blocks = page.slideBlocks
        var mend: [String] = []
        for (index, block) in blocks.enumerated() where touched.contains(block.uuid) {
            let slide = block.slide, name = "Slide \(index + 1)"
            let count = Self.words(slide.items.filter { $0.role != .title }.map(\.text).joined(separator: " "))
            let lines = slide.items.filter { [.body, .left, .right].contains($0.role) }.map(\.paragraphs.count).max() ?? 0
            if count > 75 || lines > 7 { mend.append("\(name) has too much to read (\(count) words, \(lines) lines): split it, or move the detail to its notes.") }
            if let title = slide[.title]?.text, title.count > (slide.layout.isCover ? 80 : 70) { mend.append("\(name): the title is long (\(title.count) letters).") }
            for item in slide.items where item.isEmpty && item.role != nil && item.role != .subtitle && item.role != .author && !([.number, .pictureFull].contains(slide.layout) && item.role == .title) {
                mend.append(item.role == .picture ? "\(name) waits for a picture: say in draw what it should show, or use another layout." : "\(name): its \(item.role!.rawValue) is empty.")
            }
        }
        var response: [String: JSONValue] = [
            "slides": .array(blocks.enumerated().map { index, block in .string("\(index + 1). \(block.slide.layout.rawValue)\(block.slide.isHidden ? " (hidden)" : ""): \(block.slide.name.prefix(80))") }),
            "theme": .string(page.deckBlock?.deckSetup.theme.rawValue ?? ""),
        ]
        if !mend.isEmpty { response["to_mend"] = .array(mend.prefix(12).map(JSONValue.string)) }
        if !fitted.isEmpty { response["fitted"] = .array(fitted.prefix(12).map(JSONValue.string)) }
        return response
    }

    // MARK: Declarations

    nonisolated private static let paperProperties: [String: JSONValue] = [
        "look": ["type": "string", "enum": .array(PaperLook.allCases.map { .string($0.rawValue) }), "description": "modern (work, default), classic (serif, formal letters), editorial (magazine), academic (Times 12, double spaced, APA), plain."],
        "size": ["type": "string", "enum": .array(PaperSize.allCases.map { .string($0.rawValue) }), "description": "Omit for the usual one here."],
        "landscape": ["type": "boolean"],
        "margins": ["type": "string", "enum": ["normal", "narrow", "wide"]],
        "font": ["type": "string", "description": "Only when they ask for one, like Arial or Georgia."],
        "font_size": ["type": "number"],
        "line_spacing": ["type": "number", "description": "1, 1.15, 1.5 or 2."],
        "accent": ["type": "string", "description": "The headings' color, like #2F5FB3."],
        "header": ["type": "string"],
        "footer": ["type": "string"],
        "page_numbers": ["type": "boolean"],
        "cover": ["type": "boolean", "description": "The first page goes without header, footer and number."],
    ]

    nonisolated private static let slideSchema: [String: JSONValue] = [
        "layout": ["type": "string", "enum": .array(SlideLayout.allCases.map { .string($0.rawValue) }), "description": "title, section and closing: title, subtitle. content: title, text. twoColumns: title, left, right. comparison: title, left_title, left, right_title, right. pictureRight, pictureLeft: title, text, image. pictureFull: title, image. number: number, caption (title, small above). quote: quote, author. table: title, table. chart: title, chart. titleOnly: title."],
        "title": ["type": "string", "description": "What the slide says, in a few words: a conclusion rather than a topic."],
        "subtitle": ["type": "string"],
        "text": ["type": "string", "description": "Markdown: 3 to 6 short lines with \"- \", two spaces to go a level in, **bold**."],
        "left_title": ["type": "string"], "left": ["type": "string"], "right_title": ["type": "string"], "right": ["type": "string"],
        "number": ["type": "string", "description": "One big figure, like 82 %."],
        "caption": ["type": "string"],
        "quote": ["type": "string"], "author": ["type": "string"],
        "table": ["type": "string", "description": "A Markdown table, small: up to 6 rows and 5 columns."],
        "chart": [
            "type": "object",
            "properties": [
                "kind": ["type": "string", "enum": .array(SlideChart.Kind.allCases.map { .string($0.rawValue) })],
                "labels": ["type": "array", "items": ["type": "string"]],
                "series": ["type": "array", "items": ["type": "object", "properties": ["name": ["type": "string"], "values": ["type": "array", "items": ["type": "number"]]], "required": ["name", "values"]]],
            ],
            "required": ["kind", "labels", "series"],
        ],
        "image": imageField,
        "draw": drawField,
        "notes": ["type": "string", "description": "What to say with it, for whoever presents."],
        "one_by_one": ["type": "boolean", "description": "Its lines come in one at a time."],
        "hidden": ["type": "boolean"],
    ]

    /// The same fields without their explanations, which are given once.
    nonisolated private static let slideFields = slideSchema.mapValues { field -> JSONValue in
        guard case .object(var said) = field else { return field }
        said["description"] = nil
        return .object(said)
    }

    nonisolated private static let deckProperties: [String: JSONValue] = [
        "theme": ["type": "string", "enum": .array(DeckTheme.allCases.map { .string($0.rawValue) }), "description": "paper (warm, everyday), swiss (white and red, bold), night (dark), ocean (blue, business), chalk (green board, classes), clay (earthy, culture), mint (fresh, health), berry (elegant)."],
        "accent": ["type": "string", "description": "A color of theirs over the theme's, like #2F5FB3."],
        "transition": ["type": "string", "enum": .array(SlideTransition.allCases.map { .string($0.rawValue) })],
        "slide_numbers": ["type": "boolean"],
        "footer": ["type": "string"],
    ]

    nonisolated private static let deckPageSchema: JSONValue = ["type": "string", "description": "Page id; omit for the open page."]

    nonisolated static let paperDeclarations: [JSONValue] = [
        [
            "name": .string(documentTool),
            "description": "Makes a document on paper, like Word's (it's saved as .docx or PDF from its menu): letters, reports, essays, résumés, contracts, minutes. For notes and study pages use create_page.",
            "parameters": [
                "type": "object",
                "properties": .object(paperProperties.merging([
                    "title": ["type": "string", "description": "The file's name."],
                    "parent": ["type": "string", "description": "Page id; omit for the top level."],
                    "heading": ["type": "string", "description": "The big title on the first page; omit in a letter."],
                    "subtitle": ["type": "string"],
                    "content": ["type": "string", "description": "The whole text in Markdown: #, ## and ### headings, lists, - [ ] boxes, > quotes, tables, **bold**. A line that is only [toc] lists the headings, [page] starts a new page, --- draws a rule. {center}, {right} or {caption} at the start of a line place it. A picture on a line of its own: ![what it shows](its image_id), or ![what it shows](draw: what to draw, in full)."],
                ]) { $1 }),
                "required": ["title", "content"],
            ],
        ],
        [
            "name": .string(paperTool),
            "description": "Changes how a document's paper is set up (only what you give), or lays an ordinary page on paper, as a document. Its words are changed with edit_block, insert_blocks and the rest, as any page's.",
            "parameters": ["type": "object", "properties": .object(paperProperties.merging(["page": deckPageSchema]) { $1 })],
        ],
        [
            "name": .string(deckTool),
            "description": "Makes a presentation, like PowerPoint's (it's saved as .pptx or PDF from its menu, and shown with Present). Vary the layouts: a title slide, then one idea per slide, few words, the detail in the notes. When they want pictures, give each slide its own in draw, all in this one call.",
            "parameters": [
                "type": "object",
                "properties": .object(deckProperties.merging([
                    "title": ["type": "string", "description": "The file's name."],
                    "parent": ["type": "string", "description": "Page id; omit for the top level."],
                    "slides": ["type": "array", "items": ["type": "object", "properties": .object(slideSchema), "required": ["layout"]]],
                ]) { $1 }),
                "required": ["title", "slides"],
            ],
        ],
        [
            "name": .string(slidesTool),
            "description": "Changes a presentation: its slides (only the fields you give change), new ones, the order, the theme. read_page numbers its slides. The person can undo it from its card.",
            "parameters": [
                "type": "object",
                "properties": .object(deckProperties.merging([
                    "page": deckPageSchema,
                    "slides": ["type": "array", "description": "With make_presentation's fields.", "items": ["type": "object", "properties": .object(slideFields.merging([
                        "slide": ["type": "integer", "description": "The number of the slide to change. Omit it for a new one."],
                        "after": ["type": "integer", "description": "For a new one: the slide it goes after, 0 for the start; omit for the end."],
                    ]) { $1 })]],
                    "remove": ["type": "array", "items": ["type": "integer"], "description": "Slides to take away, by the number they have now."],
                    "order": ["type": "array", "items": ["type": "integer"], "description": "The slides in their new order, by the number they have now."],
                ]) { $1 }),
            ],
        ],
    ]
}
