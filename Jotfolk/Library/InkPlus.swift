import SwiftUI
import JotfolkDesign

/// Every + that makes something new looks the same: ink lines on a patch of sky wide enough to
/// sit behind the whole +, so it reads as one painted button and not as a second icon.
struct InkPlusMark: View {
    var size: CGFloat = Theme.Icon.l
    var weight: CGFloat = GlyphStroke.bar

    var body: some View {
        GlyphIcon(.plus, size: size, weight: weight)
            .foregroundStyle(Theme.ink)
            .background {
                ZStack {
                    InkBlob(variant: 0).fill(InkPaint.sky.fill.opacity(0.92))
                    InkBlob(variant: 0).stroke(InkPaint.sky.rim.opacity(0.5), lineWidth: 0.9)
                }
                .frame(width: size * 1.05, height: size)
                .allowsHitTesting(false)
            }
    }
}

/// The + of a top bar: the painted + (`InkPlusMark`), a quarter turn with a bounce, and a wash
/// of the same sky that opens behind it and dries away.
struct InkPlusButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    // Apple's own plus, at the bar's size.
    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
        }
        .accessibilityLabel(Text(title))
        .help(Text(title))
    }
}
