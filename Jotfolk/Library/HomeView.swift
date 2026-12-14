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
            VStack(alignment: .leading, spacing: Theme.Space.xxl) {
                // The date reads as the title's subtitle, not as one more section label.
                Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .padding(.top, -Theme.Space.s)
                    .padding(.bottom, -Theme.Space.s)
                    .jfArrival(0)

                if !appModel.usesTabs {
                    jotField
                        .jfArrival(1)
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
                Button {
                    showsNotifications = true
                } label: {
                    GlyphIcon(.bellClassic, size: Theme.Icon.l, weight: GlyphStroke.bar)
                            .overlay(alignment: .topTrailing) {
                                if NotificationBadge.count(todos: openTodos, store: store) > 0 {
                                    Circle().fill(Theme.overdue)
                                        .frame(width: 8, height: 8)
                                        .offset(x: 2, y: -1)
                                }
                            }
                }
                .accessibilityLabel(Text("Notifications"))
                .accessibilityValue(Text("\(NotificationBadge.count(todos: openTodos, store: store))"))
                Button {
                    appModel.newPageRequest += 1
                } label: {
                    Label("New Page", glyph: .plus, weight: GlyphStroke.bar)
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
                .jfArrival(2)
            ScrollView(.horizontal) {
                LazyHStack(spacing: Theme.Space.m) {
                    ForEach(Array(recents.enumerated()), id: \.element.id) { index, page in
                        let card = "recent-\(page.uuid)"
                        Button {
                            open(page, from: card)
                        } label: {
                            PageCard(page: page)
                        }
                        .buttonStyle(.pressableCard)
                        .pageZoomSource(card)
                        .jfArrival(3 + index, rise: 14)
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
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            SectionLabel("Favorites")
                .jfArrival(6)
            VStack(spacing: 0) {
                ForEach(Array(favorites.enumerated()), id: \.element.id) { index, page in
                    let line = "favorite-\(page.uuid)"
                    if index > 0 {
                        Rectangle()
                            .fill(Theme.line)
                            .frame(height: 0.5)
                            .padding(.leading, Theme.Space.l + Theme.Icon.m + Theme.Space.m)
                    }
                    Button {
                        open(page, from: line)
                    } label: {
                        PageLine(page: page)
                            .padding(.horizontal, Theme.Space.l)
                    }
                    .buttonStyle(.pressableRow)
                    .pageZoomSource(line)
                    .jfArrival(7 + index)
                }
            }
            // Favorites sit on one paper card, the same as the lists in Today and Pages.
            .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
            .clipShape(.rect(cornerRadius: Theme.Radius.card, style: .continuous))
        }
    }

    /// Opens a page; on iPhone it grows out of the card or line it was opened from.
    private func open(_ page: Page, from source: String) {
        appModel.zoomSource = PageZoomSource(id: source, page: page.uuid)
        appModel.open(page)
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label {
                Text("Nothing here yet")
            } icon: {
                InkGlyph(.notebookPen, size: Theme.Icon.empty)
            }
        } description: {
            Text("Start with a new page.")
        } actions: {
            // The gray below is for the words; the button keeps its own white label.
            Button("New Page") { appModel.newPageRequest += 1 }
                .buttonStyle(.glassProminent)
                .foregroundStyle(Theme.onAccent)
        }
        .foregroundStyle(Theme.graphite)
        .frame(maxWidth: .infinity)
        .padding(.top, Theme.Space.xxxl)
        .jfArrival(1)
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

/// A recent page as a small sheet of paper: icon, title, the first words written on it, and
/// when it was edited. No color.
private struct PageCard: View {
    let page: Page

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageIconView(page.icon, size: 22)
                .foregroundStyle(Theme.ink2)
                .padding(.bottom, Theme.Space.m)
            Text(page.displayTitle)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if let preview {
                Text(preview)
                    .font(.caption)
                    .foregroundStyle(Theme.graphite)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .padding(.top, Theme.Space.xxs)
            } else if page.kind == .database {
                Text("\(rowCount) rows")
                    .font(.caption)
                    .foregroundStyle(Theme.graphite)
                    .padding(.top, Theme.Space.xxs)
            }
            Spacer(minLength: Theme.Space.s)
            Text(page.updatedAt, format: .relative(presentation: .named))
                .font(.caption2)
                .foregroundStyle(Theme.graphite.opacity(0.8))
                .lineLimit(1)
        }
        .padding(Theme.Space.l)
        .frame(width: 164, height: 176, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Theme.card)
                .shadow(color: Theme.Elevation.card, radius: 1, y: 1)
                .shadow(color: Theme.Elevation.card, radius: 14, y: 6)
        }
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.line, lineWidth: 0.5)
        }
        .contentShape(.rect(cornerRadius: Theme.Radius.card))
    }

    private var rowCount: Int {
        (page.database?.rows ?? []).filter { !$0.isTrashed }.count
    }

    /// The first words of the page, on one line, without repeating the title.
    private var preview: String? {
        let lines = page.plainTextCache
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let body = lines.first == page.title ? Array(lines.dropFirst()) : lines
        let text = body.prefix(4).joined(separator: " ")
        return text.isEmpty ? nil : String(text.prefix(140))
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
