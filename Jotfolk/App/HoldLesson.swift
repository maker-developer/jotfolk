import SwiftUI
import JotfolkDesign

extension View {
    /// Shows, instead of saying it, that things here can be held and carried: the first time its
    /// screen is seen, this one rises a little, drifts and goes back to its place. Once for each
    /// screen, and never with Reduce Motion.
    func showsItCanBeHeld(on screen: HoldLesson.Screen, isFirst: Bool = true, hasShadow: Bool = true) -> some View {
        modifier(HoldLesson(screen: screen, isFirst: isFirst, hasShadow: hasShadow))
    }
}

struct HoldLesson: ViewModifier {
    enum Screen: String { case home, projects, calendar, map }

    let screen: Screen
    let isFirst: Bool
    let hasShadow: Bool
    @State private var isUp = false
    @State private var isAside = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var key: String { "lesson.hold.\(screen.rawValue)" }

    func body(content: Content) -> some View {
        content
            .jfShadow(.lifted, isOn: isUp && hasShadow)
            .scaleEffect(isUp ? 1.03 : 1)
            .rotationEffect(.degrees(isAside ? 0.8 : 0))
            .offset(x: isAside ? 9 : 0, y: isUp ? -6 : 0)
            .task(id: isFirst) {
                guard isFirst, !reduceMotion, !UserDefaults.standard.bool(forKey: key) else { return }
                // Once everything has arrived and been looked at.
                try? await Task.sleep(for: .seconds(1.7))
                guard !Task.isCancelled, !UserDefaults.standard.bool(forKey: key) else { return }
                UserDefaults.standard.set(true, forKey: key)
                withAnimation(Theme.Motion.lively) { isUp = true }
                try? await Task.sleep(for: .milliseconds(300))
                withAnimation(Theme.Motion.gentle) { isAside = true }
                try? await Task.sleep(for: .milliseconds(560))
                withAnimation(Theme.Motion.lively) { isAside = false; isUp = false }
            }
    }
}
