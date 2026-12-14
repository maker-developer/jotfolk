import Foundation
import Testing
@testable import JotfolkCore

@Suite("Three-way merge")
struct MergeTests {
    private func merge(_ base: String, _ mine: String, _ theirs: String, preferMine: Bool = true) -> (text: String, conflicted: Bool) {
        TextMerge.merge(base: base, mine: mine, theirs: theirs, preferMine: preferMine)
    }

    @Test func keepsEditsToDifferentParts() {
        let result = merge("Buy milk and bread today", "Buy oat milk and bread today", "Buy milk and bread tomorrow")
        #expect(result.text == "Buy oat milk and bread tomorrow")
        #expect(!result.conflicted)
    }

    @Test func takesTheOnlyChange() {
        #expect(merge("Hola", "Hola", "Hola mundo").text == "Hola mundo")
        #expect(merge("Hola", "Hola mundo", "Hola").text == "Hola mundo")
        #expect(merge("Hola", "Adiós", "Adiós").text == "Adiós")
    }

    @Test func keepsBothAdditionsAtTheSamePlace() {
        let result = merge("Notes", "Notes: mine", "Notes: theirs")
        #expect(!result.conflicted)
        #expect(result.text.contains("mine") && result.text.contains("theirs"))
    }

    @Test func sameWordChangedTwiceIsAConflict() {
        let mineWins = merge("The cat sat", "The dog sat", "The bird sat", preferMine: true)
        #expect(mineWins.conflicted)
        #expect(mineWins.text == "The dog sat")
        let theirsWin = merge("The cat sat", "The dog sat", "The bird sat", preferMine: false)
        #expect(theirsWin.text == "The bird sat")
    }

    @Test func deletionsMerge() {
        let result = merge("one two three four", "one three four", "one two three five")
        #expect(result.text == "one three five")
        #expect(!result.conflicted)
    }

    @Test func handlesEmojiAndAccents() {
        let result = merge("Café 😀 hoy", "Café 😀👍 hoy", "Café 😀 mañana")
        #expect(result.text == "Café 😀👍 mañana")
    }

    @Test func mergesFormattingWithText() {
        // Base "hello world"; mine bolds "hello"; theirs adds "big " before "world".
        let base = (text: "hello world", rich: RichText.empty)
        let mine = (text: "hello world", rich: RichText(runs: [.init(location: 0, length: 5, marks: .bold)]))
        let theirs = (text: "hello big world", rich: RichText(runs: [.init(location: 6, length: 3, marks: .italic)]))
        let outcome = TextMerge.merge(base: base, mine: mine, theirs: theirs, preferMine: true)
        #expect(outcome.text == "hello big world")
        #expect(!outcome.conflicted)
        #expect(outcome.rich == RichText(runs: [
            .init(location: 0, length: 5, marks: .bold),
            .init(location: 6, length: 3, marks: .italic),
        ]))
    }

    @Test func mergesBlockRecordsFieldByField() {
        let base: [String: JSONValue] = [
            "text": "Plan the trip", "rich": SyncFields.bytes(Data()), "checked": false, "sortKey": "a0",
            "updatedAt": .number(100),
        ]
        var mine = base
        mine["text"] = "Plan the long trip"
        mine["updatedAt"] = .number(200)
        var theirs = base
        theirs["checked"] = true
        theirs["text"] = "Plan the trip to Rome"
        theirs["updatedAt"] = .number(150)
        let outcome = RecordMerge.merge(.block, base: base, mine: mine, theirs: theirs, mineIsNewer: true)
        #expect(outcome.data["text"] == "Plan the long trip to Rome")
        #expect(outcome.data["checked"] == true)
        #expect(outcome.data["updatedAt"] == .number(200))
        #expect(!outcome.conflicted)
    }

    @Test func mergesPayloadKeys() throws {
        func payload(_ object: [String: JSONValue]) throws -> JSONValue {
            SyncFields.bytes(try JSONValue.object(object).data())
        }
        let base: [String: JSONValue] = ["payload": SyncFields.bytes(Data())]
        let mine: [String: JSONValue] = ["payload": try payload(["due": "2026-12-20"])]
        let theirs: [String: JSONValue] = ["payload": try payload(["remind": "09:00"])]
        let outcome = RecordMerge.merge(.block, base: base, mine: mine, theirs: theirs, mineIsNewer: false)
        let merged = try JSONValue(data: try #require(SyncFields.bytes(outcome.data["payload"])))
        #expect(merged["due"] == "2026-12-20")
        #expect(merged["remind"] == "09:00")
    }

    @Test func conflictingBlockTextIsFlagged() {
        let base: [String: JSONValue] = ["text": "Meet at 5"]
        let outcome = RecordMerge.merge(.block, base: base, mine: ["text": "Meet at 6"], theirs: ["text": "Meet at 7"],
                                        mineIsNewer: false)
        #expect(outcome.conflicted)
        #expect(outcome.data["text"] == "Meet at 7")
    }

    @Test func otherFieldsGoToTheNewerSide() {
        let outcome = RecordMerge.merge(.page, base: ["icon": "a"], mine: ["icon": "b"], theirs: ["icon": "c"], mineIsNewer: true)
        #expect(outcome.data["icon"] == "b")
        #expect(!outcome.conflicted)
        let titles = RecordMerge.merge(.page, base: ["title": "Trip"], mine: ["title": "Trip 2027"], theirs: ["title": "Rome Trip"],
                                       mineIsNewer: true)
        #expect(titles.data["title"] == "Rome Trip 2027")
    }

    @Test func pushCarriesTheBase() throws {
        var record = SyncRecord(kind: .block, id: UUID(), data: ["text": "x"], modifiedAt: .now)
        #expect(record.pushJSON["base"] == nil)
        record.baseSeq = 42
        #expect(record.pushJSON["base"] == .number(42))
    }

    @Test func conflictCopyKeepsTheLosingVersionMarked() throws {
        let page = UUID()
        let date = Date(timeIntervalSince1970: 1_797_242_400)
        let due = SyncFields.bytes(try JSONValue.object(["due": "2026-12-20"]).data())
        let copy = SyncConflict.copy(of: ["text": "Meet at 6", "sortKey": "a0", "payload": due], sortKey: "a0V", page: page, at: date)
        #expect(copy["text"] == "Meet at 6")
        #expect(copy["sortKey"] == "a0V")
        #expect(copy["page"] == SyncFields.uuid(page))
        let payload = try JSONValue(data: try #require(SyncFields.bytes(copy["payload"])))
        #expect(payload["due"] == "2026-12-20")
        #expect(payload[SyncConflict.payloadKey]?["at"] == SyncFields.date(date))
    }
}
