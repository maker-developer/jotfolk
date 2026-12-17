import SwiftUI

/// Pushed screens keep the system's own back button, its size and its edge swipe. Kept as a
/// modifier so every pushed screen still says where it wants one.
struct SystemBackButton: ViewModifier {
    func body(content: Content) -> some View {
        content
    }
}

extension View {
    /// Use on every pushed screen.
    func glyphBackButton() -> some View {
        modifier(SystemBackButton())
    }
}
