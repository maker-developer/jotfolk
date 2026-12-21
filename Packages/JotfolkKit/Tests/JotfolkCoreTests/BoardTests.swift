import Foundation
import Testing
@testable import JotfolkCore

struct BoardTests {
    private func shaky(_ points: [BoardPoint], by amount: Double = 2.5) -> [BoardPoint] {
        points.enumerated().map { index, p in
            BoardPoint(p.x + sin(Double(index) * 1.7) * amount, p.y + cos(Double(index) * 2.3) * amount)
        }
    }

    @Test func readsShapesDrawnByHand() {
        let line = SketchedShape(shaky(SketchedShape.line(BoardPoint(10, 10), BoardPoint(300, 22)).outline()))
        guard case .line(let a, let b) = line else { Issue.record("not a line: \(String(describing: line))"); return }
        #expect(a.y == b.y)

        let circle = SketchedShape(shaky(SketchedShape.ellipse(center: BoardPoint(200, 200), width: 180, height: 170, angle: 0).outline()))
        guard case .ellipse(_, let w, let h, _) = circle else { Issue.record("not round: \(String(describing: circle))"); return }
        #expect(w == h)

        let box = SketchedShape(shaky(SketchedShape.polygon([BoardPoint(0, 0), BoardPoint(200, 9), BoardPoint(196, 126), BoardPoint(-4, 118)]).outline()))
        guard case .polygon(let corners) = box else { Issue.record("not a box: \(String(describing: box))"); return }
        #expect(corners.count == 4)
        #expect(abs(corners[0].y - corners[1].y) < 0.01 || abs(corners[0].x - corners[1].x) < 0.01)

        let triangle = SketchedShape(shaky(SketchedShape.polygon([BoardPoint(100, 0), BoardPoint(200, 170), BoardPoint(0, 170)]).outline()))
        guard case .polygon(let three) = triangle else { Issue.record("not a triangle: \(String(describing: triangle))"); return }
        #expect(three.count == 3)

        let arrow = SketchedShape(shaky(SketchedShape.arrow(BoardPoint(0, 0), BoardPoint(260, 120)).outline(), by: 1.5))
        guard case .arrow = arrow else { Issue.record("not an arrow: \(String(describing: arrow))"); return }
    }

    /// Corners cut short by a quick hand, as a finger draws them.
    @Test func readsHurriedRectangles() {
        let hand = [(180, 480), (260, 486), (340, 478), (430, 490), (438, 560), (426, 640), (340, 646), (250, 636), (176, 644), (172, 560), (184, 488)].map { BoardPoint(Double($0.0) / 1.79, Double($0.1) / 1.79) }
        guard case .polygon(let corners) = SketchedShape(hand) else { Issue.record("not a rectangle"); return }
        #expect(corners.count == 4)
        let turned = SketchedShape.polygon([BoardPoint(100, 0), BoardPoint(200, 100), BoardPoint(100, 200), BoardPoint(0, 100)])
        guard case .polygon(let four) = SketchedShape(shaky(turned.outline())) else { Issue.record("not a diamond"); return }
        #expect(four.count == 4)
        let tilted = SketchedShape.ellipse(center: BoardPoint(0, 0), width: 220, height: 110, angle: 0.6)
        guard case .ellipse(_, let w, let h, let angle) = SketchedShape(shaky(tilted.outline())) else { Issue.record("not round"); return }
        #expect(w > h * 1.6 && abs(angle - 0.6) < 0.15)
    }

    @Test func leavesOrdinaryStrokesAlone() {
        let wave = (0...80).map { BoardPoint(Double($0) * 4, sin(Double($0) / 5) * 40) }
        #expect(SketchedShape(wave) == nil)
        #expect(SketchedShape([BoardPoint(0, 0), BoardPoint(4, 4), BoardPoint(6, 5)]) == nil)
        let spiral: [BoardPoint] = (0...200).map { (step: Int) -> BoardPoint in
            let turn = Double(step) / 10, reach = Double(step) / 2
            return BoardPoint(cos(turn) * reach, sin(turn) * reach)
        }
        #expect(SketchedShape(spiral) == nil)
    }

    @Test func arrowsFollowWhatTheyHold() {
        let a = BoardItem(.note, frame: BoardRect(x: 0, y: 0, width: 100, height: 100))
        let b = BoardItem(.note, frame: BoardRect(x: 300, y: 0, width: 100, height: 100))
        let arrow = BoardItem.arrow(joining: a.id, b.id)
        var board = Board(items: [a, b, arrow])
        #expect(board.curve(of: arrow).start == BoardPoint(107, 50))
        #expect(board.curve(of: arrow).end == BoardPoint(293, 50))
        board.move([b.id], by: BoardPoint(-300, 400))
        #expect(board.curve(of: arrow).start == BoardPoint(50, 107))
        board.remove([a.id])
        #expect(board.items.map(\.id) == [b.id])
    }

    @Test func sectionsCarryWhatsInside() {
        let section = BoardItem(.section, frame: BoardRect(x: 0, y: 0, width: 400, height: 400))
        let inside = BoardItem(.note, frame: BoardRect(x: 20, y: 20, width: 100, height: 100))
        let outside = BoardItem(.note, frame: BoardRect(x: 500, y: 20, width: 100, height: 100))
        let board = Board(items: [inside, section, outside])
        #expect(board.carried(by: [section.id]) == [section.id, inside.id])
        #expect(board.item(at: BoardPoint(60, 60))?.id == inside.id)
        #expect(board.item(at: BoardPoint(250, 250)) == nil)
        #expect(board.item(at: BoardPoint(3, 200))?.id == section.id)
    }

    @Test func ideasGrowWithoutLandingOnEachOther() throws {
        let note = BoardItem(.note, frame: BoardRect(x: 0, y: 0, width: 160, height: 160), paint: .rose)
        var board = Board(items: [note])
        for _ in 0..<4 { #expect(board.grow(from: note.id, toward: BoardPoint(1, 0)) != nil) }
        let notes = board.items.filter { $0.kind == .note }
        #expect(notes.count == 5)
        #expect(notes.allSatisfy { $0.paint == .rose })
        for (i, a) in notes.enumerated() { for b in notes.dropFirst(i + 1) { #expect(!a.bounds.intersects(b.bounds)) } }
        #expect(board.items.filter { $0.kind == .arrow }.count == 4)
    }

    @Test func copiesKeepTheirArrows() throws {
        let a = BoardItem(.note), b = BoardItem(.note)
        var board = Board(items: [a, b, .arrow(joining: a.id, b.id)])
        let made = board.duplicate([a.id, b.id])
        #expect(made.count == 3)
        let arrow = try #require(board.items.last { $0.kind == .arrow })
        let from = try #require(arrow.from), to = try #require(arrow.to)
        #expect(made.contains(from))
        #expect(made.contains(to))
    }

    @Test func linesUpWithNeighbours() {
        let still = BoardItem(.note, frame: BoardRect(x: 0, y: 0, width: 100, height: 100))
        let board = Board(items: [still])
        let near = board.snap(BoardRect(x: 4, y: 200, width: 100, height: 100), ignoring: [], within: 6)
        #expect(near.delta == BoardPoint(-4, 0))
        #expect(near.guides.contains { $0.isVertical && $0.at == 0 })
        #expect(board.snap(BoardRect(x: 30, y: 200, width: 90, height: 100), ignoring: [], within: 6).guides.isEmpty)
    }

    @Test func survivesTheTripToDisk() throws {
        for starter in BoardStarter.allCases {
            let board = starter.board { english, _ in english }
            #expect(!board.items.isEmpty)
            let read = try JSONDecoder().decode(Board.self, from: JSONEncoder().encode(board))
            #expect(read == board)
        }
        // From a later version: an unknown thing keeps its kind, unknown paints fall back.
        let later = #"{"items":[{"id":"6F1B3C1E-0000-4000-8000-000000000001","k":"hologram","p":"plaid"}],"tone":"glow"}"#
        let read = try JSONDecoder().decode(Board.self, from: Data(later.utf8))
        #expect(read.items[0].kindRaw == "hologram")
        #expect(read.tone == .auto)
    }
}
