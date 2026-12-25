import SwiftUI
import JotfolkDesign

/// On iPhone, a page opened from a card in Projects grows out of that card, and shrinks back into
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

/// Something in a page that opens on the whole screen (a photo, a drawing, a sheet, a PDF, code):
/// the screen grows out of its card and goes back into it.
struct WholeScreen<Whole: View>: ViewModifier {
    @Binding var isOpen: Bool
    /// Off where a finger draws or pinches: only its own button closes it.
    var canPullDown = true
    @ViewBuilder let whole: () -> Whole
    @Environment(\.cardZoom) private var zoom

    func body(content: Content) -> some View {
        #if os(iOS)
        content.fullScreenCover(isPresented: $isOpen) {
            if let zoom {
                whole()
                    .interactiveDismissDisabled(!canPullDown)
                    .navigationTransition(.zoom(sourceID: "card", in: zoom))
            } else {
                whole()
            }
        }
        #else
        content.sheet(isPresented: $isOpen) { whole() }
        #endif
    }
}

extension EnvironmentValues {
    /// A card's own, between its picture and the screen it opens.
    @Entry var cardZoom: Namespace.ID? = nil
}

extension View {
    /// The part of a card its whole screen grows out of.
    func cardZoomSource(_ zoom: Namespace.ID, radius: CGFloat) -> some View {
        #if os(iOS)
        matchedTransitionSource(id: "card", in: zoom) { $0.clipShape(.rect(cornerRadius: radius, style: .continuous)) }
        #else
        self
        #endif
    }

    func opensWhole(_ isOpen: Binding<Bool>, from zoom: Namespace.ID, canPullDown: Bool = true, @ViewBuilder whole: @escaping () -> some View) -> some View {
        modifier(WholeScreen(isOpen: isOpen, canPullDown: canPullDown, whole: whole)).environment(\.cardZoom, zoom)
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
