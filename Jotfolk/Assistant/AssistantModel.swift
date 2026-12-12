import Foundation
import Observation
import SwiftData
import JotfolkCore
import JotfolkData

/// Jot, the assistant: the conversation, the calls to Gemini and the tools it may use.
///
/// Jot stays quiet: it never writes on its own, only answers what is asked. Whatever it
/// creates shows as a card with Open and Undo.
@Observable
final class AssistantModel {
    enum Role {
        case person
        case jot
    }

    struct Message: Identifiable {
        let id = UUID()
        var role: Role
        var text: String
        /// What Jot created while answering, one card each.
        var changes: [AssistantChange] = []
        /// Pages Jot read to answer, shown as small links under the answer.
        var sources: [UUID] = []
        var isError = false
    }

    private(set) var messages: [Message] = []
    private(set) var isThinking = false
    /// Changes the person undid from their card.
    private(set) var undone: Set<UUID> = []
    private(set) var hasKey = KeychainStore.geminiKey != nil

    var model: String {
        get { UserDefaults.standard.string(forKey: Self.modelKey) ?? GeminiClient.defaultModel }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            UserDefaults.standard.set(trimmed.isEmpty ? nil : trimmed, forKey: Self.modelKey)
        }
    }

    private static let modelKey = "jotfolk.assistant.model"
    /// The raw turns sent to Gemini, including tool calls and their results.
    private var history: [JSONValue] = []
    private var task: Task<Void, Never>?

    // MARK: - Key

    func saveKey(_ key: String) -> Bool {
        let saved = KeychainStore.setGeminiKey(key)
        hasKey = KeychainStore.geminiKey != nil
        return saved
    }

    // MARK: - Conversation

    func send(_ text: String, openPageID: UUID?, context: ModelContext) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isThinking else { return }
        messages.append(Message(role: .person, text: text))
        guard let key = KeychainStore.geminiKey else {
            hasKey = false
            messages.append(Message(role: .jot, text: String(localized: "Add your Gemini key first, in Jot's settings."), isError: true))
            return
        }
        isThinking = true
        task = Task {
            await answer(text, openPageID: openPageID, context: context, client: GeminiClient(apiKey: key, model: model))
            isThinking = false
        }
    }

    func stop() {
        task?.cancel()
    }

    func clear() {
        task?.cancel()
        messages = []
        history = []
        undone = []
        isThinking = false
    }

    /// Removes what a card created. Returns the pages that went away, so they can be left.
    func undo(_ change: AssistantChange, context: ModelContext) -> Set<UUID> {
        guard !undone.contains(change.id) else { return [] }
        let removed = AssistantTools(repository: PageRepository(context: context)).undo(change)
        try? context.save()
        undone.insert(change.id)
        // Tell the model, so it doesn't speak of the page as if it were still there.
        history.append(["role": "user", "parts": [["text": .string("(I undid this: \(change.kind.rawValue) “\(change.pageTitle)”.)")]]])
        history.append(["role": "model", "parts": [["text": "Ok."]]])
        return removed
    }

    private func answer(_ text: String, openPageID: UUID?, context: ModelContext, client: GeminiClient) async {
        let historyBefore = history
        history.append(["role": "user", "parts": [["text": .string(text)]]])
        var changes: [AssistantChange] = []
        var sources: [UUID] = []

        do {
            for _ in 0..<Self.maxRounds {
                try Task.checkCancellation()
                let tools = AssistantTools(repository: PageRepository(context: context), openPageID: openPageID)
                let system = Self.instructions + "\n\n" + tools.context()
                let reply = try await client.generate(system: system, contents: history, tools: AssistantTools.declarations)
                try Task.checkCancellation()
                history.append(reply)

                let parts = reply["parts"]?.arrayValue ?? []
                let calls = parts.compactMap { $0["functionCall"] }
                if calls.isEmpty {
                    let answer = parts
                        .filter { $0["thought"]?.boolValue != true }
                        .compactMap { $0["text"]?.stringValue }
                        .joined()
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    let fallback = changes.isEmpty ? String(localized: "I don't have an answer for that.") : String(localized: "Done.")
                    messages.append(Message(role: .jot, text: answer.isEmpty ? fallback : answer, changes: changes, sources: sources))
                    return
                }

                var results: [JSONValue] = []
                for call in calls {
                    let name = call["name"]?.stringValue ?? ""
                    let args = call["args"] ?? [:]
                    let outcome = tools.run(name, args)
                    if let change = outcome.change { changes.append(change) }
                    if name == "read_page", let id = outcome.response["id"]?.stringValue.flatMap(UUID.init(uuidString:)), !sources.contains(id) {
                        sources.append(id)
                    }
                    var response: [String: JSONValue] = ["name": .string(name), "response": outcome.response]
                    if let id = call["id"] { response["id"] = id }
                    results.append(["functionResponse": .object(response)])
                }
                if !changes.isEmpty { try? context.save() }
                history.append(["role": "user", "parts": .array(results)])
            }
            messages.append(Message(role: .jot, text: String(localized: "Done."), changes: changes, sources: sources))
        } catch is CancellationError {
            history = historyBefore
            if !changes.isEmpty {
                messages.append(Message(role: .jot, text: String(localized: "Stopped."), changes: changes))
            }
        } catch {
            // Keep the history the model sees consistent; what was already created keeps its card.
            history = historyBefore
            if (error as? GeminiClient.Failure) == .badKey { hasKey = KeychainStore.geminiKey != nil }
            let text = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            messages.append(Message(role: .jot, text: text, changes: changes, isError: true))
        }
    }

    /// Tool rounds per message, so a confused model can't loop forever.
    private static let maxRounds = 8

    private static let instructions = """
    You are Jot, the assistant inside Jotfolk, a notes, study and to-do app. You help the person \
    find what is in their pages and create pages and to-dos for them.

    - Answer in the language the person writes in (usually Spanish).
    - Be brief and calm: one to three short sentences, or a short list. No greetings, no emoji, \
    no offers of more help, no questions at the end unless you truly need an answer to go on.
    - Before answering about their notes, look them up with the tools. Never invent pages, dates \
    or to-dos. If you can't find it, say so in one line.
    - When they ask you to create or add something, do it right away with the tools (each result \
    shows a card they can undo), then say in one short line what you did and where. Don't create \
    or change anything they didn't ask for.
    - "This page" means the open page described below.
    - Work out relative dates ("el jueves", "mañana", "next week") from the current date below. \
    Tools take days as yyyy-MM-dd and times as 24-hour HH:mm.
    - For study questions, use toggle blocks with the answer inside.
    - You may use **bold** for the key fact. Refer to pages by their title, never by id.
    """
}
