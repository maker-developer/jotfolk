import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// What the account keeps of its agents besides what the server has of each: how Jot is called and
/// looks, whether it's still there, and from when each thread counts. Jot is the one there is from the
/// first day, so the app isn't empty, and nothing else: it changes and goes like any other.
///
/// It travels with the account's records, one of its own, the same on every device.
@MainActor
@Observable
final class Crew {
    static let shared = Crew()

    private(set) var note = CrewNote()
    @ObservationIgnored private(set) var userID: String?
    @ObservationIgnored private var defaults: UserDefaults?
    /// Called after a change made here (the sync sends it soon).
    @ObservationIgnored var onChange: (() -> Void)?
    /// The change the sync took, to know whether there's been another since.
    @ObservationIgnored private var taken: Date?

    private static let key = "jot.crew", unsentKey = "jot.crewUnsent"

    // MARK: Jot

    static let jotName = "Jot"
    var hasJot: Bool { !note.isJotGone }
    var jotName: String { note.name ?? Self.jotName }
    var jotLook: CursorLook { CursorLook(mark: note.look) ?? .jot }

    /// Who's asked when nobody in particular is: Jot or, without it, the first agent there is.
    var frontAgent: Agent? { hasJot ? nil : AgentsStore.shared.agents.first }
    var front: (name: String, look: CursorLook) { frontAgent.map { ($0.name, $0.look) } ?? (jotName, jotLook) }

    func dress(name: String, look: CursorLook) {
        change {
            $0.name = name == Self.jotName ? nil : name
            $0.look = look == .jot ? nil : look.mark
        }
    }

    /// Off the app, with what it was called: back, it's the one from the first day.
    func removeJot() {
        change {
            $0.isJotGone = true
            $0.name = nil
            $0.look = nil
            $0.jotDailyTokens = nil
        }
    }

    /// The most Jot may use in a day, counted on each device as its details show it.
    var jotLimit: Int? {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-atLimit") { return note.jotDailyTokens ?? 0 }
        #endif
        return note.jotDailyTokens
    }
    func limitJot(to tokens: Int?) { change { $0.jotDailyTokens = tokens } }

    func bringJotBack() { change { $0.isJotGone = false } }

    // MARK: Threads

    func clear(_ agent: UUID, upTo last: Date) { change { $0.cleared[agent.uuidString] = last } }
    func clearedAt(_ agent: UUID) -> Date? { note.cleared[agent.uuidString] }
    /// From before its thread was emptied.
    func isForgotten(_ agent: UUID, _ date: Date?) -> Bool { note.isForgotten(agent, date) }

    // MARK: Keeping it

    func use(userID: String?, defaults: UserDefaults?) {
        self.userID = userID
        self.defaults = defaults
        taken = nil
        note = CrewNote(data: defaults?.data(forKey: Self.key)) ?? CrewNote()
    }

    private func change(_ make: (inout CrewNote) -> Void) {
        var new = note
        make(&new)
        guard new != note else { return }
        new.changedAt = .now
        keep(new)
        defaults?.set(true, forKey: Self.unsentKey)
        onChange?()
    }

    private func keep(_ new: CrewNote) {
        withAnimation(Theme.Motion.standard) { note = new }
        if let data = new.data { defaults?.set(data, forKey: Self.key) }
    }

    func pendingRecords(for user: String) -> [SyncRecord] {
        guard user == userID, defaults?.bool(forKey: Self.unsentKey) == true, let record = note.record else { return [] }
        taken = note.changedAt
        return [record]
    }

    func sent(_ records: [SyncRecord], for user: String) {
        guard user == userID, records.contains(where: { $0.id == CrewNote.recordID }), taken == note.changedAt else { return }
        defaults?.set(false, forKey: Self.unsentKey)
    }

    /// As another device left it, unless it changed here since.
    func apply(_ records: [SyncRecord], for user: String) {
        guard user == userID, let new = note.newer(in: records) else { return }
        keep(new)
        defaults?.set(false, forKey: Self.unsentKey)
    }
}

extension AppModel {
    /// Whoever answers when nobody in particular is asked.
    var front: Partner { partner(Crew.shared.frontAgent?.id) }

    /// With nobody's thread picked and no Jot, the first agent's is the one that's open.
    func settleThread() {
        if openAgentID == nil, let agent = Crew.shared.frontAgent { openAgentID = agent.id }
    }

    /// Something asked from anywhere in the app, of whoever answers. With nobody there, the words wait
    /// for the first one who comes.
    func ask(_ words: String, from room: JotRoom? = nil, about page: UUID?, context: ModelContext) {
        if Crew.shared.hasJot {
            assistant.send(words, from: room, openPageID: page, context: context)
        } else if let agent = Crew.shared.frontAgent {
            AgentsStore.shared.tell(agent, words, on: stage)
        } else {
            composerDraft = words
        }
    }
}
