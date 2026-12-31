import Foundation
import JotfolkCore
import JotfolkData

/// Jot's thread, kept on this device so it survives closing the app: one JSON file in the
/// account's folder. It syncs with the account's other devices, like the pages: a change here
/// waits in an outbox until the sync sends it.
///
/// It holds what the person sees (messages, cards, steps) and what the model needs to go on (the
/// raw history). There's only one, the same on every device; earlier versions kept many chats.
final class ConversationStore {
    /// The same id on every device, so they all write the same thread.
    static let thread = UUID(uuid: (0x4A, 0x4F, 0x54, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, 1))
    /// Who signs the records of the chats erased on the server.
    static let eraser = "erase"

    private let folder: URL
    /// Where earlier versions kept their chats: not read any more.
    private let old: URL
    private var outbox: Outbox?
    /// The outbox as it was when the sync took it, to clear only what was sent.
    private var taken: Int?
    /// Called after the thread is saved here (the sync sends it soon).
    var onChange: (() -> Void)?

    private struct Outbox: Codable {
        var changedAt: Date
        var revision: Int
    }

    init(folder: URL, old: URL) {
        self.folder = folder
        self.old = old
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        outbox = (try? Data(contentsOf: outboxURL)).flatMap { try? JSONDecoder().decode(Outbox.self, from: $0) }
    }

    func load() -> SavedConversation? {
        (try? Data(contentsOf: url)).flatMap { try? Self.decoder.decode(SavedConversation.self, from: $0) }
    }

    func save(_ conversation: SavedConversation) {
        guard write(conversation) else { return }
        outbox = Outbox(changedAt: .now, revision: (outbox?.revision ?? 0) + 1)
        writeOutbox()
        onChange?()
    }

    // MARK: - Sync

    /// The thread, if it changed here since the last sync.
    func pendingRecords() -> [SyncRecord] {
        taken = outbox?.revision
        guard outbox != nil, let data = try? Data(contentsOf: url), let object = (try? JSONValue(data: data))?.objectValue, let saved = load() else { return [] }
        return [SyncRecord(kind: .conversation, id: Self.thread, data: object, modifiedAt: saved.updatedAt)]
    }

    /// The sync sent it: it leaves the outbox, unless it changed again meanwhile.
    func sent(_ records: [SyncRecord]) {
        if records.contains(where: { $0.id == Self.thread }), outbox?.revision == taken { outbox = nil }
        taken = nil
        writeOutbox()
    }

    /// Takes in the thread as another device left it, unless it changed here since. Answers
    /// whether it did. The chats of earlier versions never come back; once erased for the
    /// account, what this device kept of them goes too.
    func apply(_ records: [SyncRecord]) -> Bool {
        var changed = false
        for record in records {
            guard record.id == Self.thread else {
                if record.deleted {
                    let gone = record.deviceID == Self.eraser ? old : old.appendingPathComponent(record.id.uuidString).appendingPathExtension("json")
                    try? FileManager.default.removeItem(at: gone)
                }
                continue
            }
            if let outbox, outbox.changedAt > record.modifiedAt { continue }
            guard !record.deleted, let data = try? JSONValue.object(record.data).data(),
                  let conversation = try? Self.decoder.decode(SavedConversation.self, from: data), write(conversation) else { continue }
            outbox = nil
            writeOutbox()
            changed = true
        }
        return changed
    }

    // MARK: - Files

    private var url: URL { folder.appendingPathComponent("thread.json") }
    private var outboxURL: URL { folder.appendingPathComponent("Sync Outbox.data") }

    private func writeOutbox() {
        guard let outbox, let data = try? JSONEncoder().encode(outbox) else {
            try? FileManager.default.removeItem(at: outboxURL)
            return
        }
        try? data.write(to: outboxURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func write(_ conversation: SavedConversation) -> Bool {
        guard let data = try? Self.encoder.encode(conversation) else { return false }
        return (try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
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
    var room: JotRoom?
    var news: WatchNews?
    var projectReviews: [ProjectReview]?
    var webSources: [WebSource]?
    var images: [GeneratedImage]?
    var given: [Handout]?
    var cards: [WebCardGroup]?
    var places: [PlaceGroup]?
    var call: CallNote?
    var helpers: [HelperNote]?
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
    var memory: ChangeMemory?
    /// The pages that went to the Trash with that one.
    var others: [UUID]?
}

enum OneLine {
    /// The text on one line: list items joined with a middle dot, without their bullets.
    static func of(_ text: String) -> String {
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
        changes = message.changes.map { SavedChange($0) }
        sources = message.sources
        steps = message.steps.map { SavedStep(title: $0.title, activity: $0.activity.name, detail: $0.detail) }
        startedAt = message.startedAt
        finishedAt = message.finishedAt
        // An answer cut off when the app closed comes back as stopped.
        wasStopped = message.wasStopped || message.isLive
        isError = message.isError
        // Settled, it's what was allowed and where: not what the page said nor what was written.
        if case .permission(let permission)? = message.request, message.outcome != .waiting { request = .permission(permission.settled) } else { request = message.request }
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
        room = message.room
        news = message.news
        projectReviews = message.projectReviews.isEmpty ? nil : message.projectReviews
        webSources = message.webSources.isEmpty ? nil : message.webSources
        images = message.images.isEmpty ? nil : message.images
        given = message.given.isEmpty ? nil : message.given
        cards = message.cards.isEmpty ? nil : message.cards
        places = message.places.isEmpty ? nil : message.places
        call = message.call
        helpers = message.helpers.isEmpty ? nil : message.helpers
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
        message.room = room
        message.news = news
        message.projectReviews = projectReviews ?? []
        message.webSources = webSources ?? []
        message.cards = cards ?? []
        message.places = places ?? []
        message.call = call
        // One that was at it when the app closed isn't any more.
        message.helpers = (helpers ?? []).map { helper in
            var helper = helper
            if helper.state == .working, helper.run == nil { helper.state = .stopped }
            return helper
        }
        message.images = images ?? []
        message.given = given ?? []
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
        memory = change.memory
        database = change.database
        others = change.otherPageIDs.isEmpty ? nil : change.otherPageIDs
    }

    var change: AssistantChange? {
        guard let kind = AssistantChange.Kind(rawValue: kind) else { return nil }
        var change = AssistantChange(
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
            database: database,
            memory: memory
        )
        change.otherPageIDs = others ?? []
        return change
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
