import Foundation
import SwiftData
import CryptoKit
import JotfolkCore

/// What one sync did.
public struct SyncReport: Sendable, Equatable {
    public var sent: Int
    public var received: Int
    /// Changes made both here and elsewhere, merged.
    public var merged: Int = 0
}

/// Records that live outside SwiftData (Jot's conversations), synced alongside the notes.
/// The app provides what changed here, hears what was sent, and applies what came in.
public struct SyncSide: Sendable {
    public var kind: SyncKind
    public var pending: @Sendable () async -> [SyncRecord]
    public var sent: @Sendable ([SyncRecord]) async -> Void
    public var apply: @Sendable ([SyncRecord]) async -> Void

    public init(kind: SyncKind,
                pending: @escaping @Sendable () async -> [SyncRecord],
                sent: @escaping @Sendable ([SyncRecord]) async -> Void,
                apply: @escaping @Sendable ([SyncRecord]) async -> Void) {
        self.kind = kind
        self.pending = pending
        self.sent = sent
        self.apply = apply
    }
}

/// Syncs one account's notes with Jotfolk's server. See `SyncAPI` for how it works.
///
/// What changed here comes from SwiftData's history: every save the app makes is a
/// transaction, and the engine reads those after the last one it handled. Its own saves (what
/// came from the server) are marked with the author "sync" and never sent back.
///
/// Deletions: history says what kind of thing was deleted, not which one, so the engine keeps
/// the ids both sides know and sends a deletion for each one that's gone.
///
/// Conflicts: the engine keeps, for each record, the server's version this device last had
/// (its "base", in `Sync Bases.json`). Changes go up with their base; if the server's version
/// moved on, it answers with it, and the engine merges the three (`RecordMerge`), applies the
/// result here and sends it again. Text both sides changed in the same words keeps the newer
/// change, and a block also gets a copy with the other one, marked as a conflict.
///
/// Its state (where it is in the server's changes and in history, the known ids, files already
/// uploaded) is one file in the account's folder, erased with the account.
public actor SyncEngine: ModelActor {
    public nonisolated let modelContainer: ModelContainer
    public nonisolated let modelExecutor: any ModelExecutor

    /// The author of the engine's own saves.
    public static let author = "sync"
    /// Files bigger than this stay on the device (the bucket's limit).
    static let fileLimit = 50 * 1024 * 1024
    /// The bases' file, next to the state's.
    public static let basesName = "Sync Bases.json"

    private let config: CloudConfig
    private let userID: String
    private let stateURL: URL
    private let side: SyncSide?
    private let accessToken: @Sendable (_ force: Bool) async throws -> String
    private var state: SyncState
    /// The server's version of each record as this device last had it, by key.
    private var bases: [String: SyncBase]
    private let basesURL: URL
    private var isRunning = false
    /// Models found in the current pass, by record key.
    private var found: [String: any PersistentModel] = [:]
    /// Whose folder files go to and come from right now: a shared page's files are its
    /// owner's. `nil`: this account's.
    private var fileOwner: String?
    /// The shared pages by share and by their page (from `state.shares`, kept at hand).
    private var sharesByID: [UUID: ShareInfo] = [:]
    private var sharesByRoot: [UUID: ShareInfo] = [:]

    /// - Parameters:
    ///   - stateURL: Where the engine keeps its state (in the account's folder).
    ///   - accessToken: A valid token; with `true`, a renewed one (after the server turned
    ///     one down).
    public init(container: ModelContainer, config: CloudConfig, userID: String, stateURL: URL, side: SyncSide?,
                accessToken: @escaping @Sendable (_ force: Bool) async throws -> String) {
        modelContainer = container
        let context = ModelContext(container)
        context.author = Self.author
        context.autosaveEnabled = false
        modelExecutor = DefaultSerialModelExecutor(modelContext: context)
        let owner = userID.lowercased()
        self.config = config
        self.userID = owner
        self.stateURL = stateURL
        self.side = side
        self.accessToken = accessToken
        // A state left by another account (one deleted while a sync ran) doesn't count.
        var loaded = SyncState(userID: owner)
        if let saved = try? JSONDecoder().decode(SyncState.self, from: Data(contentsOf: stateURL)), saved.userID == owner {
            loaded = saved
        }
        let basesURL = stateURL.deletingLastPathComponent().appendingPathComponent(Self.basesName)
        var savedBases: [String: SyncBase]?
        if loaded.basesReady == true {
            savedBases = try? JSONDecoder().decode([String: SyncBase].self, from: Data(contentsOf: basesURL))
        }
        if savedBases == nil { loaded.basesReady = nil }
        self.basesURL = basesURL
        bases = savedBases ?? [:]
        state = loaded
        let infos = (loaded.shares ?? [:]).values.map(\.info)
        sharesByID = Dictionary(infos.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        sharesByRoot = Dictionary(infos.map { ($0.rootPage, $0) }, uniquingKeysWith: { $1 })
    }

    /// When this device last finished a sync.
    public var lastSynced: Date? { state.lastSynced }

    /// This device, for this account (the server tags its changes with it).
    public var deviceID: String { state.deviceID }

    /// Sends what changed here, then applies what changed elsewhere. A sync already running
    /// makes this one return at once.
    @discardableResult
    public func sync() async throws -> SyncReport {
        guard !isRunning else { return SyncReport(sent: 0, received: 0) }
        isRunning = true
        merged = 0
        defer {
            isRunning = false
            found = [:]
        }

        // A device that synced before bases existed learns them once from the server.
        if state.joined, state.basesReady != true { try await learnBases() }

        let history = try transactions(after: state.historyToken)
        let historyEnd = history.last?.token ?? state.historyToken

        var outgoing: [SyncRecord]
        if state.joined {
            outgoing = try await changes(in: history)
        } else {
            // This device's first sync for the account. If the account already has notes on
            // the server, the samples this device made on its own (and nobody touched) go:
            // the account's own copies come down instead, so nothing shows twice.
            if try await serverHasRecords() { try dropUntouchedSamples() }
            outgoing = try await everything()
        }
        let sideRecords = await side?.pending() ?? []
        outgoing += sideRecords
        outgoing += try await leftovers(skipping: Set(outgoing.map { SyncAPI.key($0.kind, $0.id) }))
        outgoing += try await sharedTrees(for: outgoing)

        try await push(outgoing)
        state.resendRoots = nil
        state.joined = true
        state.historyToken = historyEnd
        saveState()
        if !sideRecords.isEmpty { await side?.sent(sideRecords) }
        forgetHistory(through: historyEnd)

        var received = try await pull()
        received += try await pullShares()
        state.lastSynced = .now
        state.basesReady = true
        saveState()
        return SyncReport(sent: outgoing.count, received: received, merged: merged)
    }

    // MARK: - Sending

    /// Sends records, each with its base. Those another device changed meanwhile come back,
    /// are merged here and go up again (a few rounds at most; what's left goes next time).
    private func push(_ records: [SyncRecord]) async throws {
        var queue = records
        var round = 0
        while !queue.isEmpty {
            var conflicts: [(sent: SyncRecord, server: SyncRecord)] = []
            var routes: [String: UUID?] = [:]
            for record in queue { routes[SyncAPI.key(record.kind, record.id)] = route(record) }
            let editable = Set(sharedPages.values.filter(\.role.canEdit).map(\.id))
            let groups = ShareRouting.split(queue.map(withBase), share: { routes[SyncAPI.key($0.kind, $0.id)] ?? nil },
                                            canEdit: { editable.contains($0) })
            for group in groups {
            let share = group.share
            for batch in SyncAPI.batches(group.records.map { placed($0, in: share) }) {
                let device = state.deviceID
                let (data, status) = try await send { SyncAPI.push(self.config, accessToken: $0, records: batch, device: device, share: share) }
                guard (200..<300).contains(status) else { throw SyncFailure.from(status: status, data: data) }
                let sent = Dictionary(batch.map { (SyncAPI.key($0.kind, $0.id), $0) }, uniquingKeysWith: { $1 })
                for result in try SyncAPI.pushResults(from: data) {
                    let key = SyncAPI.key(result.kind, result.id)
                    guard let record = sent[key] else { continue }
                    if result.status == .conflict, let server = result.current {
                        conflicts.append((record, server))
                        continue
                    }
                    state.leftovers?.remove(key)
                    guard record.kind != .conversation else { continue }
                    if record.deleted {
                        state.known[record.kind.rawValue]?.remove(record.id)
                        state.recordShare?[key] = nil
                        bases[key] = nil
                    } else {
                        state.known[record.kind.rawValue, default: []].insert(record.id)
                        if result.status == .stored {
                            noteShare(key, share)
                            if let seq = result.seq { bases[key] = SyncBase(seq: seq, data: record.data) }
                        }
                    }
                }
                saveState()
            }
            }
            round += 1
            guard !conflicts.isEmpty else { break }
            queue = try await resolve(conflicts)
            if round >= 4 {
                // Still changing elsewhere: the merged versions are here; they go up next time.
                state.leftovers = (state.leftovers ?? []).union(queue.map { SyncAPI.key($0.kind, $0.id) })
                break
            }
        }
        saveBases()
        saveState()
    }

    /// The record with the `seq` of the server's version it was made on.
    private func withBase(_ record: SyncRecord) -> SyncRecord {
        var record = record
        if record.kind != .conversation, !record.deleted {
            record.baseSeq = bases[SyncAPI.key(record.kind, record.id)]?.seq
        }
        return record
    }

    /// Records merged here that didn't make it up last time.
    private func leftovers(skipping keys: Set<String>) async throws -> [SyncRecord] {
        var records: [SyncRecord] = []
        for key in state.leftovers ?? [] where !keys.contains(key) {
            guard let parsed = Self.parse(key), let model = find(parsed.kind, parsed.id),
                  let record = try await encodeRouted(model, modifiedAt: .now)
            else {
                state.leftovers?.remove(key)
                continue
            }
            records.append(record)
        }
        return records
    }

    // MARK: - Merging

    /// How many records this sync merged.
    private var merged = 0

    /// Settles records the server had a newer version of: merges each with what's here now
    /// (it may have changed while the push was on its way), applies the result, and answers
    /// what has to go up again.
    private func resolve(_ conflicts: [(sent: SyncRecord, server: SyncRecord)]) async throws -> [SyncRecord] {
        var again: [SyncRecord] = []
        var changed = false
        for (sent, server) in conflicts {
            let key = SyncAPI.key(server.kind, server.id)
            if server.kind == .conversation {
                await side?.apply([server])
                continue
            }
            if server.deleted {
                // Deleted elsewhere: it goes here too.
                if let model = find(server.kind, server.id) {
                    modelContext.delete(model)
                    found = [:]
                    changed = true
                }
                state.known[server.kind.rawValue]?.remove(server.id)
                state.links.removeAll { $0.from == key }
                bases[key] = nil
                continue
            }
            guard let model = find(server.kind, server.id), let here = try await encodeRouted(model, modifiedAt: sent.modifiedAt) else { continue }
            fileOwner = shareOf(model)?.ownerID
            defer { fileOwner = nil }
            let hereIsNewer = sent.modifiedAt >= server.modifiedAt
            let outcome = RecordMerge.merge(server.kind, base: bases[key]?.data ?? [:], mine: here.data, theirs: server.data,
                                            mineIsNewer: hereIsNewer)
            merged += 1
            bases[key] = SyncBase(seq: server.seq ?? 0, data: server.data)
            state.known[server.kind.rawValue, default: []].insert(server.id)
            if outcome.data != here.data {
                try await fill(model, from: outcome.data, key: key)
                changed = true
            }
            if outcome.conflicted, let block = model as? Block,
               let copy = try await conflictCopy(beside: block, data: hereIsNewer ? server.data : here.data) {
                again.append(copy)
                changed = true
            }
            if outcome.data != server.data {
                again.append(SyncRecord(kind: server.kind, id: server.id, data: outcome.data,
                                        modifiedAt: max(sent.modifiedAt, server.modifiedAt)))
            }
        }
        if changed {
            resolveLinks()
            try modelContext.save()
        }
        return again
    }

    /// A new block right after `block`, holding the version of it that lost (`data`), marked
    /// as a conflict so the page shows it with "keep" and "discard".
    private func conflictCopy(beside block: Block, data: [String: JSONValue]) async throws -> SyncRecord? {
        guard let page = block.page else { return nil }
        let next = (page.blocks ?? []).map(\.sortKey).filter { $0 > block.sortKey }.min()
        guard let sortKey = try? FractionalIndex.key(between: block.sortKey, and: next) else { return nil }
        let id = UUID()
        let copy = SyncConflict.copy(of: data, sortKey: sortKey, page: page.uuid, at: .now)
        let model = create(.block, id)
        try await fill(model, from: copy, key: SyncAPI.key(.block, id))
        return SyncRecord(kind: .block, id: id, data: copy, modifiedAt: .now)
    }

    /// Learns the server's version of every record this device already has, once.
    private func learnBases() async throws {
        let end = state.cursor ?? 0
        var after: Int64 = 0
        while after < end {
            let from = after
            let owner = userID
            let (data, status) = try await send { SyncAPI.pull(self.config, accessToken: $0, after: from, owner: owner) }
            guard status == 200 else { throw SyncFailure.from(status: status, data: data) }
            for record in try SyncAPI.records(fromPull: data) where (record.seq ?? .max) <= end {
                noteBase(record)
            }
            let rows = (try? JSONValue(data: data))?.arrayValue?.count ?? 0
            guard rows >= SyncAPI.pullLimit, let last = SyncAPI.lastSeq(fromPull: data) else { break }
            after = last
        }
        state.basesReady = true
        saveBases()
        saveState()
    }

    /// Takes a pulled record as the base for its key, unless the base is already newer.
    private func noteBase(_ record: SyncRecord) {
        guard record.kind != .conversation, let seq = record.seq else { return }
        let key = SyncAPI.key(record.kind, record.id)
        if let base = bases[key], base.seq >= seq { return }
        bases[key] = record.deleted ? nil : SyncBase(seq: seq, data: record.data)
    }

    /// What changed here in these transactions, besides the engine's own.
    private func changes(in history: [DefaultHistoryTransaction]) async throws -> [SyncRecord] {
        var touched: [PersistentIdentifier: Date] = [:]
        var deletions: [SyncKind: Date] = [:]
        for transaction in history where transaction.author != Self.author {
            for change in transaction.changes {
                switch change {
                case .insert(let insert):
                    touched[insert.changedPersistentIdentifier] = transaction.timestamp
                case .update(let update):
                    touched[update.changedPersistentIdentifier] = transaction.timestamp
                case .delete(let delete):
                    if let kind = Self.kind(ofEntity: delete.changedPersistentIdentifier.entityName) {
                        deletions[kind] = max(deletions[kind] ?? .distantPast, transaction.timestamp)
                    }
                @unknown default:
                    break
                }
            }
        }
        var records: [SyncRecord] = []
        for (id, date) in touched {
            guard let model = model(with: id), let record = try await encodeRouted(model, modifiedAt: date) else { continue }
            records.append(record)
        }
        for (kind, date) in deletions {
            let present = currentIDs(of: kind)
            for gone in state.known[kind.rawValue, default: []].subtracting(present) {
                records.append(.deletion(kind, gone, at: date))
            }
        }
        return records
    }

    /// Everything on this device, for its first sync. Each record carries its own last
    /// change, so on the server a newer copy from another device wins.
    private func everything() async throws -> [SyncRecord] {
        let models = all(Page.self) + all(Database.self) + all(PropertyDefinition.self) + all(ViewDefinition.self)
            + all(Asset.self) + all(Block.self) + all(PageCanvas.self) + all(PropertyValue.self) + all(PDFPageAnnotation.self)
        var records: [SyncRecord] = []
        for model in models {
            if let record = try await encodeRouted(model, modifiedAt: nil) { records.append(record) }
        }
        return records
    }

    /// Whether the account has anything on the server yet.
    private func serverHasRecords() async throws -> Bool {
        let owner = userID
        let (data, status) = try await send { SyncAPI.anyRecord(self.config, accessToken: $0, owner: owner) }
        guard status == 200 else { throw SyncFailure.from(status: status, data: data) }
        return !((try? JSONValue(data: data))?.arrayValue?.isEmpty ?? true)
    }

    // MARK: - Receiving

    /// Applies what changed on the server since the last pull. Answers how many records came.
    private func pull() async throws -> Int {
        var received = 0
        while true {
            let after = state.cursor ?? 0
            let owner = userID
            let (data, status) = try await send { SyncAPI.pull(self.config, accessToken: $0, after: after, owner: owner) }
            guard status == 200 else { throw SyncFailure.from(status: status, data: data) }
            let rows = (try? JSONValue(data: data))?.arrayValue?.count ?? 0
            guard rows > 0, let last = SyncAPI.lastSeq(fromPull: data) else { break }
            let pulled = try SyncAPI.records(fromPull: data)
            let pending = pendingHere()
            // What changed here too keeps its old base: it goes up next, meets this version
            // and is merged with it.
            for record in pulled where !pending.contains(SyncAPI.key(record.kind, record.id)) { noteBase(record) }
            for record in pulled where record.kind != .conversation {
                noteShare(SyncAPI.key(record.kind, record.id), record.deleted ? nil : record.shareID)
            }
            let records = SyncAPI.toApply(pulled, device: state.deviceID, pending: pending)
            let notes = records.filter { $0.kind != .conversation }
            if !notes.isEmpty { try await apply(notes) }
            if let side {
                let theirs = records.filter { $0.kind == side.kind }
                if !theirs.isEmpty { await side.apply(theirs) }
            }
            received += records.count
            state.cursor = last
            saveBases()
            saveState()
            if rows < SyncAPI.pullLimit { break }
        }
        if state.cursor == nil { state.cursor = 0 }
        return received
    }

    /// Changes made here after the last push (while this sync ran), by record key: a pulled
    /// record doesn't overwrite them; they go up next time and are merged with it.
    private func pendingHere() -> Set<String> {
        var pending = state.leftovers ?? []
        guard let history = try? transactions(after: state.historyToken) else { return pending }
        for transaction in history where transaction.author != Self.author {
            for change in transaction.changes {
                let id: PersistentIdentifier
                switch change {
                case .insert(let insert): id = insert.changedPersistentIdentifier
                case .update(let update): id = update.changedPersistentIdentifier
                default: continue
                }
                if let model = model(with: id), let key = Self.key(of: model) {
                    pending.insert(key)
                }
            }
        }
        return pending
    }

    private func apply(_ records: [SyncRecord]) async throws {
        for record in records {
            let key = SyncAPI.key(record.kind, record.id)
            if record.deleted {
                if let model = find(record.kind, record.id) {
                    modelContext.delete(model)
                    // What went with it (a page's blocks) mustn't be found again.
                    found = [:]
                }
                state.known[record.kind.rawValue]?.remove(record.id)
                state.links.removeAll { $0.from == key }
                bases[key] = nil
                continue
            }
            let model = find(record.kind, record.id) ?? create(record.kind, record.id)
            try await fill(model, from: record.data, key: key)
            state.known[record.kind.rawValue, default: []].insert(record.id)
        }
        resolveLinks()
        try modelContext.save()
    }

    // MARK: - Encoding

    private func encode(_ model: any PersistentModel, modifiedAt: Date?) async throws -> SyncRecord? {
        typealias F = SyncFields
        switch model {
        case let page as Page:
            return SyncRecord(kind: .page, id: page.uuid, data: [
                "title": .string(page.title),
                "icon": F.optional(page.icon),
                "kind": .string(page.kindRaw),
                "sortKey": .string(page.sortKey),
                "style": .string(page.pageStyleRaw),
                "favorite": .bool(page.isFavorite),
                "template": .bool(page.isTemplate),
                "text": .string(page.plainTextCache),
                "cover": F.uuid(page.coverAssetUUID),
                "createdAt": F.date(page.createdAt),
                "updatedAt": F.date(page.updatedAt),
                "trashedAt": F.date(page.trashedAt),
                "parent": F.uuid(page.parent?.uuid),
                "rowOf": F.uuid(page.rowOf?.uuid),
            ], modifiedAt: modifiedAt ?? page.updatedAt)
        case let block as Block:
            return SyncRecord(kind: .block, id: block.uuid, data: [
                "type": .string(block.typeRaw),
                "sortKey": .string(block.sortKey),
                "indent": .number(Double(block.indent)),
                "rich": F.bytes(block.richText),
                "text": .string(block.plainText),
                "checked": .bool(block.isChecked),
                "collapsed": .bool(block.isCollapsed),
                "payload": F.bytes(block.payload),
                "createdAt": F.date(block.createdAt),
                "updatedAt": F.date(block.updatedAt),
                "page": F.uuid(block.page?.uuid),
                "asset": F.uuid(block.asset?.uuid),
            ], modifiedAt: modifiedAt ?? block.updatedAt)
        case let canvas as PageCanvas:
            let key = SyncAPI.key(.canvas, canvas.uuid)
            return SyncRecord(kind: .canvas, id: canvas.uuid, data: [
                "drawing": try await file(canvas.drawing, key: key + "/drawing"),
                "height": .number(canvas.height),
                "paper": .string(canvas.paperRaw),
                "thumbnail": try await file(canvas.thumbnail, key: key + "/thumbnail"),
                "recognized": .string(canvas.recognizedText),
                "updatedAt": F.date(canvas.updatedAt),
                "block": F.uuid(canvas.block?.uuid),
            ], modifiedAt: modifiedAt ?? canvas.updatedAt)
        case let database as Database:
            return SyncRecord(kind: .database, id: database.uuid, data: [
                "createdAt": F.date(database.createdAt),
                "host": F.uuid(database.hostPage?.uuid),
            ], modifiedAt: modifiedAt ?? database.createdAt)
        case let property as PropertyDefinition:
            return SyncRecord(kind: .property, id: property.uuid, data: [
                "name": .string(property.name),
                "type": .string(property.typeRaw),
                "sortKey": .string(property.sortKey),
                "config": F.bytes(property.config),
                "database": F.uuid(property.database?.uuid),
            ], modifiedAt: modifiedAt ?? property.database?.createdAt ?? Self.longAgo)
        case let value as PropertyValue:
            return SyncRecord(kind: .value, id: value.uuid, data: [
                "property": F.uuid(value.propertyUUID),
                "text": .string(value.text),
                "number": value.number.map(JSONValue.number) ?? .null,
                "date": F.date(value.date),
                "dateEnd": F.date(value.dateEnd),
                "bool": .bool(value.bool),
                "options": .array(value.optionIDs.map(JSONValue.string)),
                "related": .array(value.relatedPageUUIDs.map { F.uuid($0) }),
                "url": .string(value.url),
                "updatedAt": F.date(value.updatedAt),
                "row": F.uuid(value.row?.uuid),
            ], modifiedAt: modifiedAt ?? value.updatedAt)
        case let view as ViewDefinition:
            return SyncRecord(kind: .view, id: view.uuid, data: [
                "name": .string(view.name),
                "type": .string(view.typeRaw),
                "sortKey": .string(view.sortKey),
                "config": F.bytes(view.config),
                "database": F.uuid(view.database?.uuid),
            ], modifiedAt: modifiedAt ?? view.database?.createdAt ?? Self.longAgo)
        case let asset as Asset:
            let key = SyncAPI.key(.asset, asset.uuid)
            return SyncRecord(kind: .asset, id: asset.uuid, data: [
                "kind": .string(asset.kindRaw),
                "filename": .string(asset.filename),
                "data": try await file(asset.data, key: key + "/data"),
                "pageCount": .number(Double(asset.pageCount)),
                "thumbnail": try await file(asset.thumbnail, key: key + "/thumbnail"),
                "createdAt": F.date(asset.createdAt),
            ], modifiedAt: modifiedAt ?? asset.createdAt)
        case let annotation as PDFPageAnnotation:
            let key = SyncAPI.key(.annotation, annotation.uuid)
            return SyncRecord(kind: .annotation, id: annotation.uuid, data: [
                "pageIndex": .number(Double(annotation.pageIndex)),
                "drawing": try await file(annotation.drawing, key: key + "/drawing"),
                "updatedAt": F.date(annotation.updatedAt),
                "asset": F.uuid(annotation.asset?.uuid),
            ], modifiedAt: modifiedAt ?? annotation.updatedAt)
        default:
            return nil
        }
    }

    /// For things with no date of their own: older than any real change, so a copy from
    /// another device wins.
    private static let longAgo = Date(timeIntervalSince1970: 0)

    // MARK: - Decoding

    private func create(_ kind: SyncKind, _ id: UUID) -> any PersistentModel {
        let model: any PersistentModel
        switch kind {
        case .page: model = Page(uuid: id)
        case .block: let block = Block(); block.uuid = id; model = block
        case .canvas: let canvas = PageCanvas(); canvas.uuid = id; model = canvas
        case .database: let database = Database(); database.uuid = id; model = database
        case .property: let property = PropertyDefinition(); property.uuid = id; model = property
        case .value: let value = PropertyValue(propertyUUID: UUID()); value.uuid = id; model = value
        case .view: let view = ViewDefinition(); view.uuid = id; model = view
        case .asset: let asset = Asset(); asset.uuid = id; model = asset
        case .annotation, .conversation: let annotation = PDFPageAnnotation(); annotation.uuid = id; model = annotation
        }
        modelContext.insert(model)
        found[SyncAPI.key(kind, id)] = model
        return model
    }

    private func fill(_ model: any PersistentModel, from d: [String: JSONValue], key: String) async throws {
        typealias F = SyncFields
        switch model {
        case let page as Page:
            page.title = F.string(d["title"]) ?? page.title
            page.icon = F.string(d["icon"])
            page.kindRaw = F.string(d["kind"]) ?? page.kindRaw
            page.sortKey = F.string(d["sortKey"]) ?? page.sortKey
            page.pageStyleRaw = F.string(d["style"]) ?? page.pageStyleRaw
            page.isFavorite = F.bool(d["favorite"]) ?? page.isFavorite
            page.isTemplate = F.bool(d["template"]) ?? page.isTemplate
            page.plainTextCache = F.string(d["text"]) ?? page.plainTextCache
            page.coverAssetUUID = F.uuid(d["cover"])
            page.createdAt = F.date(d["createdAt"]) ?? page.createdAt
            page.updatedAt = F.date(d["updatedAt"]) ?? page.updatedAt
            page.trashedAt = F.date(d["trashedAt"])
            link(key, "parent", F.uuid(d["parent"]))
            link(key, "rowOf", F.uuid(d["rowOf"]))
        case let block as Block:
            block.typeRaw = F.string(d["type"]) ?? block.typeRaw
            block.sortKey = F.string(d["sortKey"]) ?? block.sortKey
            block.indent = F.int(d["indent"]) ?? block.indent
            block.richText = F.bytes(d["rich"]) ?? block.richText
            block.plainText = F.string(d["text"]) ?? block.plainText
            block.isChecked = F.bool(d["checked"]) ?? block.isChecked
            block.isCollapsed = F.bool(d["collapsed"]) ?? block.isCollapsed
            block.payload = F.bytes(d["payload"]) ?? block.payload
            block.createdAt = F.date(d["createdAt"]) ?? block.createdAt
            block.updatedAt = F.date(d["updatedAt"]) ?? block.updatedAt
            link(key, "page", F.uuid(d["page"]))
            link(key, "asset", F.uuid(d["asset"]))
        case let canvas as PageCanvas:
            if let drawing = try await download(d["drawing"], key: key + "/drawing") { canvas.drawing = drawing ?? Data() }
            canvas.height = F.number(d["height"]) ?? canvas.height
            canvas.paperRaw = F.string(d["paper"]) ?? canvas.paperRaw
            if let thumbnail = try await download(d["thumbnail"], key: key + "/thumbnail") { canvas.thumbnail = thumbnail }
            canvas.recognizedText = F.string(d["recognized"]) ?? canvas.recognizedText
            canvas.updatedAt = F.date(d["updatedAt"]) ?? canvas.updatedAt
            link(key, "block", F.uuid(d["block"]))
        case let database as Database:
            database.createdAt = F.date(d["createdAt"]) ?? database.createdAt
            link(key, "host", F.uuid(d["host"]))
        case let property as PropertyDefinition:
            property.name = F.string(d["name"]) ?? property.name
            property.typeRaw = F.string(d["type"]) ?? property.typeRaw
            property.sortKey = F.string(d["sortKey"]) ?? property.sortKey
            property.config = F.bytes(d["config"]) ?? property.config
            link(key, "database", F.uuid(d["database"]))
        case let value as PropertyValue:
            value.propertyUUID = F.uuid(d["property"]) ?? value.propertyUUID
            value.text = F.string(d["text"]) ?? value.text
            value.number = F.number(d["number"])
            value.date = F.date(d["date"])
            value.dateEnd = F.date(d["dateEnd"])
            value.bool = F.bool(d["bool"]) ?? value.bool
            value.optionIDs = d["options"]?.arrayValue?.compactMap { F.string($0) } ?? value.optionIDs
            value.relatedPageUUIDs = d["related"]?.arrayValue?.compactMap { F.uuid($0) } ?? value.relatedPageUUIDs
            value.url = F.string(d["url"]) ?? value.url
            value.updatedAt = F.date(d["updatedAt"]) ?? value.updatedAt
            link(key, "row", F.uuid(d["row"]))
        case let view as ViewDefinition:
            view.name = F.string(d["name"]) ?? view.name
            view.typeRaw = F.string(d["type"]) ?? view.typeRaw
            view.sortKey = F.string(d["sortKey"]) ?? view.sortKey
            view.config = F.bytes(d["config"]) ?? view.config
            link(key, "database", F.uuid(d["database"]))
        case let asset as Asset:
            asset.kindRaw = F.string(d["kind"]) ?? asset.kindRaw
            asset.filename = F.string(d["filename"]) ?? asset.filename
            if let data = try await download(d["data"], key: key + "/data") { asset.data = data ?? Data() }
            asset.pageCount = F.int(d["pageCount"]) ?? asset.pageCount
            if let thumbnail = try await download(d["thumbnail"], key: key + "/thumbnail") { asset.thumbnail = thumbnail }
            asset.createdAt = F.date(d["createdAt"]) ?? asset.createdAt
        case let annotation as PDFPageAnnotation:
            annotation.pageIndex = F.int(d["pageIndex"]) ?? annotation.pageIndex
            if let drawing = try await download(d["drawing"], key: key + "/drawing") { annotation.drawing = drawing ?? Data() }
            annotation.updatedAt = F.date(d["updatedAt"]) ?? annotation.updatedAt
            link(key, "asset", F.uuid(d["asset"]))
        default:
            break
        }
    }

    // MARK: - Links

    /// Points `field` of the record at `key` to `target`, now if it's here, or once it
    /// arrives (a pull can bring a block before its page).
    private func link(_ key: String, _ field: String, _ target: UUID?) {
        state.links.removeAll { $0.from == key && $0.field == field }
        guard let from = found[key] else { return }
        guard let target else {
            setLink(from, field, nil)
            return
        }
        if let kind = Self.linkTarget(from, field), let to = find(kind, target) {
            setLink(from, field, to)
        } else {
            state.links.append(PendingLink(from: key, field: field, to: target))
        }
    }

    /// Links waiting for their target: those whose target came are set. A link whose record
    /// is gone, or that waited through many syncs, is dropped.
    private func resolveLinks() {
        var waiting: [PendingLink] = []
        for var pending in state.links {
            guard let source = Self.parse(pending.from), let from = find(source.kind, source.id),
                  let targetKind = Self.linkTarget(from, pending.field)
            else { continue }
            if let to = find(targetKind, pending.to) {
                setLink(from, pending.field, to)
            } else if pending.tries < 50 {
                pending.tries += 1
                waiting.append(pending)
            }
        }
        state.links = waiting
    }

    private static func linkTarget(_ model: any PersistentModel, _ field: String) -> SyncKind? {
        switch (model, field) {
        case (is Page, "parent"), (is Block, "page"), (is PropertyValue, "row"), (is Database, "host"): .page
        case (is Page, "rowOf"), (is PropertyDefinition, "database"), (is ViewDefinition, "database"): .database
        case (is Block, "asset"), (is PDFPageAnnotation, "asset"): .asset
        case (is PageCanvas, "block"): .block
        default: nil
        }
    }

    private func setLink(_ model: any PersistentModel, _ field: String, _ target: (any PersistentModel)?) {
        switch (model, field) {
        case (let page as Page, "parent"): page.parent = target as? Page
        case (let page as Page, "rowOf"): page.rowOf = target as? Database
        case (let block as Block, "page"): block.page = target as? Page
        case (let block as Block, "asset"): block.asset = target as? Asset
        case (let canvas as PageCanvas, "block"): canvas.block = target as? Block
        case (let database as Database, "host"): database.hostPage = target as? Page
        case (let property as PropertyDefinition, "database"): property.database = target as? Database
        case (let view as ViewDefinition, "database"): view.database = target as? Database
        case (let value as PropertyValue, "row"): value.row = target as? Page
        case (let annotation as PDFPageAnnotation, "asset"): annotation.asset = target as? Asset
        default: break
        }
    }

    // MARK: - Files

    /// A file field: the file's SHA-256, after making sure the server has it. Empty or
    /// missing data is `null`.
    private func file(_ data: Data?, key: String) async throws -> JSONValue {
        guard let data, !data.isEmpty else {
            state.files[key] = nil
            return .null
        }
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        state.files[key] = hash
        let folder = fileOwner ?? userID
        let stored = uploadedName(hash, in: folder)
        if !state.uploaded.contains(stored), data.count <= Self.fileLimit {
            let (answer, status) = try await send { SyncAPI.upload(self.config, accessToken: $0, userID: folder, hash: hash, data: data) }
            if SyncAPI.uploadSucceeded(status: status, data: answer) {
                state.uploaded.insert(stored)
            }
        }
        return .string(hash)
    }

    /// The bytes for a file field, if they changed: `nil` when there's nothing to do,
    /// `.some(nil)` when the field is now empty. A file the server doesn't have (too big for
    /// it, say) leaves the field as it is.
    private func download(_ value: JSONValue?, key: String) async throws -> Data?? {
        guard case .string(let hash)? = value, !hash.isEmpty else {
            if state.files[key] == nil { return nil }
            state.files[key] = nil
            return .some(nil)
        }
        if state.files[key] == hash { return nil }
        let folder = fileOwner ?? userID
        let (data, status) = try await send { SyncAPI.download(self.config, accessToken: $0, userID: folder, hash: hash) }
        if status == 200 {
            state.files[key] = hash
            state.uploaded.insert(uploadedName(hash, in: folder))
            return .some(data)
        }
        if status == 400 || status == 404 { return nil }
        throw SyncFailure.from(status: status, data: data)
    }

    // MARK: - Samples

    /// Removes the sample pages this device made, if nobody touched them since: the
    /// account's own copies come from the server instead.
    private func dropUntouchedSamples() throws {
        for id in SampleContent.IDs.all {
            guard let root = find(.page, id) as? Page else { continue }
            let limit = root.createdAt.addingTimeInterval(300)
            var pages: [Page] = []
            func collect(_ page: Page) {
                pages.append(page)
                for child in page.children ?? [] { collect(child) }
                for row in page.database?.rows ?? [] { collect(row) }
            }
            collect(root)
            let blocks = pages.flatMap { $0.blocks ?? [] }
            let untouched = pages.allSatisfy { $0.updatedAt <= limit && $0.createdAt <= limit }
                && blocks.allSatisfy { $0.updatedAt <= limit }
                && blocks.allSatisfy { ($0.canvas?.updatedAt ?? .distantPast) <= limit }
            guard untouched else { continue }
            var assets = blocks.compactMap(\.asset)
            for page in pages {
                if let cover = page.coverAssetUUID, let asset = find(.asset, cover) as? Asset { assets.append(asset) }
            }
            var seen: Set<PersistentIdentifier> = []
            for asset in assets where seen.insert(asset.persistentModelID).inserted
                && (asset.blocks ?? []).allSatisfy({ block in blocks.contains { $0 === block } }) {
                modelContext.delete(asset)
            }
            modelContext.delete(root)
            // Saved one tree at a time, so a sample inside another one is gone before it's looked at.
            try modelContext.save()
            found = [:]
        }
    }

    // MARK: - Finding things

    private func find(_ kind: SyncKind, _ id: UUID) -> (any PersistentModel)? {
        let key = SyncAPI.key(kind, id)
        if let model = found[key] { return model }
        let model: (any PersistentModel)? = switch kind {
        case .page: first(#Predicate<Page> { $0.uuid == id })
        case .block: first(#Predicate<Block> { $0.uuid == id })
        case .canvas: first(#Predicate<PageCanvas> { $0.uuid == id })
        case .database: first(#Predicate<Database> { $0.uuid == id })
        case .property: first(#Predicate<PropertyDefinition> { $0.uuid == id })
        case .value: first(#Predicate<PropertyValue> { $0.uuid == id })
        case .view: first(#Predicate<ViewDefinition> { $0.uuid == id })
        case .asset: first(#Predicate<Asset> { $0.uuid == id })
        case .annotation: first(#Predicate<PDFPageAnnotation> { $0.uuid == id })
        case .conversation: nil
        }
        found[key] = model
        return model
    }

    private func model(with id: PersistentIdentifier) -> (any PersistentModel)? {
        switch Self.kind(ofEntity: id.entityName) {
        case .page?: first(#Predicate<Page> { $0.persistentModelID == id })
        case .block?: first(#Predicate<Block> { $0.persistentModelID == id })
        case .canvas?: first(#Predicate<PageCanvas> { $0.persistentModelID == id })
        case .database?: first(#Predicate<Database> { $0.persistentModelID == id })
        case .property?: first(#Predicate<PropertyDefinition> { $0.persistentModelID == id })
        case .value?: first(#Predicate<PropertyValue> { $0.persistentModelID == id })
        case .view?: first(#Predicate<ViewDefinition> { $0.persistentModelID == id })
        case .asset?: first(#Predicate<Asset> { $0.persistentModelID == id })
        case .annotation?: first(#Predicate<PDFPageAnnotation> { $0.persistentModelID == id })
        default: nil
        }
    }

    private func first<M: PersistentModel>(_ predicate: Predicate<M>) -> M? {
        var descriptor = FetchDescriptor<M>(predicate: predicate)
        descriptor.fetchLimit = 1
        return try? modelContext.fetch(descriptor).first
    }

    private func all<M: PersistentModel>(_ type: M.Type) -> [any PersistentModel] {
        (try? modelContext.fetch(FetchDescriptor<M>())) ?? []
    }

    private func currentIDs(of kind: SyncKind) -> Set<UUID> {
        switch kind {
        case .page: ids(Page.self, \.uuid)
        case .block: ids(Block.self, \.uuid)
        case .canvas: ids(PageCanvas.self, \.uuid)
        case .database: ids(Database.self, \.uuid)
        case .property: ids(PropertyDefinition.self, \.uuid)
        case .value: ids(PropertyValue.self, \.uuid)
        case .view: ids(ViewDefinition.self, \.uuid)
        case .asset: ids(Asset.self, \.uuid)
        case .annotation: ids(PDFPageAnnotation.self, \.uuid)
        case .conversation: []
        }
    }

    private func ids<M: PersistentModel>(_ type: M.Type, _ path: KeyPath<M, UUID>) -> Set<UUID> {
        var descriptor = FetchDescriptor<M>()
        descriptor.propertiesToFetch = [path]
        return Set(((try? modelContext.fetch(descriptor)) ?? []).map { $0[keyPath: path] })
    }

    private static func key(of model: any PersistentModel) -> String? {
        switch model {
        case let page as Page: SyncAPI.key(.page, page.uuid)
        case let block as Block: SyncAPI.key(.block, block.uuid)
        case let canvas as PageCanvas: SyncAPI.key(.canvas, canvas.uuid)
        case let database as Database: SyncAPI.key(.database, database.uuid)
        case let property as PropertyDefinition: SyncAPI.key(.property, property.uuid)
        case let value as PropertyValue: SyncAPI.key(.value, value.uuid)
        case let view as ViewDefinition: SyncAPI.key(.view, view.uuid)
        case let asset as Asset: SyncAPI.key(.asset, asset.uuid)
        case let annotation as PDFPageAnnotation: SyncAPI.key(.annotation, annotation.uuid)
        default: nil
        }
    }

    private static func parse(_ key: String) -> (kind: SyncKind, id: UUID)? {
        let parts = key.split(separator: "/")
        guard parts.count == 2, let kind = SyncKind(rawValue: String(parts[0])), let id = UUID(uuidString: String(parts[1])) else { return nil }
        return (kind, id)
    }

    /// The record kind of a SwiftData entity (its class name, maybe with the schema in front).
    static func kind(ofEntity name: String) -> SyncKind? {
        switch name.split(separator: ".").last.map(String.init) {
        case "Page": .page
        case "Block": .block
        case "PageCanvas": .canvas
        case "Database": .database
        case "PropertyDefinition": .property
        case "PropertyValue": .value
        case "ViewDefinition": .view
        case "Asset": .asset
        case "PDFPageAnnotation": .annotation
        default: nil
        }
    }

    // MARK: - History

    private func transactions(after token: DefaultHistoryToken?) throws -> [DefaultHistoryTransaction] {
        var descriptor = HistoryDescriptor<DefaultHistoryTransaction>()
        if let token {
            descriptor.predicate = #Predicate { $0.token > token }
        }
        return try modelContext.fetchHistory(descriptor)
    }

    /// History already handled isn't needed again; dropping it keeps the store small.
    private func forgetHistory(through token: DefaultHistoryToken?) {
        guard let token else { return }
        var descriptor = HistoryDescriptor<DefaultHistoryTransaction>()
        descriptor.predicate = #Predicate { $0.token < token }
        try? modelContext.deleteHistory(descriptor)
    }

    // MARK: - Network

    /// Sends a request with a valid token, renewing it once if the server turns it down.
    private func send(_ make: (String) -> URLRequest) async throws -> (Data, Int) {
        var token = try await accessToken(false)
        for attempt in 0..<2 {
            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await URLSession.shared.data(for: make(token))
            } catch let error as URLError where Self.offlineCodes.contains(error.code) {
                throw SyncFailure.offline
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401, attempt == 0 {
                token = try await accessToken(true)
                continue
            }
            return (data, status)
        }
        throw SyncFailure.unauthorized
    }

    private static let offlineCodes: Set<URLError.Code> = [
        .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost,
        .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff,
    ]

    // MARK: - State

    private func saveState() {
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: stateURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func saveBases() {
        guard let data = try? JSONEncoder().encode(bases) else { return }
        try? data.write(to: basesURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

// MARK: - Sharing

extension SyncEngine {
    /// The pages this account shares or that are shared with it, as the server lists them now.
    /// A page someone just shared goes up whole with the share; a page this account was taken
    /// out of (or left) goes from this device. Call it before `sync()`, only with a list the
    /// server gave: an empty list means "in no shared page".
    public func setShares(_ list: [ShareInfo]) throws {
        let old = state.shares ?? [:]
        var next: [String: SharedPageState] = [:]
        for info in list {
            let id = info.id.uuidString.lowercased()
            next[id] = SharedPageState(info: info, cursor: old[id]?.cursor)
            if info.isMine, old[id] == nil, state.recordShare?[SyncAPI.key(.page, info.rootPage)] != info.id {
                state.resendRoots = (state.resendRoots ?? []).union([info.rootPage])
            }
        }
        state.shares = next.isEmpty ? nil : next
        sharesByID = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        sharesByRoot = Dictionary(list.map { ($0.rootPage, $0) }, uniquingKeysWith: { $1 })
        for (id, gone) in old where next[id] == nil {
            if gone.info.isMine {
                state.recordShare = state.recordShare?.filter { $0.value != gone.info.id }
            } else {
                try leave(gone.info)
            }
        }
        saveState()
    }

    /// The shared pages by share id.
    var sharedPages: [UUID: ShareInfo] { sharesByID }

    /// The shared page a model sits in: the nearest shared page above it (or itself).
    func shareOf(_ model: any PersistentModel) -> ShareInfo? {
        let byRoot = sharesByRoot
        guard !byRoot.isEmpty else { return nil }
        var page = Self.page(holding: model)
        var hops = 0
        while let current = page, hops < 500 {
            if let share = byRoot[current.uuid] { return share }
            page = current.parent ?? current.rowOf?.hostPage
            hops += 1
        }
        return nil
    }

    /// The page a model is part of.
    static func page(holding model: any PersistentModel) -> Page? {
        switch model {
        case let page as Page: page
        case let block as Block: block.page
        case let canvas as PageCanvas: canvas.block?.page
        case let database as Database: database.hostPage
        case let property as PropertyDefinition: property.database?.hostPage
        case let view as ViewDefinition: view.database?.hostPage
        case let value as PropertyValue: value.row
        case let asset as Asset: asset.blocks?.first?.page
        case let annotation as PDFPageAnnotation: annotation.asset?.blocks?.first?.page
        default: nil
        }
    }

    /// The share a record goes up with (`nil`: the account's own). Deletions, and files only a
    /// cover points to, go where they went before.
    func route(_ record: SyncRecord) -> UUID? {
        guard record.kind != .conversation else { return nil }
        let key = SyncAPI.key(record.kind, record.id)
        let shares = sharedPages
        if !record.deleted, let model = find(record.kind, record.id) {
            if let share = shareOf(model) { return share.id }
            guard record.kind == .asset else { return nil }
        }
        guard let id = state.recordShare?[key], shares[id] != nil else { return nil }
        return id
    }

    /// A record as it goes up to `share`: a member's version of the shared page's top keeps
    /// where its owner placed it.
    func placed(_ record: SyncRecord, in share: UUID?) -> SyncRecord {
        guard let share, let info = sharedPages[share], !info.isMine,
              record.kind == .page, record.id == info.rootPage, !record.deleted
        else { return record }
        var record = record
        record.data = ShareRouting.keepingPlacement(record.data, base: bases[SyncAPI.key(.page, record.id)]?.data)
        return record
    }

    func noteShare(_ key: String, _ share: UUID?) {
        if let share {
            if state.recordShare == nil { state.recordShare = [:] }
            state.recordShare?[key] = share
        } else {
            state.recordShare?[key] = nil
        }
    }

    /// Encodes a model, its files going to the folder of the shared page it's in.
    func encodeRouted(_ model: any PersistentModel, modifiedAt: Date?) async throws -> SyncRecord? {
        fileOwner = shareOf(model).flatMap { $0.isMine ? nil : $0.ownerID }
        defer { fileOwner = nil }
        return try await encode(model, modifiedAt: modifiedAt)
    }

    /// A file's name in the list of files the server has: the hash, with the folder in front
    /// when it's another person's (a shared page's).
    func uploadedName(_ hash: String, in folder: String) -> String {
        folder == userID ? hash : folder + "/" + hash
    }

    /// Everything under the pages that just became shared, and under pages that moved into
    /// (or out of) a shared page, besides what already goes up.
    func sharedTrees(for outgoing: [SyncRecord]) async throws -> [SyncRecord] {
        var roots: [Page] = []
        for id in state.resendRoots ?? [] {
            if let page = find(.page, id) as? Page { roots.append(page) }
        }
        for record in outgoing where record.kind == .page && !record.deleted {
            guard let page = find(.page, record.id) as? Page else { continue }
            let before = state.recordShare?[SyncAPI.key(.page, record.id)]
            let now = shareOf(page)?.id
            if before != now { roots.append(page) }
        }
        guard !roots.isEmpty else { return [] }
        var keys = Set(outgoing.map { SyncAPI.key($0.kind, $0.id) })
        var records: [SyncRecord] = []
        for root in roots {
            let share = shareOf(root)
            for model in tree(of: root) {
                guard let key = Self.key(of: model), keys.insert(key).inserted else { continue }
                // A file only a cover points to has no page of its own: it goes with the tree.
                if model is Asset, let share, share.isMine { noteShare(key, share.id) }
                if let record = try await encodeRouted(model, modifiedAt: nil) { records.append(record) }
            }
        }
        return records
    }

    /// A page and everything under it.
    func tree(of root: Page) -> [any PersistentModel] {
        var models: [any PersistentModel] = []
        var seen: Set<PersistentIdentifier> = []
        func add(_ model: any PersistentModel) -> Bool {
            guard seen.insert(model.persistentModelID).inserted else { return false }
            models.append(model)
            return true
        }
        func addAsset(_ asset: Asset) {
            guard add(asset) else { return }
            for annotation in asset.annotations ?? [] { _ = add(annotation) }
        }
        func walk(_ page: Page, depth: Int) {
            guard depth < 100, add(page) else { return }
            if let cover = page.coverAssetUUID, let asset = find(.asset, cover) as? Asset { addAsset(asset) }
            for block in page.blocks ?? [] {
                _ = add(block)
                if let canvas = block.canvas { _ = add(canvas) }
                if let asset = block.asset { addAsset(asset) }
            }
            for value in page.propertyValues ?? [] { _ = add(value) }
            if let database = page.database, add(database) {
                for property in database.properties ?? [] { _ = add(property) }
                for view in database.views ?? [] { _ = add(view) }
                for row in database.rows ?? [] { walk(row, depth: depth + 1) }
            }
            for child in page.children ?? [] { walk(child, depth: depth + 1) }
        }
        walk(root, depth: 0)
        return models
    }

    /// Applies what changed in the pages shared with this account since the last pull of each.
    func pullShares() async throws -> Int {
        var received = 0
        for (id, shared) in state.shares ?? [:] where !shared.info.isMine {
            let share = shared.info
            while true {
                let after = state.shares?[id]?.cursor ?? 0
                let (data, status) = try await send { SyncAPI.pull(self.config, accessToken: $0, after: after, share: share.id) }
                guard status == 200 else { throw SyncFailure.from(status: status, data: data) }
                let rows = (try? JSONValue(data: data))?.arrayValue?.count ?? 0
                guard rows > 0, let last = SyncAPI.lastSeq(fromPull: data) else { break }
                let pulled = try SyncAPI.records(fromPull: data).filter { $0.kind != .conversation }
                let pending = pendingHere()
                for record in pulled {
                    let key = SyncAPI.key(record.kind, record.id)
                    if !pending.contains(key) { noteBase(record) }
                    noteShare(key, record.deleted ? nil : share.id)
                }
                var records = SyncAPI.toApply(pulled, device: state.deviceID, pending: pending)
                // The shared page sits at the top of this account's pages.
                for index in records.indices where records[index].kind == .page && records[index].id == share.rootPage {
                    records[index].data["parent"] = .null
                    records[index].data["favorite"] = .bool(false)
                }
                if !records.isEmpty {
                    fileOwner = share.ownerID
                    defer { fileOwner = nil }
                    try await apply(records)
                }
                received += records.count
                state.shares?[id]?.cursor = last
                saveBases()
                saveState()
                if rows < SyncAPI.pullLimit { break }
            }
        }
        return received
    }

    /// Removes a page this account no longer has access to from this device (as the engine,
    /// so it isn't sent as a deletion).
    func leave(_ share: ShareInfo) throws {
        var keys = (state.recordShare ?? [:]).filter { $0.value == share.id }.map(\.key)
        keys.append(SyncAPI.key(.page, share.rootPage))
        if let root = find(.page, share.rootPage) { modelContext.delete(root) }
        for key in keys {
            guard let parsed = Self.parse(key) else { continue }
            if let model = find(parsed.kind, parsed.id), !model.isDeleted { modelContext.delete(model) }
            state.known[parsed.kind.rawValue]?.remove(parsed.id)
            state.recordShare?[key] = nil
            state.links.removeAll { $0.from == key }
            bases[key] = nil
        }
        found = [:]
        try modelContext.save()
        saveBases()
    }
}

/// The server's version of a record, as this device last had it.
struct SyncBase: Codable {
    var seq: Int64
    var data: [String: JSONValue]
}

/// The engine's state, kept between launches.
struct SyncState: Codable {
    /// The account it belongs to.
    var userID: String?
    /// This device, for this account: its own changes are skipped when they come back.
    var deviceID = UUID().uuidString.lowercased()
    /// Set once this device sent everything it had for the account.
    var joined = false
    /// The last server change applied here.
    var cursor: Int64?
    /// The last SwiftData transaction handled.
    var historyToken: DefaultHistoryToken?
    /// The ids both this device and the server know, by kind.
    var known: [String: Set<UUID>] = [:]
    /// The file each file field holds ("canvas/<id>/drawing" → SHA-256).
    var files: [String: String] = [:]
    /// Files the server has.
    var uploaded: Set<String> = []
    /// Links waiting for what they point to.
    var links: [PendingLink] = []
    var lastSynced: Date?
    /// Whether `Sync Bases.json` holds the bases (`nil` in states from before bases).
    var basesReady: Bool?
    /// Records merged here that still have to go up.
    var leftovers: Set<String>?
    /// Shared pages this account owns or is in, by share id, with how far each one's
    /// changes were pulled (for those shared with it).
    var shares: [String: SharedPageState]?
    /// The share each record of a shared page belongs to, by record key (so a deletion goes to
    /// the right place, and a page that moves into a share takes everything under it along).
    var recordShare: [String: UUID]?
    /// Shared pages whose whole tree still has to go up with the share.
    var resendRoots: Set<UUID>?
}

struct SharedPageState: Codable {
    var info: ShareInfo
    var cursor: Int64?
}

struct PendingLink: Codable, Hashable {
    var from: String
    var field: String
    var to: UUID
    var tries = 0
}
