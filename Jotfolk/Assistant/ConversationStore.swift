import Foundation
import JotfolkCore
import JotfolkData

/// Jot's conversations, kept on this device so they survive closing the app: one small JSON
/// file each, in the account's folder. They sync with the account's other devices, like the
/// pages: what changed here waits in an outbox until the sync sends it.
///
/// Each file holds what the person sees (messages, cards, steps) and what the model needs to
/// go on (the raw history), so an old conversation can be opened and continued.
final class ConversationStore {
    /// How many conversations are kept; the oldest go first.
    static let limit = 50

    private let folder: URL?
    /// Conversations saved or deleted here and not sent yet, kept in the folder.
    private var outbox: [UUID: OutboxEntry] = [:]
    /// The outbox as it was when the sync took it, to clear only what was sent.
    private var taken: [UUID: Int] = [:]
    private var revision = 0
    /// Called after a conversation is saved or deleted here (the sync sends it soon).
    var onChange: (() -> Void)?

    /// - Parameter folder: The account's conversations folder (see `AccountSpace`).
    init(folder: URL) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: outboxURL),
           let saved = try? JSONDecoder().decode([UUID: OutboxEntry].self, from: data) {
            outbox = saved
            revision = saved.values.map(\.revision).max() ?? 0
        } else {
            // No outbox yet: conversations saved before sync existed go up once.
            for conversation in all() {
                revision += 1
                outbox[conversation.id] = OutboxEntry(deleted: false, changedAt: conversation.updatedAt, revision: revision)
            }
            writeOutbox()
        }
    }

    /// Every saved conversation, pinned ones first, then newest first, as list rows.
    func summaries() -> [ConversationSummary] {
        let rows = all().map(ConversationSummary.init)
        return rows.filter(\.isPinned) + rows.filter { !$0.isPinned }
    }

    func load(_ id: UUID) -> SavedConversation? {
        guard let url = url(for: id), let data = try? Data(contentsOf: url) else { return nil }
        return try? Self.decoder.decode(SavedConversation.self, from: data)
    }

    func save(_ conversation: SavedConversation) {
        guard write(conversation) else { return }
        note(conversation.id, deleted: false)
        prune()
    }

    func delete(_ id: UUID) {
        guard let url = url(for: id) else { return }
        try? FileManager.default.removeItem(at: url)
        note(id, deleted: true)
    }

    // MARK: - Sync

    /// What changed here since the last sync, as records.
    func pendingRecords() -> [SyncRecord] {
        taken = outbox.mapValues(\.revision)
        return outbox.compactMap { id, entry -> SyncRecord? in
            if entry.deleted { return .deletion(.conversation, id, at: entry.changedAt) }
            guard let url = url(for: id), let data = try? Data(contentsOf: url),
                  let object = (try? JSONValue(data: data))?.objectValue,
                  let saved = try? Self.decoder.decode(SavedConversation.self, from: data)
            else { return nil }
            return SyncRecord(kind: .conversation, id: id, data: object, modifiedAt: saved.updatedAt)
        }
    }

    /// The sync sent these: they leave the outbox, unless they changed again meanwhile.
    func sent(_ records: [SyncRecord]) {
        for record in records where outbox[record.id]?.revision == taken[record.id] {
            outbox[record.id] = nil
        }
        taken = [:]
        writeOutbox()
    }

    /// Applies conversations that changed on another device. One changed here more recently
    /// (and not sent yet) stays as it is. Answers the ids that changed.
    @discardableResult
    func apply(_ records: [SyncRecord]) -> Set<UUID> {
        var changed: Set<UUID> = []
        for record in records {
            if let local = outbox[record.id], local.changedAt > record.modifiedAt { continue }
            if record.deleted {
                if let url = url(for: record.id) { try? FileManager.default.removeItem(at: url) }
            } else {
                guard let data = try? JSONValue.object(record.data).data(),
                      let conversation = try? Self.decoder.decode(SavedConversation.self, from: data),
                      write(conversation)
                else { continue }
            }
            outbox[record.id] = nil
            changed.insert(record.id)
        }
        if !changed.isEmpty { writeOutbox() }
        return changed
    }

    private func note(_ id: UUID, deleted: Bool) {
        revision += 1
        outbox[id] = OutboxEntry(deleted: deleted, changedAt: .now, revision: revision)
        writeOutbox()
        onChange?()
    }

    private func writeOutbox() {
        guard folder != nil, let data = try? JSONEncoder().encode(outbox) else { return }
        try? data.write(to: outboxURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Not a .json file, so it's never read as a conversation.
    private var outboxURL: URL {
        (folder ?? FileManager.default.temporaryDirectory).appendingPathComponent("Sync Outbox.data")
    }

    private struct OutboxEntry: Codable {
        var deleted: Bool
        var changedAt: Date
        var revision: Int
    }

    // MARK: - Files

    private func all() -> [SavedConversation] {
        guard let folder,
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return [] }
        return files
            .filter { $0.pathExtension == "json" }
            .compactMap { try? Self.decoder.decode(SavedConversation.self, from: Data(contentsOf: $0)) }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    @discardableResult
    private func write(_ conversation: SavedConversation) -> Bool {
        guard let url = url(for: conversation.id), let data = try? Self.encoder.encode(conversation) else { return false }
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch {
            return false
        }
    }

    private func prune() {
        let saved = all()
        guard saved.count > Self.limit else { return }
        for old in saved.dropFirst(Self.limit) { delete(old.id) }
    }

    private func url(for id: UUID) -> URL? {
        folder?.appendingPathComponent(id.uuidString).appendingPathExtension("json")
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}

// MARK: - Saved form

/// One conversation as written to disk.
struct SavedConversation: Codable, Identifiable {
    var id: UUID
    var updatedAt: Date
    var messages: [SavedMessage]
    /// The model's raw turns, in the Gemini format the assistant keeps.
    var history: [JSONValue]
    /// Cards the person undid.
    var undone: [UUID]
    /// The turn waiting for the person's answer or permission. Optional fields, so files
    /// written before they existed still open.
    var pending: AssistantModel.PendingTurn?
    var alwaysAllowed: [String]?
    var usage: TokenUsage?
    /// A name the person gave the conversation, in place of their first question.
    var customTitle: String?
    /// Pinned conversations come first in the list.
    var isPinned: Bool?
    /// The name Jot gave it from what the person wanted.
    var autoTitle: String?
    /// What happened before the turns in `history`, for a long conversation.
    var brief: String?
    /// The text of the PDFs and photos attached in the chat.
    var documents: [JotDocument]?
    /// The job under way: its plan (with its project) and the answer that shows it.
    var plan: JotPlan? = nil
    var planMessageID: UUID? = nil
}

struct SavedMessage: Codable {
    var isPerson: Bool
    var text: String
    var changes: [SavedChange]
    var sources: [UUID]
    var steps: [SavedStep]
    var startedAt: Date?
    var finishedAt: Date?
    var wasStopped: Bool
    var isError: Bool
    var request: AssistantRequest?
    var outcome: AssistantModel.RequestOutcome?
    var isAnswer: Bool?
    var usage: TokenUsage?
    var studyResult: StudyResult?
    var studySaved: Bool?
    var isPractice: Bool?
    var practiceAnswers: [StudyAnswer]?
    var plan: JotPlan?
    var reviewAccepted: [Int]?
    var attachments: [AssistantModel.Attachment]?
    var projectReviews: [ProjectReview]?
    var webSources: [WebSource]?
    var images: [GeneratedImage]?
}

struct SavedStep: Codable {
    var title: String
    var activity: String
    var detail: String?
}

struct SavedChange: Codable {
    var id: UUID
    var kind: String
    var pageID: UUID
    var pageTitle: String
    var detail: String
    var due: String?
    var reminder: String?
    var createdPageIDs: [UUID]
    var createdBlockIDs: [UUID]
    var blockID: UUID?
    var previous: TaskSnapshot?
    var previousTitle: String?
    var previousParentID: UUID?
    var previousSortKey: String?
    var edit: PageEdit?
    var database: DatabaseEdit?
}

/// A row in the list of conversations.
struct ConversationSummary: Identifiable, Equatable {
    var id: UUID
    /// The name the person gave it, or the first thing they asked.
    var title: String
    /// The start of Jot's last answer.
    var preview: String
    var updatedAt: Date
    var isPinned = false

    init(_ conversation: SavedConversation) {
        id = conversation.id
        updatedAt = conversation.updatedAt
        isPinned = conversation.isPinned ?? false
        let question = conversation.messages.first { $0.isPerson }?.text ?? ""
        title = conversation.customTitle ?? conversation.autoTitle ?? Self.oneLine(question)
        let answer = conversation.messages.last { !$0.isPerson && !$0.text.isEmpty }?.text ?? ""
        preview = Self.oneLine(BackgroundAnswer.plainText(of: answer))
    }

    /// The text on one line: list items joined with a middle dot, without their bullets.
    static func oneLine(_ text: String) -> String {
        let markers = ["- ", "* ", "• ", "+ "]
        return text.split(whereSeparator: \.isNewline)
            .map { line -> String in
                var line = line.trimmingCharacters(in: .whitespaces)
                if let marker = markers.first(where: line.hasPrefix) { line.removeFirst(marker.count) }
                return line
            }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

// MARK: - Conversions

extension SavedMessage {
    init(_ message: AssistantModel.Message) {
        isPerson = message.role == .person
        text = message.text
        changes = message.changes.map(SavedChange.init)
        sources = message.sources
        steps = message.steps.map { SavedStep(title: $0.title, activity: $0.activity.name, detail: $0.detail) }
        startedAt = message.startedAt
        finishedAt = message.finishedAt
        // An answer cut off when the app closed comes back as stopped.
        wasStopped = message.wasStopped || message.isLive
        isError = message.isError
        request = message.request
        outcome = message.outcome
        isAnswer = message.isAnswer ? true : nil
        usage = message.usage
        studyResult = message.studyResult
        studySaved = message.studySaved ? true : nil
        isPractice = message.isPractice ? true : nil
        practiceAnswers = message.practiceAnswers
        plan = message.plan
        reviewAccepted = message.reviewAccepted
        attachments = message.attachments.isEmpty ? nil : message.attachments
        projectReviews = message.projectReviews.isEmpty ? nil : message.projectReviews
        webSources = message.webSources.isEmpty ? nil : message.webSources
        images = message.images.isEmpty ? nil : message.images
    }

    var message: AssistantModel.Message {
        var message = AssistantModel.Message(role: isPerson ? .person : .jot, text: text)
        message.changes = changes.compactMap(\.change)
        message.sources = sources
        message.steps = steps.map {
            AssistantModel.Step(title: $0.title, activity: .init(name: $0.activity), detail: $0.detail, isDone: true)
        }
        message.startedAt = startedAt
        message.finishedAt = finishedAt
        message.wasStopped = wasStopped
        message.isError = isError
        message.request = request
        message.outcome = outcome
        message.isAnswer = isAnswer ?? false
        message.usage = usage
        message.studyResult = studyResult
        message.studySaved = studySaved ?? false
        message.isPractice = isPractice ?? false
        message.practiceAnswers = practiceAnswers
        message.plan = plan
        message.reviewAccepted = reviewAccepted
        message.attachments = attachments ?? []
        message.projectReviews = projectReviews ?? []
        message.webSources = webSources ?? []
        message.images = images ?? []
        return message
    }
}

extension SavedChange {
    init(_ change: AssistantChange) {
        id = change.id
        kind = change.kind.rawValue
        pageID = change.pageID
        pageTitle = change.pageTitle
        detail = change.detail
        due = change.due?.string
        reminder = change.reminder?.string
        createdPageIDs = change.createdPageIDs
        createdBlockIDs = change.createdBlockIDs
        blockID = change.blockID
        previous = change.previous
        previousTitle = change.previousTitle
        previousParentID = change.previousParentID
        previousSortKey = change.previousSortKey
        edit = change.edit
        database = change.database
    }

    var change: AssistantChange? {
        guard let kind = AssistantChange.Kind(rawValue: kind) else { return nil }
        return AssistantChange(
            id: id,
            kind: kind,
            pageID: pageID,
            pageTitle: pageTitle,
            detail: detail,
            due: due.flatMap(DueDay.init(string:)),
            reminder: reminder.flatMap(ReminderTime.init(string:)),
            createdPageIDs: createdPageIDs,
            createdBlockIDs: createdBlockIDs,
            blockID: blockID,
            previous: previous,
            previousTitle: previousTitle,
            previousParentID: previousParentID,
            previousSortKey: previousSortKey,
            edit: edit,
            database: database
        )
    }
}

extension AssistantModel.Step.Activity {
    var name: String {
        switch self {
        case .thinking: "thinking"
        case .reading: "reading"
        case .creating: "creating"
        case .writing: "writing"
        }
    }

    init(name: String) {
        switch name {
        case "reading": self = .reading
        case "creating": self = .creating
        case "writing": self = .writing
        default: self = .thinking
        }
    }
}
