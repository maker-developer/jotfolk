#if os(iOS)
import CoreSpotlight
import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The person's pages in the search of their iPhone or iPad: by their name, or by anything written in
/// them, each with its face. What's kept for it stays on this device, is of the account that's open and
/// of no other, and goes with it.
///
/// Only what has changed since the last time is read again: when the account opens and when the app is
/// left, which is when somebody could be about to search.
@MainActor
final class PhoneSearch {
    static let shared = PhoneSearch()
    /// Whether they're there at all (Account › Privacy and the Web). It's of the device, as its search is.
    static let key = "jotfolk.search.phone"
    private static let domain = "pages"

    /// A page as it's written down for the search, read away from the screen.
    private struct Entry: Sendable {
        let id: UUID
        let title: String
        let text: String
        /// Where it is, from the top.
        let path: [String]
        let created: Date
        let edited: Date
        let isFavorite: Bool
        let look: String
        let stamp: String
    }

    /// What's in the search already, and whose it is.
    private struct Kept: Codable {
        var owner: String
        var stamps: [UUID: String] = [:]
    }

    private let index = CSSearchableIndex(name: "Pages", protectionClass: .completeUntilFirstUserAuthentication)
    /// One thing at a time and in order, so nothing is written down after it was to be forgotten.
    private var last: Task<Void, Never>?
    private var faces: [String: Data] = [:]

    private static let file = URL.cachesDirectory.appendingPathComponent("Phone Search.json")
    /// Longer pages are found by how they begin.
    nonisolated private static let longest = 40_000

    var isOn: Bool { UserDefaults.standard.object(forKey: Self.key) as? Bool ?? true }

    // MARK: Keeping it up to date

    func refresh() {
        guard CSSearchableIndex.isIndexingAvailable() else { return }
        guard isOn, let space = AccountSpaces.shared.current else { return forget() }
        let context = space.container.mainContext
        if context.hasChanges { try? context.save() }
        // A moment more, when it's because the app is being left.
        var stay = UIBackgroundTaskIdentifier.invalid
        let end = { if stay != .invalid { UIApplication.shared.endBackgroundTask(stay); stay = .invalid } }
        let before = last
        let work = Task {
            await before?.value
            await write(space)
            end()
        }
        last = work
        stay = UIApplication.shared.beginBackgroundTask { MainActor.assumeIsolated { work.cancel(); end() } }
    }

    /// Nothing of theirs is found any more.
    func forget() {
        let before = last
        before?.cancel()
        last = Task {
            await before?.value
            guard FileManager.default.fileExists(atPath: Self.file.path) else { return }
            try? await index.deleteAllSearchableItems()
            try? FileManager.default.removeItem(at: Self.file)
        }
    }

    private func write(_ space: AccountSpace) async {
        var kept = (try? JSONDecoder().decode(Kept.self, from: Data(contentsOf: Self.file))) ?? Kept(owner: "")
        // Someone else's, or no word of what's there.
        if kept.owner != space.userID {
            try? await index.deleteAllSearchableItems()
            kept = Kept(owner: space.userID)
        }
        let container = space.container
        let all = await Task.detached(priority: .utility) { Self.read(container) }.value
        func isStill() -> Bool { !Task.isCancelled && AccountSpaces.shared.current === space }
        guard isStill() else { return }

        let here = Set(all.map(\.id)), gone = kept.stamps.keys.filter { !here.contains($0) }
        if !gone.isEmpty {
            guard (try? await index.deleteSearchableItems(withIdentifiers: gone.map(\.uuidString))) != nil else { return }
            for id in gone { kept.stamps[id] = nil }
            Self.keep(kept)
        }
        let new = all.filter { kept.stamps[$0.id] != $0.stamp }
        let repository = PageRepository(context: container.mainContext)
        for start in stride(from: 0, to: new.count, by: 40) {
            guard isStill() else { return }
            let some = new[start..<min(start + 40, new.count)]
            let items = some.map { entry in item(entry, face: face(entry, repository)) }
            guard (try? await index.indexSearchableItems(items)) != nil else { return }
            for entry in some { kept.stamps[entry.id] = entry.stamp }
            Self.keep(kept)
        }
        if kept.stamps.isEmpty { Self.keep(kept) }
    }

    private static func keep(_ kept: Kept) { try? JSONEncoder().encode(kept).write(to: file, options: .atomic) }

    // MARK: A page, as it's found

    nonisolated private static func read(_ container: ModelContainer) -> [Entry] {
        let context = ModelContext(container)
        let pages = (try? context.fetch(FetchDescriptor<Page>(predicate: #Predicate { $0.trashedAt == nil && !$0.isTemplate }))) ?? []
        return pages.compactMap { page in
            let title = page.title.trimmingCharacters(in: .whitespacesAndNewlines), text = String(page.plainTextCache.prefix(longest))
            guard !title.isEmpty || !text.isEmpty else { return nil }
            var path: [String] = [], next = page.parent ?? page.rowOf?.hostPage, isThere = page.kind != .row || page.rowOf?.hostPage != nil
            while let above = next, path.count < 40 {
                if above.trashedAt != nil { isThere = false }
                if !above.title.isEmpty { path.insert(above.title, at: 0) }
                next = above.parent ?? above.rowOf?.hostPage
            }
            guard isThere else { return nil }
            let look = "\(page.kindRaw)|\(page.icon ?? "")|\(page.icon == nil ? page.uuid.uuidString : "")"
            return Entry(id: page.uuid, title: title, text: text, path: path, created: page.createdAt, edited: page.updatedAt, isFavorite: page.isFavorite, look: look,
                         stamp: "2|\(page.updatedAt.timeIntervalSinceReferenceDate)|\(text.count)|\(title)|\(path.joined(separator: "/"))|\(look)|\(page.isFavorite)")
        }
    }

    private func item(_ entry: Entry, face: Data?) -> CSSearchableItem {
        let words = entry.text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && $0 != entry.title }
        let about = CSSearchableItemAttributeSet(contentType: .text)
        about.title = entry.title.isEmpty ? String(localized: "Untitled") : entry.title
        about.displayName = about.title
        // Where it is, and how it begins.
        about.contentDescription = [entry.path.joined(separator: " › "), String(words.joined(separator: " ").prefix(240))].filter { !$0.isEmpty }.joined(separator: " · ")
        about.textContent = entry.text
        about.keywords = entry.path
        about.contentCreationDate = entry.created
        about.contentModificationDate = entry.edited
        about.thumbnailData = face
        if entry.isFavorite { about.rankingHint = 50 }
        let item = CSSearchableItem(uniqueIdentifier: entry.id.uuidString, domainIdentifier: Self.domain, attributeSet: about)
        // As long as the page is.
        item.expirationDate = .distantFuture
        return item
    }

    /// The face it has in Projects, drawn once for all that share it.
    private func face(_ entry: Entry, _ repository: PageRepository) -> Data? {
        if let face = faces[entry.look] { return face }
        guard let page = repository.page(with: entry.id) else { return nil }
        let renderer = ImageRenderer(content: PageBadge(page: page, size: 60).environment(\.colorScheme, .light))
        renderer.scale = 3
        let face = renderer.uiImage?.pngData()
        faces[entry.look] = face
        return face
    }

    // MARK: Coming from it

    /// The page that was tapped there.
    static func page(in activity: NSUserActivity) -> UUID? {
        (activity.userInfo?[CSSearchableItemActivityIdentifier] as? String).flatMap(UUID.init(uuidString:))
    }

    /// What was being looked for, to go on here.
    static func words(in activity: NSUserActivity) -> String? {
        (activity.userInfo?[CSSearchQueryString] as? String).flatMap { $0.isEmpty ? nil : $0 }
    }
}

extension AppModel {
    /// A search begun outside goes on in Projects, or in Quick Open where there's a sidebar.
    func look(for words: String) {
        if usesTabs {
            tab = .projects
            projectsPath = []
        } else { isQuickOpenPresented = true }
        wordsToFind = words
    }
}
#endif
