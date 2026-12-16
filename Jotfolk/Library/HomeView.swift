import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Home: a greeting, recent pages and favorites, in the same quiet style as Pages and the
/// assistant's drawer. On iPad and Mac a glass jot field sits under the greeting and ✦ opens Jot
/// beside it; on iPhone Jot has its own tab. New pages start from + (the tab bar's on iPhone,
/// the toolbar's on iPad and Mac), so Home doesn't repeat it.
struct HomeView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    @Query(filter: #Predicate<Page> { $0.trashedAt == nil }, sort: \Page.updatedAt, order: .reverse)
    private var pages: [Page]

    @State private var jotText = ""
    @FocusState private var isJotFocused: Bool
    @State private var showsNotifications = false
    @State private var showsAccount = false
    @AppStorage("account.name") private var accountName = ""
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

    /// The large title's own margin: 16 points on iPhone, 20 on iPad and Mac.
    private var sideMargin: CGFloat {
        #if os(iOS)
        sizeClass == .regular ? Theme.Space.l + Theme.Space.xs : Theme.Space.l
        #else
        Theme.Space.l + Theme.Space.xs
        #endif
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                // The greeting reads as the title's subtitle; Today shows the date.
                Text(verbatim: HomeGreeting.line(name: accountName))
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .padding(.top, -Theme.Space.s)
                    .padding(.bottom, -Theme.Space.m)
                    .jfArrival(0)

                if !appModel.usesTabs {
                    jotField
                        .jfArrival(1)
                }

                if documents.isEmpty {
                    emptyState
                }

                if !recents.isEmpty {
                    recentSection
                }
                if !favorites.isEmpty {
                    favoritesSection
                }
            }
            .frame(maxWidth: Theme.readingWidth, alignment: .leading)
            .padding(.horizontal, sideMargin)
            .padding(.top, Theme.Space.s)
            .padding(.bottom, Theme.Space.xxxl)
            // Starts under the large title on every width, instead of centering on iPad.
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .pullToSync()
        .scrollIndicators(.hidden)
        .background(Theme.page)
        .navigationTitle("Home")
        .toolbar {
            // iPhone: the account at the top left. iPad and Mac keep it at the foot of the sidebar.
            if appModel.usesTabs {
                ToolbarItem(placement: .navigation) {
                    Button {
                        showsAccount = true
                    } label: {
                        AccountAvatar(name: accountName, size: 28)
                    }
                    .accessibilityLabel(Text("Account"))
                }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                // The bell swings when tapped; something new lays a drop of paint beside it.
                InkBellButton(hasNews: NotificationBadge.count(todos: openTodos) > 0) {
                    showsNotifications = true
                }
                .accessibilityLabel(Text("Notifications"))
                .accessibilityValue(Text("\(NotificationBadge.count(todos: openTodos))"))
                // On iPhone the + lives in the tab bar; iPad and Mac keep it here.
                if !appModel.usesTabs {
                    InkPlusButton(title: "New Page") {
                        appModel.newPageRequest += 1
                    }
                }
            }
        }
        .sheet(isPresented: $showsNotifications) {
            NotificationsView().presentationBackground(Theme.page)
        }
        #if DEBUG
        // Screenshots: `-homeSheet account|notifications` opens that sheet.
        .onAppear {
            let arguments = ProcessInfo.processInfo.arguments
            guard let index = arguments.firstIndex(of: "-homeSheet"), index + 1 < arguments.count else { return }
            switch arguments[index + 1] {
            case "account": showsAccount = true
            case "notifications": showsNotifications = true
            default: break
            }
        }
        #endif
        .sheet(isPresented: $showsAccount) {
            AccountView().presentationBackground(Theme.page)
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


    // MARK: - Jot

    private var jotField: some View {
        HStack(spacing: Theme.Space.m) {
            GlyphIcon(.pencil, size: Theme.Icon.m)
                .foregroundStyle(Theme.graphite)
            TextField("Jot something down…", text: $jotText)
                .textFieldStyle(.plain)
                .focused($isJotFocused)
                .onSubmit(jot)
                .submitLabel(.done)
            if !jotText.isEmpty {
                Button(action: jot) {
                    GlyphIcon(.arrowRight, size: Theme.Icon.m)
                }
                .buttonStyle(.pressable)
                .foregroundStyle(Theme.accent)
                .accessibilityLabel(Text("Save"))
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
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(alignment: .firstTextBaseline) {
                PagesSectionLabel("Recent")
                Spacer(minLength: Theme.Space.s)
                // iPad and Mac show every page in the sidebar already.
                if appModel.usesTabs {
                    Button("See All") { appModel.tab = .pages }
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        .buttonStyle(.pressable)
                }
            }
            .jfArrival(4)
            ScrollView(.horizontal) {
                LazyHStack(spacing: Theme.Space.m) {
                    ForEach(Array(recents.enumerated()), id: \.element.id) { index, page in
                        let card = "recent-\(page.uuid)"
                        Button {
                            open(page, from: card)
                        } label: {
                            HomePageCard(page: page)
                        }
                        .buttonStyle(.pressableCard)
                        .pageZoomSource(card)
                        .jfArrival(5 + index, rise: 14)
                    }
                }
                .padding(.vertical, Theme.Space.xs)
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }

    /// Favorites as rows, like Pages and the drawer: each page's icon on paper and its title.
    private var favoritesSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            PagesSectionLabel("Favorites")
                .jfArrival(6)
            VStack(spacing: 0) {
                ForEach(Array(favorites.enumerated()), id: \.element.id) { index, page in
                    if index > 0 {
                        Divider()
                            .padding(.leading, PagesRowMetrics.textInset(depth: 0))
                    }
                    let row = "favorite-\(page.uuid)"
                    Button {
                        open(page, from: row)
                    } label: {
                        PagesRow(page: page, line: .none)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(.pressable)
                    .pageZoomSource(row)
                    .jfArrival(7 + index)
                }
            }
        }
    }

    /// Opens a page; on iPhone it grows out of the card or row it was opened from.
    private func open(_ page: Page, from source: String) {
        appModel.zoomSource = PageZoomSource(id: source, page: page.uuid)
        appModel.open(page)
    }

    /// Before the first page: a pile of books in ink and watercolor, and a quiet button that starts one.
    private var emptyState: some View {
        VStack(spacing: Theme.Space.s) {
            EmptyHomeInk(width: 240)
                .padding(.bottom, Theme.Space.xs)
            Text("Nothing here yet")
                .font(.jfHeading3)
                .foregroundStyle(Theme.ink)
            Text("Start with a new page.")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
            Button {
                appModel.newPageRequest += 1
            } label: {
                Text("New Page")
                    .font(.jfBody.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, Theme.Space.l + Theme.Space.xs)
                    .frame(height: Theme.Control.touch)
                    .background(Theme.paper, in: .capsule)
            }
            .buttonStyle(.pressable)
            .padding(.top, Theme.Space.m)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.Space.xl)
        .jfArrival(2)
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
            .jfText(.sectionLabel)
            .foregroundStyle(Theme.graphite)
    }
}

/// A page as a quiet list line: icon, title, chevron.
struct PageLine: View {
    let page: Page

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            PageIconView(page.icon, size: Theme.Icon.m)
                .foregroundStyle(Theme.graphite)
                .frame(width: Theme.Icon.m)
            Text(page.displayTitle)
                .font(.jfBody)
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
            Spacer(minLength: Theme.Space.s)
            GlyphIcon(.chevronRight, size: Theme.Icon.xs)
                .foregroundStyle(Theme.graphite.opacity(0.5))
        }
        .padding(.vertical, Theme.Space.m)
        .contentShape(.rect)
    }
}
