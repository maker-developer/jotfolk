import Foundation
import JotfolkCore
import JotfolkData

/// Jot's conversations, kept on this device so they survive closing the app: one small JSON
/// file each, in Application Support. They never go to iCloud or anywhere else.
///
/// Each file holds what the person sees (messages, cards, steps) and what the model needs to
/// go on (the raw history), so an old conversation can be opened and continued.
final class ConversationStore {
    /// How many conversations are kept; the oldest go first.
    static let limit = 50

    private let folder: URL?

    init(folderName: String = "Jot Conversations") {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        folder = base?.appendingPathComponent(folderName, isDirectory: true)
        if let folder {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    /// Every saved conversation, newest first, as list rows.
    func summaries() -> [ConversationSummary] {
        all().map(ConversationSummary.init)
    }

    func load(_ id: UUID) -> SavedConversation? {
        guard let url = url(for: id), let data = try? Data(contentsOf: url) else { return nil }
        return try? Self.decoder.decode(SavedConversation.self, from: data)
    }

    func save(_ conversation: SavedConversation) {
        guard let url = url(for: conversation.id), let data = try? Self.encoder.encode(conversation) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        prune()
    }

    func delete(_ id: UUID) {
        guard let url = url(for: id) else { return }
        try? FileManager.default.removeItem(at: url)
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
}

/// A row in the list of conversations.
struct ConversationSummary: Identifiable, Equatable {
    var id: UUID
    /// The first thing the person asked.
    var title: String
    /// The start of Jot's last answer.
    var preview: String
    var updatedAt: Date

    init(_ conversation: SavedConversation) {
        id = conversation.id
        updatedAt = conversation.updatedAt
        let question = conversation.messages.first { $0.isPerson }?.text ?? ""
        title = Self.oneLine(question)
        let answer = conversation.messages.last { !$0.isPerson && !$0.text.isEmpty }?.text ?? ""
        preview = Self.oneLine(BackgroundAnswer.plainText(of: answer))
    }

    /// The text on one line: list items joined with a middle dot, without their bullets.
    private static func oneLine(_ text: String) -> String {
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
            previous: previous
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
