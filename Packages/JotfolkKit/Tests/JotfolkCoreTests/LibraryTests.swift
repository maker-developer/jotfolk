import Foundation
import Testing
@testable import JotfolkCore

struct LibraryTests {
    @Test func marksCarryAPattern() {
        #expect(PageMark("folder/leaf#roseDots") == PageMark(sign: "leaf", paint: "rose", isFolder: true, pattern: .dots))
        #expect(PageMark("folder/leaf#roseDots").icon == "folder/leaf#roseDots")
        #expect(PageMark("folder#Waves") == PageMark(isFolder: true, pattern: .waves))
        #expect(PageMark(isFolder: true, pattern: .waves).icon == "folder#Waves")
        // What a later version writes is kept.
        let later = PageMark("folder/🐈#seaChecksGlitter")
        #expect(later.pattern == .checks && later.extras == ["Glitter"] && later.sign == "🐈")
        #expect(later.icon == "folder/🐈#seaChecksGlitter")
        #expect(PageMark("leaf#rose").icon == "leaf#rose")
        #expect(PageMark("#️⃣").sign == "#️⃣")
        #expect(PageMark(nil).icon == nil)
    }

    @Test func aFolderSaysWhatMattersMost() {
        let today = DueDay(year: 2026, month: 5, day: 10)
        let soon = (title: "Examen", day: today.adding(days: 3)), far = (title: "Viaje", day: today.adding(days: 40))
        #expect(FolderLine(late: 2, next: soon, open: 5, pages: 4, last: nil, today: today) == .late(2))
        #expect(FolderLine(late: 0, next: soon, open: 5, pages: 4, last: nil, today: today) == .next(title: "Examen", day: soon.day))
        #expect(FolderLine(late: 0, next: far, open: 5, pages: 4, last: nil, today: today) == .open(5))
        #expect(FolderLine(late: 0, next: nil, open: 0, pages: 4, last: nil, today: today) == .pages(4, last: nil))
    }

    @Test func shelvesFitTheirWidth() {
        #expect(ShelfGrid.columns(width: 370, least: 150, gap: 16) == 2)
        #expect(ShelfGrid.columns(width: 343, least: 102, gap: 16) == 3)
        #expect(ShelfGrid.columns(width: 370, least: 300, gap: 16) == 1)
        #expect(ShelfGrid.columns(width: 862, least: 184, gap: 22) == 4)
        #expect(ShelfGrid.columns(width: 0, least: 150, gap: 16) == 1)
        #expect(ShelfGrid.item(width: 370, columns: 2, gap: 16) == 177)
    }

    @Test func sweepingChoosesAndLetsGo() {
        let order = [1, 2, 3, 4, 5]
        #expect(SweepSelection.select([], in: order, from: 2, to: 4) == [2, 3, 4])
        #expect(SweepSelection.select([], in: order, from: 4, to: 2) == [2, 3, 4])
        #expect(SweepSelection.select([5], in: order, from: 2, to: 2) == [2, 5])
        // Begun on a chosen one, it lets go.
        #expect(SweepSelection.select([2, 3, 5], in: order, from: 2, to: 3) == [5])
        #expect(SweepSelection.select([5], in: order, from: 9, to: 3) == [5])
    }

    @Test func whatsCarriedKnowsWhereItGoes() {
        let folder = UUID(), other = UUID(), page = UUID(), file = UUID()
        let spots = [
            ShelfDrop.Spot(id: folder, kind: .folder, x: 0, y: 0, width: 100, height: 100),
            ShelfDrop.Spot(id: other, kind: .folder, x: 120, y: 0, width: 100, height: 100),
            ShelfDrop.Spot(id: page, kind: .page, x: 0, y: 140, width: 220, height: 50),
            ShelfDrop.Spot(id: file, kind: .file, x: 0, y: 190, width: 220, height: 50),
        ]
        func drop(_ x: Double, _ y: Double, carried: Set<UUID> = [], closed: Set<UUID> = [], folders: Bool = false, hand: Bool = true) -> ShelfDrop? {
            ShelfDrop.resolve(x: x, y: y, spots: spots, carried: carried, closed: closed, holdsFolders: folders, canPlace: hand)
        }
        #expect(drop(5, 50) == .into(folder))
        #expect(drop(5, 50, folders: true) == .before(folder))
        #expect(drop(215, 50, folders: true) == .after(other))
        #expect(drop(50, 50, folders: true) == .into(folder))
        // In another order there's no beside.
        #expect(drop(5, 50, folders: true, hand: false) == .into(folder))
        #expect(drop(50, 50, carried: [folder]) == nil)
        #expect(drop(50, 50, closed: [folder]) == nil)
        #expect(drop(100, 165) == .join(page))
        #expect(drop(100, 143) == .before(page))
        #expect(drop(100, 187) == .after(page))
        #expect(drop(100, 165, folders: true) == .after(page))
        #expect(drop(100, 215) == .after(file))
        #expect(drop(100, 215, hand: false) == nil)
        #expect(drop(400, 400) == nil)
    }

    @Test func searchesUnderstandWhatPagesAre() throws {
        let place = UUID(), now = Date.now
        let list = LibraryFact(id: UUID(), title: "Compra de la semana", text: "leche, pan", above: [place], kinds: [.checklists, .tasks], edited: now)
        let base = LibraryFact(id: UUID(), title: "Exámenes", text: "Fisiología el jueves", kinds: [.databases], edited: now.addingTimeInterval(-90))
        let note = LibraryFact(id: UUID(), title: "Ideas", text: "Un examen de fisiologia", kinds: [.favorites], edited: now.addingTimeInterval(-10))
        let all = [list, base, note]
        #expect(LibraryQuery(words: "examen").matches(all) == [base.id, note.id])
        #expect(LibraryQuery(words: "FISIOLOGÍA").matches(all) == [note.id, base.id])
        #expect(LibraryQuery(filters: [.checklists, .databases]).matches(all) == [list.id, base.id])
        #expect(LibraryQuery(filters: [.checklists, .databases, .tasks]).matches(all) == [list.id])
        #expect(LibraryQuery(words: "pan", place: place).matches(all) == [list.id])
        #expect(LibraryQuery(place: UUID()).matches(all).isEmpty)
        let query = LibraryQuery(words: "a", filters: [.late, .code], place: place)
        #expect(try JSONDecoder().decode(LibraryQuery.self, from: JSONEncoder().encode(query)) == query)
    }

    @Test func whatsKeptSurvivesWhatItDoesntKnow() throws {
        let text = #"{"views":{"root":{"size":"huge","showsSheets":true}},"saved":[{"nope":1},{"id":"6A0F0C1E-0000-4000-8000-000000000101","name":"Hoy","query":{"words":"","filters":["late"]}}],"later":3}"#
        var kept = try JSONDecoder().decode(LibraryKept.self, from: Data(text.utf8))
        #expect(kept.views["root"]?.size == .normal && kept.views["root"]?.showsSheets == true)
        #expect(kept.saved.map(\.name) == ["Hoy"])
        for word in ["uno", "dos", "Uno", "a", "tres"] { kept.remember(word) }
        #expect(kept.recent == ["tres", "Uno", "dos"])
        #expect(try JSONDecoder().decode(LibraryKept.self, from: JSONEncoder().encode(kept)) == kept)
    }
}
