import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkDesign

/// Whoever the person is dealing with: Jot, or one of their agents. Calls, the browser and whatever
/// else can be with any of them ask here how it's going, what it waits for and how to answer it.
@MainActor
struct Partner {
    let id: UUID
    let app: AppModel

    var isJot: Bool { id == AgentStage.jot }
    private var assistant: AssistantModel { app.assistant }
    private var store: AgentsStore { .shared }
    var agent: Agent? { isJot ? nil : store.agents.first { $0.id == id } }

    var name: String { isJot ? Crew.shared.jotName : agent?.name ?? "" }
    var look: CursorLook { isJot ? Crew.shared.jotLook : agent?.look ?? .of(id) }
    var voice: CallVoice { isJot ? store.jotVoice ?? .jot(inSpanish: CallVoice.isSpanish) : agent?.voice ?? .of(id, inSpanish: CallVoice.isSpanish) }

    // MARK: How it's going

    /// At something, or about to be.
    var isWorking: Bool { isJot ? assistant.isThinking || !assistant.queued.isEmpty : store.isBusy(id) }
    /// What it waits for from the person.
    var request: AssistantRequest? { isJot ? assistant.openRequest : store.request(of: id) }
    /// A question of its own in plain words, answered with words.
    var question: String? { isJot ? nil : store.question(of: id) }
    /// What it's on, in a line.
    var doing: String? {
        if isJot { return assistant.isThinking ? assistant.messages.last?.steps.last { !$0.isDone }?.title : nil }
        return store.isBusy(id) ? app.stage.strip.flatMap { $0.agent == id && $0.state == .working ? $0.line : nil } : nil
    }
    /// What it does this very moment, for whoever is only hearing it: on a page, what it does there.
    /// Nothing between one thing and the next.
    var live: String? {
        guard isWorking else { return nil }
        #if os(iOS)
        let browser = JotBrowser.shared
        if let hand = isJot ? browser.jot : browser.agents.first(where: { $0.id == id }), hand.isActing, let line = hand.line { return line }
        #endif
        let line = isJot ? assistant.messages.last { $0.isLive }?.steps.last { !$0.isDone }?.title : store.doing[id]
        return line.flatMap { AssistantModel.pauses.contains($0) ? nil : $0 }
    }
    /// What it's answering, as it's being written; only Jot's comes a word at a time.
    var saying: String? {
        guard isJot, let message = assistant.messages.last(where: \.isLive), let step = message.steps.last, step.activity == .writing, AssistantModel.pauses.contains(step.title), !message.text.isEmpty else { return nil }
        return BackgroundAnswer.plainText(of: message.text)
    }
    /// It's making something, or it's on the web: worth looking at.
    var isShowingWork: Bool { isJot ? assistant.isShowingWork : store.isBusy(id) && app.stage.actors.first { $0.id == id }?.mood == .writing }
    /// The last thing it said, as one would say it.
    var answer: String {
        if isJot { return assistant.messages.last { $0.role == .jot && $0.call == nil }.map { BackgroundAnswer.plainText(of: $0.text) } ?? "" }
        if let trouble = store.trouble[id] { return trouble }
        guard let run = store.latest[id], run.status.isOver else { return "" }
        return run.summary.map { BackgroundAnswer.plainText(of: AgentText.clean($0)) } ?? (run.status == .failed ? AgentText.trouble(run.error) : "")
    }
    /// The last thing it was asked.
    var asked: String? { isJot ? assistant.messages.last { $0.role == .person && $0.news == nil }?.text : store.lastAsked[id] }

    // MARK: Telling it

    /// Something said on a call, with what had been said before it. At work already, it reads it as soon as
    /// it can.
    func ask(_ words: String, said: String, context: ModelContext) {
        if isJot { assistant.ask(words, after: said, openPageID: app.visiblePageID, context: context) } else if let agent { store.tell(agent, words, said: said, on: app.stage) }
    }

    func reply(_ reply: AssistantModel.RequestReply, context: ModelContext) {
        if isJot { assistant.respond(reply, openPageID: app.visiblePageID, context: context) } else if let agent { Task { try? await store.respond(reply, by: agent, on: app.stage) } }
    }

    func stop() { if isJot { assistant.stop() } else { Task { await store.stopWork(of: id) } } }

    func keep(_ call: CallNote) { if isJot { assistant.keepCall(call) } else { store.keep(call, with: id) } }

    func openThread() { if isJot { app.openJot() } else if app.openAgentID != id || !app.stage.showsThread { app.openAgent(id) } }
}

extension AppModel {
    var jot: Partner { Partner(id: AgentStage.jot, app: self) }
    func partner(_ id: UUID?) -> Partner { Partner(id: id ?? AgentStage.jot, app: self) }

    #if os(iOS)
    /// Who has something to do with the page in front: whoever waits for a yes about the web, or is on it.
    var webPartner: Partner {
        let browser = JotBrowser.shared
        if let agent = browser.agents.first(where: { hand in
            guard case .permission(let permission) = AgentsStore.shared.request(of: hand.id) else { return false }
            return BrowserTools.names.contains(permission.tool)
        }) { return partner(agent.id) }
        if let hand = browser.front.flatMap(browser.hand(on:)), browser.agents.contains(where: { $0 === hand }), hand.line != nil { return partner(hand.id) }
        return front
    }
    #endif
}

extension CallVoice {
    /// The app's own language.
    static var isSpanish: Bool { Locale.current.language.languageCode?.identifier == "es" }
}
