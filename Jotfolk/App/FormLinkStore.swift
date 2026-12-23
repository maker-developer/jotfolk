import Foundation
import Observation
import SwiftData
import JotfolkCore
import JotfolkData

/// The account's public form links, and the answers people send through them: each one
/// becomes a row of its database, then leaves the server.
@MainActor
@Observable
final class FormLinkStore {
    /// Links by form view, as the server last said; closed ones included.
    private(set) var links: [UUID: FormLink] = [:]

    @ObservationIgnored private let container: ModelContainer
    private var loadedAt: Date?
    /// Whether the server has said which there are.
    var isLoaded: Bool { loadedAt != nil }
    @ObservationIgnored private var isImporting = false

    init(container: ModelContainer) {
        self.container = container
    }

    /// The open link of a form view.
    func link(of view: UUID) -> URL? {
        guard let link = links[view], link.isOpen else { return nil }
        return FormsAPI.webLink(slug: link.slug)
    }

    func refresh(force: Bool = false) async {
        guard CloudAccount.shared.isSignedIn else { return }
        if !force, let loadedAt, Date().timeIntervalSince(loadedAt) < 300 { return }
        guard let data = try? await SharingClient.send({ FormsAPI.mine($0, accessToken: $1) }),
              let all = try? FormsAPI.links(from: data)
        else { return }
        loadedAt = Date()
        let new = Dictionary(all.map { ($0.view, $0) }, uniquingKeysWith: { first, _ in first })
        if new != links { links = new }
    }

    /// Opens the form's link, or sends what it asks again after its questions changed.
    @discardableResult
    func open(_ view: ViewDefinition) async throws -> URL {
        guard let database = view.database, let host = database.hostPage else { throw SyncFailure.server(200, "Unexpected answer.") }
        let repository = PageRepository(context: container.mainContext)
        let spec = PublicForm.spec(
            title: host.displayTitle,
            description: view.settings.formDescription,
            questions: repository.publicQuestions(of: view, in: database)
        )
        let id = view.uuid
        let page = host.uuid
        let data = try await SharingClient.send { FormsAPI.publish($0, accessToken: $1, databasePage: page, view: id, spec: spec) }
        guard let slug = PublishingAPI.slug(from: data) else { throw SyncFailure.server(200, "Unexpected answer.") }
        links[id] = FormLink(view: id, slug: slug, isOpen: true)
        return FormsAPI.webLink(slug: slug)
    }

    /// The link stops taking answers. Answers already sent still arrive.
    func close(_ view: UUID) async throws {
        _ = try await SharingClient.send { FormsAPI.close($0, accessToken: $1, view: view) }
        links[view]?.isOpen = false
    }

    /// The form's settings changed: if its link is open, the web shows the new questions.
    func formChanged(_ view: ViewDefinition) {
        guard links[view.uuid]?.isOpen == true else { return }
        Task { _ = try? await open(view) }
    }

    /// Makes rows of the answers waiting on the server, then takes them off it. Answers for a
    /// form this device doesn't have yet wait for one that does.
    func importAnswers() async {
        guard CloudAccount.shared.isSignedIn, !isImporting else { return }
        isImporting = true
        defer { isImporting = false }
        await refresh()
        guard !links.isEmpty,
              let data = try? await SharingClient.send({ FormsAPI.responses($0, accessToken: $1) }),
              let responses = try? FormsAPI.responses(from: data), !responses.isEmpty
        else { return }
        let views = Dictionary(links.values.map { ($0.slug, $0.view) }, uniquingKeysWith: { first, _ in first })
        let context = container.mainContext
        let repository = PageRepository(context: context)
        var taken: [UUID] = []
        var answered: [UUID: (title: String, count: Int)] = [:]
        for response in responses {
            guard let viewID = views[response.slug], let view = repository.view(with: viewID),
                  let host = view.database?.hostPage, host.trashedAt == nil else { continue }
            // One already here (it couldn't be taken off the server the last time) isn't news again.
            if repository.importFormAnswer(response.id, answers: response.answers, view: view) != nil {
                answered[host.uuid] = (host.displayTitle, (answered[host.uuid]?.count ?? 0) + 1)
            }
            taken.append(response.id)
        }
        guard !taken.isEmpty else { return }
        do {
            try context.save()
        } catch {
            return
        }
        for (page, form) in answered { Bell.shared.answered(form: page, title: form.title, count: form.count) }
        _ = try? await SharingClient.send { FormsAPI.take($0, accessToken: $1, ids: taken) }
    }
}
