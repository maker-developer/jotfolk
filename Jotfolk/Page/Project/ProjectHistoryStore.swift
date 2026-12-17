import Foundation
import Observation
import JotfolkCore
import JotfolkData

/// Restore points of code projects, kept on this device in the account's folder: one file per
/// project, the newest forty points.
///
/// The assistant keeps one before it first writes in a project in an answer; the person keeps
/// one by hand from the project's history; going back to a point keeps one of how things were,
/// so that can be undone too.
@MainActor
@Observable
final class ProjectHistoryStore {
    static let shared = ProjectHistoryStore()

    /// Bumps when any project's points change, so what shows them is drawn again.
    private(set) var revision = 0

    @ObservationIgnored private var folder: URL?
    @ObservationIgnored private var cache: [UUID: [ProjectSnapshot]] = [:]

    private init() {}

    func use(folder: URL?) {
        self.folder = folder
        cache = [:]
        revision += 1
    }

    /// True while there's an account folder to keep points in.
    var isAvailable: Bool { folder != nil }

    /// The project's points, newest first.
    func points(of root: UUID) -> [ProjectSnapshot] {
        _ = revision
        if let cached = cache[root] { return cached }
        guard let folder else { return [] }
        let list = (try? Data(contentsOf: Self.url(for: root, in: folder)))
            .flatMap { try? JSONDecoder().decode([ProjectSnapshot].self, from: $0) }?
            .sorted { $0.date > $1.date } ?? []
        cache[root] = list
        return list
    }

    func point(_ id: UUID, of root: UUID) -> ProjectSnapshot? {
        points(of: root).first { $0.id == id }
    }

    /// Keeps the files as a point. When they're just as the newest point has them, that point
    /// stands for them and nothing is added. Nil without an account folder.
    @discardableResult
    func record(_ files: [String: String], label: String, origin: ProjectSnapshot.Origin, of root: UUID, date: Date = .now) -> ProjectSnapshot? {
        guard folder != nil else { return nil }
        let list = points(of: root)
        let point = ProjectSnapshot(date: date, label: label, origin: origin, files: files)
        let updated = ProjectSnapshot.adding(point, to: list)
        guard updated != list else { return list.first }
        store(updated, of: root)
        return point
    }

    func delete(_ id: UUID, of root: UUID) {
        let list = points(of: root)
        let updated = list.filter { $0.id != id }
        guard updated.count != list.count else { return }
        store(updated, of: root)
    }

    private func store(_ list: [ProjectSnapshot], of root: UUID) {
        cache[root] = list
        revision += 1
        guard let folder else { return }
        let url = Self.url(for: root, in: folder)
        Task.detached(priority: .utility) {
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(list).write(to: url, options: .atomic)
            } catch {
                // A point that can't be written stays for this session; the project is unaffected.
            }
        }
    }

    private static func url(for root: UUID, in folder: URL) -> URL {
        folder.appendingPathComponent(root.uuidString.lowercased()).appendingPathExtension("json")
    }
}

extension ProjectSnapshot.Origin {
    /// Its symbol in the history, in outline.
    var symbol: String {
        switch self {
        case .assistant: "lightbulb"
        case .manual: "bookmark"
        case .restore: "arrow.uturn.backward"
        }
    }
}
