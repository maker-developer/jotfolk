import Foundation

/// The fixed geometry of a handwriting canvas.
///
/// A canvas is drawn on a page of fixed width and shown scaled to the space it has, so the
/// same notes look the same on an iPhone, an iPad and a Mac. Heights are in the same
/// canvas points.
public enum CanvasMetrics {
    /// Width of every canvas, in canvas points.
    public static let width: Double = 768
    public static let defaultHeight: Double = 320
    public static let minHeight: Double = 160
    public static let maxHeight: Double = 6000
    /// How much a canvas grows at a time.
    public static let growStep: Double = 240
    /// Writing closer than this to the bottom edge makes the canvas grow.
    public static let growMargin: Double = 64
    /// Distance between the lines, squares or dots of the paper.
    public static let paperSpacing: Double = 28

    /// A height kept between the minimum and the maximum.
    public static func clamped(_ height: Double) -> Double {
        min(maxHeight, max(minHeight, height.rounded()))
    }

    /// The height a canvas should have once its writing reaches `contentBottom`: one step
    /// taller when the writing gets near the bottom edge, otherwise unchanged.
    public static func grownHeight(current: Double, contentBottom: Double) -> Double {
        guard contentBottom > current - growMargin else { return current }
        return clamped(max(current, contentBottom + growMargin) + growStep)
    }
}
