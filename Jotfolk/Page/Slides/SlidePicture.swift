#if os(iOS)
import JotfolkCore
import JotfolkData
import PencilKit
import UIKit

/// Slides as pictures and as a PDF, the same as on screen.
@MainActor
enum SlidePicture {
    /// One slide, `width` points wide.
    static func image(of page: Presentation.Page, setup: DeckSetup, width: CGFloat, scale: CGFloat = 2) -> UIImage {
        draw(page.slide, setup: setup, pictures: page.pictures, ink: page.ink.flatMap { UIImage(data: $0) }, number: nil, width: width, scale: scale)
    }

    /// Any slide at any size. It can be asked for away from the main thread.
    nonisolated static func draw(_ slide: Slide, setup: DeckSetup, pictures: [String: Data] = [:], ink: UIImage? = nil, number: Int? = nil, width: CGFloat, scale: CGFloat,
                                 showsPlaces: Bool = false, isBare: Bool = false) -> UIImage {
        let zoom = width / setup.shape.width
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        var painter = SlidePainter(setup: setup, slide: slide, pictures: pictures, density: zoom * scale)
        painter.showsPlaces = showsPlaces
        painter.isBare = isBare
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: (setup.shape.height * zoom).rounded()), format: format).image { context in
            context.cgContext.scaleBy(x: zoom, y: zoom)
            painter.paint(slide, ink: ink, number: number, in: context.cgContext)
        }
    }

    /// What was written by hand on a slide, clear behind, as a PNG the size of the slide.
    static func ink(of block: Block) -> Data? {
        inkImage(block.canvas?.drawing ?? Data(), shape: block.page?.deckBlock?.deckSetup.shape ?? .wide, scale: 2)?.pngData()
    }

    /// Ink is kept as it was drawn: a slide has its own colors, light or dark, whatever the device's.
    nonisolated static func inkImage(_ data: Data, shape: DeckShape, scale: CGFloat) -> UIImage? {
        guard !data.isEmpty, let drawing = try? PKDrawing(data: data), !drawing.strokes.isEmpty else { return nil }
        return inkImage(drawing, shape: shape, scale: scale)
    }

    nonisolated static func inkImage(_ drawing: PKDrawing, shape: DeckShape, scale: CGFloat) -> UIImage? {
        guard !drawing.strokes.isEmpty else { return nil }
        var image: UIImage?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            image = drawing.image(from: CGRect(x: 0, y: 0, width: shape.width, height: shape.height), scale: scale)
        }
        return image
    }

    /// A page for each slide that's shown, with its words as words.
    static func pdf(_ presentation: Presentation) -> Data {
        let setup = presentation.setup, page = CGRect(x: 0, y: 0, width: setup.shape.width, height: setup.shape.height)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: presentation.title, kCGPDFContextCreator as String: "Jotfolk"]
        let shown = presentation.pages.enumerated().filter { !$0.element.slide.isHidden }
        return UIGraphicsPDFRenderer(bounds: page, format: format).pdfData { context in
            // A PDF with no pages isn't one: with everything hidden, an empty page.
            if shown.isEmpty { context.beginPage() }
            for (index, one) in shown {
                context.beginPage()
                SlidePainter(setup: setup, slide: one.slide, pictures: one.pictures, density: 2.5)
                    .paint(one.slide, ink: one.ink.flatMap { UIImage(data: $0) }, number: index + 1, in: context.cgContext)
            }
        }
    }
}
#endif
