import Foundation
import Observation
import JotfolkCore
import JotfolkData

/// Something that happened and that only this device noticed: answers to a public form, or a page
/// someone shared.
struct BellNote: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case answers, shared }
    var id = UUID()
    var kind: Kind
    var page: UUID
    var title: String
    /// Who shared it.
    var who = ""
    /// How many answers came in.
    var count = 1
    var date = Date.now
}

/// What the bell knows beyond the notes themselves: when it was last opened, when each agent's
/// thread was last on screen, and the small things only this device saw happen. Kept per account.
///
/// What's new is what came after the bell was last opened. A question from Jot or an agent isn't
/// ruled by that: it stays until it's answered. Tasks that are due aren't news, so they never light
/// the bell; Home and Calendar already show them.
@MainActor
@Observable
final class Bell {
    static let shared = Bell()
    static let fileName = "Bell.json"

    private(set) var notes: [BellNote] = []
    private(set) var seenAt = Date.distantPast
    private var agentsSeen: [String: Date] = [:]

    @ObservationIgnored private var file: URL?
    @ObservationIgnored private var defaults: UserDefaults?

    private static let seenKey = "account.bellSeen"
    private static let agentsKey = "account.bellAgentsSeen"
    private static let sharesKey = "account.bellShares"
    /// How long something stays listed.
    static let keeps: TimeInterval = 14 * 86_400

    func use(folder: URL?, defaults: UserDefaults?) {
        file = folder?.appendingPathComponent(Self.fileName)
        self.defaults = defaults
        notes = file.flatMap { try? JSONDecoder().decode([BellNote].self, from: Data(contentsOf: $0)) } ?? []
        agentsSeen = defaults?.dictionary(forKey: Self.agentsKey) as? [String: Date] ?? [:]
        // The first time, what's already there isn't news.
        if let defaults, defaults.object(forKey: Self.seenKey) == nil { defaults.set(Date.now, forKey: Self.seenKey) }
        seenAt = defaults?.object(forKey: Self.seenKey) as? Date ?? .distantPast
    }

    /// The bell was opened: what's in it is no longer new.
    func markSeen() {
        seenAt = .now
        defaults?.set(seenAt, forKey: Self.seenKey)
    }

    /// An agent's thread is on screen: what it says there has been read.
    func sawAgent(_ id: UUID) {
        agentsSeen[id.uuidString] = .now
        defaults?.set(agentsSeen, forKey: Self.agentsKey)
    }

    /// Whether an agent's work ended out of the person's sight.
    func isUnseen(_ run: AgentRun) -> Bool {
        guard run.isNews, let finished = run.finishedAt else { return false }
        return finished > max(seenAt, agentsSeen[run.agent.uuidString] ?? .distantPast)
    }

    // MARK: - What only this device sees

    func answered(form page: UUID, title: String, count: Int) {
        guard count > 0 else { return }
        // More answers to the same form, while the last ones are still new, are one line.
        if let index = notes.firstIndex(where: { $0.kind == .answers && $0.page == page && $0.date > seenAt }) {
            notes[index].count += count
            notes[index].date = .now
        } else {
            notes.insert(BellNote(kind: .answers, page: page, title: title, count: count), at: 0)
        }
        save()
    }

    /// The pages shared with the person, as the server lists them: one that wasn't there is news.
    func shared(_ shares: [ShareInfo]) {
        guard let defaults else { return }
        let theirs = shares.filter { !$0.isMine }
        let now = theirs.map(\.id.uuidString)
        defer { defaults.set(now, forKey: Self.sharesKey) }
        guard let known = defaults.stringArray(forKey: Self.sharesKey) else { return }
        for share in theirs where !known.contains(share.id.uuidString) {
            notes.insert(BellNote(kind: .shared, page: share.rootPage, title: share.title, who: share.ownerName), at: 0)
        }
        save()
    }

    private func save() {
        notes.removeAll { $0.date < .now.addingTimeInterval(-Self.keeps) }
        guard let file, let data = try? JSONEncoder().encode(notes) else { return }
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    #if DEBUG
    /// `-bellDemo`: one of each, for screenshots.
    func pretend(page: Page?) {
        guard let page, notes.isEmpty else { return }
        seenAt = .now.addingTimeInterval(-3 * 3600)
        notes = [BellNote(kind: .answers, page: page.uuid, title: "Inscripción al taller", count: 3, date: .now.addingTimeInterval(-1500)),
                 BellNote(kind: .shared, page: page.uuid, title: "Viaje a Lisboa", who: "Andrés Gil", date: .now.addingTimeInterval(-86_400 * 2))]
    }

    static let demoActivity: [ActivityItem] = [
        ActivityItem(id: UUID(), kind: .mention, comment: UUID(), page: UUID(), pageTitle: "Hoja de ruta", actorName: "Marta Ruiz",
                     excerpt: "@Lucía ¿lo vemos el jueves?", createdAt: .now.addingTimeInterval(-2400)),
        ActivityItem(id: UUID(), kind: .assigned, comment: nil, page: UUID(), pageTitle: "Revisar el contrato", actorName: "Pablo Soto",
                     excerpt: "Tareas del lanzamiento", createdAt: .now.addingTimeInterval(-86_400), readAt: .now.addingTimeInterval(-80_000)),
    ]
    #endif
}

// MARK: - What it lists

/// One line of the bell.
enum BellEntry: Identifiable {
    case agent(AgentRun, Agent)
    case activity(ActivityItem)
    /// A reminder that rang and whose task is still open.
    case rang(NotificationsView.DueEntry, at: Date)
    case note(BellNote)

    var id: UUID {
        switch self {
        case .agent(let run, _): run.id
        case .activity(let item): item.id
        case .rang(let entry, _): entry.id
        case .note(let note): note.id
        }
    }

    var isTask: Bool { if case .rang = self { true } else { false } }

    var date: Date {
        switch self {
        case .agent(let run, _): run.finishedAt ?? run.createdAt ?? .distantPast
        case .activity(let item): item.createdAt
        case .rang(_, let date): date
        case .note(let note): note.date
        }
    }
}

extension Bell {
    /// The agents that wait for an answer, whenever they asked.
    var waiting: [(run: AgentRun, agent: Agent)] {
        let store = AgentsStore.shared
        return store.agents.compactMap { agent in
            guard let run = store.latest[agent.id], store.asksPerson(run) else { return nil }
            return (run, agent)
        }
    }

    /// When a task's reminder rang, if it already did, not long ago, and it's still open.
    static func rang(_ block: Block, now: Date = .now) -> Date? {
        guard !block.isChecked, let day = block.dueDay, let time = block.reminderTime else { return nil }
        let date = time.date(on: day)
        return date <= now && date > now.addingTimeInterval(-2 * 86_400) ? date : nil
    }

    /// Whether something came in since the bell was last opened, or someone waits for an answer.
    func hasNews(todos: [Block]) -> Bool {
        let prefs = AccountPreferences.current
        return !waiting.isEmpty
            || AccountSpaces.shared.current?.appModel.assistant.openRequest != nil
            || AgentsStore.shared.latest.values.contains(where: isUnseen)
            || (AccountSpaces.shared.current?.sync.comments.activity ?? []).contains { $0.isUnread && prefs.showsInBell($0.kind) }
            || notes.contains { $0.date > seenAt }
            || (prefs.reminders && todos.contains { block in
                guard let date = Self.rang(block), date > seenAt, let page = block.page else { return false }
                return !page.isTrashed
            })
    }
}
