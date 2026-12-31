import SwiftUI
import JotfolkDesign

/// Whoever answers, in the tab bar: its cursor in one line, with its two eyes, like its neighbours.
@MainActor
enum JotTabIcon {
    private static var drawn: [CursorShape: Image] = [:]

    static func image(_ shape: CursorShape) -> Image {
        if let known = drawn[shape] { return known }
        let size: CGFloat = 26, unit = size / 100
        let picture = UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { context in
            let c = context.cgContext
            c.setStrokeColor(UIColor.black.cgColor)
            c.setLineWidth(1.75)
            c.setLineJoin(.round)
            c.setLineCap(.round)
            c.addPath(shape.outline.applying(CGAffineTransform(scaleX: unit, y: unit).translatedBy(x: 1, y: 1)).cgPath)
            c.strokePath()
            c.setLineWidth(2.1)
            for x in [-10.0, 11.0] {
                c.move(to: CGPoint(x: (shape.face.x + x) * unit, y: (shape.face.y - 6) * unit))
                c.addLine(to: CGPoint(x: (shape.face.x + x) * unit, y: (shape.face.y + 8) * unit))
            }
            c.strokePath()
        }
        let image = Image(uiImage: picture.withRenderingMode(.alwaysTemplate))
        drawn[shape] = image
        return image
    }
}
