import Foundation
import Testing
@testable import JotfolkCore

/// Line-by-line differences and restore points, as the review and the history show them.
struct LineDiffTests {
    @Test func findsTheChangedLinesWithTheirNumbers() {
        let old = "a\nb\nc\nd\ne\n"
        let new = "a\nb\nC\nd\ne\nf\n"
        let diff = LineDiff(old: old, new: new, context: 1)
        #expect(diff.added == 2)
        #expect(diff.removed == 1)
        #expect(diff.hunks.count == 1)
        let lines = diff.hunks[0].lines
        let removed = lines.first { $0.kind == .removed }
        #expect(removed?.text == "c")
        #expect(removed?.oldNumber == 3)
        let added = lines.filter { $0.kind == .added }.map(\.text)
        #expect(added == ["C", "f"])
        // Removals come before what replaces them.
        let order = lines.map(\.kind)
        #expect(order.firstIndex(of: .removed)! < order.firstIndex(of: .added)!)
    }

    @Test func farApartChangesMakeSeparateHunks() {
        let old = (1...30).map(String.init).joined(separator: "\n")
        var lines = (1...30).map(String.init)
        lines[1] = "two"
        lines[27] = "twenty-eight"
        let diff = LineDiff(old: old, new: lines.joined(separator: "\n"))
        #expect(diff.hunks.count == 2)
        #expect(diff.hunks[0].header == "@@ -1,5 +1,5 @@")
        #expect(diff.unified(oldName: "a", newName: "b").contains("+twenty-eight"))
    }

    @Test func identicalTextsHaveNoChanges() {
        #expect(LineDiff(old: "x\ny", new: "x\ny\n").isEmpty)
        #expect(LineDiff(old: "", new: "").hunks.isEmpty)
        let fromNothing = LineDiff(old: "", new: "one\ntwo")
        #expect(fromNothing.added == 2 && fromNothing.removed == 0)
    }

    @Test func projectChangesAreAddedRemovedOrModified() {
        let before = ["a.swift": "let a = 1", "b.swift": "let b = 2", "README.md": "# Hola"]
        let after = ["a.swift": "let a = 10", "c.swift": "let c = 3", "README.md": "# Hola"]
        let changes = ProjectFileChange.between(before, after)
        #expect(changes.map(\.path) == ["a.swift", "b.swift", "c.swift"])
        #expect(changes.map(\.kind) == [.modified, .removed, .added])
        #expect(changes.linesAdded == 2)
        #expect(changes.linesRemoved == 2)
    }

    @Test func restorePointsSkipRepeatsAndKeepTheNewest() {
        let one = ProjectSnapshot(date: Date(timeIntervalSince1970: 1), label: "1", origin: .manual, files: ["a": "1"])
        let same = ProjectSnapshot(date: Date(timeIntervalSince1970: 2), label: "2", origin: .assistant, files: ["a": "1"])
        var list = ProjectSnapshot.adding(one, to: [])
        list = ProjectSnapshot.adding(same, to: list)
        #expect(list.count == 1)
        for index in 0..<(ProjectSnapshot.limit + 5) {
            let point = ProjectSnapshot(date: Date(timeIntervalSince1970: Double(10 + index)), label: "\(index)", origin: .assistant, files: ["a": "\(index)"])
            list = ProjectSnapshot.adding(point, to: list)
        }
        #expect(list.count == ProjectSnapshot.limit)
        #expect(list.first?.label == "\(ProjectSnapshot.limit + 4)")
    }
}
