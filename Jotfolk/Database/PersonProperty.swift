import SwiftUI
import SwiftData
import Observation
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Who can be picked in a person property: the people of the shared page a database is in,
/// asked of the server at most once a minute per share and kept for the session.
@MainActor
@Observable
final class PeopleDirectory {
    static let shared = PeopleDirectory()

    struct Person: Identifiable, Hashable {
        let id: String
        let name: String
    }

    private var members: [UUID: [Person]] = [:]
    @ObservationIgnored private var loadedAt: [UUID: Date] = [:]
    @ObservationIgnored private var loading: Set<UUID> = []

    private init() {}

    /// The share a database is in, if its page is shared.
    func share(of database: Database) -> ShareInfo? {
        guard let page = database.hostPage else { return nil }
        return AccountSpaces.shared.current?.sync.share(of: page)
    }

    /// The people of a share, once loaded (`nil` until then).
    func people(in share: ShareInfo) -> [Person]? {
        members[share.id]
    }

    /// Asks the server who is in a share, unless it was asked a moment ago.
    func load(_ share: ShareInfo) async {
        if let at = loadedAt[share.id], Date.now.timeIntervalSince(at) < 60 { return }
        guard !loading.contains(share.id) else { return }
        loading.insert(share.id)
        defer { loading.remove(share.id) }
        guard let data = try? await SharingClient.send({ SharingAPI.people($0, accessToken: $1, share: share.id) }),
              let list = try? SharingAPI.people(from: data) else { return }
        // Invites still waiting for their account can't be picked yet: they have no id.
        members[share.id] = list.compactMap { person in
            guard !person.pending, let id = person.userID else { return nil }
            return Person(id: People.id(id), name: People.displayName(name: person.name, email: person.email))
        }
        loadedAt[share.id] = .now
    }

    /// The signed-in person as the picker shows them.
    var me: Person? {
        guard let id = People.currentID else { return nil }
        let saved = AccountSpaces.shared.current?.defaults.string(forKey: AccountSpace.nameKey) ?? ""
        let email = CloudAccount.shared.email ?? ""
        let name = People.displayName(name: saved, email: email)
        return Person(id: id, name: name.isEmpty ? String(localized: "Me") : name)
    }

    /// Forgets everyone, when the account closes.
    func forget() {
        members = [:]
        loadedAt = [:]
    }
}

// MARK: - Telling people

/// Tells people they were given a row, when its database is in a shared page: the server puts
/// it in their bell. Nobody is told about rows of pages that aren't shared, nor about
/// themselves. If it can't reach the server the row is still theirs; only the notice is lost.
@MainActor
enum Assignments {
    static func tell(_ ids: [String], row: Page, in property: PropertyDefinition) {
        guard let database = property.database, let share = PeopleDirectory.shared.share(of: database),
              share.role.canEdit else { return }
        let people = ids.filter { $0 != People.currentID }
        guard !people.isEmpty else { return }
        let rowTitle = row.displayTitle
        let databaseTitle = database.hostPage?.displayTitle ?? ""
        Task {
            _ = try? await SharingClient.send {
                CommentsAPI.assign($0, accessToken: $1, share: share.id, row: row.uuid, rowTitle: rowTitle,
                                   databaseTitle: databaseTitle, people: people)
            }
        }
    }
}

// MARK: - Avatars

/// A person's initials in a circle of their colour.
struct PersonAvatar: View {
    let option: PropertyOption
    var size: CGFloat = 20

    var body: some View {
        Text(verbatim: People.initials(option.name))
            .font(.system(size: size * 0.46, weight: .bold, design: .rounded))
            .foregroundStyle(option.color.text)
            .frame(width: size, height: size)
            .background(option.color.fill, in: .circle)
            .accessibilityHidden(true)
    }
}

/// A person as a name with their avatar.
struct PersonChip: View {
    let option: PropertyOption
    var compact = false

    var body: some View {
        HStack(spacing: Theme.Space.xs + 2) {
            PersonAvatar(option: option, size: compact ? 20 : 24)
            Text(option.name)
                .font(compact ? .jfLabel : .jfBody)
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
        }
    }
}

/// Several people: one shows with their name, more as overlapping avatars.
struct PeopleStack: View {
    let people: [PropertyOption]
    var compact = true

    var body: some View {
        if people.count == 1, let only = people.first {
            PersonChip(option: only, compact: compact)
        } else {
            let size: CGFloat = compact ? 20 : 24
            HStack(spacing: -size * 0.3) {
                ForEach(people.prefix(4)) { person in
                    PersonAvatar(option: person, size: size)
                        .overlay(Circle().strokeBorder(Theme.paper, lineWidth: 1.5))
                }
                if people.count > 4 {
                    Text(verbatim: "+\(people.count - 4)")
                        .font(.jfLabel.monospacedDigit())
                        .foregroundStyle(Theme.graphite)
                        .padding(.leading, size * 0.45)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: people.map(\.name).formatted(.list(type: .and))))
        }
    }
}

// MARK: - Editing

/// Picks the people of a row: the signed-in person, everyone in the shared page the
/// database is in, and anyone it had before (who may have left since).
struct PersonCell: View {
    let property: PropertyDefinition
    let row: Page
    var compact = false
    @Environment(\.modelContext) private var modelContext
    private var directory: PeopleDirectory { .shared }

    private var repository: PageRepository { PageRepository(context: modelContext) }
    private var value: CellValue { repository.value(of: property.uuid, in: row) }
    private var share: ShareInfo? { property.database.flatMap(directory.share(of:)) }

    /// Everyone who can be picked, the signed-in person first.
    private var candidates: [PeopleDirectory.Person] {
        var list: [PeopleDirectory.Person] = []
        var seen: Set<String> = []
        func add(_ person: PeopleDirectory.Person) {
            guard seen.insert(person.id).inserted else { return }
            list.append(person)
        }
        if let me = directory.me { add(me) }
        let members = share.flatMap(directory.people(in:)) ?? []
        for person in members.sorted(by: { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { add(person) }
        for option in property.settings.options { add(.init(id: option.id, name: option.name)) }
        return list
    }

    private var memberIDs: Set<String> {
        Set((share.flatMap(directory.people(in:)) ?? []).map(\.id))
    }

    var body: some View {
        Menu {
            let chosen = Set(value.optionIDs)
            Section {
                ForEach(candidates) { person in
                    Button { toggle(person) } label: {
                        if chosen.contains(person.id) {
                            Label(verbatim: label(for: person), glyph: .check)
                        } else {
                            Text(verbatim: label(for: person))
                        }
                    }
                }
            } footer: {
                if share == nil {
                    Text("Share this page to assign rows to others.")
                } else if share.flatMap(directory.people(in:)) == nil {
                    Text("Loading people…")
                }
            }
            if !chosen.isEmpty {
                Section {
                    Button { set([]) } label: { Label("Clear", glyph: .eraser) }
                }
            }
        } label: {
            let chosen = value.optionIDs.compactMap { property.settings.option($0) }
            if chosen.isEmpty {
                Text("Empty")
                    .font(compact ? .jfSecondary : .jfBody)
                    .foregroundStyle(Theme.graphite.opacity(0.6))
            } else if compact {
                PeopleStack(people: chosen)
            } else {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    ForEach(chosen) { PersonChip(option: $0) }
                }
            }
        }
        .menuStyle(.button)
        .buttonStyle(.pressable)
        .fixedSize()
        .task(id: share?.id) {
            guard let share else { return }
            await directory.load(share)
            refreshNames()
        }
    }

    /// "Lucía (you)", or "Marcos (left)" for someone no longer in the shared page.
    private func label(for person: PeopleDirectory.Person) -> String {
        if person.id == People.currentID { return String(localized: "\(person.name) (you)") }
        if share != nil, share.flatMap(directory.people(in:)) != nil, !memberIDs.contains(person.id) {
            return String(localized: "\(person.name) (no longer here)")
        }
        return person.name
    }

    private func toggle(_ person: PeopleDirectory.Person) {
        var ids = value.optionIDs
        if let index = ids.firstIndex(of: person.id) {
            ids.remove(at: index)
        } else {
            repository.addPeople([(person.id, person.name)], to: property)
            ids.append(person.id)
            Assignments.tell([person.id], row: row, in: property)
        }
        set(ids)
    }

    private func set(_ ids: [String]) {
        var next = value
        next.optionIDs = ids
        repository.setValue(next, for: property, in: row)
    }

    /// Keeps the names the property knows up to date with the shared page, adding nobody.
    private func refreshNames() {
        guard share?.role.canEdit == true, let members = share.flatMap(directory.people(in:)) else { return }
        let known = Set(property.settings.options.map(\.id))
        let renamed = members.filter { member in
            known.contains(member.id) && property.settings.option(member.id)?.name != member.name
        }
        guard !renamed.isEmpty else { return }
        repository.addPeople(renamed.map { ($0.id, $0.name) }, to: property)
    }
}
