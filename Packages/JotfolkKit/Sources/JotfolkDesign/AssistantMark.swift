import SwiftUI

/// The assistant's mark: a light bulb, Apple's own outline symbol. Plain and tinted like the
/// symbols beside it in the tab bar, where it lights up (its rays show) while the assistant is
/// open; elsewhere painted in the assistant's watercolors, the colors its work glows in.
public enum AssistantMark {
    /// The bulb at rest.
    public static let symbol = "lightbulb"
    /// The bulb lit, with its rays.
    public static let litSymbol = "lightbulb.max"

    /// The watercolors running down the bulb: sky at the top, through lavender and rose, to
    /// sand at the base.
    @MainActor public static let paint = LinearGradient(
        colors: Array(AssistantRing.paintColors.prefix(4)),
        startPoint: .top,
        endPoint: .bottom
    )

    /// The bulb in its colors as an image, drawn once and kept, for lists and sidebars that
    /// take an `Image`.
    @MainActor
    public static func colorIcon(size: CGFloat = 24, lit: Bool = false) -> Image {
        let key = "\(size)/\(lit)"
        if let cached = cache[key] {
            return Image(decorative: cached, scale: 3).renderingMode(.original)
        }
        let bulb = Image(systemName: lit ? litSymbol : symbol)
            .font(.system(size: size * 0.9, weight: .regular))
            .foregroundStyle(paint)
            .frame(width: size, height: size)
        let renderer = ImageRenderer(content: bulb)
        renderer.scale = 3
        guard let image = renderer.cgImage else { return Image(systemName: lit ? litSymbol : symbol) }
        cache[key] = image
        return Image(decorative: image, scale: 3).renderingMode(.original)
    }

    @MainActor private static var cache: [String: CGImage] = [:]
}
