import SwiftUI
import JotfolkCore
import JotfolkDesign

/// Where in the marketplace the person is: its home, a shelf, or what they saved.
enum MarketplaceShelf: Hashable {
    case home
    case category(MarketplaceCategory)
    case free
    case saved
}

/// A screen the marketplace pushes.
enum MarketplaceRoute: Hashable {
    case item(String)
    case shelf(MarketplaceShelf)
}

/// Templates to get or buy, in shelves like a small shop: a search, categories, featured
/// picks, a hero card and rows of covers.
struct MarketplaceView: View {
    @Environment(MarketplaceStore.self) private var store
    @State private var shelf: MarketplaceShelf = .home
    @State private var query = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                shelfTabs
                if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                    results(store.catalog.search(query), empty: "No templates match your search.")
                } else {
                    switch shelf {
                    case .home: home
                    case .saved: results(store.items.filter(store.isSaved), empty: "Tap ♡ on a template to keep it here.")
                    default: ShelfList(shelf: shelf)
                    }
                }
            }
            .padding(.bottom, Theme.Space.xxxl)
        }
        .scrollIndicators(.hidden)
        .background(Theme.page)
        .navigationTitle("Marketplace")
        #if os(iOS)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Search templates"))
        #else
        .searchable(text: $query, prompt: Text("Search templates"))
        #endif
        .navigationDestination(for: MarketplaceRoute.self) { route in
            switch route {
            case .item(let id):
                if let item = store.item(id) { MarketplaceItemView(item: item).glyphBackButton() }
            case .shelf(let shelf):
                ScrollView { ShelfList(shelf: shelf).padding(.vertical, Theme.Space.m) }
                    .background(Theme.page)
                    .navigationTitle(shelf.title)
                    .glyphBackButton()
            }
        }
        .task { await store.refresh() }
    }

    // MARK: Tabs

    private var shelfTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Space.l) {
                tab(.home, "Home")
                ForEach(MarketplaceCategory.allCases, id: \.self) { category in
                    tab(.category(category), category.title)
                }
                tab(.free, "Free")
                Button { withAnimation(Theme.Motion.quick) { shelf = .saved } } label: {
                    Label { Text("Saved") } icon: { GlyphIcon(.heart, size: Theme.Icon.s) }
                        .font(.jfSecondary.weight(.medium))
                        .foregroundStyle(shelf == .saved ? Theme.onAccent : Theme.accent)
                        .padding(.horizontal, Theme.Space.m)
                        .frame(height: 32)
                        .background(shelf == .saved ? Theme.accent : Theme.accent.opacity(0.12), in: .capsule)
                }
                .buttonStyle(.pressable)
            }
            .padding(.horizontal, Theme.Space.xl)
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1).padding(.horizontal, Theme.Space.xl) }
    }

    private func tab(_ value: MarketplaceShelf, _ title: LocalizedStringKey) -> some View {
        let isOn = shelf == value
        return Button { withAnimation(Theme.Motion.quick) { shelf = value } } label: {
            Text(title)
                .font(.jfBody.weight(isOn ? .semibold : .regular))
                .foregroundStyle(isOn ? Theme.accent : Theme.graphite)
                .padding(.vertical, Theme.Space.row)
                .overlay(alignment: .bottom) {
                    if isOn { Capsule().fill(Theme.accent).frame(height: 2.5) }
                }
        }
        .buttonStyle(.pressable)
    }

    // MARK: Home

    @ViewBuilder
    private var home: some View {
        let items = store.items
        featuredCircles
        Shelf(title: "Plan your 2027", items: items.filter { $0.category == .planners }, route: .shelf(.category(.planners)))
        if let pick = items.first(where: \.isFeatured) {
            PickedForYou(item: pick, others: items.filter { $0.isFeatured && $0.id != pick.id })
                .padding(.horizontal, Theme.Space.xl)
        }
        Shelf(title: "New In", items: items.filter(\.isNew), route: nil)
        Shelf(title: "Ace Your Exams", items: items.filter { $0.category == .study }, route: .shelf(.category(.study)))
        Shelf(title: "Free to Start", items: items.filter(\.isFree), route: .shelf(.free))
        Shelf(title: "Work Smarter", items: items.filter { $0.category == .work }, route: .shelf(.category(.work)))
        Shelf(title: "Life, Organized", items: items.filter { $0.category == .life }, route: .shelf(.category(.life)))
    }

    private var featuredCircles: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text("Featured").jfText(.heading2).foregroundStyle(Theme.ink).padding(.horizontal, Theme.Space.xl)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: Theme.Space.l) {
                    circle(.free, title: "Free", glyph: .gift, palette: "peach")
                    ForEach(MarketplaceCategory.allCases, id: \.self) { category in
                        circle(.category(category), title: category.title, glyph: category.glyph,
                               palette: ["study": "sky", "planners": "lavender", "work": "slate", "life": "rose"][category.rawValue] ?? "sand")
                    }
                    circle(.saved, title: "Saved", glyph: .heart, palette: "cinnamon")
                }
                .padding(.horizontal, Theme.Space.xl)
            }
        }
    }

    private func circle(_ target: MarketplaceShelf, title: LocalizedStringKey, glyph: Glyph, palette: String) -> some View {
        let colors = MarketplacePalette.named(palette)
        return NavigationLink(value: MarketplaceRoute.shelf(target)) {
            VStack(spacing: Theme.Space.s) {
                GlyphIcon(glyph, size: Theme.Icon.empty)
                    .foregroundStyle(colors.deep)
                    .frame(width: 72, height: 72)
                    .background(colors.background, in: .circle)
                Text(title)
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
            }
            .frame(width: 84)
        }
        .buttonStyle(.pressable)
    }

    // MARK: Results

    @ViewBuilder
    private func results(_ items: [MarketplaceItem], empty: LocalizedStringKey) -> some View {
        if items.isEmpty {
            VStack(spacing: Theme.Space.m) {
                GlyphIcon(.searchSoft, size: Theme.Icon.empty)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 84, height: 84)
                    .background(Theme.accent.opacity(0.1), in: .circle)
                Text(empty)
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, Theme.Space.xxl)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: Theme.Space.m)], spacing: Theme.Space.xl) {
                ForEach(items) { item in ItemCard(item: item, width: nil) }
            }
            .padding(.horizontal, Theme.Space.xl)
        }
    }
}

extension MarketplaceShelf {
    var title: LocalizedStringKey {
        switch self {
        case .home: "Marketplace"
        case .category(let category): category.title
        case .free: "Free"
        case .saved: "Saved"
        }
    }
}

// MARK: - Shelves

/// A titled row of covers that scrolls sideways, with "See All".
private struct Shelf: View {
    let title: LocalizedStringKey
    let items: [MarketplaceItem]
    let route: MarketplaceRoute?

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).jfText(.heading2).foregroundStyle(Theme.ink)
                    Spacer()
                    if let route {
                        NavigationLink(value: route) {
                            Text("See All").font(.jfBody).foregroundStyle(Theme.accent)
                        }
                    }
                }
                .padding(.horizontal, Theme.Space.xl)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: Theme.Space.m) {
                        ForEach(items) { item in ItemCard(item: item, width: 250) }
                    }
                    .padding(.horizontal, Theme.Space.xl)
                }
                .scrollTargetBehavior(.viewAligned)
            }
        }
    }
}

/// Every item of a shelf, one large card under another, with a sort.
private struct ShelfList: View {
    let shelf: MarketplaceShelf
    @Environment(MarketplaceStore.self) private var store
    @State private var sort = Sort.recommended

    enum Sort: String, CaseIterable { case recommended, newest, priceLow }

    private var items: [MarketplaceItem] {
        let base: [MarketplaceItem] = switch shelf {
        case .home: store.items
        case .category(let category): store.items.filter { $0.category == category }
        case .free: store.items.filter(\.isFree)
        case .saved: store.items.filter(store.isSaved)
        }
        switch sort {
        case .recommended: return base.sorted { ($0.isFeatured ? 1 : 0, $0.likes) > ($1.isFeatured ? 1 : 0, $1.likes) }
        case .newest: return base.sorted { ($0.isNew ? 1 : 0) > ($1.isNew ? 1 : 0) }
        case .priceLow: return base.sorted { ($0.price ?? 0) < ($1.price ?? 0) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xl) {
            HStack {
                Text("\(items.count) templates").font(.jfSecondary).foregroundStyle(Theme.graphite)
                Spacer()
                Menu {
                    Picker("Sort", selection: $sort) {
                        Text("Recommended").tag(Sort.recommended)
                        Text("Newest").tag(Sort.newest)
                        Text("Price: Low to High").tag(Sort.priceLow)
                    }
                } label: {
                    Label { Text(sortTitle) } icon: { GlyphIcon(.sortDesc, size: Theme.Icon.m) }
                        .font(.jfBody)
                        .foregroundStyle(Theme.accent)
                }
            }
            ForEach(items) { item in ItemCard(item: item, width: nil, large: true) }
        }
        .padding(.horizontal, Theme.Space.xl)
    }

    private var sortTitle: LocalizedStringKey {
        switch sort {
        case .recommended: "Recommended"
        case .newest: "Newest"
        case .priceLow: "Price: Low to High"
        }
    }
}

/// A cover with the creator, name, tag, likes and price under it.
struct ItemCard: View {
    let item: MarketplaceItem
    let width: CGFloat?
    var large = false
    @Environment(MarketplaceStore.self) private var store

    var body: some View {
        NavigationLink(value: MarketplaceRoute.item(item.id)) {
            VStack(alignment: .leading, spacing: 5) {
                TemplateCover(item: item)
                    .aspectRatio(large ? 1.45 : 1.3, contentMode: .fit)
                HStack(spacing: 5) {
                    JotfolkStudioMark(size: 16)
                    Text(item.creator).font(.jfSecondary).foregroundStyle(Theme.graphite).lineLimit(1)
                }
                .padding(.top, Theme.Space.xs)
                Text(item.name.value())
                    .font(.jfBody.weight(.medium))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                HStack(spacing: Theme.Space.s) {
                    if let tag = item.tags.first {
                        Text("#\(tag)").font(.jfSecondary).foregroundStyle(Theme.graphite)
                    }
                    HStack(spacing: 3) {
                        GlyphIcon(.heart, size: Theme.Icon.xs)
                        Text("\(item.likes + (store.isSaved(item) ? 1 : 0))")
                    }
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                }
                PricePill(item: item)
                    .padding(.top, Theme.Space.xxs)
            }
            .frame(width: width)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
    }
}

/// The price (or Free, or Owned) as a soft pill.
struct PricePill: View {
    let item: MarketplaceItem
    @Environment(MarketplaceStore.self) private var store

    var body: some View {
        let owned = store.owns(item)
        HStack(spacing: 4) {
            if owned { GlyphIcon(.check, size: Theme.Icon.s) }
            Text(owned ? String(localized: "Owned") : store.price(of: item))
        }
        .font(.jfSecondary.weight(.semibold))
        .foregroundStyle(owned ? Theme.graphite : Theme.accent)
        .padding(.horizontal, Theme.Space.m)
        .frame(height: 28)
        .background(owned ? Theme.well : Theme.accent.opacity(0.12), in: .capsule)
    }
}

/// The studio's little round mark beside its name.
struct JotfolkStudioMark: View {
    var size: CGFloat = 16

    var body: some View {
        JotCat.image()
            .resizable()
            .scaledToFit()
            .padding(size * 0.12)
            .frame(width: size, height: size)
            .foregroundStyle(Theme.ink)
            .background(Theme.paper, in: .circle)
            .overlay(Circle().strokeBorder(Theme.line))
    }
}

// MARK: - Picked for you

/// A deep-coloured hero card for one featured template.
private struct PickedForYou: View {
    let item: MarketplaceItem
    let others: [MarketplaceItem]

    var body: some View {
        let palette = MarketplacePalette.named(item.palette)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                Text("Picked for You")
                    .font(.jfSecondary.weight(.medium))
                    .foregroundStyle(.white.opacity(0.8))
                NavigationLink(value: MarketplaceRoute.item(item.id)) {
                    VStack(alignment: .leading, spacing: Theme.Space.m) {
                        TemplateCover(item: item, badge: false)
                            .aspectRatio(1.35, contentMode: .fit)
                        Text(item.name.value())
                            .jfText(.heading2)
                            .foregroundStyle(.white)
                        Text(item.subtitle.value())
                            .font(.jfSecondary)
                            .foregroundStyle(.white.opacity(0.8))
                        HStack(spacing: Theme.Space.s) {
                            JotfolkStudioMark(size: 22)
                            Text(item.creator).font(.jfSecondary).foregroundStyle(.white.opacity(0.9))
                        }
                        Text("Take a Look")
                            .font(.jfBody.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, Theme.Space.l)
                            .frame(height: 38)
                            .background(.black.opacity(0.25), in: .capsule)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.pressable)
            }
            .padding(Theme.Space.l)
            if !others.isEmpty {
                Rectangle().fill(.white.opacity(0.18)).frame(height: 1)
                NavigationLink(value: MarketplaceRoute.shelf(.home)) {
                    Text("See All")
                        .font(.jfBody)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .contentShape(.rect)
                }
                .buttonStyle(.pressable)
            }
        }
        .background {
            LinearGradient(colors: [palette.deep, palette.deep.opacity(0.82)], startPoint: .top, endPoint: .bottom)
                .environment(\.colorScheme, .light)
                .clipShape(.rect(cornerRadius: Theme.Radius.panel))
        }
    }
}
