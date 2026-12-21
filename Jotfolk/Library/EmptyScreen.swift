import SwiftUI
import JotfolkDesign

/// The one layout of the empty screens (Home, Calendar, Projects and the conversations in
/// Jot's drawer): the picture, a heading, a line under it and, if there is one, a way to start.
///
/// The picture's ground runs at the same height from the top of the window on every one of
/// them, and the words start the same distance under it, so going from tab to tab nothing
/// jumps, whatever sits above (a greeting, a date, a search field).
struct EmptyScreen<Action: View>: View {
    let scene: InkScene
    let width: CGFloat
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    @ViewBuilder var action: () -> Action

    /// Where the ground of every picture runs, from the top of the window.
    static var groundLine: CGFloat { 400 }
    /// From the ground to the heading.
    private static var underGround: CGFloat { Theme.Space.l }

    var body: some View {
        GeometryReader { proxy in
            let ground = scene.ground * width / scene.grid.width
            let wanted = Self.groundLine - ground - proxy.frame(in: .global).minY
            let top = max(Theme.Space.s, min(wanted, proxy.size.height * 0.4))
            VStack(spacing: Theme.Space.s) {
                // The picture hangs from the top of a box that ends at its ground, so what is
                // drawn below the ground (a pencil's edge) doesn't push the words down.
                InkSceneDrawIn(scene: scene, width: width)
                    .frame(width: width, height: ground, alignment: .top)
                    .padding(.bottom, Self.underGround - Theme.Space.s)
                Text(title)
                    .font(.jfHeading3)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                Text(detail)
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
                action()
                    .padding(.top, Theme.Space.m)
            }
            .padding(.horizontal, Theme.Space.xl)
            .padding(.top, top)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .jfArrival(0)
    }
}

extension EmptyScreen where Action == EmptyView {
    init(scene: InkScene, width: CGFloat, title: LocalizedStringKey, detail: LocalizedStringKey) {
        self.init(scene: scene, width: width, title: title, detail: detail) { EmptyView() }
    }
}
