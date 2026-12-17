import Foundation
import Testing
@testable import JotfolkCore

@Suite("Shared pages, live")
struct ShareChannelTests {
    private let share = UUID(uuidString: "6A0F0C1E-0000-4000-8000-0000000005A1")!
    private let page = UUID(uuidString: "6A0F0C1E-0000-4000-8000-0000000005A2")!

    @Test func joinsAndTracksTheSharesChannel() throws {
        let join = ShareChannel.join(share: share, accessToken: "jwt", device: "dev-1", ref: "7")
        #expect(join.topic == "realtime:share:6a0f0c1e-0000-4000-8000-0000000005a1")
        #expect(join.payload["config"]?["private"] == true)
        #expect(join.payload["config"]?["presence"]?["key"] == "dev-1")
        #expect(ShareChannel.share(ofTopic: join.topic) == share)
        #expect(ShareChannel.share(ofTopic: "realtime:user:abc") == nil)
        let track = ShareChannel.track(share: share, userID: "ABC", name: "Lucía", page: page, ref: "8", joinRef: "7")
        #expect(track.payload["payload"]?["user"] == "abc")
        #expect(track.payload["payload"]?["name"] == "Lucía")
        #expect(track.payload["payload"]?["page"] == "6a0f0c1e-0000-4000-8000-0000000005a2")
        #expect(ShareChannel.leave(share: share, ref: "9", joinRef: "7").event == "phx_leave")
    }

    @Test func hearsThatSharesChanged() throws {
        let message = RealtimeMessage(topic: "realtime:user:abc", event: "broadcast",
                                      payload: ["event": "shares", "payload": ["at": "now"]])
        #expect(LiveChannel.signal(of: message, joinRef: "1") == .sharesChanged)
    }

    @Test func peopleOnAPageOnceEachWithoutMe() throws {
        var roster = PresenceRoster()
        let here = page.uuidString.lowercased()
        let state = try JSONValue(data: Data("""
        {"d1":{"metas":[{"phx_ref":"a","user":"me","name":"Yo","page":"\(here)"}]},
         "d2":{"metas":[{"phx_ref":"b","user":"u2","name":"Lucía","page":"\(here)"}]},
         "d3":{"metas":[{"phx_ref":"c","user":"u2","name":"Lucía","page":"\(here)"}]},
         "d4":{"metas":[{"phx_ref":"d","user":"u3","name":"Ana","page":"\(here)"}]},
         "d5":{"metas":[{"phx_ref":"e","user":"u4","name":"Bea","page":null}]}}
        """.utf8))
        roster.replace(with: state)
        let people = SharePresence.people(in: roster, on: page, except: "ME")
        #expect(people.map(\.name) == ["Ana", "Lucía"])
        #expect(SharePresence.people(in: roster, on: share, except: "me").isEmpty)
    }

    @Test func membersPullTheSharesFeed() {
        let request = SyncAPI.pull(.jotfolk, accessToken: "tok", after: 3, share: share)
        #expect(request.url?.path == "/rest/v1/share_feed")
        #expect(SyncAPI.pull(.jotfolk, accessToken: "tok", after: 3, owner: "x").url?.path == "/rest/v1/sync_records")
    }
}
