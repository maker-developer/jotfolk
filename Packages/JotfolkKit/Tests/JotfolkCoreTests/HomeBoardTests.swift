import Foundation
import Testing
@testable import JotfolkCore

struct HomeBoardTests {
    @Test func marksReadAndWriteEveryPart() {
        #expect(PageMark("leaf") == PageMark(sign: "leaf"))
        #expect(PageMark("folder") == PageMark(isFolder: true))
        #expect(PageMark("folder/leaf#rose") == PageMark(sign: "leaf", paint: "rose", isFolder: true))
        #expect(PageMark("#rose") == PageMark(paint: "rose"))
        #expect(PageMark("🐈#sea") == PageMark(sign: "🐈", paint: "sea"))
        #expect(PageMark("#️⃣").sign == "#️⃣")
        #expect(PageMark(nil).icon == nil)
        for icon in ["leaf", "folder", "folder/leaf", "folder/leaf#rose", "folder#sky", "#rose", "🐈#sea", "file-text#leaf"] {
            #expect(PageMark(icon).icon == icon)
        }
    }

    @Test func widgetsFillTheGapsInOrder() {
        let cells = HomeLayout.place([.small, .medium, .small, .large], columns: 2)
        #expect(cells[0] == HomeCell(column: 0, row: 0, columns: 1, rows: 1))
        #expect(cells[1] == HomeCell(column: 0, row: 1, columns: 2, rows: 1))
        // The gap beside the first is filled.
        #expect(cells[2] == HomeCell(column: 1, row: 0, columns: 1, rows: 1))
        #expect(cells[3] == HomeCell(column: 0, row: 2, columns: 2, rows: 2))
    }

    @Test func noTwoWidgetsOverlapOnAnyBoard() {
        let sizes: [HomeWidget.Size] = [.medium, .small, .extraLarge, .large, .small, .small, .medium, .extraLarge, .large, .small]
        for columns in 2...8 {
            var seen: Set<[Int]> = []
            for cell in HomeLayout.place(sizes, columns: columns) {
                #expect(cell.column + cell.columns <= columns)
                for row in cell.row..<(cell.row + cell.rows) {
                    for column in cell.column..<(cell.column + cell.columns) { #expect(seen.insert([row, column]).inserted) }
                }
            }
        }
    }

    @Test func theBoardSurvivesAWidgetItDoesNotKnow() throws {
        let data = try JSONEncoder().encode(HomeBoard.start)
        #expect(try JSONDecoder().decode(HomeBoard.self, from: data) == HomeBoard.start)
        let odd = #"{"widgets":[{"id":"\#(UUID().uuidString)","kind":"weather","size":"small"},{"id":"\#(UUID().uuidString)","kind":"jot","size":"small"}]}"#
        #expect(try JSONDecoder().decode(HomeBoard.self, from: Data(odd.utf8)).widgets.map(\.kind) == [.jot])
    }

    @Test func movingKeepsEveryWidget() {
        var board = HomeBoard.start
        let first = board.widgets[0].id
        board.move(first, to: 3)
        #expect(board.widgets[3].id == first && board.widgets.count == HomeBoard.start.widgets.count)
        board.move(first, to: 99)
        #expect(board.widgets.last?.id == first)
    }

    @Test func aSmartWidgetShowsWhatMattersNow() {
        var late = HomeMoment(hour: 17)
        late.late = 2
        late.agentMinutes = 400
        #expect(late.ranking.first == .today)
        var news = HomeMoment(hour: 9)
        news.agentMinutes = 20
        news.dueToday = 1
        #expect(news.ranking.first == .agent)
        var night = HomeMoment(hour: 22)
        night.hasWrittenToday = true
        #expect(night.ranking.first == .progress)
        #expect(!HomeMoment(hour: 12).ranking.isEmpty)
    }

    @Test func figuresComeOutOfATable() {
        let table = SheetTable(columns: ["Mes", "Gasto"], rows: [
            [.text("Ene"), .number(10)], [.text("Feb"), .number(30)], [.text("Ene"), .number(5)], [.empty, .empty],
        ])
        #expect(HomeFigure.columns(table) == ["Gasto"])
        #expect(HomeFigure.value(table, column: "Gasto", measure: .sum) == 45)
        #expect(HomeFigure.value(table, column: nil, measure: .average) == 15)
        #expect(HomeFigure.value(table, column: nil, measure: .count) == 3)
        #expect(HomeFigure.value(table, column: "Otra", measure: .sum) == nil)
        let points = HomeFigure.points(table, column: "Gasto", limit: 5)
        #expect(points.map(\.label) == ["Ene", "Feb"] && points.map(\.value) == [15, 30])
    }

    @Test func eachAgentGetsItsOwnWidgetOnce() throws {
        let news = UUID(), money = UUID()
        var board = HomeBoard.start
        board.place(agents: [news, money])
        let agents = board.widgets.filter { $0.kind == .agent }
        // The Agent widget that showed anyone is now the first agent's; the second gets one after it.
        #expect(agents.map(\.target) == [news, money])
        #expect(board.widgets.firstIndex { $0.target == money } == board.widgets.firstIndex { $0.target == news }.map { $0 + 1 })

        // Removed by the person, it doesn't come back; the list survives being kept.
        board.widgets.removeAll { $0.target == money }
        board.place(agents: [news, money])
        #expect(!board.widgets.contains { $0.target == money })
        let kept = try JSONDecoder().decode(HomeBoard.self, from: JSONEncoder().encode(board))
        #expect(kept.placedAgents == [news, money])

        // A board kept before this knew nothing of placed agents.
        let old = try JSONDecoder().decode(HomeBoard.self, from: Data(#"{"widgets":[]}"#.utf8))
        #expect(old.placedAgents.isEmpty)
    }

    @Test func widgetsPileUpAndComeApart() throws {
        let day = HomeWidget(kind: .today, size: .medium), recent = HomeWidget(kind: .recent, size: .medium)
        let note = HomeWidget(kind: .jot, size: .small), smart = HomeWidget(kind: .smart, size: .medium)
        var board = HomeBoard(widgets: [day, note, recent, smart])
        board.pile(note.id, on: day.id)
        board.pile(day.id, on: smart.id)
        #expect(board.widgets.count == 4)

        board.pile(recent.id, on: day.id)
        #expect(board.widgets.map(\.id) == [recent.id, note.id, smart.id])
        #expect(board.widgets[0].pile.map(\.id) == [recent.id, day.id])

        // One under another is changed and found like any, and the pile survives being kept.
        var painted = day
        painted.paint = "sea"
        board.update(painted)
        #expect(board.widget(day.id)?.paint == "sea")
        var front = recent
        front.paint = "rose"
        board.update(front)
        #expect(board.widgets[0].pile.count == 2)
        board = try JSONDecoder().decode(HomeBoard.self, from: JSONEncoder().encode(board))
        #expect(board.widgets[0].pile.count == 2)

        // Taking the front off leaves the one under it in its place.
        var less = board
        less.remove(recent.id)
        #expect(less.widgets.map(\.id) == [day.id, note.id, smart.id])
        board.spread(recent.id)
        #expect(board.widgets.map(\.id) == [recent.id, day.id, note.id, smart.id])
    }

    @Test func habitsCountTheirDays() {
        let today = DueDay(year: 2026, month: 3, day: 2)
        let days = Set([0, -1, -2, -5, -6, -7, -8].map { today.adding(days: $0) })
        #expect(HabitTrail.streak(days, today: today) == 3)
        #expect(HabitTrail.streak(days.subtracting([today]), today: today) == 2)
        #expect(HabitTrail.streak([today.adding(days: -2)], today: today) == 0)
        #expect(HabitTrail.best(days) == 4)
        #expect(HabitTrail.best([]) == 0)
    }

    @Test func readyBoardsFit() {
        for ready in HomeBoard.Ready.allCases {
            #expect(HomeBoard.ready(ready).widgets.allSatisfy { $0.kind.sizes.contains($0.size) })
        }
    }
}
