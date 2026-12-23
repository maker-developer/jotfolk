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
            case .projects: return "on Projects, looking at all their folders and pages."
            case .calendar: return calendar(app)
            default: return "on Home, looking at their widgets."
            }
        }
    }

    private static func screen(_ item: SidebarItem?, _ app: AppModel, _ repository: PageRepository) -> String {
        switch item {
        case .page(let id), .folder(let id): page(id, repository)
        case .smart(let id): "in the folder that fills itself “\(LibraryStore.shared.saved(id)?.name ?? "")”."
        case .trash: "in the Trash."
        case .library: "on Projects, looking at all their folders and pages."
        case .calendar: calendar(app)
        case .home, nil: "on Home, looking at their widgets."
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
    }

    private var works: [UUID: Work] = [:]
    private static let keptKey = "account.agentHands"
    private struct Kept: Codable { var run: UUID; var changes: [SavedChange] }

    func allow(_ tool: String, in run: UUID) { works[run, default: Work()].allowed.insert(tool) }

    /// Carries out one call of an agent's. What the server has made comes down first and what's
    /// made here goes up after, so both see the same pages.
    func perform(_ step: AgentStep, of agent: Agent, run: UUID, granted: Bool, stage: AgentStage) async -> Result {
        guard let app = stage.app, let space = AccountSpaces.shared.current, let name = step.tool else { return .answer(["error": "The app isn't in front now."]) }
        let args = step.args ?? [:]
        let context = space.container.mainContext, repository = PageRepository(context: context)
        await space.sync.refresh()
        var work = works[run] ?? Work()

        if JotAppTools.names.contains(name) {
            if !granted, let permission = JotAppTools.permission(name, args, alwaysAllowed: work.allowed, repository: repository) { return .asks(permission) }
            return .answer(await JotAppTools.perform(name, args, stage: stage, repository: repository, by: agent.id))
        }

        var tools = AssistantTools(repository: repository, openPageID: app.visiblePageID, edits: work.edits, databaseNames: .localized, project: agent.writeRoot)
        tools.ownPages = Set(work.changes.flatMap(\.createdPageIDs))
        tools.ownTasks = Set(work.changes.flatMap(\.createdBlockIDs))
        tools.canEdit = { PageRights($0).canEdit }
        tools.canMove = { PageRights($0).canMove }
        tools.knowsIcon = { GlyphCatalog.icon(named: $0) != nil || Glyph(named: $0) != nil }
        let isWriting = AssistantTools.writingTools.contains(name)
        if isWriting, !agent.canWrite { return .answer(["error": "You may only read: you can't change pages."]) }
        if !granted, let permission = tools.permission(for: name, args, alwaysAllowed: work.allowed) { return .asks(permission) }

        await stage.will(agent.id, tools.places(before: name, args), isWriting ? .moving : .reading, line: AgentText.line(step), waits: isWriting, makes: AgentText.makes(name))
        guard !Task.isCancelled else { return .answer(["error": "The person stopped this."]) }
        let outcome = tools.run(name, args)
        if let change = outcome.change {
            try? context.save()
            if change.reminder != nil { ReminderScheduler.shared.reminderWasSet() }
            if let index = work.changes.firstIndex(where: { $0.id == change.id }) { work.changes[index] = change } else { work.changes.append(change) }
            works[run] = work
            keep(run, work.changes)
        }
        if outcome.response["error"] == nil {
            let places = tools.places(after: outcome, of: name, args)
            stage.did(agent.id, places, written: outcome.written, page: outcome.written.first.flatMap { id in
                places.lazy.compactMap { if case .block(id, let page) = $0 { page } else { nil } }.first
            } ?? outcome.change?.pageID, isWriting ? .writing : .reading)
        }
        if outcome.change != nil { await space.sync.refresh() }
        return .answer(outcome.response)
    }

    // MARK: Taking it back

    private var defaults: UserDefaults { AccountSpaces.shared.current?.defaults ?? .standard }
    private var kept: [Kept] { defaults.data(forKey: Self.keptKey).flatMap { try? JSONDecoder().decode([Kept].self, from: $0) } ?? [] }

    /// Kept for later, so a run can be undone after closing the app.
    private func keep(_ run: UUID, _ changes: [AssistantChange]) {
        let all = [Kept(run: run, changes: changes.map(SavedChange.init))] + kept.filter { $0.run != run }.prefix(19)
        defaults.set(try? JSONEncoder().encode(Array(all)), forKey: Self.keptKey)
    }

    /// Undoes what a run did here, the last thing first.
    func undo(_ run: UUID) {
        guard let space = AccountSpaces.shared.current, let done = kept.first(where: { $0.run == run }) else { return }
        let context = space.container.mainContext
        let tools = AssistantTools(repository: PageRepository(context: context), edits: works[run]?.edits ?? EditSession())
        var gone: Set<UUID> = []
        for change in done.changes.compactMap(\.change).reversed() { gone.formUnion(tools.undo(change)) }
        try? context.save()
        for app in space.allAppModels { app.leave(pageIDs: gone) }
        works[run] = nil
        defaults.set(try? JSONEncoder().encode(kept.filter { $0.run != run }), forKey: Self.keptKey)
    }
}
