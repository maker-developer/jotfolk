import Foundation
import Testing
@testable import JotfolkCore

@Suite("Comments and mentions")
struct CommentsTests {
    private let page = UUID(uuidString: "6A0F0C1E-0000-4000-8000-0000000005A2")!

    private func comment(_ minute: Int, parent: UUID? = nil, resolved: Bool = false, deleted: Bool = false) -> PageComment {
        PageComment(page: page, parent: parent, authorID: "a", authorName: "Ana", body: "c\(minute)",
                    resolvedAt: resolved ? Date(timeIntervalSince1970: 9_000) : nil,
                    createdAt: Date(timeIntervalSince1970: Double(minute) * 60), deleted: deleted)
    }

    @Test func groupsThreadsOpenFirst() {
        let resolved = comment(1, resolved: true)
        let open = comment(2)
        let answer = comment(5, parent: open.id)
        let earlier = comment(3, parent: open.id)
        let orphan = comment(4, parent: UUID())
        let gone = comment(6, deleted: true)
        let goneWithAnswer = comment(7, deleted: true)
        let kept = comment(8, parent: goneWithAnswer.id)
        let threads = CommentThread.threads([resolved, open, answer, earlier, orphan, gone, goneWithAnswer, kept])
        #expect(threads.map(\.id) == [open.id, goneWithAnswer.id, resolved.id])
        #expect(threads[0].replies.map(\.id) == [earlier.id, answer.id])
        #expect(threads[0].lastActivity == answer.createdAt)
        #expect(threads[2].isResolved)
    }

    @Test func readsCommentsAndActivity() throws {
        let rows = """
        [{"id":"6a0f0c1e-0000-4000-8000-000000000c01","page":"6a0f0c1e-0000-4000-8000-0000000005a2","block":null,"quote":"",
          "parent":null,"author_id":"AAAA","author_name":"Lucía","body":"Hola @Ana","mentions":["BBBB"],
          "resolved_at":null,"created_at":"2026-12-14T10:00:00+00:00","edited_at":null,"deleted":false}]
        """
        let comments = try CommentsAPI.comments(from: Data(rows.utf8))
        #expect(comments.count == 1)
        #expect(comments[0].authorID == "aaaa" && comments[0].mentions == ["bbbb"] && comments[0].body == "Hola @Ana")
        let activity = """
        [{"id":"6a0f0c1e-0000-4000-8000-000000000a01","kind":"mention","comment_id":"6a0f0c1e-0000-4000-8000-000000000c01",
          "page":"6a0f0c1e-0000-4000-8000-0000000005a2","page_title":"Anatomía","actor_name":"Lucía","excerpt":"Hola",
          "created_at":"2026-12-14T10:00:00+00:00","read_at":null},
         {"id":"x","kind":"mention"}]
        """
        let items = try CommentsAPI.activity(from: Data(activity.utf8))
        #expect(items.count == 1 && items[0].kind == .mention && items[0].isUnread && items[0].pageTitle == "Anatomía")
    }

    /// An assignment has no comment; any other kind without one is skipped.
    @Test func readsAssignments() throws {
        let activity = """
        [{"id":"6a0f0c1e-0000-4000-8000-000000000a02","kind":"assigned","comment_id":null,
          "page":"6a0f0c1e-0000-4000-8000-0000000005a3","page_title":"Logo cliente","actor_name":"Luis","excerpt":"Encargos",
          "created_at":"2026-12-14T10:00:00+00:00","read_at":null},
         {"id":"6a0f0c1e-0000-4000-8000-000000000a03","kind":"reply","comment_id":null,
          "page":"6a0f0c1e-0000-4000-8000-0000000005a3","created_at":"2026-12-14T10:00:00+00:00"}]
        """
        let items = try CommentsAPI.activity(from: Data(activity.utf8))
        #expect(items.count == 1)
        #expect(items[0].kind == .assigned && items[0].comment == nil && items[0].excerpt == "Encargos")
        let request = CommentsAPI.assign(.jotfolk, accessToken: "t", share: page, row: page, rowTitle: "Logo",
                                         databaseTitle: "Encargos", people: ["ABC"])
        #expect(request.url?.path == "/rest/v1/rpc/assign_notify")
        let body = try JSONValue(data: try #require(request.httpBody))
        #expect(body["p_people"] == ["abc"] && body["p_row_title"] == "Logo" && body["p_database_title"] == "Encargos")
    }

    @Test func addsWithMentions() throws {
        let request = CommentsAPI.add(.jotfolk, accessToken: "t", share: nil, page: page, pageTitle: "P", block: nil, quote: "",
                                      parent: nil, body: "Hola", mentions: ["ABC"])
        #expect(request.url?.path == "/rest/v1/rpc/comment_add")
        let body = try JSONValue(data: try #require(request.httpBody))
        #expect(body["p_share"] == .null && body["p_mentions"] == ["abc"] && body["p_body"] == "Hola")
        #expect(try JSONValue(data: try #require(CommentsAPI.markRead(.jotfolk, accessToken: "t", ids: nil).httpBody))["p_ids"] == .null)
    }

    @Test func countsOpenThreadsByPage() {
        let other = UUID()
        let data = Data(#"[{"page":"\#(page.uuidString)"},{"page":"\#(page.uuidString)"},{"page":"\#(other.uuidString)"}]"#.utf8)
        let counts = CommentsAPI.counts(from: data)
        #expect(counts[page] == 2 && counts[other] == 1)
    }

    @Test func mentionsBeingTyped() {
        #expect(Mentions.typing(in: "Hola @") == "")
        #expect(Mentions.typing(in: "Hola @Lu") == "Lu")
        #expect(Mentions.typing(in: "@Lucía Pé") == "Lucía Pé")
        #expect(Mentions.typing(in: "correo@ejemplo") == nil)
        #expect(Mentions.typing(in: "Sin arroba") == nil)
        #expect(Mentions.typing(in: "@Lucía Pérez dijo algo") == nil)
        #expect(Mentions.complete("Mira esto @Lu", with: "Lucía") == "Mira esto @Lucía ")
        #expect(Mentions.named(in: "Hola @Lucía y @Ana", picked: ["u1": "Lucía", "u2": "Bea", "u3": "Ana"]) == ["u1", "u3"])
    }

    @Test func matchesNamesByWordStartIgnoringAccents() {
        let people = ["Lucía Pérez", "Ana Luz", "Bea"]
        #expect(Mentions.matches("lu", in: people, name: { $0 }) == ["Lucía Pérez", "Ana Luz"])
        #expect(Mentions.matches("pere", in: people, name: { $0 }) == ["Lucía Pérez"])
        #expect(Mentions.matches("", in: people, name: { $0 }).count == 3)
    }

    @Test func hearsCommentsAndActivity() {
        let changed = RealtimeMessage(topic: "realtime:share:x", event: "broadcast",
                                      payload: ["event": "comments", "payload": ["page": .string(page.uuidString.lowercased())]])
        #expect(LiveChannel.signal(of: changed, joinRef: nil) == .comments(page: page))
        let activity = RealtimeMessage(topic: "realtime:user:x", event: "broadcast", payload: ["event": "activity", "payload": [:]])
        #expect(LiveChannel.signal(of: activity, joinRef: nil) == .activity)
    }
}
