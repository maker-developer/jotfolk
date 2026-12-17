import Foundation
import Testing
@testable import JotfolkCore

@Suite("Publishing to the web")
struct PublishingTests {
    private let config = CloudConfig(url: URL(string: "https://example.supabase.co")!, publishableKey: "key")
    private let page = UUID(uuidString: "6A0F0C1E-0000-4000-8000-0000000007B1")!

    @Test func slugsAreTwentyLowercaseHex() {
        #expect(PublishingAPI.isSlug("0123456789abcdef0123"))
        #expect(!PublishingAPI.isSlug("0123456789ABCDEF0123"))
        #expect(!PublishingAPI.isSlug("0123456789abcdef012"))
        #expect(!PublishingAPI.isSlug("../../etc/passwd0000"))
    }

    @Test func linksGoToTheSite() {
        let link = PublishingAPI.webLink(slug: "0123456789abcdef0123")
        #expect(link.absoluteString == PublishingAPI.site.absoluteString + "/p/0123456789abcdef0123")
    }

    @Test func readsPublishedPages() throws {
        let json = """
        [{"page":"\(page.uuidString.lowercased())","slug":"0123456789abcdef0123","updated_at":"2026-12-14T10:00:00.123+00:00"},
         {"page":"nope","slug":"0123456789abcdef0123"},
         {"page":"\(UUID().uuidString)","slug":"bad"}]
        """
        let pages = try PublishingAPI.pages(from: Data(json.utf8))
        #expect(pages.count == 1)
        #expect(pages[0].page == page)
        #expect(pages[0].updatedAt != nil)
    }

    @Test func readsTheSlugAnswer() {
        #expect(PublishingAPI.slug(from: Data("\"0123456789abcdef0123\"".utf8)) == "0123456789abcdef0123")
        #expect(PublishingAPI.slug(from: Data("\"../x\"".utf8)) == nil)
    }

    @Test func uploadsReplaceTheCopy() {
        let request = PublishingAPI.upload(config, accessToken: "t", slug: "0123456789abcdef0123", html: "<p>Hola</p>")
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path == "/storage/v1/object/published/0123456789abcdef0123.html")
        #expect(request.value(forHTTPHeaderField: "x-upsert") == "true")
        #expect(request.httpBody == Data("<p>Hola</p>".utf8))
        let remove = PublishingAPI.remove(config, accessToken: "t", slug: "0123456789abcdef0123")
        #expect(remove.httpMethod == "DELETE")
    }
}
