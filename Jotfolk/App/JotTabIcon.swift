import SwiftUI
import JotfolkDesign

/// Jot in the tab bar: its cursor in one line, with its two eyes, like its neighbours.
enum JotTabIcon {
    static let image: Image = {
        let size: CGFloat = 26, unit = size / 100
        let picture = UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { context in
            let c = context.cgContext
            c.setStrokeColor(UIColor.black.cgColor)
            c.setLineWidth(1.75)
            c.setLineJoin(.round)
            c.setLineCap(.round)
            c.addPath(CursorShape.arrow.outline.applying(CGAffineTransform(scaleX: unit, y: unit).translatedBy(x: 1, y: 1)).cgPath)
            c.strokePath()
            c.setLineWidth(2.1)
            for x in [36.0, 57.0] {
                c.move(to: CGPoint(x: x * unit, y: 40 * unit))
                c.addLine(to: CGPoint(x: x * unit, y: 54 * unit))
            }
            c.strokePath()
        }
        return Image(uiImage: picture.withRenderingMode(.alwaysTemplate))
    }()
}
