import Foundation
import Observation
import JotfolkCore
import JotfolkData

/// The account's pages published to the web: which ones, and their copies kept up to date. A
/// published page's copy is made again a few seconds after it changes.
@MainActor
@Observable
final class PublishStore {
    /// Slugs by page, as the server last said.
    private(set) var slugs: [UUID: String] = [:]

    private var loadedAt: Date?
    /// Whether the server has said which there are.
    var isLoaded: Bool { loadedAt != nil }
    @ObservationIgnored private var updates: [UUID: Task<Void, Never>] = [:]

    /// How long after a change the copy is made again, so a burst of typing is one update.
    private static let settle: Duration = .seconds(4)

    enum Failure: LocalizedError {
        case tooBig

        var errorDescription: String? {
            String(localized: "This page is too big to publish. Remove a few photos and try again.")
        }
    }

    func link(of page: UUID) -> URL? {
        slugs[page].map(PublishingAPI.webLink(slug:))
    }

    func refresh(force: Bool = false) async {
        guard CloudAccount.shared.isSignedIn else { return }
        if !force, let loadedAt, Date().timeIntervalSince(loadedAt) < 300 { return }
        guard let data = try? await SharingClient.send({ PublishingAPI.mine($0, accessToken: $1) }),
              let pages = try? PublishingAPI.pages(from: data)
        else { return }
        loadedAt = Date()
        let new = Dictionary(pages.map { ($0.page, $0.slug) }, uniquingKeysWith: { first, _ in first })
        if new != slugs { slugs = new }
    }

    /// Publishes the page (or makes its copy again) and answers its link.
    @discardableResult
    func publish(_ page: Page, repository: PageRepository) async throws -> URL {
        let html = PageExport.exporter(for: page, repository: repository).bodyHTML
        guard html.utf8.count <= PublishingAPI.maxBytes else { throw Failure.tooBig }
        let title = page.displayTitle
        let id = page.uuid
        let data = try await SharingClient.send { PublishingAPI.publish($0, accessToken: $1, page: id, title: title) }
        guard let slug = PublishingAPI.slug(from: data) else { throw SyncFailure.server(200, "Unexpected answer.") }
        _ = try await SharingClient.send { PublishingAPI.upload($0, accessToken: $1, slug: slug, html: html) }
        if slugs[id] != slug { slugs[id] = slug }
        return PublishingAPI.webLink(slug: slug)
    }

    /// Takes the page off the web: its link then says it isn't published.
    func unpublish(_ page: UUID) async throws {
        updates[page]?.cancel()
        updates[page] = nil
        if let slug = slugs[page] {
            // The copy goes before the page's name does: without its name nobody could take it
            // away, and its link would go on opening it. One that's already gone is fine.
            do {
                _ = try await SharingClient.send { PublishingAPI.remove($0, accessToken: $1, slug: slug) }
            } catch SyncFailure.server(let code, _) where code == 400 || code == 404 {}
        }
        _ = try await SharingClient.send { PublishingAPI.stop($0, accessToken: $1, page: page) }
        slugs[page] = nil
    }

    /// What a published copy carries: 2 added the cover. A page published before is made again
    /// once, the next time it is opened.
    private static let format = 2
    private static let formatKey = "publishedCopies.format\(format)"

    /// Makes a published page's copy again if it was made before the current format.
    func renewIfOld(_ page: Page, repository: PageRepository) {
        let id = page.uuid
        guard slugs[id] != nil else { return }
        var renewed = Set(UserDefaults.standard.stringArray(forKey: Self.formatKey) ?? [])
        guard !renewed.contains(id.uuidString) else { return }
        Task { [weak self] in
            guard let self, (try? await publish(page, repository: repository)) != nil else { return }
            renewed.insert(id.uuidString)
            UserDefaults.standard.set(Array(renewed), forKey: Self.formatKey)
        }
    }

    /// A page changed: if it's published, its copy is made again soon (or, in the trash, it
    /// comes off the web).
    func pageChanged(_ page: Page, repository: PageRepository) {
        let id = page.uuid
        guard slugs[id] != nil else { return }
        updates[id]?.cancel()
        updates[id] = Task { [weak self] in
            try? await Task.sleep(for: Self.settle)
            guard !Task.isCancelled, let self else { return }
            updates[id] = nil
            if page.isDeleted || page.trashedAt != nil {
                try? await unpublish(id)
            } else {
                _ = try? await publish(page, repository: repository)
            }
        }
    }
}
