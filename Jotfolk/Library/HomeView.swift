import SwiftUI
import SwiftData
import JotfolkData
import JotfolkDesign

/// Home: a quick "jot" field and the most recently edited pages.
struct HomeView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext

    @Query(filter: #Predicate<Page> { $0.trashedAt == nil }, sort: \Page.updatedAt, order: .reverse)
    private var pages: [Page]

    @State private var jotText = ""
    @FocusState private var isJotFocused: Bool

    private var recents: [Page] {
        Array(pages.filter { $0.kind != .row }.prefix(12))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xxl) {
                jotField
                if recents.isEmpty {
                    emptyState
                } else {
                    recentSection
                }
            }
            .frame(maxWidth: Theme.readingWidth, alignment: .leading)
            .padding(.horizontal, Theme.Space.xl)
            .padding(.vertical, Theme.Space.xl)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.page)
        .navigationTitle("Home")
    }

    // MARK: - Jot

    private var jotField: some View {
        HStack(spacing: Theme.Space.m) {
            GlyphIcon(.pencil, size: 20)
                .foregroundStyle(Theme.graphite)
            TextField("Jot something down…", text: $jotText)
                .textFieldStyle(.plain)
                .focused($isJotFocused)
                .onSubmit(jot)
                .submitLabel(.done)
            Button(action: jot) {
                GlyphIcon(.plus, size: 20)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.accent)
            .disabled(jotText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel(Text("Jot"))
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.vertical, 14)
        .background(Theme.card, in: .rect(cornerRadius: Theme.Radius.card))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.card)
                .strokeBorder(isJotFocused ? Theme.accent : Theme.line, lineWidth: 1)
        }
    }

    /// Creates a top-level page: the first line is the title, the rest becomes its first paragraph.
    private func jot() {
        let text = jotText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let lines = text.split(separator: "\n", maxSplits: 1).map(String.init)
        let repository = PageRepository(context: modelContext)
        withAnimation {
            let page = repository.createPage(title: lines[0])
            if lines.count > 1 {
                repository.appendBlock(to: page, text: lines[1])
            }
        }
        jotText = ""
    }

    // MARK: - Recents

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text("Recent")
                .font(.jfLabel)
                .foregroundStyle(Theme.graphite)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: Theme.Space.m)], spacing: Theme.Space.m) {
                ForEach(recents) { page in
                    Button {
                        appModel.open(page)
                    } label: {
                        PageCard(page: page)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label {
                Text("Nothing here yet")
            } icon: {
                GlyphIcon(.notebookPen, size: 32)
            }
        } description: {
            Text("Start with a new page.")
        } actions: {
            Button("New Page") { appModel.newPageRequest += 1 }
                .buttonStyle(.borderedProminent)
        }
        .foregroundStyle(Theme.graphite)
        .frame(maxWidth: .infinity)
        .padding(.top, Theme.Space.xxxl)
    }
}

/// A recent page: icon on a soft color, title, location and last edit.
private struct PageCard: View {
    let page: Page

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageIconView(page.icon, size: 24)
                .foregroundStyle(Theme.ink2)
                .frame(maxWidth: .infinity, minHeight: 64)
                .background(page.cardColor.background)
            VStack(alignment: .leading, spacing: 3) {
                Text(page.displayTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2, reservesSpace: true)
                Text(page.pathDescription ?? String(localized: "Edited \(page.updatedAt, format: .relative(presentation: .named))"))
                    .font(.caption)
                    .foregroundStyle(Theme.graphite)
                    .lineLimit(1)
            }
            .padding(Theme.Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.card)
        .clipShape(.rect(cornerRadius: Theme.Radius.card))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.card)
                .strokeBorder(Theme.line, lineWidth: 1)
        }
        .contentShape(.rect(cornerRadius: Theme.Radius.card))
    }
}
