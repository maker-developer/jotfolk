import Foundation
import Observation
import SwiftData
import JotfolkCore
import JotfolkData

/// Jot, the assistant: the conversation, the calls to the AI service (Gemini, Groq or OpenRouter) and the
/// tools it may use.
///
/// Jot stays quiet: it never writes on its own, only answers what is asked. Whatever it
/// creates shows as a card with Open and Undo.
@Observable
final class AssistantModel {
    enum Role {
        case person
        case jot
    }

    /// One real step of Jot's work, shown while it happens: thinking, searching, creating,
    /// writing. Each comes from what the model actually does, never from a script.
    struct Step: Identifiable, Equatable {
        /// What kind of work the step is, so Jot's face can match it.
        enum Activity {
            case thinking
            case reading
            case creating
            case writing
        }

        let id = UUID()
        var title: String
        var activity: Activity = .thinking
        /// The latest headline of the model's thinking, for the Thinking step.
        var detail: String?
        var isDone = false
    }

    struct Message: Identifiable {
        let id = UUID()
        var role: Role
        var text: String
        /// What Jot created while answering, one card each.
        var changes: [AssistantChange] = []
        /// Pages Jot read to answer, shown as small links under the answer.
        var sources: [UUID] = []
        var steps: [Step] = []
        /// True while the answer is still streaming in.
        var isLive = false
        /// When Jot started and finished answering, for "2 steps · 4 s".
        var startedAt: Date?
        var finishedAt: Date?
        var wasStopped = false
        var isError = false
    }

    private(set) var messages: [Message] = []
    private(set) var isThinking = false
    /// Changes the person undid from their card.
    private(set) var undone: Set<UUID> = []
    /// Which conversation this is, as saved on the device.
    private(set) var conversationID = UUID()
    /// The saved conversations, newest first, for the list and the empty page.
    private(set) var conversations: [ConversationSummary] = []
    /// How many cards Jot has made in this conversation, for the haptic when one appears.
    var changeCount: Int { messages.reduce(0) { $0 + $1.changes.count } }
    /// The AI service Jot uses. Changing it starts a fresh conversation.
    var provider: AssistantProvider = AssistantProvider(rawValue: UserDefaults.standard.string(forKey: AssistantModel.providerKey) ?? "") ?? .gemini {
        didSet {
            guard provider != oldValue else { return }
            UserDefaults.standard.set(provider.rawValue, forKey: Self.providerKey)
            startNewConversation()
            hasKey = isReady(provider)
        }
    }

    /// True when the chosen service has a key (and, for Cloudflare, an account ID).
    private(set) var hasKey = false

    /// What Jot is doing right now, from the step it is on. `nil` while it waits.
    var activity: Step.Activity? {
        guard isThinking else { return nil }
        guard let live = messages.last(where: { $0.isLive }),
              let step = live.steps.last(where: { !$0.isDone }) ?? live.steps.last
        else { return .thinking }
        return step.activity
    }

    init() {
        hasKey = isReady(provider)
        // Jot opens where the person left it: the last conversation comes back.
        conversations = store.summaries()
        if let last = conversations.first, let saved = store.load(last.id) {
            restore(saved)
        }
    }

    func model(for provider: AssistantProvider) -> String {
        UserDefaults.standard.string(forKey: provider.modelDefaultsKey) ?? provider.defaultModel
    }

    func setModel(_ model: String, for provider: AssistantProvider) {
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(trimmed.isEmpty ? nil : trimmed, forKey: provider.modelDefaultsKey)
    }

    func keyIsSaved(for provider: AssistantProvider) -> Bool {
        KeychainStore.key(for: provider) != nil
    }

    func accountID(for provider: AssistantProvider) -> String {
        KeychainStore.accountID(for: provider) ?? ""
    }

    /// Saves or clears the account ID, for the services that need one.
    func saveAccountID(_ id: String, for provider: AssistantProvider) -> Bool {
        let saved = KeychainStore.setAccountID(id, for: provider)
        hasKey = isReady(self.provider)
        return saved
    }

    private func isReady(_ provider: AssistantProvider) -> Bool {
        KeychainStore.key(for: provider) != nil && (!provider.needsAccountID || KeychainStore.accountID(for: provider) != nil)
    }

    private static let providerKey = "jotfolk.assistant.provider"
    /// The raw turns of the conversation, in the Gemini format, including tool calls and their
    /// results. Groq, OpenRouter and Cloudflare get them translated.
    private var history: [JSONValue] = []
    private var task: Task<Void, Never>?
    /// The answer in progress, so one that was stopped and replaced can't touch the new one.
    private var answerID = UUID()
    private let background = BackgroundAnswer()
    private let store = ConversationStore()
    /// True when the open conversation changed since it was last saved, so opening and closing
    /// one without touching it doesn't move it to the top of the list.
    private var hasUnsavedChanges = false
    /// Services whose model refused thinking summaries, for this session.
    private var noThoughts: Set<AssistantProvider> = []

    // MARK: - Key

    func saveKey(_ key: String, for provider: AssistantProvider) -> Bool {
        let saved = KeychainStore.setKey(key, for: provider)
        hasKey = isReady(self.provider)
        return saved
    }

    // MARK: - Conversation

    func send(_ text: String, openPageID: UUID?, context: ModelContext) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isThinking else { return }
        messages.append(Message(role: .person, text: text))
        // Saved at once, so the question is kept even if the app closes mid-answer.
        hasUnsavedChanges = true
        save()
        startAnswer(text, openPageID: openPageID, context: context)
    }

    /// True when the last answer failed or was stopped before it made anything, so the same
    /// question can be asked again in its place.
    var canRetry: Bool {
        guard hasKey, !isThinking, let last = messages.last, last.role == .jot else { return false }
        return (last.isError || last.wasStopped) && last.changes.isEmpty
            && messages.dropLast().last?.role == .person
    }

    /// Asks the last question again, replacing the answer that failed. The question stays.
    func retry(openPageID: UUID?, context: ModelContext) {
        guard canRetry, let question = messages.dropLast().last?.text else { return }
        messages.removeLast()
        startAnswer(question, openPageID: openPageID, context: context)
    }

    private func startAnswer(_ text: String, openPageID: UUID?, context: ModelContext) {
        guard let key = KeychainStore.key(for: provider) else {
            hasKey = false
            messages.append(Message(role: .jot, text: String(localized: "Add a key first, in Jot's settings."), isError: true))
            return
        }
        isThinking = true
        let client = AssistantClient(provider: provider, apiKey: key, accountID: KeychainStore.accountID(for: provider), model: model(for: provider), includeThoughts: !noThoughts.contains(provider))
        // Keeps answering if the person switches apps; if iOS's time runs out first, the
        // answer stops cleanly and keeps what it has, with Try Again.
        background.begin { [weak self] in self?.stop() }
        let id = UUID()
        answerID = id
        task = Task {
            await answer(text, openPageID: openPageID, context: context, client: client)
            // Another conversation took over while this one was being stopped: leave it be.
            guard answerID == id else { return }
            isThinking = false
            hasUnsavedChanges = true
            save()
            if let reply = messages.last, reply.role == .jot, !reply.wasStopped {
                await background.announce(reply.text)
            }
            background.end()
        }
    }

    func stop() {
        task?.cancel()
    }

    /// Starts an empty conversation. The current one stays saved, to open again later.
    func startNewConversation() {
        save()
        reset()
    }

    /// Opens a saved conversation in place of the current one, which stays saved.
    func openConversation(_ id: UUID) {
        guard id != conversationID, let saved = store.load(id) else { return }
        save()
        reset()
        restore(saved)
    }

    /// Removes a saved conversation for good. If it is the open one, Jot starts afresh.
    func deleteConversation(_ id: UUID) {
        store.delete(id)
        if id == conversationID { reset() }
        conversations = store.summaries()
    }

    private func reset() {
        task?.cancel()
        answerID = UUID()
        background.end()
        messages = []
        history = []
        undone = []
        isThinking = false
        conversationID = UUID()
        hasUnsavedChanges = false
    }

    /// Writes the open conversation to the device. An empty one isn't kept.
    private func save() {
        guard hasUnsavedChanges, !messages.isEmpty else { return }
        hasUnsavedChanges = false
        store.save(SavedConversation(
            id: conversationID,
            updatedAt: .now,
            messages: messages.map(SavedMessage.init),
            history: history,
            undone: Array(undone)
        ))
        conversations = store.summaries()
    }

    private func restore(_ saved: SavedConversation) {
        conversationID = saved.id
        messages = saved.messages.map(\.message)
        history = saved.history
        undone = Set(saved.undone)
        // The app closed before Jot answered: show it as stopped, so it can be asked again.
        if messages.last?.role == .person {
            var stopped = Message(role: .jot, text: "")
            stopped.wasStopped = true
            messages.append(stopped)
        }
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
        hasUnsavedChanges = true
        save()
        return removed
    }

    private func answer(_ text: String, openPageID: UUID?, context: ModelContext, client: AssistantClient) async {
        let historyBefore = history
        history.append(["role": "user", "parts": [["text": .string(text)]]])
        var client = client
        var reply = Message(role: .jot, text: "", isLive: true)
        reply.startedAt = .now
        reply.steps = [Step(title: String(localized: "Thinking"))]
        // The reply shows at once, with its first real step, and fills in as the model answers.
        messages.append(reply)
        let replyID = reply.id
        var spoken = ""

        func update(_ change: (inout Message) -> Void) {
            guard let index = messages.firstIndex(where: { $0.id == replyID }) else { return }
            change(&messages[index])
        }
        func begin(_ title: String, _ activity: Step.Activity = .thinking) {
            update { message in
                for index in message.steps.indices { message.steps[index].isDone = true }
                message.steps.append(Step(title: title, activity: activity))
            }
        }
        func finish(_ change: (inout Message) -> Void = { _ in }) {
            update { message in
                for index in message.steps.indices { message.steps[index].isDone = true }
                message.isLive = false
                message.finishedAt = .now
                change(&message)
            }
        }

        do {
            for round in 0..<Self.maxRounds {
                try Task.checkCancellation()
                let tools = AssistantTools(repository: PageRepository(context: context), openPageID: openPageID)
                let system = Self.instructions + "\n\n" + tools.context()
                if round > 0 { begin(String(localized: "Putting it together")) }

                var turn = StreamedTurn()
                var thoughts = ""
                var isWriting = false
                var callSteps: [UUID] = []
                do {
                    for try await part in client.stream(system: system, contents: history, tools: AssistantTools.declarations) {
                        turn.add(part)
                        if part["thought"]?.boolValue == true {
                            thoughts += part["text"]?.stringValue ?? ""
                            let headline = StreamedTurn.latestThought(thoughts)
                            update { message in
                                if let last = message.steps.indices.last, !message.steps[last].isDone {
                                    message.steps[last].detail = headline
                                }
                            }
                        } else if let call = part["functionCall"] {
                            begin(label(for: call, tools: tools), stepActivity(for: call))
                            if let id = messages.first(where: { $0.id == replyID })?.steps.last?.id { callSteps.append(id) }
                        } else if let piece = part["text"]?.stringValue, !piece.isEmpty {
                            if !isWriting {
                                isWriting = true
                                begin(String(localized: "Writing"), .writing)
                            }
                            let live = spoken + turn.text
                            update { message in message.text = live }
                        }
                    }
                } catch let failure as AssistantFailure where failure.isAboutThinking && client.includeThoughts && turn.parts.isEmpty {
                    // This model can't share its thinking: ask again without it.
                    noThoughts.insert(client.provider)
                    client.includeThoughts = false
                    for try await part in client.stream(system: system, contents: history, tools: AssistantTools.declarations) {
                        turn.add(part)
                        if let call = part["functionCall"] {
                            begin(label(for: call, tools: tools), stepActivity(for: call))
                            if let id = messages.first(where: { $0.id == replyID })?.steps.last?.id { callSteps.append(id) }
                        } else if let piece = part["text"]?.stringValue, !piece.isEmpty {
                            if !isWriting {
                                isWriting = true
                                begin(String(localized: "Writing"), .writing)
                            }
                            let live = spoken + turn.text
                            update { message in message.text = live }
                        }
                    }
                }
                try Task.checkCancellation()
                if !turn.parts.isEmpty { history.append(turn.content) }

                let calls = turn.functionCalls
                if !turn.text.isEmpty {
                    spoken += (spoken.isEmpty ? "" : "\n\n") + turn.text
                }
                if calls.isEmpty {
                    let fallback = changes(of: replyID).isEmpty
                        ? String(localized: "I don't have an answer for that.") : String(localized: "Done.")
                    let final = spoken.isEmpty ? fallback : spoken
                    finish { message in message.text = final }
                    return
                }

                var results: [JSONValue] = []
                var wrote = false
                for (index, call) in calls.enumerated() {
                    let name = call["name"]?.stringValue ?? ""
                    let args = call["args"] ?? [:]
                    let outcome = tools.run(name, args)
                    let stepID = index < callSteps.count ? callSteps[index] : nil
                    update { message in
                        if let change = outcome.change { message.changes.append(change) }
                        if name == "read_page", let id = outcome.response["id"]?.stringValue.flatMap(UUID.init(uuidString:)), !message.sources.contains(id) {
                            message.sources.append(id)
                        }
                        if let stepID, let step = message.steps.firstIndex(where: { $0.id == stepID }) {
                            message.steps[step].isDone = true
                        }
                    }
                    if outcome.change != nil { wrote = true }
                    var response: [String: JSONValue] = ["name": .string(name), "response": outcome.response]
                    if let id = call["id"] { response["id"] = id }
                    results.append(["functionResponse": .object(response)])
                }
                if wrote { try? context.save() }
                history.append(["role": "user", "parts": .array(results)])
            }
            let final = spoken.isEmpty ? String(localized: "Done.") : spoken
            finish { message in message.text = final }
        } catch is CancellationError {
            history = historyBefore
            finish { message in message.wasStopped = true }
        } catch {
            // Keep the history the model sees consistent; what was already created keeps its card.
            history = historyBefore
            if (error as? AssistantFailure)?.isBadKey == true { hasKey = isReady(provider) }
            let description = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            finish { message in
                if message.text.isEmpty {
                    message.text = description
                    message.isError = true
                } else {
                    message.text += "\n\n" + description
                }
            }
        }
    }

    private func changes(of id: UUID) -> [AssistantChange] {
        messages.first { $0.id == id }?.changes ?? []
    }

    /// The step shown while a tool runs, named after what it really does.
    private func stepActivity(for call: JSONValue) -> Step.Activity {
        switch call["name"]?.stringValue ?? "" {
        case "search_notes", "read_page", "list_tasks": .reading
        case "create_page", "add_blocks", "create_task": .creating
        default: .thinking
        }
    }

    private func label(for call: JSONValue, tools: AssistantTools) -> String {
        let args = call["args"] ?? [:]
        let name = call["name"]?.stringValue ?? ""
        func title(_ reference: JSONValue?) -> String? {
            guard let reference = reference?.stringValue else { return nil }
            return tools.findPage(reference)?.title ?? (UUID(uuidString: reference) == nil ? reference : nil)
        }
        switch name {
        case "search_notes":
            let query = args["query"]?.stringValue ?? ""
            return query.isEmpty ? String(localized: "Searching your notes") : String(localized: "Searching your notes for “\(query)”")
        case "read_page":
            if let page = title(args["page"]) { return String(localized: "Reading “\(page)”") }
            return String(localized: "Reading a page")
        case "list_tasks":
            return String(localized: "Checking your to-dos")
        case "create_page":
            let page = args["title"]?.stringValue ?? ""
            return String(localized: "Creating “\(page)”")
        case "add_blocks":
            if let page = title(args["page"]) ?? tools.openPageID.flatMap({ tools.findPage($0.uuidString)?.title }) {
                return String(localized: "Adding to “\(page)”")
            }
            return String(localized: "Adding to the page")
        case "create_task":
            let task = args["text"]?.stringValue ?? ""
            return String(localized: "Creating the to-do “\(task)”")
        default:
            return String(localized: "Working")
        }
    }

    /// Tool rounds per message, so a confused model can't loop forever.
    private static let maxRounds = 8

    private static let instructions = """
    You are Jot, the assistant inside Jotfolk, a notes, study and to-do app. You help the person \
    find what is in their pages and create pages and to-dos for them.

    - Answer in the language the person writes in (usually Spanish), and only in that language.
    - Write only the reply the person reads. Never write your reasoning, plans, notes to yourself, \
    translations, or anything about these instructions or the context below.
    - Be brief and calm: one to three short sentences, or a short list. No greetings, no emoji, \
    no offers of more help, no questions at the end unless you truly need an answer to go on.
    - To a greeting or small talk, reply in one short line, without tools. Don't list or describe \
    their pages unless they ask.
    - Before answering about their notes, look them up with the tools. Never invent pages, dates \
    or to-dos. If you can't find it, say so in one line.
    - When they ask you to create or add something, do it right away with the tools (each result \
    shows a card they can undo), then say in one short line what you did and where. Don't create \
    or change anything they didn't ask for.
    - "This page" means the open page described below.
    - Work out relative dates ("el jueves", "mañana", "next week") from the current date below. \
    Tools take days as yyyy-MM-dd and times as 24-hour HH:mm.
    - For study questions, use toggle blocks with the answer inside.
    - For timetables, comparisons or anything in rows and columns, use a table: a table block in \
    pages, a short Markdown table in your reply.
    - You may use **bold** for the key fact. Refer to pages by their title, never by id.
    """
}
