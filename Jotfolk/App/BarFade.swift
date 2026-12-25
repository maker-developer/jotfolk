import SwiftUI
import JotfolkDesign

extension EnvironmentValues {
    /// The iPhone's bar is along the bottom of the screen.
    @Entry var hasTabBar = false
}

extension View {
    /// What's scrolled goes into the page before it reaches the bar, instead of being cut by it: a
    /// folder's name is read whole or not at all.
    func fadesUnderBar(into color: Color = Theme.page) -> some View { modifier(BarFade(color: color)) }
}

private struct BarFade: ViewModifier {
    let color: Color
    @Environment(\.hasTabBar) private var hasTabBar

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if hasTabBar {
                VStack(spacing: 0) {
                Spacer(minLength: 0)
                LinearGradient(stops: [
                    .init(color: color.opacity(0), location: 0), .init(color: color.opacity(0.36), location: 0.16),
                    .init(color: color.opacity(0.86), location: 0.36), .init(color: color.opacity(0.97), location: 0.56), .init(color: color, location: 1),
                ], startPoint: .top, endPoint: .bottom)
                .frame(height: 118)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}
