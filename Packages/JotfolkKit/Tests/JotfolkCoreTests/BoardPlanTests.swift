import Foundation
import Testing
@testable import JotfolkCore

struct BoardPlanTests {
    typealias Node = BoardPlan.Node

    /// Nothing lies over anything else, but for what a column holds.
    private func isTidy(_ items: [BoardItem]) -> Bool {
        let things = items.filter { $0.kind != .arrow && $0.kind != .section }
        for (index, a) in things.enumerated() { for b in things.dropFirst(index + 1) where a.frame.intersects(b.frame) { return false } }
        return true
    }

    @Test func aMindMapGoesAroundItsMiddle() {
        var nodes = [Node(key: "a", text: "Viaje a Lisboa")]
        for branch in 1...5 {
            nodes.append(Node(key: "b\(branch)", text: "Parte número \(branch)", under: "a"))
            for leaf in 1...3 { nodes.append(Node(key: "c\(branch)\(leaf)", text: "Un detalle algo más largo del punto \(leaf)", under: "b\(branch)")) }
        }
        let items = BoardPlan.lay(nodes, style: .mindMap, title: "Plan")
        #expect(isTidy(items))
        // A line to each one that hangs from another, and the title over it all.
        #expect(items.count { $0.kind == .arrow } == 20)
        #expect(items.first?.text == "Plan")
        let core = items.first { $0.text == "Viaje a Lisboa" }!
        #expect(items.contains { $0.kind == .shape && $0.frame.x > core.frame.maxX } && items.contains { $0.kind == .shape && $0.frame.maxX < core.frame.x })
    }

    @Test func aFlowGoesDownAndSaysItsAnswers() {
        let nodes = [
            Node(key: "1", text: "Empieza", links: [.init("2")]),
            Node(key: "2", text: "¿Hay leche?", links: [.init("3", label: "Sí"), .init("4", label: "No")]),
            Node(key: "3", text: "Haz el café", links: [.init("5")]),
            Node(key: "4", text: "Ve a por ella", links: [.init("2")]),
            Node(key: "5", text: "Bébelo"),
        ]
        let items = BoardPlan.lay(nodes, style: .flow)
        func top(_ text: String) -> Double { items.first { $0.text == text }!.frame.y }
        #expect(top("Empieza") < top("¿Hay leche?") && top("¿Hay leche?") < top("Haz el café") && top("Haz el café") < top("Bébelo"))
        #expect(top("Haz el café") == top("Ve a por ella") || abs(top("Haz el café") - top("Ve a por ella")) < 30)
        #expect(items.first { $0.text == "¿Hay leche?" }?.shape == .diamond)
        // What goes back up is drawn too, and doesn't hang it forever.
        #expect(items.count { $0.kind == .arrow } == 5)
        #expect(items.contains { $0.kind == .text && $0.text == "Sí" } && items.contains { $0.kind == .text && $0.text == "No" })
        #expect(isTidy(items.filter { $0.kind != .text }))
    }

    @Test func aFlowWithNoArrowsSaidFollowsItsOrder() {
        let items = BoardPlan.lay([Node(key: "a", text: "Uno"), Node(key: "b", text: "Dos"), Node(key: "c", text: "Tres")], style: .flow)
        #expect(items.count { $0.kind == .arrow } == 2)
        #expect(items.first { $0.text == "Uno" }!.frame.y < items.first { $0.text == "Tres" }!.frame.y)
    }

    @Test func columnsHoldTheirNotes() {
        let items = BoardPlan.lay([
            Node(key: "p", text: "Por hacer"), Node(key: "h", text: "Hecho"),
            Node(key: "1", text: "Llamar al fontanero", under: "p"), Node(key: "2", text: "Comprar pintura y rodillos para el salón", under: "p"), Node(key: "3", text: "Presupuesto", under: "h"),
            Node(key: "4", picture: "foto", aspect: 1.5),
        ], style: .columns)
        #expect(isTidy(items))
        let todo = items.first { $0.text == "Por hacer" }!
        #expect(todo.kind == .section)
        #expect(items.filter { ["Llamar al fontanero", "Comprar pintura y rodillos para el salón"].contains($0.text) }.allSatisfy { todo.frame.contains($0.frame) })
        #expect(items.contains { $0.kind == .picture && $0.picture == "foto" && $0.frame.width > $0.frame.height })
    }

    @Test func whatIsAddedFindsItsRoom() {
        let first = Node(key: "a", text: "Jardín"), second = Node(key: "b", text: "Rosas", under: "a")
        let board = Board(items: BoardPlan.lay([first, second, Node(key: "c", text: "Riego", under: "a")], style: .mindMap))
        let new = BoardPlan.add([
            Node(key: "n1", text: "Rojas", under: "b"), Node(key: "n3", text: "De té", under: "n2"), Node(key: "n2", text: "Amarillas", under: "b"),
            Node(key: "s", text: "Suelta", links: [.init("a", label: "de aquí")]),
        ], to: board, style: .mindMap, known: ["a": first.id, "b": second.id])
        let all = board.items + new
        #expect(isTidy(all))
        #expect(["Rojas", "Amarillas", "De té", "Suelta"].allSatisfy { text in new.contains { $0.text == text } })
        #expect(new.contains { $0.kind == .arrow && $0.from == second.id } && new.contains { $0.kind == .arrow && $0.to == first.id && $0.hasHead })
    }

    @Test func aColumnTakesOneMore() {
        let column = Node(key: "p", text: "Por hacer")
        let board = Board(items: BoardPlan.lay([column, Node(key: "1", text: "Uno", under: "p"), Node(key: "2", text: "Dos", under: "p")], style: .columns))
        let new = BoardPlan.add([Node(key: "3", text: "Tres", under: "p")], to: board, style: .columns, known: ["p": column.id])
        #expect(new.count == 1 && isTidy(board.items + new))
        #expect(new[0].frame.y > board.items.first { $0.text == "Dos" }!.frame.y && new[0].frame.x >= board[column.id]!.frame.x)
    }

    @Test func whatIsSaidWrongDoesNotBreakIt() {
        // Two that hang from each other, one repeated and links to nowhere.
        for style in BoardPlan.Style.allCases {
            let items = BoardPlan.lay([
                Node(key: "a", text: "A", under: "b", links: [.init("zz"), .init("a")]), Node(key: "b", text: "B", under: "a"),
                Node(key: "a", text: "Otra A"), Node(key: "c", text: "", under: "nadie"),
            ], style: style)
            #expect(items.contains { $0.text == "A" } && items.contains { $0.text == "B" } && !items.contains { $0.text == "Otra A" })
            #expect(isTidy(items))
        }
        #expect(BoardPlan.lay([], style: .flow).isEmpty)
    }
}
