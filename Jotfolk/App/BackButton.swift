import SwiftUI
import JotfolkDesign

/// Replaces the system back arrow with the Glyphfolk chevron, so every screen uses the same
/// thin icons. The edge swipe to go back keeps working (see the extension below).
struct GlyphBackButton: ViewModifier {
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(true)
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button {
                        dismiss()
                    } label: {
                        // A plain image: toolbars show a Label's title when its icon is a
                        // custom view, so the glyph is rendered to an Image.
                        Glyph.chevronLeft.image(size: Theme.Icon.l, weight: GlyphStroke.bar)
                    }
                    .tint(Theme.ink)
                    .accessibilityLabel(Text("Back"))
                }
            }
    }
}

extension View {
    /// Use on every pushed screen.
    func glyphBackButton() -> some View {
        modifier(GlyphBackButton())
    }
}

#if os(iOS)
import UIKit

/// Hiding the system back button also turns off the edge swipe to go back. Turning the
/// gesture back on for every navigation stack keeps the iOS feel.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}
#endif
