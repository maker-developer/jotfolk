import SwiftUI
import JotfolkDesign

/// On iPhone, a page opened from a card on Home grows out of that card, and shrinks back into
/// it when you go back (or pull the page down). Elsewhere pages open as before.

extension EnvironmentValues {
    /// Shared by a tab's cards and the pages its stack pushes; nil where pages don't zoom.
    @Entry var pageZoom: Namespace.ID? = nil
}

extension View {
    /// Marks this card as the place a page opened from it grows out of.
    func pageZoomSource(_ id: String, radius: CGFloat = Theme.Radius.card) -> some View {
        modifier(PageZoomSourceModifier(id: id, radius: radius))
    }

    /// Grows the pushed page out of the card it was opened from, if it was.
    func pageZoomDestination(_ page: UUID) -> some View {
        modifier(PageZoomDestinationModifier(page: page))
    }
}

private struct PageZoomSourceModifier: ViewModifier {
    let id: String
    let radius: CGFloat
    @Environment(\.pageZoom) private var namespace

    func body(content: Content) -> some View {
        #if os(iOS)
        if let namespace {
            content.matchedTransitionSource(id: id, in: namespace) { source in
                source.clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

private struct PageZoomDestinationModifier: ViewModifier {
    let page: UUID
    /// Where it grew from, once and for all: the same page opened again elsewhere doesn't change it.
    @State private var kept: String??
    @Environment(\.pageZoom) private var namespace
    @Environment(AppModel.self) private var appModel

    func body(content: Content) -> some View {
        #if os(iOS)
        let source: String? = kept ?? appModel.zoomSources[page]
        Group {
            if let namespace, let source {
                content.navigationTransition(.zoom(sourceID: source, in: namespace))
            } else {
                content
            }
        }
        .onAppear { if kept == nil { kept = .some(appModel.zoomSources[page]) } }
        #else
        content
        #endif
    }
}
