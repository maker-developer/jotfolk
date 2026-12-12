import Foundation
import CoreGraphics
import CoreText
import ImageIO

/// Pictures for the sample pages, drawn in code so they work on every platform and need no
/// bundled files.
enum SampleArtwork {
    /// A labeled action-potential curve (membrane potential over time), as PNG data.
    static func actionPotential() -> Data? {
        let width = 1400, height = 820
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }

        let paper = CGColor(red: 0.984, green: 0.980, blue: 0.969, alpha: 1)
        let ink = CGColor(red: 0.055, green: 0.055, blue: 0.047, alpha: 1)
        let graphite = CGColor(red: 0.455, green: 0.443, blue: 0.416, alpha: 1)
        let line = CGColor(red: 0.894, green: 0.882, blue: 0.851, alpha: 1)
        let accent = CGColor(red: 0.169, green: 0.231, blue: 1, alpha: 1)
        let marker = CGColor(red: 0.965, green: 0.890, blue: 0.420, alpha: 1)

        // Core Graphics draws with y going up, which suits a chart.
        context.setFillColor(paper)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        let plot = CGRect(x: 150, y: 110, width: 1160, height: 560)
        let minMV = -95.0, maxMV = 45.0
        func y(_ mv: Double) -> CGFloat { plot.minY + CGFloat((mv - minMV) / (maxMV - minMV)) * plot.height }
        func x(_ ms: Double) -> CGFloat { plot.minX + CGFloat(ms / 5) * plot.width }

        // Grid.
        context.setStrokeColor(line)
        context.setLineWidth(2)
        for mv in stride(from: -90.0, through: 40, by: 10) {
            context.move(to: CGPoint(x: plot.minX, y: y(mv)))
            context.addLine(to: CGPoint(x: plot.maxX, y: y(mv)))
        }
        context.strokePath()

        // Axes.
        context.setStrokeColor(graphite)
        context.setLineWidth(2.5)
        context.move(to: CGPoint(x: plot.minX, y: plot.maxY))
        context.addLine(to: CGPoint(x: plot.minX, y: plot.minY))
        context.addLine(to: CGPoint(x: plot.maxX, y: plot.minY))
        context.strokePath()

        // Highlighted threshold band, like a highlighter on paper.
        context.setFillColor(marker.copy(alpha: 0.45) ?? marker)
        context.fill(CGRect(x: plot.minX, y: y(-57), width: plot.width, height: y(-53) - y(-57)))

        // Reference lines.
        func dashed(_ mv: Double, color: CGColor) {
            context.setStrokeColor(color)
            context.setLineWidth(2.5)
            context.setLineDash(phase: 0, lengths: [12, 10])
            context.move(to: CGPoint(x: plot.minX, y: y(mv)))
            context.addLine(to: CGPoint(x: plot.maxX, y: y(mv)))
            context.strokePath()
            context.setLineDash(phase: 0, lengths: [])
        }
        dashed(-70, color: graphite)
        dashed(0, color: line)

        // The curve.
        let curve = CGMutablePath()
        curve.move(to: CGPoint(x: x(0), y: y(-70)))
        curve.addLine(to: CGPoint(x: x(0.9), y: y(-70)))
        curve.addCurve(to: CGPoint(x: x(1.35), y: y(-55)), control1: CGPoint(x: x(1.1), y: y(-70)), control2: CGPoint(x: x(1.25), y: y(-62)))
        curve.addCurve(to: CGPoint(x: x(1.7), y: y(32)), control1: CGPoint(x: x(1.45), y: y(-40)), control2: CGPoint(x: x(1.6), y: y(32)))
        curve.addCurve(to: CGPoint(x: x(2.55), y: y(-70)), control1: CGPoint(x: x(1.85), y: y(32)), control2: CGPoint(x: x(2.2), y: y(-40)))
        curve.addCurve(to: CGPoint(x: x(3.0), y: y(-84)), control1: CGPoint(x: x(2.7), y: y(-80)), control2: CGPoint(x: x(2.85), y: y(-84)))
        curve.addCurve(to: CGPoint(x: x(4.1), y: y(-70)), control1: CGPoint(x: x(3.4), y: y(-84)), control2: CGPoint(x: x(3.7), y: y(-70)))
        curve.addLine(to: CGPoint(x: x(5), y: y(-70)))
        context.addPath(curve)
        context.setStrokeColor(accent)
        context.setLineWidth(6)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.strokePath()

        // Labels.
        func text(_ string: String, at point: CGPoint, size: CGFloat, color: CGColor, bold: Bool = false, alignRight: Bool = false) {
            let font = CTFontCreateUIFontForLanguage(bold ? .emphasizedSystem : .system, size, nil)
                ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
            let attributes: [NSAttributedString.Key: Any] = [
                kCTFontAttributeName as NSAttributedString.Key: font,
                kCTForegroundColorAttributeName as NSAttributedString.Key: color,
            ]
            let ctLine = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
            let width = CTLineGetTypographicBounds(ctLine, nil, nil, nil)
            context.textPosition = CGPoint(x: alignRight ? point.x - CGFloat(width) : point.x, y: point.y)
            CTLineDraw(ctLine, context)
        }

        text("Potencial de acción de una neurona", at: CGPoint(x: plot.minX, y: 740), size: 44, color: ink, bold: true)
        text("Potencial de membrana (mV) frente al tiempo (ms)", at: CGPoint(x: plot.minX, y: 696), size: 26, color: graphite)
        for mv in [-90.0, -70, -55, 0, 30] {
            text("\(Int(mv))", at: CGPoint(x: plot.minX - 18, y: y(mv) - 9), size: 24, color: graphite, alignRight: true)
        }
        for ms in 0...5 {
            text("\(ms)", at: CGPoint(x: x(Double(ms)) - 7, y: plot.minY - 40), size: 24, color: graphite)
        }
        text("Umbral", at: CGPoint(x: x(0.05), y: y(-55) + 10), size: 24, color: ink, bold: true)
        text("Reposo", at: CGPoint(x: x(0.05), y: y(-70) - 34), size: 24, color: graphite)

        func phase(_ number: String, _ title: String, _ detail: String, at point: CGPoint, labelOnLeft: Bool = false) {
            context.setFillColor(ink)
            context.fillEllipse(in: CGRect(x: point.x - 20, y: point.y - 20, width: 40, height: 40))
            text(number, at: CGPoint(x: point.x - 7, y: point.y - 10), size: 26, color: paper, bold: true)
            let labelX = labelOnLeft ? point.x - 34 : point.x + 34
            text(title, at: CGPoint(x: labelX, y: point.y - 2), size: 26, color: ink, bold: true, alignRight: labelOnLeft)
            text(detail, at: CGPoint(x: labelX, y: point.y - 32), size: 22, color: graphite, alignRight: labelOnLeft)
        }
        phase("1", "Despolarización", "entra Na⁺", at: CGPoint(x: x(1.38), y: y(18)), labelOnLeft: true)
        phase("2", "Repolarización", "sale K⁺", at: CGPoint(x: x(2.45), y: y(14)))
        phase("3", "Hiperpolarización", "breve, antes del reposo", at: CGPoint(x: x(3.25), y: y(-60)))

        guard let image = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
