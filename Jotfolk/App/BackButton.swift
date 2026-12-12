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
                        Label {
                            Text("Back")
                        } icon: {
                            GlyphIcon(.chevronLeft, size: 22)
                        }
                        .labelStyle(.iconOnly)
                    }
                    .tint(Theme.ink)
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
