import Foundation
import Testing
@testable import JotfolkCore

@Suite("The live channel")
struct RealtimeTests {
    private let user = "10F4F757-0000-4000-8000-000000000001"

    @Test func connectsToTheProjectsRealtime() {
        let url = LiveChannel.url(.jotfolk)
        #expect(url.absoluteString.hasPrefix("wss://xpwcibtudsdzpactqxzl.supabase.co/realtime/v1/websocket?apikey=sb_publishable_"))
        #expect(url.absoluteString.hasSuffix("&vsn=1.0.0"))
    }

    @Test func joinsThePrivateChannelOfTheAccount() throws {
        let join = LiveChannel.join(userID: user, accessToken: "jwt", device: "dev-1", ref: "1")
        #expect(join.topic == "realtime:user:10f4f757-0000-4000-8000-000000000001")
        #expect(join.event == "phx_join")
        #expect(join.payload["config"]?["private"] == true)
        #expect(join.payload["config"]?["presence"]?["key"] == "dev-1")
        #expect(join.payload["access_token"] == "jwt")
        let back = try #require(RealtimeMessage(text: join.text))
        #expect(back == join)
    }

    @Test func tracksThePageShown() {
        let page = UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000101")!
        let track = LiveChannel.track(userID: user, kind: "iPad", page: page, ref: "4", joinRef: "1")
        #expect(track.event == "presence")
        #expect(track.payload["event"] == "track")
        #expect(track.payload["payload"]?["kind"] == "iPad")
        #expect(track.payload["payload"]?["page"] == "6a0f0c1e-0000-4000-8000-000000000101")
        #expect(LiveChannel.track(userID: user, kind: "Mac", page: nil, ref: "5", joinRef: "1").payload["payload"]?["page"] == .null)
    }

    @Test func readsWhatTheServerSays() {
        func signal(_ text: String, joinRef: String? = "1") -> LiveChannel.Signal {
            LiveChannel.signal(of: RealtimeMessage(text: text)!, joinRef: joinRef)
        }
        #expect(signal(#"{"topic":"realtime:user:a","event":"phx_reply","payload":{"status":"ok","response":{}},"ref":"1","join_ref":"1"}"#) == .joined)
        #expect(signal(#"{"topic":"phoenix","event":"phx_reply","payload":{"status":"ok","response":{}},"ref":"7"}"#) == .other)
        #expect(signal(#"{"topic":"realtime:user:a","event":"phx_reply","payload":{"status":"error","response":{"reason":"InvalidJWTExpiration: Token has expired 300 seconds ago"}},"ref":"1","join_ref":"1"}"#)
            == .refused(reason: "InvalidJWTExpiration: Token has expired 300 seconds ago", expired: true))
        #expect(signal(#"{"topic":"realtime:user:a","event":"broadcast","payload":{"event":"changed","type":"broadcast","payload":{"device":"dev-2"}},"ref":null}"#)
            == .changed(device: "dev-2"))
        #expect(signal(#"{"topic":"realtime:user:a","event":"phx_close","payload":{},"ref":"1"}"#) == .closed)
        #expect(signal(#"{"topic":"realtime:user:a","event":"system","payload":{"status":"error","message":"Token has expired"},"ref":null}"#) == .closed)
        #expect(signal(#"{"topic":"realtime:user:a","event":"system","payload":{"status":"ok","message":"Subscribed"},"ref":null}"#) == .other)
    }

    @Test func hearsWhereAnAgentIsWorking() throws {
        let agent = try #require(UUID(uuidString: "0B5C8A8E-6D1F-4A51-9A4D-1D2A3B4C5D6E"))
        let run = try #require(UUID(uuidString: "1B5C8A8E-6D1F-4A51-9A4D-1D2A3B4C5D6E"))
        func signal(_ payload: String) throws -> LiveChannel.Signal {
            let text = #"{"topic":"realtime:user:a","event":"broadcast","payload":{"event":"agent","type":"broadcast","payload":\#(payload)},"ref":null}"#
            return LiveChannel.signal(of: try #require(RealtimeMessage(text: text)), joinRef: "1")
        }
        let ids = #""agent":"\#(agent.uuidString.lowercased())","run":"\#(run.uuidString.lowercased())""#
        #expect(try signal("{\(ids),\"step\":9,\"kind\":\"going\",\"tool\":\"read_page\",\"place\":{\"in\":\"page\",\"page\":\"\(run.uuidString)\"},\"status\":\"running\"}")
            == .agent(AgentSignal(agent: agent, run: run, step: 9, kind: .going, tool: "read_page", place: .page(run), status: .running)))
        // Only the run changed.
        #expect(try signal("{\(ids),\"step\":null,\"kind\":null,\"tool\":null,\"place\":null,\"status\":\"done\"}")
            == .agent(AgentSignal(agent: agent, run: run, status: .done)))
        // What a newer server says that this app doesn't know is left out.
        #expect(try signal("{\(ids),\"kind\":\"dancing\",\"place\":{\"in\":\"the moon\"},\"status\":\"asleep\",\"mood\":1}")
            == .agent(AgentSignal(agent: agent, run: run)))
        #expect(try signal(#"{"agent":"nobody"}"#) == .other)
        #expect(try signal("null") == .other)
    }

    @Test func followsWhoIsHere() throws {
        var roster = PresenceRoster()
        let state = try JSONValue(data: Data("""
        {"dev-1":{"metas":[{"phx_ref":"a","kind":"iPhone","page":null}]},
         "dev-2":{"metas":[{"phx_ref":"b","kind":"iPad","page":"p1"}]}}
        """.utf8))
        roster.replace(with: state)
        #expect(roster.devices(except: "dev-1").map(\.key) == ["dev-2"])
        #expect(roster.devices(except: "dev-1").first?.meta["page"] == "p1")

        // The iPad opens another page: its new entry comes, the old one goes.
        roster.apply(diff: try JSONValue(data: Data("""
        {"joins":{"dev-2":{"metas":[{"phx_ref":"c","kind":"iPad","page":"p2"}]}},
         "leaves":{"dev-2":{"metas":[{"phx_ref":"b"}]}}}
        """.utf8)))
        #expect(roster.devices(except: "dev-1").first?.meta["page"] == "p2")

        // The iPad leaves.
        roster.apply(diff: try JSONValue(data: Data(#"{"joins":{},"leaves":{"dev-2":{"metas":[{"phx_ref":"c"}]}}}"#.utf8)))
        #expect(roster.devices(except: "dev-1").isEmpty)
        #expect(roster.devices().map(\.key) == ["dev-1"])
    }
}
