import SwiftUI
import JotfolkDesign

/// The way back to a conversation's newest line, the same in every thread: the system's glass button,
/// a step smaller than the bars', since it floats over what's being read.
struct JumpToLatest: View {
    /// What's being done down there, out of sight.
    var doing: String?
    let isFollowing: Bool
    let action: () -> Void

    /// Between the field and the button floating above it.
    private static let gap: CGFloat = 14

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.s) {
                ChatSymbol("arrow.down", size: doing == nil ? 18 : 15).frame(width: doing == nil ? 24 : nil, height: doing == nil ? 24 : nil)
                if let doing { Text(verbatim: doing).font(.jfSecondary.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(1).frame(maxWidth: 230).fixedSize().contentTransition(.opacity) }
            }
        }
        .animation(Theme.Motion.quick, value: doing)
        .buttonStyle(.glass)
        .buttonBorderShape(doing == nil ? .circle : .capsule)
        .controlSize(.regular)
        .tint(Theme.ink)
        .jfFeedback(.jfSelect, trigger: isFollowing) { _, following in following }
        .accessibilityLabel(Text("Jump to Latest"))
        .padding(.bottom, Self.gap)
        .transition(AnyTransition.scale(scale: 0.6).combined(with: .opacity).animation(Theme.Motion.quick))
    }
}

extension ScrollGeometry {
    /// How far the last line is from resting just above the field. By what's in sight, bars and all:
    /// the container's own size leaves them out, so with it the end never seemed to be reached.
    var distanceFromEnd: CGFloat { contentSize.height + contentInsets.bottom - visibleRect.maxY }
}

extension ScrollPhase {
    /// Moved by a finger, or still going from it.
    var isPersons: Bool { self == .tracking || self == .interacting || self == .decelerating }
}
