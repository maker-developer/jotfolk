import SwiftUI
import SwiftData
import JotfolkData
import JotfolkDesign

/// Home: today's date, recent pages and favorites. On iPad and Mac a glass jot field sits on
/// top and ✦ opens Jot beside it; on iPhone Jot lives in the bar above the tabs and new pages
/// start from +.
struct HomeView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext

    @Query(filter: #Predicate<Page> { $0.trashedAt == nil }, sort: \Page.updatedAt, order: .reverse)
    private var pages: [Page]

    @State private var jotText = ""
    @FocusState private var isJotFocused: Bool
    @State private var showsNotifications = false
    @State private var showsAccount = false
    @State private var showsNotionImport = false
    /// The "Coming from Notion?" card stays until the person imports or says not now.
    @AppStorage(NotionImportSheet.cardDismissedKey) private var notionCardDismissed = false
    @AppStorage("account.name") private var accountName = ""
    @Environment(MarketplaceStore.self) private var store
    @Query(filter: #Predicate<Block> { $0.typeRaw == "todo" && $0.isChecked == false })
    private var openTodos: [Block]

    private var documents: [Page] {
        pages.filter { $0.kind != .row }
    }

    private var recents: [Page] {
        Array(documents.prefix(10))
    }

    private var favorites: [Page] {
        documents.filter(\.isFavorite).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xxl) {
                Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
                    .textCase(.uppercase)
                    .padding(.bottom, -Theme.Space.l)

                if !appModel.usesTabs {
                    jotField
                }

                if !notionCardDismissed {
                    notionCard
                        .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
                }

                if documents.isEmpty {
                    emptyState
                } else {
                    recentSection
                    if !favorites.isEmpty {
                        favoritesSection
                    }
                }
            }
            .frame(maxWidth: Theme.readingWidth, alignment: .leading)
            .padding(.horizontal, Theme.Space.xl)
            .padding(.top, Theme.Space.s)
            .padding(.bottom, Theme.Space.xxxl)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(Theme.page)
        .navigationTitle("Home")
        .toolbar {
            if !appModel.usesTabs {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        appModel.isAssistantPresented.toggle()
                    } label: {
                        Label { Text("Ask Jot") } icon: { JotCat.image() }
                    }
                    .tint(appModel.isAssistantPresented ? Theme.accent : Theme.graphite)
                }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    showsNotifications = true
                } label: {
                    GlyphIcon(.bellClassic, size: 20)
                            .overlay(alignment: .topTrailing) {
                                if NotificationBadge.count(todos: openTodos, store: store) > 0 {
                                    Circle().fill(Color(red: 0.86, green: 0.28, blue: 0.24))
                                        .frame(width: 8, height: 8)
                                        .offset(x: 2, y: -1)
                                }
                            }
                }
                .accessibilityLabel(Text("Notifications"))
                .accessibilityValue(Text("\(NotificationBadge.count(todos: openTodos, store: store))"))
                Button {
                    showsAccount = true
                } label: {
                    AccountAvatar(name: accountName, size: 28)
                }
                .accessibilityLabel(Text("Account"))
                Button {
                    appModel.newPageRequest += 1
                } label: {
                    Label("New Page", glyph: .plus)
                }
            }
        }
        .sheet(isPresented: $showsNotifications) {
            NotificationsView().presentationBackground(Theme.page)
        }
        .sheet(isPresented: $showsAccount) {
            AccountView().presentationBackground(Theme.page)
        }
        .sheet(isPresented: $showsNotionImport) {
            NotionImportSheet().presentationBackground(Theme.page)
        }
        // Opening a page from a sheet closes it, so the page is in front.
        .onChange(of: appModel.homePath) {
            showsNotifications = false
            showsAccount = false
        }
        .onChange(of: appModel.selection) {
            showsNotifications = false
            showsAccount = false
        }
    }

    // MARK: - Notion

    private var notionCard: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                GlyphIcon(.arrowDown, size: 20)
                    .foregroundStyle(Theme.accent)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                    Text("Coming from Notion?")
                        .font(.jfBody.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                    Text("Bring all your pages and databases, with their pictures and files.")
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                }
            }
            HStack(spacing: Theme.Space.m) {
                Button("Import from Notion") { showsNotionImport = true }
                    .buttonStyle(.glassProminent)
                Button("Not Now") {
                    withAnimation(.smooth(duration: 0.25)) { notionCardDismissed = true }
                }
                .font(.jfLabel)
                .foregroundStyle(Theme.graphite)
                .buttonStyle(.plain)
            }
        }
        .padding(Theme.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: .rect(cornerRadius: Theme.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.line))
    }

    // MARK: - Jot

    private var jotField: some View {
        HStack(spacing: Theme.Space.m) {
            GlyphIcon(.pencil, size: 18)
                .foregroundStyle(Theme.graphite)
            TextField("Jot something down…", text: $jotText)
                .textFieldStyle(.plain)
                .focused($isJotFocused)
                .onSubmit(jot)
                .submitLabel(.done)
            if !jotText.isEmpty {
                Button(action: jot) {
                    GlyphIcon(.arrowRight, size: 18)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.accent)
                .accessibilityLabel(Text("Jot"))
            }
        }
        .padding(.horizontal, Theme.Space.l)
        .frame(height: 48)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    private func jot() {
        withAnimation {
            Jot.create(from: jotText, in: modelContext)
        }
        jotText = ""
    }

    // MARK: - Sections

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            SectionLabel("Recent")
            ScrollView(.horizontal) {
                LazyHStack(spacing: Theme.Space.m) {
                    ForEach(recents) { page in
                        Button {
                            appModel.open(page)
                        } label: {
                            PageCard(page: page)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }

    private var favoritesSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            SectionLabel("Favorites")
            VStack(spacing: 0) {
                ForEach(favorites) { page in
                    Button {
                        appModel.open(page)
                    } label: {
                        PageLine(page: page)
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
                .buttonStyle(.glassProminent)
        }
        .foregroundStyle(Theme.graphite)
        .frame(maxWidth: .infinity)
        .padding(.top, Theme.Space.xxxl)
    }
}

/// A small gray section title.
struct SectionLabel: View {
    private let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.jfLabel)
            .foregroundStyle(Theme.graphite)
    }
}

/// A recent page: thin icon, title and when it was edited. Paper on paper, no color.
private struct PageCard: View {
    let page: Page

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageIconView(page.icon, size: 22)
                .foregroundStyle(Theme.ink2)
            Spacer(minLength: Theme.Space.m)
            Text(page.displayTitle)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(page.updatedAt, format: .relative(presentation: .named))
                .font(.caption)
                .foregroundStyle(Theme.graphite)
                .lineLimit(1)
                .padding(.top, 2)
        }
        .padding(Theme.Space.l)
        .frame(width: 148, height: 132, alignment: .topLeading)
        .background(Theme.card, in: .rect(cornerRadius: Theme.Radius.card))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.card)
                .strokeBorder(Theme.line, lineWidth: 0.5)
        }
        .contentShape(.rect(cornerRadius: Theme.Radius.card))
    }
}

/// A page as a quiet list line: icon, title, chevron.
struct PageLine: View {
    let page: Page

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            PageIconView(page.icon, size: 18)
                .foregroundStyle(Theme.graphite)
            Text(page.displayTitle)
                .font(.jfBody)
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
            Spacer(minLength: Theme.Space.s)
            GlyphIcon(.chevronRight, size: 14)
                .foregroundStyle(Theme.line)
        }
        .padding(.vertical, Theme.Space.m)
        .contentShape(.rect)
    }
}
