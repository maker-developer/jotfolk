import Foundation
import SwiftData
import JotfolkCore

// Jot's hands on boards: mind maps, flow charts, ideas in columns, with their pictures. It says what's
// on one and what leads to what; `BoardPlan` finds each thing its place.

extension AssistantTools {
    nonisolated public static let boardTool = "make_board"
    nonisolated static let mostOnBoard = 150
    /// The icon a drawing's page is made with, as `Glyph` names it.
    nonisolated static let boardIcon = "pen-nib"

    /// A new board, or more for the one of a page.
    func makeBoard(_ args: JSONValue) -> Outcome {
        guard (args["page"]?.stringValue ?? "").isEmpty else { return growBoard(args) }
        return trying {
            let title = (args["title"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { throw ToolFailure("A title is needed; or page, to add to a board there is.") }
            let parent = try parentPage(args)
            try refuseTwin(of: title, in: parent)
            let style = try boardStyle(args), specs = try boardSpecs(args)
            guard !specs.isEmpty else { throw ToolFailure("Give what's on it, in items.") }
            let page = repository.createPage(title: String(title.prefix(200)), icon: Self.boardIcon, parent: parent)
            let block = repository.insertCanvas(in: page, after: nil)
            let items = BoardPlan.lay(try boardNodes(specs, known: [], on: block), style: style)
            repository.setBoard(block, Board(items: items))
            return Outcome(response: [
                "created_page_id": .string(page.uuid.uuidString),
                "path": .string(path(of: page)),
                "on_it": .number(Double(items.count { $0.kind != .arrow })),
                "lines": .number(Double(items.count { $0.kind == .arrow })),
                "note": "It's laid out already. To add to it, make_board with this page.",
            ], change: AssistantChange(kind: .createdPage, pageID: page.uuid, pageTitle: page.title, detail: "1", createdPageIDs: [page.uuid]), written: [block.uuid])
        }
    }

    private func growBoard(_ args: JSONValue) -> Outcome {
        editing(args) { page in
            let style = try boardStyle(args), specs = try boardSpecs(args)
            let going = (args["remove"]?.arrayValue ?? []).compactMap { $0.stringValue ?? $0.intValue.map(String.init) }
            guard !specs.isEmpty || !going.isEmpty else { throw ToolFailure("Nothing to do: give items or remove.") }
            let block = page.orderedBlocks.first { $0.type == .canvas } ?? repository.insertCanvas(in: page, after: page.orderedBlocks.last)
            var board = block.board
            for reference in going {
                guard let id = item(reference, on: board) else { throw ToolFailure("Nothing on the board is “\(reference)”: read_page gives their ids.") }
                board.items.removeAll { $0.id == id || $0.from == id || $0.to == id }
            }
            // One it names that's there changes; the rest are new.
            var fresh: [JSONValue] = []
            for spec in specs {
                guard let id = spec["id"]?.stringValue.flatMap({ item($0, on: board, byWords: false) }), var one = board[id] else { fresh.append(spec); continue }
                if let text = spec["text"]?.stringValue { one.text = text }
                if let paint = Self.paint(spec["color"]?.stringValue) { one.paint = paint }
                if let shape = spec["shape"]?.stringValue.flatMap(BoardShape.init(rawValue:)), one.kind == .shape { one.shape = shape }
                if one.kind == .picture, let canvas = block.canvas {
                    let new = picture(spec["image"])
                    if let new { one.picture = repository.addPicture(new, to: canvas) }
                    if let data = new ?? one.picture.flatMap({ canvas.pictures[$0] }), new != nil || one.photoFoot != board[id]?.photoFoot {
                        let size = Self.size(of: data)
                        one.fitPhoto(aspect: size.width / size.height)
                    }
                }
                board[id] = one
                for link in Self.links(spec["to"]) {
                    guard let end = item(link.to, on: board), end != id, !board.items.contains(where: { $0.from == id && $0.to == end }) else { continue }
                    board.items.append(.arrow(joining: id, end))
                }
            }
            let refs = BlockRefs.refs(for: board.items.map(\.id))
            let known = board.items.filter { $0.kind != .arrow }.compactMap { one in refs[one.id].map { (name: $0, item: one) } }
            let nodes = try boardNodes(fresh, known: known, on: block)
            board.items += board.items.isEmpty ? BoardPlan.lay(nodes, style: style)
                : BoardPlan.add(nodes, to: board, style: style, known: Dictionary(uniqueKeysWithValues: known.map { ($0.name, $0.item.id) }))
            guard board.items.count <= Self.mostOnBoard * 3 else { throw ToolFailure("That's too much for one board: make another.") }
            repository.setBoard(block, board)
            return ["board": .string(board.outline(limit: 60))]
        }
    }

    private func boardStyle(_ args: JSONValue) throws -> BoardPlan.Style {
        guard let name = args["style"]?.stringValue, !name.isEmpty else { return .free }
        guard let style = BoardPlan.Style.allCases.first(where: { $0.rawValue.replacingOccurrences(of: "_", with: "") == name.lowercased().filter(\.isLetter) }) else {
            throw ToolFailure("style must be one of: \(BoardPlan.Style.allCases.map(\.rawValue).joined(separator: ", ")).")
        }
        return style
    }

    private func boardSpecs(_ args: JSONValue) throws -> [JSONValue] {
        let specs = args["items"]?.arrayValue ?? []
        guard specs.count <= Self.mostOnBoard else { throw ToolFailure("At most \(Self.mostOnBoard) things at a time.") }
        return specs
    }

    /// What a thing on the board is called: its short id, or its own words.
    private func item(_ reference: String, on board: Board, byWords: Bool = true) -> UUID? {
        let things = board.items.filter { $0.kind != .arrow }
        if let id = BlockRefs.match(reference, in: things.map(\.id)) { return id }
        guard byWords else { return nil }
        let same = things.filter { Self.fold($0.text) == Self.fold(reference) }
        return same.count == 1 ? same[0].id : nil
    }

    /// The things as said, each with a name the others can use: its id, or its own words.
    private func boardNodes(_ specs: [JSONValue], known: [(name: String, item: BoardItem)], on block: Block) throws -> [BoardPlan.Node] {
        var names: [String: String] = [:]
        for (name, item) in known.reversed() { names[Self.fold(item.text)] = name }
        for (name, _) in known { names[name] = name }
        let keys = specs.enumerated().map { index, spec -> String in
            let key = (spec["id"]?.stringValue ?? spec["id"]?.intValue.map(String.init) ?? "").trimmingCharacters(in: .whitespaces)
            return key.isEmpty ? "n\(index + 1)" : key
        }
        for (key, spec) in zip(keys, specs).reversed() { if let text = spec["text"]?.stringValue, !text.isEmpty { names[Self.fold(text)] = key } }
        for key in keys { names[Self.fold(key)] = key }
        func name(_ said: String?) -> String? { said.flatMap { names[Self.fold($0)] ?? names[$0] } }

        return try zip(keys, specs).map { key, spec in
            var node = BoardPlan.Node(key: key, text: (spec["text"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
            if let kind = spec["kind"]?.stringValue, !kind.isEmpty {
                guard let known = BoardKind(rawValue: kind.lowercased()), [.section, .note, .text, .shape].contains(known) else { throw ToolFailure("kind must be one of: shape, note, text, section.") }
                node.kind = known
            }
            if let shape = spec["shape"]?.stringValue, !shape.isEmpty {
                guard let known = BoardShape(rawValue: shape.lowercased()) else { throw ToolFailure("shape must be one of: \(BoardShape.allCases.map(\.rawValue).joined(separator: ", ")).") }
                node.shape = known
                node.kind = node.kind ?? .shape
            }
            node.paint = Self.paint(spec["color"]?.stringValue)
            node.under = name(spec["under"]?.stringValue ?? spec["under"]?.intValue.map(String.init))
            node.links = Self.links(spec["to"]).compactMap { link in
                // “3: Yes” is a name and what the arrow says; a name may have its own colon.
                if let whole = name(link.label.isEmpty ? link.to : "\(link.to): \(link.label)") { return .init(whole) }
                return name(link.to).map { .init($0, label: link.label) }
            }
            if let data = picture(spec["image"]), let canvas = block.canvas {
                let size = Self.size(of: data)
                node.picture = repository.addPicture(data, to: canvas)
                node.aspect = size.width / size.height
            }
            if let page = findPage(spec["page"]?.stringValue) {
                node.page = page.uuid
                if node.text.isEmpty { node.text = page.title }
            }
            return node
        }
    }

    private static func links(_ value: JSONValue?) -> [BoardPlan.Link] {
        (value?.arrayValue ?? value.map { [$0] } ?? []).compactMap { one in
            if let object = one.objectValue { return (object["id"]?.stringValue ?? object["to"]?.stringValue).map { .init($0, label: object["label"]?.stringValue ?? "") } }
            guard let said = one.stringValue ?? one.intValue.map(String.init), !said.isEmpty else { return nil }
            guard let colon = said.firstIndex(of: ":") else { return .init(said.trimmingCharacters(in: .whitespaces)) }
            return .init(said[..<colon].trimmingCharacters(in: .whitespaces), label: said[said.index(after: colon)...].trimmingCharacters(in: .whitespaces))
        }
    }

    /// A paint by its name on the board, or by the everyday one.
    static func paint(_ said: String?) -> BoardPaint? {
        guard let word = said?.lowercased(), !word.isEmpty else { return nil }
        return BoardPaint(rawValue: word) ?? ["yellow": .honey, "orange": .coral, "red": .coral, "pink": .rose, "purple": .violet, "blue": .sky, "turquoise": .teal, "green": .sage, "white": .paper, "gray": .paper, "black": .ink][word]
    }

    nonisolated static let boardDeclarations: [JSONValue] = [
        [
            "name": .string(boardTool),
            "description": "Draws a board, laid out by itself: a mind_map (the first item in the middle), a flow, columns of notes (an item with others under it is a column) or free notes, with pictures if they fit. With page, adds to the board there, changes the things whose id it has (read_page gives them) or removes them.",
            "parameters": [
                "type": "object",
                "properties": [
                    "title": ["type": "string"],
                    "style": ["type": "string", "enum": .array(BoardPlan.Style.allCases.map { .string($0.rawValue) })],
                    "parent": ["type": "string", "description": "Page id; omit for the top level."],
                    "page": ["type": "string", "description": "The board there is, instead of a new one."],
                    "items": ["type": "array", "items": ["type": "object", "properties": [
                        "id": ["type": "string", "description": "Any short name, for the others to point at it."],
                        "text": ["type": "string"],
                        "under": ["type": "string", "description": "The id it hangs from."],
                        "to": ["type": "array", "items": ["type": "string"], "description": "Arrows from it: an id, or “id: what the arrow says”."],
                        "kind": ["type": "string", "enum": ["shape", "note", "text", "section"]],
                        "shape": ["type": "string", "enum": .array(BoardShape.allCases.map { .string($0.rawValue) })],
                        "color": ["type": "string", "enum": .array(BoardPaint.allCases.map { .string($0.rawValue) })],
                        "image": imageField, "draw": drawField,
                        "page": ["type": "string", "description": "A page id, to show it as a card."],
                    ]]],
                    "remove": ["type": "array", "items": ["type": "string"]],
                ],
            ],
        ],
    ]

    /// Wherever a picture fits: one there is, or one to be drawn for it.
    nonisolated static let imageField: JSONValue = ["type": "string", "description": "A picture there is: its image_id, its doc id or its https address."]
    nonisolated static let drawField: JSONValue = ["type": "string", "description": "Or one to be drawn for here: describe it fully, in English."]
}
