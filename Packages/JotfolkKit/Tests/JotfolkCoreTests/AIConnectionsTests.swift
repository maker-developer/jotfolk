import Foundation
import Testing
@testable import JotfolkCore

@Suite("Connect AI links")
struct AIConnectionsTests {
    private let config = CloudConfig(url: URL(string: "https://example.supabase.co")!, publishableKey: "key")
    private let key = String(repeating: "ab12", count: 16)

    @Test func linksAreOnlyMadeOfKeys() {
        #expect(AIConnectionsAPI.link(key: key)?.absoluteString == "https://jotfolk-web.flow-api.workers.dev/mcp/\(key)")
        #expect(AIConnectionsAPI.link(key: "short") == nil)
        #expect(AIConnectionsAPI.link(key: key.uppercased()) == nil)
        #expect(AIConnectionsAPI.link(key: String(key.dropLast()) + "/") == nil)
    }

    @Test func aNewLinkComesBackWithItsKeyOnce() throws {
        let data = Data(#"{"id":"6a0f0c1e-0000-4000-8000-000000000001","key":"\#(key)"}"#.utf8)
        let made = try AIConnectionsAPI.created(from: data)
        #expect(made.id == UUID(uuidString: "6A0F0C1E-0000-4000-8000-000000000001"))
        #expect(made.link.lastPathComponent == key)
        #expect(throws: SyncFailure.self) { try AIConnectionsAPI.created(from: Data(#"{"id":"x"}"#.utf8)) }
    }

    @Test func theListReadsPostgresTimes() throws {
        let data = Data("""
        [{"id":"6a0f0c1e-0000-4000-8000-000000000001","name":"Claude","hint":"ab12","created_at":"2026-12-15T10:00:00.123456+00:00","last_used_at":null},
         {"id":"6a0f0c1e-0000-4000-8000-000000000002","name":"ChatGPT","hint":"cd34","created_at":"2026-12-14T09:30:00+00:00","last_used_at":"2026-12-15T11:00:00.5+00:00","can_write":true},
         {"id":"nope","name":"x","created_at":"2026-12-14T09:30:00+00:00"}]
        """.utf8)
        let list = try AIConnectionsAPI.connections(from: data)
        #expect(list.map(\.name) == ["Claude", "ChatGPT"])
        #expect(list[0].lastUsedAt == nil)
        #expect(list.map(\.canWrite) == [false, true])
        #expect(abs(list[0].createdAt.timeIntervalSince1970 - 1797328800.123) < 0.01)
        #expect(abs((list[1].lastUsedAt?.timeIntervalSince1970 ?? 0) - 1797332400.5) < 0.01)
    }

    @Test func requestsNeverAskForTheHash() throws {
        let list = AIConnectionsAPI.list(config, accessToken: "t")
        #expect(list.url?.absoluteString.contains("key_hash") == false)
        #expect(list.url?.absoluteString.contains("select=id,name,hint,created_at,last_used_at") == true)
        let create = AIConnectionsAPI.create(config, accessToken: "t", name: "Claude")
        #expect(create.url?.lastPathComponent == "mcp_key_create")
        #expect(create.httpMethod == "POST")
        let body = try JSONValue(data: create.httpBody ?? Data())
        #expect(body["p_write"]?.boolValue == false)
        let editing = try JSONValue(data: AIConnectionsAPI.create(config, accessToken: "t", name: "Claude", canWrite: true).httpBody ?? Data())
        #expect(editing["p_write"]?.boolValue == true)
    }

    @Test func pageLinksOpenPages() {
        let id = UUID()
        #expect(AIConnectionsAPI.pageID(in: URL(string: "jotfolk://page/\(id.uuidString.lowercased())")!) == id)
        #expect(AIConnectionsAPI.pageID(in: URL(string: "jotfolk://share/abc")!) == nil)
        #expect(AIConnectionsAPI.pageID(in: URL(string: "https://x.com/page/\(id)")!) == nil)
    }
}
