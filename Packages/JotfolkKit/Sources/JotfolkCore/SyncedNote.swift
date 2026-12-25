import Foundation

/// A small thing an account keeps besides its pages. It goes up as a record of its own beside Jot's
/// thread, so every device has the same.
public protocol SyncedNote: Codable, Equatable, Sendable {
    /// The same record on every device.
    static var recordID: UUID { get }
    init()
    var changedAt: Date { get set }
    /// This one and what another device has, as one.
    func joined(with other: Self) -> Self
}

extension SyncedNote {
    public init?(data: Data?) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let data, let note = try? decoder.decode(Self.self, from: data) else { return nil }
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

    /// As the account has it, when it comes among these.
    public init?(in records: [SyncRecord]) {
        guard let record = records.last(where: { $0.id == Self.recordID }), !record.deleted,
              var note = Self(data: try? JSONValue.object(record.data).data()) else { return nil }
        note.changedAt = record.modifiedAt
        self = note
    }
}
