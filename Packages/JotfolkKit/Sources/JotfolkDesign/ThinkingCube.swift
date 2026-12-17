import SwiftUI

/// Nine dots on a 3 x 3 grid that keep twisting like a Rubik's cube while Jot works: a corner
/// block of four turns a quarter, then another, now one way, now the other. Three of the dots
/// are in the accent, so each twist reads as it scrambles them. Still with Reduce Motion on.
public struct ThinkingCube: View {
    private let size: CGFloat
    /// `cells[position]` is the dot at that place on the grid, positions row by row.
    @State private var cells = Array(0..<9)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(size: CGFloat = 14) {
        self.size = size
    }

    public var body: some View {
        let pitch = size / 3
        ZStack(alignment: .topLeading) {
            ForEach(0..<9, id: \.self) { dot in
                let place = cells.firstIndex(of: dot) ?? dot
                Circle()
                    .fill(Self.isAccent(dot) ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(ForegroundStyle()))
                    .frame(width: pitch * 0.62, height: pitch * 0.62)
                    .opacity(Self.isAccent(dot) ? 1 : 0.55)
                    .position(x: pitch * (CGFloat(place % 3) + 0.5), y: pitch * (CGFloat(place / 3) + 0.5))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task {
            guard !reduceMotion else { return }
            var step = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(420))
                guard !Task.isCancelled else { return }
                withAnimation(.spring(duration: 0.34, bounce: 0.22)) { twist(step) }
                step += 1
            }
        }
    }

    /// The accent dots start on a diagonal, so the first twists already move them apart.
    private static func isAccent(_ dot: Int) -> Bool { dot == 0 || dot == 4 || dot == 8 }

    /// Corner blocks to turn, in an order that wanders around the grid, and the direction of
    /// each turn.
    private static let moves: [(corner: Int, clockwise: Bool)] = [
        (0, true), (3, true), (1, false), (2, true), (3, false), (0, false), (2, false), (1, true),
    ]

    private func twist(_ step: Int) {
        let move = Self.moves[step % Self.moves.count]
        // The block's top-left place: corner 0 top left, 1 top right, 2 bottom left, 3 bottom right.
        let origin = [0, 1, 3, 4][move.corner]
        // Around the block: top left, top right, bottom right, bottom left.
        let ring = [origin, origin + 1, origin + 4, origin + 3]
        var next = cells
        for index in 0..<4 {
            let from = ring[index]
            let to = ring[(index + (move.clockwise ? 1 : 3)) % 4]
            next[to] = cells[from]
        }
        cells = next
    }
}
