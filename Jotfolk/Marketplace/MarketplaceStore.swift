import SwiftUI
import Observation
import StoreKit
import JotfolkCore
import JotfolkDesign

/// The marketplace's state: the catalog, what the person saved and what they own.
///
/// The catalog is bundled today (`Marketplace.json`, built by `scripts/build_marketplace.py`);
/// `load(from:)` takes the same JSON from a server later. Free templates are owned once you
/// get them; paid ones are unlocked by their App Store product, so purchases follow the
/// Apple ID to every device without an account of our own.
@Observable
final class MarketplaceStore {
    static let shared = MarketplaceStore()

    private(set) var catalog = MarketplaceCatalog(items: [])
    /// App Store products that exist, by product id. Missing ones aren't on sale yet.
    private(set) var products: [String: Product] = [:]
    private(set) var purchasedProductIDs: Set<String> = []
    private(set) var saved: Set<String>
    private(set) var gotFree: Set<String>
    /// Items announced in Notifications that the person has already seen.
    private(set) var seenNews: Set<String>
    var purchaseError: String?
    private(set) var buying: String?

    /// The open account's settings, where what it saved and got is kept (see `AccountSpace`).
    /// Purchases aren't: they follow the Apple ID.
    private var defaults = UserDefaults.standard
    private var updates: Task<Void, Never>?

    private init() {
        saved = Set(defaults.stringArray(forKey: "marketplace.saved") ?? [])
        gotFree = Set(defaults.stringArray(forKey: "marketplace.free") ?? [])
        seenNews = Set(defaults.stringArray(forKey: "marketplace.seenNews") ?? [])
        if let url = Bundle.main.url(forResource: "Marketplace", withExtension: "json"),
           let data = try? Data(contentsOf: url) {
            load(from: data)
        }
        updates = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let transaction) = update {
                    await transaction.finish()
                    await self?.refreshEntitlements()
                }
            }
        }
        Task { await refresh() }
    }

    /// Switches to the signed-in account's saved and free templates.
    func use(defaults: UserDefaults) {
        self.defaults = defaults
        saved = Set(defaults.stringArray(forKey: "marketplace.saved") ?? [])
        gotFree = Set(defaults.stringArray(forKey: "marketplace.free") ?? [])
        seenNews = Set(defaults.stringArray(forKey: "marketplace.seenNews") ?? [])
    }

    func load(from data: Data) {
        if let catalog = try? MarketplaceCatalog.decode(data) { self.catalog = catalog }
    }

    var items: [MarketplaceItem] { catalog.items }

    func item(_ id: String) -> MarketplaceItem? { items.first { $0.id == id } }

    // MARK: Store

    func refresh() async {
        let ids = items.compactMap(\.productID)
        if let found = try? await Product.products(for: ids) {
            products = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        }
        await refreshEntitlements()
    }

    private func refreshEntitlements() async {
        var owned: Set<String> = []
        for await entitlement in Transaction.currentEntitlements {
            if case .verified(let transaction) = entitlement, transaction.revocationDate == nil {
                owned.insert(transaction.productID)
            }
        }
        purchasedProductIDs = owned
    }

    func owns(_ item: MarketplaceItem) -> Bool {
        if let product = item.productID { return purchasedProductIDs.contains(product) }
        return gotFree.contains(item.id)
    }

    /// Whether a paid item can be bought now (its product is live in the App Store).
    func isOnSale(_ item: MarketplaceItem) -> Bool {
        item.productID.map { products[$0] != nil } ?? true
    }

    /// The price as the App Store shows it, or the catalog's price until it answers.
    func price(of item: MarketplaceItem) -> String {
        if item.isFree { return String(localized: "Free") }
        if let id = item.productID, let product = products[id] { return product.displayPrice }
        return (item.price ?? 0).formatted(.currency(code: "USD"))
    }

    /// Gets a free item, or buys a paid one. Returns true once it is owned.
    @discardableResult
    func acquire(_ item: MarketplaceItem) async -> Bool {
        if owns(item) { return true }
        guard let productID = item.productID else {
            gotFree.insert(item.id)
            defaults.set(Array(gotFree), forKey: "marketplace.free")
            return true
        }
        guard let product = products[productID] else { return false }
        buying = item.id
        defer { buying = nil }
        do {
            let result = try await product.purchase()
            if case .success(let verification) = result, case .verified(let transaction) = verification {
                await transaction.finish()
                purchasedProductIDs.insert(transaction.productID)
                return true
            }
        } catch {
            purchaseError = error.localizedDescription
        }
        return false
    }

    func restore() async {
        try? await AppStore.sync()
        await refreshEntitlements()
    }

    // MARK: Saved and news

    func isSaved(_ item: MarketplaceItem) -> Bool { saved.contains(item.id) }

    func toggleSaved(_ item: MarketplaceItem) {
        if saved.contains(item.id) { saved.remove(item.id) } else { saved.insert(item.id) }
        defaults.set(Array(saved), forKey: "marketplace.saved")
    }

    /// New items not yet seen in Notifications.
    var unseenNews: [MarketplaceItem] { items.filter { $0.isNew && !seenNews.contains($0.id) } }

    func markNewsSeen() {
        seenNews.formUnion(items.filter(\.isNew).map(\.id))
        defaults.set(Array(seenNews), forKey: "marketplace.seenNews")
    }

    /// Templates the person owns, for the template picker.
    var ownedTemplates: [PageTemplate] {
        items.filter(owns).map { $0.pageTemplate() }
    }
}

// MARK: - Look

/// The colours of a cover: a soft background and a deeper ink, in light and dark.
struct MarketplacePalette {
    let background: Color
    let deep: Color

    static func named(_ name: String) -> MarketplacePalette {
        switch name {
        case "lavender": .init(background: .dynamic(light: 0xE6DEF7, dark: 0x2E2742), deep: .dynamic(light: 0x5B3F99, dark: 0xC9B6F2))
        case "rose": .init(background: .dynamic(light: 0xF8DDE4, dark: 0x45242E), deep: .dynamic(light: 0x9A3556, dark: 0xF2B4C6))
        case "sky": .init(background: .dynamic(light: 0xDCEBFA, dark: 0x1E3045), deep: .dynamic(light: 0x2B5E9B, dark: 0xAECDF2))
        case "mint": .init(background: .dynamic(light: 0xDAF0E4, dark: 0x1D3A2C), deep: .dynamic(light: 0x2E7350, dark: 0xA6DDBE))
        case "sand": .init(background: .dynamic(light: 0xF3EAD8, dark: 0x3C3424), deep: .dynamic(light: 0x7D6532, dark: 0xE4D1A6))
        case "cinnamon": .init(background: .dynamic(light: 0xF4E2D6, dark: 0x40291C), deep: .dynamic(light: 0xA0623A, dark: 0xE7B08A))
        case "slate": .init(background: .dynamic(light: 0xE3E6EA, dark: 0x2A2F35), deep: .dynamic(light: 0x3F4B5A, dark: 0xC3CCD8))
        case "peach": .init(background: .dynamic(light: 0xFCE3D3, dark: 0x45291C), deep: .dynamic(light: 0xB0532A, dark: 0xF5BB98))
        case "ocean": .init(background: .dynamic(light: 0xD7ECEE, dark: 0x1B3739), deep: .dynamic(light: 0x23686F, dark: 0x9FD6DB))
        case "forest": .init(background: .dynamic(light: 0xDDE8D6, dark: 0x25321F), deep: .dynamic(light: 0x3F6230, dark: 0xB6D3A4))
        default: .init(background: Theme.paper, deep: Theme.ink)
        }
    }
}

extension MarketplaceCategory {
    var title: LocalizedStringKey {
        switch self {
        case .study: "Study"
        case .planners: "Planners"
        case .work: "Work"
        case .life: "Life"
        }
    }

    var glyph: Glyph {
        switch self {
        case .study: .graduationCap
        case .planners: .calendarDays
        case .work: .briefcase
        case .life: .heart
        }
    }
}
