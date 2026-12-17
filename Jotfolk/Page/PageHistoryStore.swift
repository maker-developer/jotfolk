import Foundation
import JotfolkCore
import JotfolkData

/// Keeps earlier versions of pages on this device, in the account's folder: one file per page.
///
/// A version is kept when a page opens (if it changed since the last one, on this device or
/// another), every ten minutes while writing, and when the page closes.
@MainActor
final class PageHistoryStore {
    static let shared = PageHistoryStore()

    private var folder: URL?
    /// When each page last got a version, so a keystroke checks a date and nothing more.
    private var lastTaken: [UUID: Date] = [:]
    private let files = HistoryFiles()

    private init() {}

    func use(folder: URL?) {
        self.folder = folder
        lastTaken = [:]
    }

    /// Keeps the page as it is now, if it changed since its last version. Without `force`,
    /// only once the ten minutes since the last one are up.
    func record(_ page: Page, repository: PageRepository, force: Bool) {
        guard let folder, page.kind != .database, !page.isDeleted, page.modelContext != nil else { return }
        let now = Date.now
        if !force, !PageHistoryRules.isDue(last: lastTaken[page.uuid], now: now) { return }
        let snapshot = repository.snapshot(of: page, date: now)
        guard !snapshot.isEmpty else { return }
        lastTaken[page.uuid] = now
        let url = Self.url(for: page.uuid, in: folder)
        Task { await files.add(snapshot, at: url) }
    }

    /// The page's versions, newest first.
    func versions(of pageID: UUID) async -> [PageSnapshot] {
        guard let folder else { return [] }
        return await files.read(Self.url(for: pageID, in: folder))
    }

    private static func url(for pageID: UUID, in folder: URL) -> URL {
        folder.appendingPathComponent(pageID.uuidString.lowercased()).appendingPathExtension("json")
    }
}

/// Reads and writes the version files away from the main thread, one at a time.
private actor HistoryFiles {
    func read(_ url: URL) -> [PageSnapshot] {
        guard let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([PageSnapshot].self, from: data) else { return [] }
        return list.sorted { $0.date > $1.date }
    }

    func add(_ snapshot: PageSnapshot, at url: URL) {
        let list = read(url)
        let updated = PageHistoryRules.adding(snapshot, to: list)
        guard updated != list else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(updated).write(to: url, options: .atomic)
        } catch {
            // A version that can't be written is skipped; the page itself is unaffected.
        }
    }
}
