import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Sync with Jotfolk's server: the records, the requests and how answers are read. Free of
// SwiftData and of any UI, so it can be tested anywhere. The engine that reads and writes the
// notes is in JotfolkData (`SyncEngine`).
//
// How it works: every synced thing (a page, a block, a canvas, a conversation...) is one
// record on the server, its fields as JSON. A device sends what changed here (`push`), then
// asks for everything that changed after the last record it saw (`pull`, by `seq`).
// Conflicts are settled record by record: the newer change wins. A page's blocks are records of
// their own, so two devices editing different paragraphs of the same page both keep their edits.
// Files (drawings, images, PDFs) go to private storage, named after their SHA-256.

/// What a record holds.
public enum SyncKind: String, CaseIterable, Codable, Sendable {
    case page, block, canvas, database, property, value, view, asset, annotation, conversation

    /// The order records are applied in, so what others point to usually exists first.
    public var applyRank: Int {
        switch self {
        case .page: 0
        case .database: 1
        case .property: 2
        case .view: 3
        case .asset: 4
        case .block: 5
        case .canvas: 6
        case .value: 7
        case .annotation: 8
        case .conversation: 9
        }
    }
}

/// One synced thing, as the server keeps it.
public struct SyncRecord: Equatable, Sendable {
    public var kind: SyncKind
    public var id: UUID
    /// The fields, as a JSON object. Empty for a deletion.
    public var data: [String: JSONValue]
    public var deleted: Bool
    /// When the change was made, on the device that made it. The newer change wins.
    public var modifiedAt: Date
    /// The device that sent it (only in pulled records).
    public var deviceID: String?
    /// Its place in the server's order of changes (only in pulled records).
    public var seq: Int64?

    public init(kind: SyncKind, id: UUID, data: [String: JSONValue] = [:], deleted: Bool = false, modifiedAt: Date,
                deviceID: String? = nil, seq: Int64? = nil) {
        self.kind = kind
        self.id = id
        self.data = data
        self.deleted = deleted
        self.modifiedAt = modifiedAt
        self.deviceID = deviceID
        self.seq = seq
    }

    public static func deletion(_ kind: SyncKind, _ id: UUID, at date: Date) -> SyncRecord {
        SyncRecord(kind: kind, id: id, deleted: true, modifiedAt: date)
    }

    /// The form `sync_push` takes.
    var pushJSON: JSONValue {
        [
            "kind": .string(kind.rawValue),
            "id": .string(id.uuidString.lowercased()),
            "data": .object(data),
            "deleted": .bool(deleted),
            "modified_at": .string(SyncDates.string(modifiedAt)),
        ]
    }

    /// Reads one row of `sync_records`. Rows of kinds this version doesn't know are skipped.
    init?(row: JSONValue) {
        guard let kind = row["kind"]?.stringValue.flatMap(SyncKind.init(rawValue:)),
              let id = row["id"]?.stringValue.flatMap(UUID.init(uuidString:)),
              let modified = row["modified_at"]?.stringValue.flatMap(SyncDates.date)
        else { return nil }
        self.init(
            kind: kind,
            id: id,
            data: row["data"]?.objectValue ?? [:],
            deleted: row["deleted"]?.boolValue ?? false,
            modifiedAt: modified,
            deviceID: row["device_id"]?.stringValue,
            seq: row["seq"].flatMap { value -> Int64? in
                switch value {
                case .number(let number): Int64(number)
                case .string(let text): Int64(text)
                default: nil
                }
            }
        )
    }

    /// A rough size, for keeping each push small enough.
    public var approximateSize: Int {
        ((try? JSONValue.object(data).data())?.count ?? 0) + 160
    }
}

/// Timestamps as the server writes and reads them.
public enum SyncDates {
    /// ISO 8601 in UTC with milliseconds.
    public static func string(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.string(from: date)
    }

    /// Reads Postgres' timestamps: with or without a fraction (of up to 6 digits), with `Z` or
    /// an offset like `+00:00`.
    public static func date(_ text: String) -> Date? {
        var text = text.trimmingCharacters(in: .whitespaces)
        if text.count > 10, let space = text.firstIndex(of: " "), text.distance(from: text.startIndex, to: space) == 10 {
            text.replaceSubrange(space...space, with: "T")
        }
        var fraction = 0.0
        if let dot = text.firstIndex(of: ".") {
            let digits = text[text.index(after: dot)...].prefix(while: \.isNumber)
            fraction = Double("0." + digits) ?? 0
            text.removeSubrange(dot..<text.index(dot, offsetBy: digits.count + 1))
        }
        // "+00" without minutes.
        if let sign = text.lastIndex(where: { $0 == "+" || $0 == "-" }), sign > text.index(text.startIndex, offsetBy: 10),
           text.distance(from: sign, to: text.endIndex) == 3 {
            text += ":00"
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        guard let whole = formatter.date(from: text) else { return nil }
        return whole.addingTimeInterval(fraction)
    }
}

/// Why a sync didn't finish.
public enum SyncFailure: Error, Equatable, Sendable {
    /// No connection.
    case offline
    /// The session was turned down.
    case unauthorized
    /// The server's words.
    case server(Int, String)

    public static func from(status: Int, data: Data) -> SyncFailure {
        if status == 401 { return .unauthorized }
        let json = try? JSONValue(data: data)
        let message = json?["message"]?.stringValue ?? json?["error"]?.stringValue ?? json?["msg"]?.stringValue ?? "HTTP \(status)"
        return .server(status, message)
    }
}

/// The requests sync uses.
public enum SyncAPI {
    /// The private bucket for files.
    public static let bucket = "user-files"
    /// How many records one pull asks for.
    public static let pullLimit = 500
    /// At most this many records, and about this many bytes, in one push.
    public static let pushLimit = 200
    public static let pushBytes = 1_500_000

    /// Sends changes. The answer is how many the server kept (older ones lose).
    public static func push(_ config: CloudConfig, accessToken: String, records: [SyncRecord], device: String) -> URLRequest {
        var request = request(config, accessToken: accessToken, path: "rest/v1/rpc/sync_push", timeout: 60)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: JSONValue = ["records": .array(records.map(\.pushJSON)), "device": .string(device)]
        request.httpBody = try? body.data()
        return request
    }

    /// The records that changed after `seq`, oldest first.
    public static func pull(_ config: CloudConfig, accessToken: String, after seq: Int64, limit: Int = pullLimit) -> URLRequest {
        let query = "select=kind,id,data,deleted,modified_at,device_id,seq&seq=gt.\(seq)&order=seq.asc&limit=\(limit)"
        return request(config, accessToken: accessToken, path: "rest/v1/sync_records", query: query, timeout: 60)
    }

    /// Reads a pull's answer.
    public static func records(fromPull data: Data) throws -> [SyncRecord] {
        guard let rows = try JSONValue(data: data).arrayValue else { throw SyncFailure.server(200, "Unexpected answer.") }
        return rows.compactMap(SyncRecord.init(row:))
    }

    /// The highest `seq` in a pull's answer, including rows this version skipped, so the
    /// next pull starts after them.
    public static func lastSeq(fromPull data: Data) -> Int64? {
        (try? JSONValue(data: data))?.arrayValue?.compactMap { row -> Int64? in
            switch row["seq"] {
            case .number(let number)?: Int64(number)
            case .string(let text)?: Int64(text)
            default: nil
            }
        }.max()
    }

    /// Whether the account has anything on the server yet.
    public static func anyRecord(_ config: CloudConfig, accessToken: String) -> URLRequest {
        request(config, accessToken: accessToken, path: "rest/v1/sync_records", query: "select=seq&limit=1", timeout: 30)
    }

    /// Where a file is kept: the person's folder, named after the file's SHA-256.
    public static func filePath(userID: String, hash: String) -> String {
        "\(userID.lowercased())/\(hash)"
    }

    /// Stores a file. If it's already there (same name, same bytes), the server says so and
    /// that counts as done: see `uploadSucceeded`.
    public static func upload(_ config: CloudConfig, accessToken: String, userID: String, hash: String, data: Data) -> URLRequest {
        var request = request(config, accessToken: accessToken, path: "storage/v1/object/\(bucket)/\(filePath(userID: userID, hash: hash))", timeout: 120)
        request.httpMethod = "POST"
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        request.httpBody = data
        return request
    }

    /// True for a stored file, or one that was there already.
    public static func uploadSucceeded(status: Int, data: Data) -> Bool {
        if (200..<300).contains(status) || status == 409 { return true }
        guard status == 400, let json = try? JSONValue(data: data) else { return false }
        let code = json["statusCode"]?.stringValue ?? ""
        let words = (json["error"]?.stringValue ?? "") + " " + (json["message"]?.stringValue ?? "")
        return code == "409" || words.localizedCaseInsensitiveContains("duplicate") || words.localizedCaseInsensitiveContains("already exists")
    }

    /// Fetches a file.
    public static func download(_ config: CloudConfig, accessToken: String, userID: String, hash: String) -> URLRequest {
        request(config, accessToken: accessToken, path: "storage/v1/object/authenticated/\(bucket)/\(filePath(userID: userID, hash: hash))", timeout: 120)
    }

    /// Splits records into pushes of at most `pushLimit` records and about `pushBytes` bytes.
    /// A record bigger than that goes alone.
    public static func batches(_ records: [SyncRecord], limit: Int = pushLimit, bytes: Int = pushBytes) -> [[SyncRecord]] {
        var batches: [[SyncRecord]] = []
        var current: [SyncRecord] = []
        var size = 0
        for record in records {
            let recordSize = record.approximateSize
            if !current.isEmpty, current.count >= limit || size + recordSize > bytes {
                batches.append(current)
                current = []
                size = 0
            }
            current.append(record)
            size += recordSize
        }
        if !current.isEmpty { batches.append(current) }
        return batches
    }

    /// The pulled records this device should apply, in the order to apply them: its own
    /// changes (already here) are left out, and so is anything older than a change made here
    /// that hasn't been sent yet. For a record that comes twice, the later one counts.
    public static func toApply(_ pulled: [SyncRecord], device: String, pending: [String: Date] = [:]) -> [SyncRecord] {
        var latest: [String: SyncRecord] = [:]
        var order: [String] = []
        for record in pulled where record.deviceID != device {
            let key = SyncAPI.key(record.kind, record.id)
            if let pendingAt = pending[key], pendingAt > record.modifiedAt { continue }
            if latest[key] == nil { order.append(key) }
            latest[key] = record
        }
        return order.compactMap { latest[$0] }
            .enumerated()
            .sorted { ($0.element.kind.applyRank, $0.offset) < ($1.element.kind.applyRank, $1.offset) }
            .map(\.element)
    }

    /// A record's name in lookups: "block/<uuid>".
    public static func key(_ kind: SyncKind, _ id: UUID) -> String {
        "\(kind.rawValue)/\(id.uuidString.lowercased())"
    }

    private static func request(_ config: CloudConfig, accessToken: String, path: String, query: String? = nil, timeout: TimeInterval) -> URLRequest {
        var components = URLComponents(url: config.url.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        components.percentEncodedQuery = query
        var request = URLRequest(url: components.url!, timeoutInterval: timeout)
        request.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        return request
    }
}

/// Small helpers for reading and writing record fields.
public enum SyncFields {
    public static func date(_ date: Date) -> JSONValue { .number(date.timeIntervalSince1970) }
    public static func date(_ date: Date?) -> JSONValue { date.map { .number($0.timeIntervalSince1970) } ?? .null }
    public static func uuid(_ id: UUID?) -> JSONValue { id.map { .string($0.uuidString.lowercased()) } ?? .null }
    public static func bytes(_ data: Data) -> JSONValue { .string(data.base64EncodedString()) }
    public static func optional(_ text: String?) -> JSONValue { text.map(JSONValue.string) ?? .null }

    public static func date(_ value: JSONValue?) -> Date? {
        if case .number(let seconds)? = value { return Date(timeIntervalSince1970: seconds) }
        return nil
    }

    public static func uuid(_ value: JSONValue?) -> UUID? {
        if case .string(let text)? = value { return UUID(uuidString: text) }
        return nil
    }

    public static func bytes(_ value: JSONValue?) -> Data? {
        if case .string(let text)? = value { return Data(base64Encoded: text) }
        return nil
    }

    public static func string(_ value: JSONValue?) -> String? {
        if case .string(let text)? = value { return text }
        return nil
    }

    public static func number(_ value: JSONValue?) -> Double? {
        if case .number(let number)? = value { return number }
        return nil
    }

    public static func int(_ value: JSONValue?) -> Int? {
        number(value).map { Int($0) }
    }

    public static func bool(_ value: JSONValue?) -> Bool? {
        if case .bool(let flag)? = value { return flag }
        return nil
    }
}
