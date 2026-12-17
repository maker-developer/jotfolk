import Foundation
import Testing
@testable import JotfolkCore

@Suite("Sharing")
struct SharingTests {
    private let config = CloudConfig.jotfolk
    private let share = UUID(uuidString: "6A0F0C1E-0000-4000-8000-0000000005A1")!
    private let root = UUID(uuidString: "6A0F0C1E-0000-4000-8000-0000000005A2")!

    @Test func rolesOrderAndEditing() {
        #expect(ShareRole.viewer < .commenter && ShareRole.commenter < .editor && ShareRole.editor < .owner)
        #expect(ShareRole.editor.canEdit && ShareRole.owner.canEdit)
        #expect(!ShareRole.viewer.canEdit && !ShareRole.commenter.canEdit)
        #expect(ShareRole.given == [.viewer, .commenter, .editor])
    }

    @Test func adminsLookAfterPeopleButNotAdmins() {
        #expect(ShareRole.editor < .admin && ShareRole.admin < .owner)
        #expect(ShareRole.admin.canEdit && ShareRole.admin.canManage)
        #expect(!ShareRole.editor.canManage && ShareRole.owner.canManage)
        #expect(ShareRole.owner.gives == [.viewer, .commenter, .editor, .admin])
        #expect(ShareRole.admin.gives == [.viewer, .commenter, .editor])
        #expect(ShareRole.editor.gives.isEmpty)
        #expect(ShareRole.owner.canChange(.admin) && !ShareRole.owner.canChange(.owner))
        #expect(ShareRole.admin.canChange(.editor) && !ShareRole.admin.canChange(.admin) && !ShareRole.admin.canChange(.owner))
        #expect(!ShareRole.editor.canChange(.viewer))
        #expect(ShareRole(rawValue: "admin") == .admin)
    }

    @Test func readsMyShares() throws {
        let body = """
        [{"id":"6a0f0c1e-0000-4000-8000-0000000005a1","root_page":"6a0f0c1e-0000-4000-8000-0000000005a2","title":"Anatomía",
          "owner_id":"AAAA0000-0000-4000-8000-000000000001","owner_name":"Lucía","role":"editor","people":3,
          "link_token":null,"link_role":null},
         {"id":"nope","root_page":"6a0f0c1e-0000-4000-8000-0000000005a2","owner_id":"x","role":"editor"},
         {"id":"6a0f0c1e-0000-4000-8000-0000000005a3","root_page":"6a0f0c1e-0000-4000-8000-0000000005a4","title":"Plan",
          "owner_id":"bbbb","owner_name":"Yo","role":"owner","people":0,"link_token":"abc123","link_role":"viewer"}]
        """
        let shares = try SharingAPI.shares(from: Data(body.utf8))
        #expect(shares.count == 2)
        #expect(shares[0].id == share && shares[0].rootPage == root)
        #expect(shares[0].ownerID == "aaaa0000-0000-4000-8000-000000000001")
        #expect(shares[0].role == .editor && shares[0].people == 3 && !shares[0].isMine)
        #expect(shares[0].linkToken == nil && shares[0].linkRole == nil)
        #expect(shares[1].isMine && shares[1].linkToken == "abc123" && shares[1].linkRole == .viewer)
    }

    @Test func readsPeople() throws {
        let body = """
        [{"user_id":"AAAA","name":"Lucía","email":"lucia@example.com","role":"owner","pending":false},
         {"user_id":null,"name":"ana@example.com","email":"ana@example.com","role":"viewer","pending":true}]
        """
        let people = try SharingAPI.people(from: Data(body.utf8))
        #expect(people.count == 2)
        #expect(people[0].userID == "aaaa" && people[0].role == .owner && !people[0].pending)
        #expect(people[1].userID == nil && people[1].pending && people[1].id == "invite:ana@example.com")
    }

    @Test func invitesWithEmailAndRole() throws {
        let request = SharingAPI.invite(config, accessToken: "tok", share: share, email: "ana@example.com", role: .editor)
        #expect(request.url?.absoluteString == "https://xpwcibtudsdzpactqxzl.supabase.co/rest/v1/rpc/share_invite")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
        let body = try JSONValue(data: try #require(request.httpBody))
        #expect(body["p_share"] == "6a0f0c1e-0000-4000-8000-0000000005a1")
        #expect(body["p_email"] == "ana@example.com")
        #expect(body["p_role"] == "editor")
        #expect(SharingAPI.inviteOutcome(from: Data("\"invited\"".utf8)) == .invited)
        #expect(SharingAPI.inviteOutcome(from: Data("\"added\"".utf8)) == .added)
    }

    @Test func linkOffSendsNull() throws {
        let request = SharingAPI.setLink(config, accessToken: "tok", share: share, role: nil)
        let body = try JSONValue(data: try #require(request.httpBody))
        #expect(body["p_role"] == .null)
        #expect(SharingAPI.token(from: Data("\"abc\"".utf8)) == "abc")
        #expect(SharingAPI.token(from: Data("null".utf8)) == nil)
    }

    @Test func readsTokensFromLinks() throws {
        #expect(SharingAPI.token(in: try #require(URL(string: "jotfolk://share/abc123DEF"))) == "abc123DEF")
        let web = SharingAPI.webLink(config, token: "f00d")
        #expect(web.absoluteString == "https://xpwcibtudsdzpactqxzl.supabase.co/functions/v1/share-link?t=f00d")
        #expect(SharingAPI.token(in: web) == "f00d")
        #expect(SharingAPI.token(in: try #require(URL(string: "jotfolk://share/abc-1"))) == nil)
        #expect(SharingAPI.token(in: try #require(URL(string: "jotfolk://page/abc"))) == nil)
        #expect(SharingAPI.token(in: try #require(URL(string: "jotfolk://share/"))) == nil)
    }

    @Test func readsJoin() {
        let body = #"[{"share_id":"6a0f0c1e-0000-4000-8000-0000000005a1","root_page":"6a0f0c1e-0000-4000-8000-0000000005a2"}]"#
        let joined = SharingAPI.joined(from: Data(body.utf8))
        #expect(joined?.share == share && joined?.root == root)
        #expect(SharingAPI.joined(from: Data("[]".utf8)) == nil)
    }

    @Test func pushesAndPullsByShare() throws {
        let push = SyncAPI.push(config, accessToken: "tok", records: [], device: "d", share: share)
        #expect(try JSONValue(data: try #require(push.httpBody))["share"] == "6a0f0c1e-0000-4000-8000-0000000005a1")
        let own = SyncAPI.pull(config, accessToken: "tok", after: 5, owner: "ABCD")
        #expect(own.url?.query?.hasSuffix("&user_id=eq.abcd") == true)
        let shared = SyncAPI.pull(config, accessToken: "tok", after: 0, share: share)
        #expect(shared.url?.query?.hasSuffix("&share_id=eq.6a0f0c1e-0000-4000-8000-0000000005a1") == true)
    }

    @Test func splitsRecordsByShare() {
        let mine = SyncRecord(kind: .page, id: UUID(), modifiedAt: .now)
        let edited = SyncRecord(kind: .block, id: UUID(), modifiedAt: .now)
        let viewed = SyncRecord(kind: .block, id: UUID(), modifiedAt: .now)
        let chat = SyncRecord(kind: .conversation, id: UUID(), modifiedAt: .now)
        let other = UUID()
        let groups = ShareRouting.split(
            [mine, edited, viewed, chat],
            share: { $0.id == edited.id ? self.share : $0.id == viewed.id || $0.id == chat.id ? other : nil },
            canEdit: { $0 == self.share }
        )
        #expect(groups.count == 2)
        #expect(groups[0].share == nil && groups[0].records.map(\.id) == [mine.id, chat.id])
        #expect(groups[1].share == share && groups[1].records.map(\.id) == [edited.id])
    }

    @Test func memberKeepsTheOwnersPlacement() {
        let base: [String: JSONValue] = ["title": "Viejo", "parent": "p-1", "sortKey": "a0", "favorite": true]
        let mine: [String: JSONValue] = ["title": "Nuevo", "parent": .null, "sortKey": "zz", "favorite": false]
        let kept = ShareRouting.keepingPlacement(mine, base: base)
        #expect(kept["title"] == "Nuevo")
        #expect(kept["parent"] == "p-1" && kept["sortKey"] == "a0" && kept["favorite"] == true)
        let fresh = ShareRouting.keepingPlacement(mine, base: nil)
        #expect(fresh["parent"] == .null && fresh["favorite"] == false)
    }
}
