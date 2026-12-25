import Foundation

/// What an account keeps of its agents besides what the server has of each: how Jot is called and
/// looks, whether it's still there, and from when each thread counts.
public struct CrewNote: SyncedNote {
    /// Jot's name and look, when the person has given it others.
    public var name: String?
    public var look: String?
    public var isJotGone = false
    /// The most tokens Jot may use in a day; `nil`, no limit.
    public var jotDailyTokens: Int?
    /// The last thing said in each thread when it was emptied, by the agent.
    public var cleared: [String: Date] = [:]
    public var changedAt = Date.distantPast

    public init() {}

    public static let recordID = UUID(uuid: (0x4A, 0x4F, 0x54, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, 2))

    /// The newer change wins.
    public func joined(with other: CrewNote) -> CrewNote { other.changedAt > changedAt ? other : self }

    /// From before an agent's thread was emptied.
    public func isForgotten(_ agent: UUID, _ date: Date?) -> Bool {
        cleared[agent.uuidString].map { (date ?? .distantFuture) <= $0 } ?? false
    }
}
