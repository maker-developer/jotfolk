import Foundation
import Testing
@testable import JotfolkCore

@Suite("Jot's page edits")
struct PageEditTests {
    private func item(_ n: Int, _ text: String, type: String = "paragraph") -> PageSnapshot.Item {
        PageSnapshot.Item(id: UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", n))!, type: type, text: text)
    }

    @Test func refsAreShortAndUnique() {
        let a = UUID(uuidString: "A3F9C100-0000-4000-8000-000000000001")!
        let b = UUID(uuidString: "A3F9C200-0000-4000-8000-000000000002")!
        let c = UUID(uuidString: "11111111-0000-4000-8000-000000000003")!
        let refs = BlockRefs.refs(for: [a, b, c])
        #expect(refs[a] == "a3f9c1")
        #expect(refs[b] == "a3f9c2")
        #expect(Set(refs.values).count == 3)
        #expect(BlockRefs.match("[a3f9c1]", in: [a, b, c]) == a)
        #expect(BlockRefs.match("A3F9C2", in: [a, b, c]) == b)
        #expect(BlockRefs.match("a3f9c", in: [a, b, c]) == nil)
        #expect(BlockRefs.match(c.uuidString, in: [a, b, c]) == c)
        #expect(BlockRefs.match("hola", in: [a, b, c]) == nil)
    }

    @Test func findsEachKindOfChange() {
        let one = item(1, "Uno"), two = item(2, "Dos"), three = item(3, "Tres"), four = item(4, "Cuatro")
        var twoChanged = two
        twoChanged.text = "Dos, corregido"
        let new = item(5, "Nuevo")
        // 1 removed, 2 changed, 4 moved before 3, 5 added at the end.
        let edit = PageEdit(before: [one, two, three, four], after: [twoChanged, four, three, new])
        #expect(edit.order == [one.id, two.id, three.id, four.id])
        #expect(edit.added == [new.id])
        #expect(Set(edit.before.map(\.id)) == [one.id, two.id])
        #expect(edit.count(.removed) == 1)
        #expect(edit.count(.changed) == 1)
        #expect(edit.count(.added) == 1)
        #expect(edit.count(.moved) == 1)
        #expect(edit.lines.first?.kind == .removed)
        #expect(edit.lines.first(where: { $0.kind == .changed })?.before == "Dos")
    }

    @Test func nothingChangedIsEmpty() {
        let blocks = [item(1, "Uno"), item(2, "Dos")]
        #expect(PageEdit(before: blocks, after: blocks).isEmpty)
    }

    @Test func wordsShowWhatWentAndCame() {
        let pieces = WordDiff.pieces(from: "El ciclo de Krebs ocurre en el citoplasma.", to: "El ciclo de Krebs ocurre en la mitocondria.")
        #expect(pieces.first == WordDiff.Piece("El ciclo de Krebs ocurre en ", .same))
        #expect(pieces.contains(WordDiff.Piece("el citoplasma.", .removed)))
        #expect(pieces.contains(WordDiff.Piece("la mitocondria.", .added)))
        let rebuilt = pieces.filter { $0.kind != .removed }.map(\.text).joined()
        #expect(rebuilt == "El ciclo de Krebs ocurre en la mitocondria.")
        #expect(WordDiff.pieces(from: "", to: "Hola").map(\.kind) == [.added])
    }
}
