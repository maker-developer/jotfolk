#if os(iOS)
import SwiftUI
import UIKit

/// Home's icon in the tab bar: a house in Apple Music's shape (a plain gable with soft
/// corners, no chimney, the door an opening in its base) drawn in outline at the symbols'
/// weight, so it sits with them.
enum HomeTabIcon {
    /// The house on the 24-unit symbol grid, as a line to stroke.
    static func path(unit u: CGFloat) -> UIBezierPath {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * u, y: y * u) }
        let path = UIBezierPath()
        let corner: CGFloat = 2.2 * u
        let base: CGFloat = 21.2, left: CGFloat = 3.4, right: CGFloat = 20.6
        let eave: CGFloat = 10.4, apex: CGFloat = 2.6
        let doorLeft: CGFloat = 9.4, doorRight: CGFloat = 14.6, doorTop: CGFloat = 14.6

        // From the door's left foot, round the house clockwise, and back up round the door.
        path.move(to: p(doorLeft, base))
        path.addLine(to: p(left + 2.2, base))
        path.addArc(withCenter: p(left + 2.2, base - 2.2), radius: corner, startAngle: .pi / 2, endAngle: .pi, clockwise: true)
        path.addLine(to: p(left, eave + 0.9))
        // The eave and the apex, softened.
        path.addQuadCurve(to: p(left + 0.9, eave - 0.9), controlPoint: p(left, eave - 0.2))
        path.addLine(to: p(12 - 1.3, apex + 1.05))
        path.addQuadCurve(to: p(12 + 1.3, apex + 1.05), controlPoint: p(12, apex))
        path.addLine(to: p(right - 0.9, eave - 0.9))
        path.addQuadCurve(to: p(right, eave + 0.9), controlPoint: p(right, eave - 0.2))
        path.addLine(to: p(right, base - 2.2))
        path.addArc(withCenter: p(right - 2.2, base - 2.2), radius: corner, startAngle: 0, endAngle: .pi / 2, clockwise: true)
        path.addLine(to: p(doorRight, base))
        // The door: straight sides, a round top.
        let doorRadius = (doorRight - doorLeft) / 2
        path.addLine(to: p(doorRight, doorTop + doorRadius))
        path.addArc(withCenter: p(12, doorTop + doorRadius), radius: doorRadius * u, startAngle: 0, endAngle: .pi, clockwise: false)
        path.addLine(to: p(doorLeft, base))
        return path
    }

    /// The icon as a template image, `size` points square with a line of `weight` points.
    static func image(size: CGFloat = 27, weight: CGFloat = 1.5) -> Image {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let rendered = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { _ in
            let path = path(unit: size / 24)
            path.lineWidth = weight
            path.lineJoinStyle = .round
            path.lineCapStyle = .round
            UIColor.black.setStroke()
            path.stroke()
        }
        return Image(uiImage: rendered.withRenderingMode(.alwaysTemplate))
    }
}
#endif
