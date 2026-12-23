#if os(iOS) && DEBUG
import JotfolkCore
import JotfolkData

/// A document to look at in the simulator: `-paperDemo`, and `-paperState …` for what's open in it.
@MainActor
enum PaperDemo {
    static func make(_ repository: PageRepository) -> Page { repository.makePaper(title: "Informe") }
}
#endif
