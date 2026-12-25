import Foundation
import Testing
@testable import JotfolkCore

/// What an account keeps of its agents, from one device to another.
struct CrewNoteTests {
    private func note(at seconds: TimeInterval) -> CrewNote {
        var note = CrewNote()
        note.name = "Luna"
        note.look = "cursor/gem/violet"
        note.isJotGone = true
        note.jotDailyTokens = 500_000
        note.changedAt = Date(timeIntervalSince1970: seconds)
        return note
    }

    @Test func arrivesAsItLeft() throws {
        let agent = UUID()
        var sent = note(at: 1_800_000_000.25)
        sent.cleared[agent.uuidString] = Date(timeIntervalSince1970: 1_799_999_000.123)
        #expect(CrewNote().newer(in: [try #require(sent.record)]) == sent)
        #expect(CrewNote(data: sent.data) == sent)
    }

    @Test func theNewerOneStays() throws {
        let old = note(at: 100), new = note(at: 200)
        #expect(new.newer(in: [try #require(old.record)]) == nil)
        #expect(new.newer(in: [try #require(new.record)]) == nil)
        #expect(old.newer(in: [try #require(new.record)]) != nil)
    }

    @Test func leavesTheThreadsRecordAlone() {
        let thread = SyncRecord(kind: .conversation, id: UUID(), data: ["messages": .array([])], modifiedAt: .now)
        #expect(CrewNote().newer(in: [thread]) == nil)
    }

    @Test func forgetsUpToTheLastThingSaid() {
        let agent = UUID(), last = Date(timeIntervalSince1970: 500)
        var note = CrewNote()
        #expect(!note.isForgotten(agent, last))
        note.cleared[agent.uuidString] = last
        #expect(note.isForgotten(agent, last))
        #expect(!note.isForgotten(agent, last.addingTimeInterval(0.01)))
        #expect(!note.isForgotten(UUID(), last))
        #expect(!note.isForgotten(agent, nil))
    }
}
