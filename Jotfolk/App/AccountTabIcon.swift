#if os(iOS)
import SwiftUI
import JotfolkDesign

/// The account in the tab bar: the person's own picture, round, when Google or GitHub gave one;
/// if not, someone in outline, like its neighbours.
@MainActor
enum AccountTabIcon {
    private static var drawn: (from: UIImage, icon: Image)?

    static func image(_ picture: UIImage?) -> Image {
        guard let picture else { return Glyph.user.image(size: 26, weight: 1.55) }
        if let drawn, drawn.from === picture { return drawn.icon }
        let side: CGFloat = 26, place = CGRect(x: 0, y: 0, width: side, height: side)
        let round = UIGraphicsImageRenderer(size: place.size).image { _ in
            UIBezierPath(ovalIn: place).addClip()
            // Filled whatever its shape: the short side fits and the rest is left out.
            let scale = side / max(1, min(picture.size.width, picture.size.height))
            let size = CGSize(width: picture.size.width * scale, height: picture.size.height * scale)
            picture.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        }
        let icon = Image(uiImage: round.withRenderingMode(.alwaysOriginal))
        drawn = (picture, icon)
        return icon
    }
}
#endif
