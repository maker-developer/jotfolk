import Foundation

/// What an account keeps of its agents besides what the server has of each: how Jot is called and
/// looks, whether it's still there, and from when each thread counts. It goes up as a record of its
/// own beside Jot's thread, and the newer change wins.
public struct CrewNote: Codable, Equatable, Sendable {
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

    /// The same record on every device.
    public static let recordID = UUID(uuid: (0x4A, 0x4F, 0x54, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, 2))

    public init?(data: Data?) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let data, let note = try? decoder.decode(CrewNote.self, from: data) else { return nil }
        self = note
    }

    public var data: Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return try? encoder.encode(self)
    }

    public var record: SyncRecord? {
        guard let data, let fields = (try? JSONValue(data: data))?.objectValue else { return nil }
        return SyncRecord(kind: .conversation, id: Self.recordID, data: fields, modifiedAt: changedAt)
    }

    /// As another device left it, when that's newer than this one.
    public func newer(in records: [SyncRecord]) -> CrewNote? {
        guard let record = records.last(where: { $0.id == Self.recordID }), !record.deleted, record.modifiedAt > changedAt,
              var note = CrewNote(data: try? JSONValue.object(record.data).data()) else { return nil }
        note.changedAt = record.modifiedAt
        return note
    }

    /// From before an agent's thread was emptied.
    public func isForgotten(_ agent: UUID, _ date: Date?) -> Bool {
        cleared[agent.uuidString].map { (date ?? .distantFuture) <= $0 } ?? false
    }
}
