import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The hands of the person's agents in the app. An agent thinks on the server; with the app open,
// what it wants done here is done here, by the same tools as Jot's, with its cursor in front.

/// Where the person is, in words an AI reads: Jot with every message, the agents with theirs.
@MainActor
enum AppSense {
    /// This device, so that only the one the person wrote from carries out what's asked.
    static let device: String = {
        let key = "agents.device"
        if let known = UserDefaults.standard.string(forKey: key) { return known }
        let new = UUID().uuidString
        UserDefaults.standard.set(new, forKey: key)
        return new
    }()

    private static var name: String {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #else
        "Mac"
        #endif
    }

    /// Who they are, for Jot and the agents, in writing and on calls. They can have changed their
    /// name since it was last said, and what's remembered would go on with the old one.
    static var person: String {
        guard let name = AccountSpaces.shared.current?.personName, !name.isEmpty else { return "" }
        return "The person's name is \(name). If you call them by name it's this one, even if another was used before or is in what you remember. "
    }

    /// How they call Jot, when they've given it another name.
    static var jot: String { Crew.shared.jotName == Crew.jotName ? "" : "They've named you \(Crew.shared.jotName): that's what you're called now, not Jot. " }

    static func describe(_ app: AppModel, _ repository: PageRepository) -> String {
        var lines: [String] = []
        if app.usesTabs {
            let inThread = app.tab == .jot
            let tab = inThread ? app.cameFrom : app.tab
            let place = screen(tab, app.path(of: tab).last, app, repository)
            lines.append(inThread ? "On the \(name), in your thread. Before coming to it they were \(place)" : "On the \(name), \(place)")
        } else {
            lines.append("On the \(name), \(screen(app.selection, app, repository)) Your thread is beside it.")
        }
        return lines.joined(separator: " ")
    }

    private static func screen(_ tab: AppTab, _ route: Route?, _ app: AppModel, _ repository: PageRepository) -> String {
        switch route {
        case .page(let id): return page(id, repository)
        case .folder(let id): return page(id, repository)
        case .smart(let id): return "in the folder that fills itself “\(LibraryStore.shared.saved(id)?.name ?? "")”."
        case .trash: return "in the Trash."
        case nil:
            switch tab {
            case .calendar: return calendar(app)
            case .account: return "on their account and the app's settings, which are only theirs."
            default: return "on Projects, looking at all their folders and pages."
            }
        }
    }

    private static func screen(_ item: SidebarItem?, _ app: AppModel, _ repository: PageRepository) -> String {
        switch item {
        case .page(let id), .folder(let id): page(id, repository)
        case .smart(let id): "in the folder that fills itself “\(LibraryStore.shared.saved(id)?.name ?? "")”."
        case .trash: "in the Trash."
        case .calendar: calendar(app)
        case .library, nil: "on Projects, looking at all their folders and pages."
        }
    }

    private static func calendar(_ app: AppModel) -> String {
        "on the Calendar, in the \(app.calendar.mode.rawValue) view, at \(app.calendar.day.string)."
    }

    private static func page(_ id: UUID, _ repository: PageRepository) -> String {
        guard let page = repository.page(with: id) else { return "on a page." }
        let above = page.ancestors.map(\.displayTitle)
        let trail = above.isEmpty ? "at the top level" : "inside " + above.joined(separator: " › ")
        return "\(page.isFolder ? "in the folder" : "on the page") “\(page.displayTitle)” [\(page.uuid.uuidString.lowercased())], \(trail)."
    }
}

@MainActor
final class AgentHands {
    static let shared = AgentHands()

    enum Result {
        case answer(JSONValue)
        /// It has to be asked first.
        case asks(AssistantPermissionRequest)
    }

    private struct Work {
        var changes: [AssistantChange] = []
        var edits = EditSession()
        var allowed: Set<String> = []
        /// Pages it made on the server: its own, to go on with without asking.
        var pages: Set<UUID> = []
        /// Things its helpers found, by the ids it was given for them.
        var found: [String: WebCard] = [:]
        var teams = 0
        var isOnWeb = false
    }

    private var works: [UUID: Work] = [:]
    private static let keptKey = "account.agentHands"
    private struct Kept: Codable { var run: UUID; var changes: [SavedChange] }

    /// Jot's tools that an agent has by another name: its own of that name work on the server, which
    /// knows neither the ids of the blocks nor the hours of the to-dos.
    nonisolated static let aliases = ["read_blocks": "read_page", "read_project": "project_tree", "set_reminder": "update_task"]
    nonisolated static let about = [
        "read_blocks": "Reads a page as the app has it, with the id of every block in brackets, for the tools that change blocks (edit_block, insert_blocks, delete_blocks, move_blocks). Only to read, read_page is enough.",
        "read_project": "Shows a code project: every file and folder by path, with its page id and size, and a map of what each file declares and which other files it uses. Read this map instead of opening every file. A project is a page whose subpages are named like files (index.html, README.md).",
        "set_reminder": "Changes an existing to-do in what only the app keeps: the hour of its reminder, how long it takes, its repeat, its priority or its alarm. Its words and its day too, if they go together. The app asks the person first when they haven't named it.",
    ]

    func allow(_ tool: String, in run: UUID) { works[run, default: Work()].allowed.insert(tool) }
    func own(_ page: UUID, in run: UUID) { works[run, default: Work()].pages.insert(page) }

    /// The person's own words of a run. What Jot or another agent asked of it isn't said by them, so it
    /// can't stand for a yes of theirs.
    private func asked(_ run: UUID, _ agent: UUID) -> String {
        AgentsStore.shared.latest[agent].flatMap { $0.id == run && $0.trigger == "manual" ? $0.news?.said ?? $0.request : nil } ?? ""
    }

    /// The person said yes to something of the browser's, which keeps its own account of it, or to their
    /// calendar, which is for good.
    func granted(_ request: AssistantPermissionRequest, always: Bool, _ step: AgentStep, of agent: Agent) {
        JotCraft.granted(request)
        #if os(iOS)
        guard let name = step.tool, BrowserTools.names.contains(name) else { return }
        BrowserTools.granted(request, always: always, call: ["name": .string(name), "args": step.args ?? [:]], by: agent.id)
        #endif
    }

    /// It has ended, or waits for the person: the web page it was on is let go of.
    func rest(_ agent: UUID, isOver: Bool) {
        #if os(iOS)
        let browser = JotBrowser.shared
        if let hand = browser.agents.first(where: { $0.id == agent }), hand.line != nil { browser.leave(hand, isOver: isOver) }
        #endif
    }

    /// Carries out one call of an agent's. What the server has made comes down first and what's
    /// made here goes up after, so both see the same pages.
    func perform(_ step: AgentStep, of agent: Agent, run: UUID, granted: Bool, stage: AgentStage) async -> Result {
        guard let app = stage.app, let space = AccountSpaces.shared.current, let tool = step.tool else { return .answer(["error": "The app isn't in front now."]) }
        let name = Self.aliases[tool] ?? tool
        var args = step.args ?? [:]
        let context = space.container.mainContext, repository = PageRepository(context: context), asked = asked(run, agent.id)

        #if os(iOS)
        if BrowserTools.names.contains(name) {
            let browser = JotBrowser.shared, hand = browser.hand(forAgent: agent.id)
            if works[run]?.isOnWeb != true {
                works[run, default: Work()].isOnWeb = true
                hand.newRequest(on: browser.size == .closed ? nil : browser.front)
                browser.signsOnPage = false
            }
            if !granted, let permission = BrowserTools.permission(name, args, asked: asked, by: agent.id) { return .asks(permission) }
            stage.say(agent.id, BrowserTools.label(name, args, by: agent.id), .reading)
            return .answer(await BrowserTools.perform(name, args, stage: stage, by: agent.id, asked: asked))
        }
        if name == JotHelpers.tool {
            guard works[run]?.teams ?? 0 < 2 else { return .answer(["error": "Helpers have already been called twice for this request: go on with what they brought."]) }
            works[run, default: Work()].teams += 1
            let (answer, found) = await JotHelpers.perform(args, stage: stage, show: { stage.say(agent.id, "\($0.name): \($0.line)", .reading) }, spent: { app.assistant.record($0) })
            works[run, default: Work()].found.merge(found) { _, new in new }
            return .answer(answer)
        }
        #endif
        if name == WebCardTools.show { return .answer(cards(args, agent.id, run)) }
        await space.sync.refresh()

        if JotAppTools.names.contains(name) {
            if !granted, let permission = JotAppTools.permission(name, args, alwaysAllowed: works[run]?.allowed ?? [], repository: repository) { return .asks(permission) }
            return .answer(await JotAppTools.perform(name, args, stage: stage, repository: repository, by: agent.id))
        }

        var work = works[run] ?? Work()
        var tools = AssistantTools(repository: repository, openPageID: app.visiblePageID, edits: work.edits, databaseNames: .localized, project: agent.writeRoot)
        tools.request = asked
        tools.wantsGone = JotRequest.asksToThrowAway(asked) || AgentsStore.shared.wantsGone(in: run)
        tools.newPages = Set(work.changes.flatMap(\.createdPageIDs)).union(work.pages)
        tools.isShared = { space.sync.share(of: $0) != nil }
        tools.ownPages = Set(work.changes.flatMap(\.createdPageIDs)).union(work.pages)
        tools.ownTasks = Set(work.changes.flatMap(\.createdBlockIDs))
        tools.given = Set(AgentsStore.shared.latest[agent.id].flatMap { $0.id == run ? $0.news?.ids : nil } ?? [])
        tools.canEdit = { PageRights($0).canEdit }
        tools.canMove = { PageRights($0).canMove }
        tools.knowsIcon = { GlyphCatalog.icon(named: $0) != nil || Glyph(named: $0) != nil }
        var seen: [Int: String] = [:]
        #if os(iOS)
        seen = JotBrowser.shared.agents.first { $0.id == agent.id }?.pictures ?? [:]
        #endif
        /// What it changed, kept so it can be undone.
        func keep(_ change: AssistantChange) {
            Watches.shared.hushed { try? context.save() }
            if change.reminder != nil { ReminderScheduler.shared.reminderWasSet() }
            if let index = work.changes.firstIndex(where: { $0.id == change.id }) { work.changes[index] = change } else { work.changes.append(change) }
            works[run] = work
            self.keep(run, work.changes)
        }

        if JotCraft.names.contains(name) {
            if JotCraft.changes(name, args), !agent.canWrite { return .answer(["error": "You may only read: you can't change anything of theirs."]) }
            if !granted, let permission = JotCraft.permission(name, args, alwaysAllowed: work.allowed, tools: tools) { return .asks(permission) }
            stage.say(agent.id, AgentText.line(step) ?? "", JotCraft.looks(name) ? .reading : .writing)
            let done = await JotCraft.perform(name, args, JotCraft.Hand(
                by: agent.id, stage: stage, tools: tools, files: files(of: agent.id).map(AssistantModel.Attachment.init),
                picture: { [seen] in await JotPictures.find($0, tools: tools, said: asked, seen: seen, file: { await self.picture($0) }) },
                takeBack: { try await self.takeBack(agent, now: run) }
            ))
            if let change = done.change {
                keep(change)
                await space.sync.refresh()
            }
            return .answer(Handout.put(done.given, in: done.response))
        }
        if name == JotDocument.tool { return .answer(await read(args, agent.id, tools)) }
        if name == AssistantTools.checkWebTool {
            guard let target = tools.webTarget(args) else { return .answer(["error": "No web page to open: the project needs an .html file (or give a .js file as the path). Pass the project id."]) }
            return .answer(await WebCheck.run(root: target.root, path: target.path, repository: repository))
        }
        let isWriting = AssistantTools.writingTools.contains(name) || name == AssistantTools.saveLinkTool
        if isWriting, !agent.canWrite { return .answer(["error": "You may only read: you can't change pages."]) }
        if !granted, let permission = tools.permission(for: name, args, alwaysAllowed: work.allowed) { return .asks(permission) }
        if name == AssistantTools.saveLinkTool {
            // The page's own words, read here: the agent never copies them.
            switch await LinkReader.read((args["url"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)) {
            case .success(let article): args = args.with("clip", LinkReader.clip(article))
            case .failure(let failure): return .answer(["error": .string(failure.message)])
            }
        }

        // Its pictures first, which take a while. Those it made before are on the server: they come here.
        let ready = await JotPictures.ready(name, args, tools: tools, said: asked, seen: seen, file: { await picture($0) }, progress: { done, total in
            guard done < total else { return }
            stage.say(agent.id, total == 1 ? String(localized: "Drawing its picture") : String(localized: "Drawing its pictures: \(done) of \(total)"), .writing)
        })
        args = ready.args

        await stage.will(agent.id, tools.places(before: name, args), isWriting ? .moving : .reading, line: AgentText.line(step), waits: isWriting, makes: AgentText.makes(name))
        guard !Task.isCancelled else { return .answer(["error": "The person stopped this."]) }
        Watches.shared.settle(context)
        let outcome = tools.run(name, args)
        if let change = outcome.change { keep(change) }
        if outcome.response["error"] == nil {
            let places = tools.places(after: outcome, of: name, args)
            stage.did(agent.id, places, written: outcome.written, page: outcome.written.first.flatMap { id in
                places.lazy.compactMap { if case .block(id, let page) = $0 { page } else { nil } }.first
            } ?? outcome.change?.pageID, isWriting ? .writing : .reading)
        }
        if outcome.change != nil { await space.sync.refresh() }
        return .answer(JotPictures.telling(ready, in: outcome.response))
    }

    // MARK: What isn't in the pages

    /// A file sent in its thread, or one that's in a page.
    private func read(_ args: JSONValue, _ agent: UUID, _ tools: AssistantTools) async -> JSONValue {
        let reference = args["document"]?.stringValue ?? ""
        let sent = files(of: agent).filter { !$0.isSeen }, documents = sent.compactMap { DocumentShelf.shared.document($0.id) }
        var document = JotDocument.match(reference, in: documents)
        if document == nil, let source = tools.documentSource(reference) {
            document = DocumentShelf.shared.document(source.id)
            if document == nil {
                let new = await DocumentReader.read(source.data, id: source.id, name: source.name, kind: source.kind) { _, _ in }
                DocumentShelf.shared.keep(new)
                document = new
            }
        }
        if let document { return document.read(from: args["from"]?.intValue, to: args["to"]?.intValue, find: args["find"]?.stringValue) }
        return ["error": .string(documents.count < sent.count ? "That file isn't on this device any more: ask the person to attach it again." : "No PDF or photo matches “\(reference)”. Use the doc id shown with the files or in the page.")]
    }

    /// The results it shows, with the page's own pictures and links. They come back whole, for the thread.
    private func cards(_ args: JSONValue, _ agent: UUID, _ run: UUID) -> JSONValue {
        #if os(iOS)
        let hand = JotBrowser.shared.agents.first { $0.id == agent }
        let cards = WebCardTools.cards(args, pictures: hand?.pictures ?? [:], links: hand?.links ?? [:], page: hand?.place, found: works[run]?.found ?? [:])
        #else
        let cards = WebCardTools.cards(args, pictures: [:], links: [:])
        #endif
        guard !cards.isEmpty else { return ["error": "None of them had a title."] }
        let group = WebCardGroup(title: String((args["title"]?.stringValue ?? "").prefix(80)), look: args["look"]?.stringValue.flatMap(WebCardGroup.Look.init) ?? (cards.count == 1 ? .one : .cards), cards: cards)
        guard let data = try? JSONEncoder().encode(group), let said = try? JSONValue(data: data) else { return ["error": "They couldn't be shown."] }
        return ["shown": .number(Double(cards.count)), "note": "The person sees them: don't list them again in words.", "cards": said]
    }

    /// A picture it made, which the server keeps by its file: brought to the device, by the id it has here.
    func picture(_ file: String) async -> UUID? {
        // One they've sent, by its file; or one it has made, with the folder it's in.
        if let sent = AgentsStore.shared.agents.lazy.flatMap({ self.files(of: $0.id) }).first(where: { $0.file == file }), await ChatFiles.shared.file(AssistantModel.Attachment(sent)) != nil { return sent.id }
        let parts = file.split(separator: "/").map(String.init)
        guard parts.count == 2, let id = UUID(uuidString: AgentPicture.uuid(from: parts[1])) else { return nil }
        if GeneratedImageStore.data(id) == nil {
            guard let data = try? await SharingClient.send({ SyncAPI.download($0, accessToken: $1, userID: parts[0], hash: parts[1]) }) else { return nil }
            try? GeneratedImageStore.save(data, id: id)
        }
        return id
    }

    // MARK: Files sent to it

    private static let filesKey = "account.agentFiles"
    private static let mostFiles = 12

    /// The files sent in an agent's thread, the last ones first. What they say is kept on this device.
    func files(of agent: UUID) -> [AgentFile] {
        (defaults.data(forKey: Self.filesKey).flatMap { try? JSONDecoder().decode([String: [AgentFile]].self, from: $0) } ?? [:])[agent.uuidString] ?? []
    }

    func keep(_ documents: [JotDocument], for agent: UUID) {
        guard !documents.isEmpty else { return }
        for document in documents where !document.isSeen { DocumentShelf.shared.keep(document) }
        var all = defaults.data(forKey: Self.filesKey).flatMap { try? JSONDecoder().decode([String: [AgentFile]].self, from: $0) } ?? [:]
        let new = documents.map(AgentFile.init)
        all[agent.uuidString] = Array((new + (all[agent.uuidString] ?? []).filter { old in !new.contains { $0.id == old.id } }).prefix(Self.mostFiles))
        defaults.set(try? JSONEncoder().encode(all), forKey: Self.filesKey)
    }

    // MARK: Taking it back

    private var defaults: UserDefaults { AccountSpaces.shared.current?.defaults ?? .standard }
    private var kept: [Kept] { defaults.data(forKey: Self.keptKey).flatMap { try? JSONDecoder().decode([Kept].self, from: $0) } ?? [] }

    /// Kept for later, so a run can be undone after closing the app.
    private func keep(_ run: UUID, _ changes: [AssistantChange]) {
        let all = [Kept(run: run, changes: changes.map(SavedChange.init))] + kept.filter { $0.run != run }.prefix(19)
        defaults.set(try? JSONEncoder().encode(Array(all)), forKey: Self.keptKey)
    }

    /// Takes back the last thing an agent did in the pages, when it's asked to in words: what it has done
    /// in this very request, or else all of the last one that changed something.
    private func takeBack(_ agent: Agent, now run: UUID) async throws -> [String] {
        if let changes = works[run]?.changes, !changes.isEmpty {
            undo(run)
            return changes.map(JotCraft.said)
        }
        let store = AgentsStore.shared
        for past in try await store.runs(of: agent, limit: 8).runs where past.id != run && past.status.isOver {
            let steps = try await store.steps(of: past.id, after: 0), changes = steps.filter(\.changesPages)
            guard !changes.isEmpty, !steps.contains(where: { $0.kind == .undone }) else { continue }
            try await store.undo(past.id)
            return changes.map(AgentText.tool)
        }
        return []
    }

    /// Undoes what a run did here, the last thing first.
    func undo(_ run: UUID) {
        guard let space = AccountSpaces.shared.current, let done = kept.first(where: { $0.run == run }) else { return }
        let context = space.container.mainContext
        let tools = AssistantTools(repository: PageRepository(context: context), edits: works[run]?.edits ?? EditSession())
        var gone: Set<UUID> = []
        for change in done.changes.compactMap(\.change).reversed() { gone.formUnion(tools.undo(change)) }
        Watches.shared.hushed { try? context.save() }
        for app in space.allAppModels { app.leave(pageIDs: gone) }
        works[run] = nil
        defaults.set(try? JSONEncoder().encode(kept.filter { $0.run != run }), forKey: Self.keptKey)
    }
}

private extension JSONValue {
    /// The same arguments with one more.
    func with(_ key: String, _ value: JSONValue) -> JSONValue {
        guard case .object(var object) = self else { return self }
        object[key] = value
        return .object(object)
    }
}
