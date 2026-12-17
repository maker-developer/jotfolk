import Foundation
import Testing
@testable import JotfolkCore

struct PageSnapshotTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let block = UUID()

    private func snapshot(_ text: String, minutesAgo: Double = 0, title: String = "Cardio") -> PageSnapshot {
        PageSnapshot(date: now.addingTimeInterval(-minutesAgo * 60), title: title, icon: nil, items: [
            .init(id: block, type: "paragraph", text: text),
        ])
    }

    @Test func skipsTheSameContentTwice() {
        let list = PageHistoryRules.adding(snapshot("Sístole", minutesAgo: 30), to: [], now: now)
        let again = PageHistoryRules.adding(snapshot("Sístole"), to: list, now: now)
        #expect(again.count == 1)
        let changed = PageHistoryRules.adding(snapshot("Sístole y diástole"), to: again, now: now)
        #expect(changed.count == 2)
        #expect(changed.first?.items.first?.text == "Sístole y diástole")
    }

    @Test func dropsOldAndSurplusVersions() {
        var list: [PageSnapshot] = []
        for index in 0..<(PageHistoryRules.maxCount + 5) {
            list = PageHistoryRules.adding(snapshot("v\(index)", minutesAgo: Double(100 - index)), to: list, now: now)
        }
        #expect(list.count == PageHistoryRules.maxCount)
        #expect(list.first?.items.first?.text == "v\(PageHistoryRules.maxCount + 4)")

        let ancient = snapshot("old", minutesAgo: 90 * 24 * 60)
        #expect(PageHistoryRules.pruned([snapshot("new"), ancient], now: now).count == 1)
        // A page left alone keeps its last version.
        #expect(PageHistoryRules.pruned([ancient], now: now).count == 1)
    }

    @Test func knowsWhenAVersionIsDue() {
        #expect(PageHistoryRules.isDue(last: nil, now: now))
        #expect(!PageHistoryRules.isDue(last: now.addingTimeInterval(-60), now: now))
        #expect(PageHistoryRules.isDue(last: now.addingTimeInterval(-11 * 60), now: now))
    }

    @Test func describesItself() throws {
        let page = snapshot("  \nEl ciclo cardíaco tiene dos fases ")
        #expect(page.preview == "El ciclo cardíaco tiene dos fases")
        #expect(page.wordCount == 6)
        #expect(!page.isEmpty)
        #expect(PageSnapshot(date: now, title: " ", icon: nil, items: [.init(id: block, type: "paragraph", text: "")]).isEmpty)
        let data = try JSONEncoder().encode(page)
        #expect(try JSONDecoder().decode(PageSnapshot.self, from: data) == page)
    }
}
