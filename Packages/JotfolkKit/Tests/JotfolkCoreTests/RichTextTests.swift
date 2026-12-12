import Foundation
import Testing
@testable import JotfolkCore

struct RichTextTests {
    @Test func togglingAddsThenRemovesAMark() {
        let bold = RichText.empty.toggling(.bold, in: 0..<4, textLength: 10)
        #expect(bold.runs == [.init(location: 0, length: 4, marks: .bold)])
        let plain = bold.toggling(.bold, in: 0..<4, textLength: 10)
        #expect(plain.isEmpty)
    }

    @Test func togglingAPartlyMarkedRangeMarksAllOfIt() {
        let partly = RichText.empty.toggling(.highlight, in: 2..<4, textLength: 10)
        let all = partly.toggling(.highlight, in: 0..<6, textLength: 10)
        #expect(all.runs == [.init(location: 0, length: 6, marks: .highlight)])
    }

    @Test func marksCombineAndSplitRuns() {
        let text = RichText.empty
            .toggling(.bold, in: 0..<6, textLength: 10)
            .toggling(.italic, in: 3..<9, textLength: 10)
        #expect(text.runs == [
            .init(location: 0, length: 3, marks: .bold),
            .init(location: 3, length: 3, marks: [.bold, .italic]),
            .init(location: 6, length: 3, marks: .italic),
        ])
        #expect(text.marks(at: 4) == [.bold, .italic])
        #expect(text.marks(at: 9) == [])
    }

    @Test func normalizingClampsToTheText() {
        let text = RichText(runs: [.init(location: 2, length: 10, marks: .bold), .init(location: 0, length: 0, marks: .italic)])
        #expect(text.normalized(textLength: 5).runs == [.init(location: 2, length: 3, marks: .bold)])
    }

    @Test func roundTripsThroughData() {
        let text = RichText.empty.toggling(.strikethrough, in: 1..<3, textLength: 4)
        #expect(RichText(data: text.data) == text)
        #expect(RichText.empty.data.isEmpty)
        #expect(RichText(data: Data("garbage".utf8)).isEmpty)
    }

    @Test func slicesAndAppendsForSplitAndMerge() {
        // "Hello world" with "lo wo" bold.
        let text = RichText.empty.toggling(.bold, in: 3..<8, textLength: 11)
        let head = text.slice(0..<5)
        let tail = text.slice(5..<11)
        #expect(head.runs == [.init(location: 3, length: 2, marks: .bold)])
        #expect(tail.runs == [.init(location: 0, length: 3, marks: .bold)])
        #expect(head.appending(tail, length: 5, otherLength: 6) == text)
    }
}
