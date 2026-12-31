import SwiftUI
import JotfolkDesign

/// Something just done that can be taken back for a few seconds, from a pill of glass.
@MainActor
@Observable
final class UndoOffer {
    struct Offer: Identifiable {
        let id = UUID()
        let words: LocalizedStringResource
        var button: LocalizedStringResource = "Undo"
        let undo: () -> Void
    }

    private(set) var current: Offer?
    @ObservationIgnored private var fading: Task<Void, Never>?

    func offer(_ words: LocalizedStringResource, button: LocalizedStringResource = "Undo", undo: @escaping () -> Void) {
        fading?.cancel()
        withAnimation(Theme.Motion.lively) { current = Offer(words: words, button: button, undo: undo) }
        AccessibilityNotification.Announcement(String(localized: words)).post()
        // Whoever listens instead of looking needs longer to get to it.
        let seconds = UIAccessibility.isVoiceOverRunning ? 14 : 6
        fading = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            withAnimation(Theme.Motion.standard) { current = nil }
        }
    }

    func takeBack() {
        fading?.cancel()
        let undo = current?.undo
        withAnimation(Theme.Motion.lively) {
            current = nil
            undo?()
        }
    }
}

struct UndoPill: View {
    let offer: UndoOffer

    var body: some View {
        if let current = offer.current {
            HStack(spacing: 14) {
                Text(current.words).font(.subheadline).foregroundStyle(Theme.ink).lineLimit(2).minimumScaleFactor(0.85)
                Button { offer.takeBack() } label: {
                    Text(current.button).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent).fixedSize().contentShape(.rect.inset(by: -12))
                }
                .buttonStyle(.plain)
            }
            .id(current.id)
            .padding(.horizontal, 20)
            .frame(minHeight: 46)
            .glassEffect(.regular.interactive(), in: .capsule)
            .padding(.horizontal, Theme.Space.l)
            .padding(.bottom, Theme.Space.l)
            .transition(AnyTransition.move(edge: .bottom).combined(with: .opacity).jfMotion())
        }
    }
}
