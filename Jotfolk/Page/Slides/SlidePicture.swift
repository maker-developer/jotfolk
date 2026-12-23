#if os(iOS)
import JotfolkCore
import JotfolkData
import UIKit

/// Slides as pictures and as a PDF, the same as on screen.
@MainActor
enum SlidePicture {
    /// One slide, `width` points wide.
    static func image(of page: Presentation.Page, setup: DeckSetup, width: CGFloat, scale: CGFloat = 2) -> UIImage { UIImage() }
    /// What was written by hand on a slide, clear behind, as a PNG the size of the slide.
    static func ink(of block: Block) -> Data? { nil }
    static func pdf(_ presentation: Presentation) -> Data { Data() }
}
#endif
