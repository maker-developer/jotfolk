import SwiftUI
import JotfolkDesign

// The menu that floats by what was held: the thing itself comes off the page, the rest goes out
// of focus, and a sheet of glass beside it holds what can be done, in roomy rows.

/// What's floating over a window, if anything.
@MainActor
@Observable
final class FloatingMenu {
    struct Shown: Identifiable {
        let id: UUID
        /// Where the thing is on the screen.
        let place: CGRect
        let lifted: AnyView
        let menu: AnyView
        /// What was lifted can be touched too.
        let isLive: Bool
    }

    fileprivate(set) var shown: Shown?
    /// Settled where it goes; false on the way in and on the way out.
    fileprivate(set) var isOpen = false

    func show(_ id: UUID, at place: CGRect, lifted: some View, menu: some View, isLive: Bool = false) {
        shown = Shown(id: id, place: place, lifted: AnyView(lifted), menu: AnyView(menu), isLive: isLive)
        isOpen = false
    }

    func close(then action: (() -> Void)? = nil) {
        guard let id = shown?.id, isOpen else { return }
        withAnimation(.spring(duration: 0.3, bounce: 0.1)) { isOpen = false }
        Task {
            try? await Task.sleep(for: .milliseconds(240))
            if shown?.id == id { shown = nil }
            action?()
        }
    }

    /// Out of the way at once: the thing is being dragged.
    func drop() {
        shown = nil
        isOpen = false
    }
}

struct FloatingMenuLayer: View {
    let menu: FloatingMenu
    @State private var lifted = CGSize.zero
    @State private var panel = CGSize.zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let gap: CGFloat = 14
    private static let margin: CGFloat = 12

    var body: some View {
        GeometryReader { proxy in
            if let shown = menu.shown {
                let room = CGRect(x: Self.margin, y: proxy.safeAreaInsets.top + 4,
                                  width: proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing - 2 * Self.margin,
                                  height: proxy.size.height - 8)
                let spot = spots(shown.place, in: room)
                ZStack(alignment: .topLeading) {
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .overlay(Theme.page.opacity(0.35))
                        .opacity(menu.isOpen ? 1 : 0)
                        .contentShape(.rect)
                        .onTapGesture { menu.close() }
                        .accessibilityLabel(Text("Close"))
                        .accessibilityAddTraits(.isButton)
                    shown.lifted
                        .allowsHitTesting(shown.isLive && menu.isOpen)
                        .fixedSize()
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { lifted = $0 }
                        .scaleEffect(menu.isOpen ? spot.scale : 1, anchor: .topLeading)
                        .shadow(color: .black.opacity(menu.isOpen ? 0.16 : 0), radius: 26, y: 12)
                        .offset(x: menu.isOpen ? spot.lifted.x : shown.place.minX, y: menu.isOpen ? spot.lifted.y : shown.place.minY)
                    // Whole when it fits; else it scrolls.
                    ViewThatFits(in: .vertical) {
                        shown.menu
                        ScrollView { shown.menu }.scrollBounceBehavior(.basedOnSize)
                    }
                        .environment(\.closeFloatingMenu, CloseFloatingMenu { [menu] action in menu.close(then: action) })
                        .frame(width: min(300, room.width))
                        .frame(maxHeight: room.height)
                        .fixedSize(horizontal: false, vertical: true)
                        .glassEffect(.regular, in: .rect(cornerRadius: 30, style: .continuous))
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { panel = $0 }
                        .scaleEffect(menu.isOpen || reduceMotion ? 1 : 0.4, anchor: spot.corner)
                        .opacity(menu.isOpen ? 1 : 0)
                        .offset(x: spot.menu.x, y: spot.menu.y)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .ignoresSafeArea()
                .animation(.spring(duration: 0.42, bounce: 0.18), value: lifted)
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape) { menu.close() }
                .task(id: shown.id) {
                    // Measured first, so it goes straight to its place.
                    try? await Task.sleep(for: .milliseconds(20))
                    withAnimation(.spring(duration: 0.42, bounce: 0.22)) { menu.isOpen = true }
                }
            }
        }
        .jfFeedback(.jfDone, trigger: menu.shown?.id) { $1 != nil }
    }

    /// The thing stays where it was when it can; both fit, one above the other.
    private func spots(_ place: CGRect, in room: CGRect) -> (lifted: CGPoint, menu: CGPoint, scale: CGFloat, corner: UnitPoint) {
        let size = lifted == .zero ? place.size : lifted
        // Beside it, where there's no room under it but there is at its side.
        if size.height + panel.height + Self.gap > room.height, size.width + panel.width + Self.gap <= room.width, size.width > 60 {
            let fit = min(1, room.height / max(size.height, 1))
            let width = size.width * fit, isLeft = place.midX < room.midX
            let x = isLeft ? min(max(place.minX, room.minX), room.maxX - width - Self.gap - panel.width) : max(min(place.maxX, room.maxX) - width, room.minX + panel.width + Self.gap)
            let y = max(room.minY, min(place.minY, room.maxY - size.height * fit))
            let top = max(room.minY, min(y, room.maxY - panel.height))
            return (CGPoint(x: x, y: y), CGPoint(x: isLeft ? x + width + Self.gap : x - Self.gap - panel.width, y: top), fit, isLeft ? .topLeading : .topTrailing)
        }
        let scale = min(1, max(0.45, (room.height - panel.height - Self.gap) / max(size.height, 1)), room.width / max(size.width, 1))
        let shown = CGSize(width: size.width * scale, height: size.height * scale)
        let lowest = room.maxY - panel.height - Self.gap - shown.height
        let y = max(room.minY, min(place.minY, lowest))
        let x = min(max(place.minX, room.minX), room.maxX - shown.width)
        let isLeft = place.midX < room.midX
        let left = isLeft ? min(x, room.maxX - panel.width) : max(room.minX, x + shown.width - panel.width)
        return (CGPoint(x: x, y: y), CGPoint(x: left, y: y + shown.height + Self.gap), scale, isLeft ? .topLeading : .topTrailing)
    }
}

struct CloseFloatingMenu {
    var close: ((() -> Void)?) -> Void = { $0?() }
    func callAsFunction(_ action: (() -> Void)? = nil) { close(action) }
}

extension EnvironmentValues {
    /// Closes the menu a view floats in, and then does something.
    @Entry var closeFloatingMenu = CloseFloatingMenu()
}

/// One thing a floating menu does: its drawing, its words, and air around them.
struct FloatingMenuRow: View {
    let title: LocalizedStringKey
    let glyph: Glyph
    var isDestructive = false
    /// What it does happens with the menu gone.
    let action: () -> Void
    @Environment(\.closeFloatingMenu) private var close

    var body: some View {
        Button(role: isDestructive ? .destructive : nil) { close(action) } label: {
            HStack(spacing: 16) {
                GlyphIcon(glyph, size: 24, weight: GlyphStroke.control)
                Text(title).font(.system(.body))
                Spacer(minLength: 0)
            }
            .foregroundStyle(isDestructive ? Theme.overdue : Theme.ink)
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .contentShape(.rect(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(Pressed())
    }

    private struct Pressed: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .background(Theme.ink.opacity(configuration.isPressed ? 0.08 : 0), in: .rect(cornerRadius: 20, style: .continuous))
                .animation(Theme.Motion.quick, value: configuration.isPressed)
        }
    }
}
