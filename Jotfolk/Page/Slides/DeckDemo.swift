#if os(iOS) && DEBUG
import JotfolkCore
import JotfolkData

/// A presentation to look at in the simulator: `-deckDemo`, and `-deckState …` for what's open in it.
@MainActor
enum DeckDemo {
    static func make(_ repository: PageRepository) -> Page { repository.makeDeck(title: "Presentación") }
}
#endif
