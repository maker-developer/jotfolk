import JotfolkDesign
import SwiftUI

/// What stands at the foot of a page that's all sheet, table, slides or document: the system's glass, with
/// what the page holds going on behind it to the edge of the screen. No ground and no line under it, or
/// the glass has nothing to bend and looks like a strip.
struct PageFoot<Content: View>: View {
    /// What's behind goes into the page on its way down, so the tools read over a table full of words.
    var ground = Theme.page
    @ViewBuilder let content: Content

    var body: some View {
        GlassEffectContainer(spacing: Theme.Space.s) { VStack(alignment: .leading, spacing: Theme.Space.s) { content } }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.Space.m)
            .padding(.vertical, Theme.Space.s)
            .background {
                LinearGradient(stops: [
                    .init(color: ground.opacity(0), location: 0), .init(color: ground.opacity(0.3), location: 0.2),
                    .init(color: ground.opacity(0.7), location: 0.6), .init(color: ground.opacity(0.94), location: 1),
                ], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(.container, edges: .bottom)
                .allowsHitTesting(false)
            }
    }
}

/// A row of tools on one capsule of glass, as wide as what it holds. What doesn't fit goes sideways, and
/// comes in and out softly under the rim; what's pinned stays at its end.
struct GlassRow<Content: View, Pinned: View>: View {
    private let height: CGFloat
    private let content: Content
    private let pinned: Pinned
    @State private var held: CGFloat = 0
    @State private var beyond = Beyond()

    /// Where there's more to see.
    private struct Beyond: Equatable { var before = false, after = false }

    init(height: CGFloat = 48, @ViewBuilder content: () -> Content, @ViewBuilder pinned: () -> Pinned) {
        self.height = height
        self.content = content()
        self.pinned = pinned()
    }

    var body: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: Theme.Space.xxs) { content }
                    .padding(.horizontal, 5)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(height: height)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { held = $0 }
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .onScrollGeometryChange(for: Beyond.self) {
                Beyond(before: $0.contentOffset.x > 1, after: $0.contentOffset.x + $0.containerSize.width < $0.contentSize.width - 1)
            } action: { _, new in withAnimation(Theme.Motion.quick) { beyond = new } }
            .frame(maxWidth: held > 0 ? held : .infinity)
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(beyond.before ? 0 : 1), .black], startPoint: .leading, endPoint: .trailing).frame(width: 18)
                    Color.black
                    LinearGradient(colors: [.black, .black.opacity(beyond.after ? 0 : 1)], startPoint: .leading, endPoint: .trailing).frame(width: 18)
                }
            }
            pinned
        }
        .frame(height: height)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

extension GlassRow where Pinned == EmptyView {
    init(height: CGFloat = 48, @ViewBuilder content: () -> Content) { self.init(height: height, content: content) { EmptyView() } }
}

/// Between two groups of tools on the same glass.
struct GlassRowLine: View {
    var body: some View { Capsule().fill(Theme.ink.opacity(0.12)).frame(width: 1, height: 20).padding(.horizontal, 5) }
}

extension Theme {
    /// A field or a chosen name let into glass: see-through, or it's a hole in it.
    static let inGlass = Theme.ink.opacity(0.08)
}

extension View {
    /// A panel of glass at a page's foot, for what takes more than a row.
    func footPanel() -> some View {
        clipShape(.rect(cornerRadius: Theme.Radius.panel, style: .continuous))
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
    }
}
