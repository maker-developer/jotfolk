import SwiftUI
import JotfolkDesign

// The drawer: the agents live behind the thread, and the thread slides aside to
// show them, its left edge rounded and lifted off the paper like a sheet pulled back. ☰ opens
// it; a swipe from the left edge opens it too, and a tap on the chat or a swipe back closes it.

/// Holds the chat (`content`) over the drawer, and slides it aside while the drawer is open.
struct AssistantDrawerHost<Content: View>: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Whether a swipe from the edge may open it: not while a page is pushed over the chat,
    /// where that swipe goes back.
    var canOpen = true
    /// The whole screen (the iPhone tab): the chat runs edge to edge, under the status bar,
    /// so sliding it aside shows one clean sheet with rounded corners, not a band at the top.
    var fullScreen = false
    @ViewBuilder var content: Content

    /// How far the finger moved the chat, while dragging.
    @State private var drag: CGFloat = 0
    @State private var isDragging = false

    private var isOpen: Bool { appModel.isAssistantDrawerOpen }

    var body: some View {
        GeometryReader { proxy in
            let width = Self.drawerWidth(for: proxy.size.width)
            let offset = min(width, max(0, (isOpen ? width : 0) + drag))
            let progress = width > 0 ? offset / width : 0
            ZStack(alignment: .leading) {
                AssistantDrawer()
                    .environment(\.drawerProgress, progress)
                    .frame(width: width)
                    .frame(maxHeight: .infinity)
                    // The list drifts in a little behind the chat, as if from under it.
                    .offset(x: reduceMotion ? 0 : -24 * (1 - progress))
                    .opacity(min(1, progress * 12) * (0.4 + 0.6 * progress))
                    .accessibilityHidden(!isOpen)

                content
                    .clipShape(.rect(cornerRadius: (fullScreen ? Self.screenRadius : 28) * progress, style: .continuous))
                    // Pulled aside, the chat steps back a little, like a card set down on the
                    // desk, and dims a touch so the list in front reads first.
                    .overlay {
                        Color.black.opacity(0.05 * progress)
                            .clipShape(.rect(cornerRadius: (fullScreen ? Self.screenRadius : 28) * progress, style: .continuous))
                            .allowsHitTesting(false)
                    }
                    .scaleEffect(reduceMotion ? 1 : 1 - 0.07 * progress, anchor: .leading)
                    .overlay {
                        // A tap on the chat closes the drawer; it takes no other taps meanwhile.
                        if isOpen {
                            Color.black.opacity(0.0001)
                                .contentShape(.rect)
                                .onTapGesture { close() }
                                .accessibilityAddTraits(.isButton)
                                .accessibilityLabel(Text("Close"))
                        }
                    }
                    .shadow(color: .black.opacity(0.10 * progress), radius: 24, x: -4, y: 0)
                    .offset(x: offset)
                    .accessibilityHidden(isOpen)
            }
            // What the chat leaves in sight as it goes aside. In a column of its own it comes with the
            // chat's move: at rest it would show above and below as two gray bands.
            .background { (fullScreen ? Theme.paper : Theme.page).overlay(Theme.paper.opacity(progress)).ignoresSafeArea() }
            // Full screen: edge to edge (the keyboard still lifts the field).
            .ignoresSafeArea(fullScreen ? .container : [], edges: .all)
            .overlay(alignment: .leading) {
                // The edge the finger opens it from.
                if canOpen, !isOpen {
                    Color.clear
                        .frame(width: 18)
                        .contentShape(.rect)
                        .gesture(dragGesture(width: width))
                }
            }
            .simultaneousGesture(isOpen ? dragGesture(width: width) : nil)
            .animation(isDragging ? nil : Theme.Motion.standard, value: isOpen)
            .animation(isDragging ? nil : Theme.Motion.standard, value: drag)
        }
        .onChange(of: canOpen) { _, can in if !can { close() } }
        .jfFeedback(.jfSelect, trigger: isOpen)
    }

    private func dragGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                // Mostly sideways, or it's the list scrolling.
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                isDragging = true
                drag = value.translation.width
            }
            .onEnded { value in
                isDragging = false
                let travelled = (isOpen ? width : 0) + value.predictedEndTranslation.width
                let open = travelled > width / 2
                drag = 0
                appModel.isAssistantDrawerOpen = open
            }
    }

    private func close() {
        appModel.isAssistantDrawerOpen = false
    }

    /// The sheet's corners while it's pulled aside: close to the screen's own.
    static var screenRadius: CGFloat { 54 }

    /// Most of a phone's width, leaving a strip of the chat to tap; narrower on big screens.
    static func drawerWidth(for width: CGFloat) -> CGFloat {
        min(max(width - 72, 240), 340)
    }
}

private struct DrawerProgressKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}

extension EnvironmentValues {
    /// How open the assistant's drawer is, from 0 to 1, while it moves.
    var drawerProgress: CGFloat {
        get { self[DrawerProgressKey.self] }
        set { self[DrawerProgressKey.self] = newValue }
    }
}
