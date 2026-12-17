import Testing
@testable import JotfolkCore

struct CanvasMetricsTests {
    @Test func heightsStayInRange() {
        #expect(CanvasMetrics.clamped(10) == CanvasMetrics.minHeight)
        #expect(CanvasMetrics.clamped(100_000) == CanvasMetrics.maxHeight)
        #expect(CanvasMetrics.clamped(400.4) == 400)
    }

    @Test func growsOnlyNearTheBottom() {
        #expect(CanvasMetrics.grownHeight(current: 320, contentBottom: 100) == 320)
        #expect(CanvasMetrics.grownHeight(current: 320, contentBottom: 0) == 320)
        // Near the bottom: the writing keeps its margin, plus one step of room to go on.
        let grown = CanvasMetrics.grownHeight(current: 320, contentBottom: 300)
        #expect(grown == 300 + CanvasMetrics.growMargin + CanvasMetrics.growStep)
        #expect(grown >= 320 + CanvasMetrics.growStep)
    }

    @Test func writingBelowTheEdgeIsAlwaysInside() {
        // Full screen lets you write past the stored height.
        let grown = CanvasMetrics.grownHeight(current: 320, contentBottom: 900)
        #expect(grown >= 900 + CanvasMetrics.growMargin)
    }

    @Test func neverPastTheMaximum() {
        let grown = CanvasMetrics.grownHeight(current: CanvasMetrics.maxHeight, contentBottom: CanvasMetrics.maxHeight)
        #expect(grown == CanvasMetrics.maxHeight)
    }
}
