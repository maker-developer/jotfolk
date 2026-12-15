import SwiftUI
import Observation
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The person's own templates, kept in a JSON file in the account's folder on this device (not
/// in the page library, so they never show up in the sidebar, search, Today or reminders).
@Observable
final class TemplateStore {
    static let shared = TemplateStore()

    private(set) var own: [PageTemplate] = []

    /// The open account's file; `nil` while nobody is signed in.
    private var url: URL?

    private init() {}

    /// Switches to the signed-in account's templates (see `AccountSpace`).
    func use(fileURL: URL) {
        url = fileURL
        own = (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode([PageTemplate].self, from: $0) } ?? []
    }

    /// Built-in templates first, then those from the marketplace, then the person's own,
    /// newest first.
    var all: [PageTemplate] {
        BuiltInTemplates.all + (Features.marketplace ? MarketplaceStore.shared.ownedTemplates : []) + own
    }

    func add(_ template: PageTemplate) {
        own.insert(template, at: 0)
        save()
    }

    func delete(_ template: PageTemplate) {
        own.removeAll { $0.id == template.id }
        save()
    }

    private func save() {
        guard let url, let data = try? JSONEncoder().encode(own) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

/// Templates that come with the app, in its language.
enum BuiltInTemplates {
    static var all: [PageTemplate] {
        [classNotes, examPrep, meeting, weeklyPlan, journal, project]
    }

    private static func id(_ n: Int) -> UUID {
        UUID(uuidString: String(format: "7E3A1E00-0000-0000-0000-%012d", n))!
    }

    private static var classNotes: PageTemplate {
        PageTemplate(id: id(1), name: String(localized: "Class Notes"), icon: Glyph.notebookPen.rawValue, blocks: [
            TemplateBlock(.callout, String(localized: "Subject · Topic · Date")),
            TemplateBlock(.heading2, String(localized: "Summary")),
            TemplateBlock(.paragraph),
            TemplateBlock(.heading2, String(localized: "Key Concepts")),
            TemplateBlock(.bulleted),
            TemplateBlock(.heading2, String(localized: "Questions to Ask")),
            TemplateBlock(.todo),
            TemplateBlock(.heading2, String(localized: "Review")),
            TemplateBlock(.todo, String(localized: "Review these notes within 24 hours")),
        ], isBuiltIn: true)
    }

    private static var examPrep: PageTemplate {
        let header = [String(localized: "Topic"), String(localized: "Status"), String(localized: "Confidence")]
        return PageTemplate(id: id(2), name: String(localized: "Exam Prep"), icon: Glyph.graduationCap.rawValue, blocks: [
            TemplateBlock(.callout, String(localized: "Exam date: ")),
            TemplateBlock(.heading2, String(localized: "Topics")),
            TemplateBlock(.table, table: TableContent(rows: [header, ["", "", ""], ["", "", ""], ["", "", ""]])),
            TemplateBlock(.heading2, String(localized: "Study Plan")),
            TemplateBlock(.todo, String(localized: "Summarize each topic")),
            TemplateBlock(.todo, String(localized: "Do past exams")),
            TemplateBlock(.todo, String(localized: "Go over my mistakes")),
            TemplateBlock(.heading2, String(localized: "Questions")),
            TemplateBlock(.bulleted),
        ], isBuiltIn: true)
    }

    private static var meeting: PageTemplate {
        PageTemplate(id: id(3), name: String(localized: "Meeting"), icon: Glyph.meeting.rawValue, title: String(localized: "Meeting {date}"), blocks: [
            TemplateBlock(.callout, String(localized: "Attendees: ")),
            TemplateBlock(.heading2, String(localized: "Agenda")),
            TemplateBlock(.numbered),
            TemplateBlock(.heading2, String(localized: "Notes")),
            TemplateBlock(.paragraph),
            TemplateBlock(.heading2, String(localized: "Next Steps")),
            TemplateBlock(.todo),
        ], isBuiltIn: true)
    }

    private static var weeklyPlan: PageTemplate {
        var calendar = Calendar.current
        calendar.locale = .current
        let symbols = calendar.standaloneWeekdaySymbols
        // Monday first, Sunday last.
        let days = Array(symbols[1...]) + [symbols[0]]
        var blocks = [
            TemplateBlock(.heading2, String(localized: "Goals for the Week")),
            TemplateBlock(.todo),
        ]
        for day in days {
            blocks.append(TemplateBlock(.heading3, day.capitalized(with: .current)))
            blocks.append(TemplateBlock(.todo))
        }
        blocks += [TemplateBlock(.heading2, String(localized: "Notes")), TemplateBlock(.paragraph)]
        return PageTemplate(id: id(4), name: String(localized: "Weekly Plan"), icon: Glyph.calendarDays.rawValue, title: String(localized: "Week of {date}"), blocks: blocks, isBuiltIn: true)
    }

    private static var journal: PageTemplate {
        PageTemplate(id: id(5), name: String(localized: "Journal"), icon: Glyph.book.rawValue, title: "{date}", blocks: [
            TemplateBlock(.heading3, String(localized: "Today I'm Grateful For")),
            TemplateBlock(.bulleted),
            TemplateBlock(.heading3, String(localized: "Most Important Today")),
            TemplateBlock(.todo),
            TemplateBlock(.heading3, String(localized: "Notes")),
            TemplateBlock(.paragraph),
        ], isBuiltIn: true)
    }

    private static var project: PageTemplate {
        PageTemplate(id: id(6), name: String(localized: "Project"), icon: Glyph.target.rawValue, blocks: [
            TemplateBlock(.callout, String(localized: "Goal: ")),
            TemplateBlock(.heading2, String(localized: "Tasks")),
            TemplateBlock(.todo),
            TemplateBlock(.heading2, String(localized: "Resources")),
            TemplateBlock(.bulleted),
            TemplateBlock(.heading2, String(localized: "Notes")),
            TemplateBlock(.paragraph),
        ], isBuiltIn: true)
    }
}

extension PageRepository {
    /// Applies a template with today's date where it asks for one.
    func apply(_ template: PageTemplate, to page: Page) {
        apply(template, to: page, date: Date.now.formatted(date: .abbreviated, time: .omitted))
    }
}

/// On an empty page: start from a template with one tap.
struct TemplateSuggestions: View {
    let page: Page
    var onMore: () -> Void
    @Environment(\.modelContext) private var modelContext
    private var store: TemplateStore { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text("Start from a template")
                .font(.jfLabel)
                .foregroundStyle(Theme.graphite)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Space.s) {
                    ForEach(store.all.prefix(8)) { template in
                        Button {
                            withAnimation(Theme.Motion.quick) { PageRepository(context: modelContext).apply(template, to: page) }
                        } label: {
                            HStack(spacing: 6) {
                                PageIconView(template.icon, size: 16)
                                Text(template.name).lineLimit(1)
                            }
                            .font(.jfSecondary)
                            .foregroundStyle(Theme.ink2)
                            .padding(.horizontal, Theme.Space.m)
                            .padding(.vertical, Theme.Space.s)
                            .background(Theme.paper, in: .capsule)
                            .overlay(Capsule().strokeBorder(Theme.line))
                            .contentShape(.capsule)
                        }
                        .buttonStyle(.pressable)
                    }
                    Button(action: onMore) {
                        Text("All…")
                            .font(.jfSecondary)
                            .foregroundStyle(Theme.graphite)
                            .padding(.horizontal, Theme.Space.m)
                            .padding(.vertical, Theme.Space.s)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.pressable)
                }
            }
            .scrollClipDisabled()
        }
    }
}

/// Every template: tap to use it on this page; swipe your own to delete them.
struct TemplatesSheet: View {
    let page: Page
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    private var store: TemplateStore { .shared }

    var body: some View {
        NavigationStack {
            List {
                Section { InkSheetHeader(ink: .lavender, glyph: .layout, title: page.displayTitle) }
                Group {
                    Section("Built In") {
                        ForEach(BuiltInTemplates.all) { row($0) }
                    }
                    Section {
                        if store.own.isEmpty {
                            Text("Save any page as a template from its ⋯ menu.")
                                .font(.jfSecondary)
                                .foregroundStyle(Theme.graphite)
                        }
                        ForEach(store.own) { row($0) }
                            .onDelete { offsets in
                                Sounds.delete(); for index in offsets { store.delete(store.own[index]) }
                            }
                    } header: {
                        Text("My Templates")
                    }
                }
                .listRowBackground(Theme.paper)
            }
            .jfGroupedBackground()
            .navigationTitle(Text("Templates"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ template: PageTemplate) -> some View {
        Button {
            PageRepository(context: modelContext).apply(template, to: page)
            dismiss()
        } label: {
            HStack(spacing: Theme.Space.m) {
                PageIconView(template.icon, size: 20)
                    .foregroundStyle(Theme.graphite)
                VStack(alignment: .leading, spacing: 2) {
                    Text(template.name)
                        .foregroundStyle(Theme.ink)
                    Text(summary(of: template))
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(1)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
    }

    /// The template's headings, to tell templates apart.
    private func summary(of template: PageTemplate) -> String {
        let headings = template.blocks
            .filter { [.heading1, .heading2, .heading3].contains($0.type) && !$0.text.isEmpty }
            .map(\.text)
        return headings.prefix(4).joined(separator: " · ")
    }
}
