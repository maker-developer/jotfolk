#if os(iOS)
import JotfolkCore
import JotfolkDesign
import SwiftUI

/// All it takes to draw a slide.
nonisolated struct SlideShot: @unchecked Sendable {
    var slide: Slide
    var setup: DeckSetup
    var pictures: [String: Data] = [:]
    var ink: Data?
    var number: Int?

    /// Tells one look from another, to draw again only what changed.
    func key(_ width: CGFloat) -> Int {
        var hasher = Hasher()
        hasher.combine(slide.layout)
        hasher.combine(slide.items)
        hasher.combine(slide.background)
        hasher.combine(setup)
        for key in slide.items.compactMap(\.picture) { hasher.combine(pictures[key]?.count) }
        if let ink { hasher.combine(ink.count); hasher.combine(ink.suffix(80)) }
        if setup.showsNumbers { hasher.combine(number) }
        hasher.combine(width)
        return hasher.finalize()
    }

    func image(width: CGFloat, scale: CGFloat, showsPlaces: Bool = false, isBare: Bool = false) -> UIImage {
        SlidePicture.draw(slide, setup: setup, pictures: pictures, ink: ink.flatMap { SlidePicture.inkImage($0, shape: setup.shape, scale: max(1, min(2, width * scale / setup.shape.width))) }, number: number,
                          width: width, scale: scale, showsPlaces: showsPlaces, isBare: isBare)
    }
}

/// The small slides, kept once drawn and drawn one at a time away from the main thread: sixty of
/// them scroll by without a stumble.
actor SlideThumbs {
    static let shared = SlideThumbs()

    nonisolated(unsafe) private static let cache: NSCache<NSNumber, UIImage> = {
        let cache = NSCache<NSNumber, UIImage>()
        cache.countLimit = 400
        return cache
    }()

    nonisolated static func known(_ key: Int) -> UIImage? { cache.object(forKey: key as NSNumber) }

    func image(_ shot: SlideShot, key: Int, width: CGFloat, scale: CGFloat, isBare: Bool) -> UIImage? {
        if let known = Self.known(key) { return known }
        guard !Task.isCancelled else { return nil }
        let made = shot.image(width: width, scale: scale, isBare: isBare)
        Self.cache.setObject(made, forKey: key as NSNumber)
        return made
    }
}

/// A small slide, as it is.
struct SlideThumb: View {
    let shot: SlideShot
    let width: CGFloat
    /// Bars instead of words: a layout to choose.
    var isBare = false
    @Environment(\.displayScale) private var displayScale
    @State private var last: UIImage?

    var body: some View {
        let key = shot.key(isBare ? -width : width), shown = SlideThumbs.known(key) ?? last
        Group {
            if let shown { Image(uiImage: shown).resizable() } else { Color(uiColor: UIColor(slide: shot.slide.background?.value(shot.setup.palette(shot.slide.layout)) ?? shot.setup.palette(shot.slide.layout).background)) }
        }
        .frame(width: width, height: width * shot.setup.shape.height / shot.setup.shape.width)
        .task(id: key) {
            if let known = SlideThumbs.known(key) { last = known; return }
            if let made = await SlideThumbs.shared.image(shot, key: key, width: width, scale: displayScale, isBare: isBare) { last = made }
        }
        .accessibilityHidden(true)
    }
}

/// The edge of a small slide: a hair, so a white one is seen on white.
extension View {
    func slideEdge(isOn: Bool = false, corner: CGFloat = 6) -> some View {
        clipShape(.rect(cornerRadius: corner, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(Theme.ink.opacity(0.12), lineWidth: 0.7) }
            .padding(3.5)
            .overlay { if isOn { RoundedRectangle(cornerRadius: corner + 3, style: .continuous).strokeBorder(Theme.accent, lineWidth: 2.2) } }
    }
}
#endif
