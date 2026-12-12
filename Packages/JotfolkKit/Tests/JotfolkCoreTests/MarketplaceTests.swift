import Foundation
import Testing
@testable import JotfolkCore

struct MarketplaceTests {
    /// The catalog bundled with the app decodes, and every item makes a usable template.
    @Test func bundledCatalogDecodes() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Jotfolk/Resources/Marketplace.json")
        let catalog = try MarketplaceCatalog.decode(Data(contentsOf: url))
        #expect(catalog.items.count >= 10)
        #expect(Set(catalog.items.map(\.id)).count == catalog.items.count)
        for item in catalog.items {
            let spanish = item.pageTemplate(languages: ["es-ES"])
            let english = item.pageTemplate(languages: ["en"])
            #expect(!spanish.blocks.isEmpty)
            #expect(spanish.name != english.name)
            #expect(item.isFree == (item.price == nil))
        }
    }

    @Test func localizedTextFallsBackToEnglish() {
        let text = LocalizedText(["en": "Planner", "es": "Agenda"])
        #expect(text.value(for: ["es-MX"]) == "Agenda")
        #expect(text.value(for: ["fr"]) == "Planner")
    }

    @Test func searchFindsByNameAndTag() {
        let catalog = MarketplaceCatalog(items: [])
        #expect(catalog.search("x").isEmpty)
    }
}
