import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// One template: its cover, what it is for, what's inside, a full preview of the page and the
/// button to get, buy or use it.
struct MarketplaceItemView: View {
    let item: MarketplaceItem
    @Environment(MarketplaceStore.self) private var store
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @State private var isWorking = false
    @State private var showsUnavailable = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                TemplateCover(item: item)
                    .aspectRatio(1.25, contentMode: .fit)

                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    HStack(spacing: Theme.Space.s) {
                        JotfolkStudioMark(size: 22)
                        Text(item.creator).font(.jfSecondary).foregroundStyle(Theme.graphite)
                        Spacer()
                        HStack(spacing: 4) {
                            GlyphIcon(.heart, size: Theme.Icon.s)
                            Text("\(item.likes + (store.isSaved(item) ? 1 : 0))")
                        }
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                    }
                    Text(item.name.value())
                        .jfText(.pageTitle)
                        .foregroundStyle(Theme.ink)
                    Text(item.subtitle.value())
                        .font(.jfBody)
                        .foregroundStyle(Theme.ink2)
                }

                actionButton

                Text(item.summary.value())
                    .font(.jfBody)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)

                if !item.highlights.isEmpty {
                    VStack(alignment: .leading, spacing: Theme.Space.s) {
                        SectionLabel("What's Inside")
                        ForEach(item.highlights, id: \.self) { highlight in
                            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                                GlyphIcon(.check, size: Theme.Icon.s).foregroundStyle(Theme.accent)
                                Text(highlight.value()).font(.jfBody).foregroundStyle(Theme.ink)
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    SectionLabel("Preview")
                    MiniPage(template: item.pageTemplate(), scale: 2.1, maxBlocks: 40)
                        .background(Color.white, in: .rect(cornerRadius: Theme.Radius.card))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.line))
                        .shadow(color: .black.opacity(0.06), radius: 12, y: 4)
                }

                if !item.tags.isEmpty {
                    HStack(spacing: Theme.Space.s) {
                        ForEach(item.tags, id: \.self) { tag in
                            Text("#\(tag)")
                                .font(.jfSecondary)
                                .foregroundStyle(Theme.graphite)
                                .padding(.horizontal, Theme.Space.row)
                                .frame(height: 28)
                                .background(Theme.well, in: .capsule)
                        }
                    }
                }

                let related = store.items.filter { $0.category == item.category && $0.id != item.id }
                if !related.isEmpty {
                    VStack(alignment: .leading, spacing: Theme.Space.m) {
                        Text("You May Also Like").jfText(.heading2).foregroundStyle(Theme.ink)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(alignment: .top, spacing: Theme.Space.m) {
                                ForEach(related) { ItemCard(item: $0, width: 200) }
                            }
                        }
                        .scrollClipDisabled()
                    }
                }
            }
            .frame(maxWidth: Theme.readingWidth)
            .padding(.horizontal, Theme.Space.xl)
            .padding(.bottom, Theme.Space.xxxl)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(Theme.page)
        .navigationTitle(item.name.value())
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .alert("Coming Soon", isPresented: $showsUnavailable) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("This template isn't on sale in the App Store yet. Save it with ♡ and we'll let you know in Notifications.")
        }
        .alert("Purchase Failed", isPresented: Binding(get: { store.purchaseError != nil }, set: { if !$0 { store.purchaseError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.purchaseError ?? "")
        }
    }

    @ViewBuilder
    private var actionButton: some View {
        let owned = store.owns(item)
        Button {
            if owned {
                use()
            } else if !store.isOnSale(item) {
                showsUnavailable = true
            } else {
                Task {
                    isWorking = true
                    if await store.acquire(item) { use() }
                    isWorking = false
                }
            }
        } label: {
            HStack(spacing: Theme.Space.s) {
                if isWorking || store.buying == item.id {
                    ProgressView().tint(Theme.onAccent)
                } else {
                    GlyphIcon(owned ? .plus : (item.isFree ? .gift : .bag), size: 17)
                }
                Text(buttonTitle(owned: owned))
            }
            .font(.jfBody.weight(.semibold))
            .foregroundStyle(Theme.onAccent)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(Theme.accent, in: .capsule)
        }
        .buttonStyle(.pressable)
        .disabled(isWorking)
        .sensoryFeedback(.jfSuccess, trigger: owned)

        if owned {
            Text("You own this template. Each time you use it, it becomes a new page.")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
        } else if !item.isFree, !store.isOnSale(item) {
            Text("Coming soon to the App Store.")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
        }
    }

    private func buttonTitle(owned: Bool) -> String {
        if owned { return String(localized: "Use Template") }
        if item.isFree { return String(localized: "Get for Free") }
        return String(localized: "Buy for \(store.price(of: item))")
    }

    /// Makes a new page from the template and opens it.
    private func use() {
        let repository = PageRepository(context: modelContext)
        let page = repository.createPage()
        repository.apply(item.pageTemplate(), to: page)
        appModel.open(page)
    }
}
