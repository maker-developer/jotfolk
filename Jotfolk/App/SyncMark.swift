import SwiftUI
import JotfolkDesign

/// The sync cloud: it breathes while a sync runs and, when one ends, a check is drawn inside
/// it with the pen.
struct SyncMark: View {
    let isWorking: Bool
    /// Change it to draw the check again.
    let done: Int
    var size: CGFloat = Theme.Icon.m
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            GlyphIcon(.cloud, size: size)
                .phaseAnimator(isWorking && !reduceMotion ? [false, true] : [false]) { cloud, inhale in
                    cloud
                        .opacity(inhale ? 0.45 : 1)
                        .scaleEffect(inhale ? 0.94 : 1)
                } animation: { _ in
                    .easeInOut(duration: 0.9)
                }
            if done > 0, !isWorking {
                InkGlyph(.check, size: size * 0.42, weight: 2.6, delay: 0.05, trigger: done)
                    .offset(y: size * 0.07)
                    .transition(.opacity)
            }
        }
        .frame(width: size, height: size)
        .animation(Theme.Motion.quick, value: isWorking)
        .accessibilityHidden(true)
    }
}

/// Beside "Edited …" on a page: each time your changes reach the account, a small cloud
/// appears, a check is drawn inside it, and it fades away. Nothing while there's nothing new.
struct SavedMark: View {
    let sync: AccountSync
    @State private var isShown = false
    @State private var hide: Task<Void, Never>?

    var body: some View {
        SyncMark(isWorking: false, done: sync.savedCount, size: Theme.Icon.s)
            .foregroundStyle(Theme.graphite)
            .opacity(isShown ? 1 : 0)
            .scaleEffect(isShown ? 1 : 0.8)
            .onChange(of: sync.savedCount) {
                withAnimation(Theme.Motion.pop) { isShown = true }
                hide?.cancel()
                hide = Task {
                    try? await Task.sleep(for: .seconds(2.4))
                    guard !Task.isCancelled else { return }
                    withAnimation(Theme.Motion.gentle) { isShown = false }
                }
            }
            .onDisappear { hide?.cancel() }
            .accessibilityHidden(true)
    }
}
