import SwiftUI
import JotfolkDesign

// The picture over "No Results" in the conversations drawer: a sheet with almost nothing on
// it, a magnifier that found nothing and a loose question mark. Ink lines like the Glyphfolk
// icons, and under them patches of watercolor in the menus' paints (`InkPaint`) that don't
// quite keep to the lines. Drawn as shapes on a 320 x 240 grid, so it stays sharp at any size,
// and it follows light and dark mode: the lines are `Theme.ink`, so they turn light on the
// dark drawer, and the paints have their own dark tones.

struct NoResultsInk: View {
    var width: CGFloat = 180

    var body: some View {
        Canvas { context, size in
            let unit = size.width / NoResultsArt.grid.width
            context.scaleBy(x: unit, y: unit)

            // The paint first, a little soft at the edges like wet paper.
            context.drawLayer { paint in
                paint.addFilter(.blur(radius: 0.9))
                for patch in NoResultsArt.patches {
                    paint.fill(patch.base, with: .color(patch.paint.fill.opacity(0.55)))
                    paint.fill(patch.inner, with: .color(patch.paint.fill.opacity(0.35)))
                    paint.stroke(patch.base, with: .color(patch.paint.rim.opacity(0.45)), lineWidth: 1.6)
                }
            }

            // Then the ink on top, one weight, round ends.
            let ink = GraphicsContext.Shading.color(Theme.ink)
            let line = StrokeStyle(lineWidth: NoResultsArt.weight, lineCap: .round, lineJoin: .round)
            context.stroke(NoResultsArt.lines, with: ink, style: line)
            var dashed = line
            dashed.dash = [2, 8]
            context.stroke(NoResultsArt.blankLine, with: ink, style: dashed)
            context.fill(NoResultsArt.dot, with: ink)
        }
        .frame(width: width, height: width * NoResultsArt.grid.height / NoResultsArt.grid.width)
        .accessibilityHidden(true)
    }
}

private enum NoResultsArt {
    static let grid = CGSize(width: 320, height: 240)
    /// The line on the grid. At the drawer's size it comes out a little under 1.5 points.
    static let weight: CGFloat = 2.4

    struct Patch {
        let paint: InkPaint
        let base: Path
        let inner: Path
    }

    /// Honey under the sheet, sky in the lens, peach behind the question mark.
    static let patches: [Patch] = [
        Patch(paint: .honey, base: {
            var base = Path()
            base.move(to: pt(198.7, 118))
            base.addQuadCurve(to: pt(187.6, 140.5), control: pt(191.6, 129.8))
            base.addQuadCurve(to: pt(176.4, 162.9), control: pt(183.5, 151.3))
            base.addQuadCurve(to: pt(157.5, 167.4), control: pt(169.3, 174.5))
            base.addQuadCurve(to: pt(136.2, 157.4), control: pt(145.7, 160.2))
            base.addQuadCurve(to: pt(118, 147.7), control: pt(126.8, 154.7))
            base.addQuadCurve(to: pt(108.6, 128.6), control: pt(109.2, 140.8))
            base.addQuadCurve(to: pt(103.8, 103.4), control: pt(107.9, 116.4))
            base.addQuadCurve(to: pt(104.7, 77.6), control: pt(99.6, 90.4))
            base.addQuadCurve(to: pt(122.3, 63.8), control: pt(109.7, 64.8))
            base.addQuadCurve(to: pt(144.7, 61.3), control: pt(134.8, 62.7))
            base.addQuadCurve(to: pt(167.4, 58.3), control: pt(154.7, 59.9))
            base.addQuadCurve(to: pt(187.4, 68.5), control: pt(180, 56.7))
            base.addQuadCurve(to: pt(200.3, 93.3), control: pt(194.9, 80.4))
            base.addQuadCurve(to: pt(198.7, 118), control: pt(205.7, 106.1))
            base.closeSubpath()
            return base
        }(), inner: {
            var inner = Path()
            inner.move(to: pt(180.4, 111.9))
            inner.addQuadCurve(to: pt(174, 129.6), control: pt(178.5, 120.4))
            inner.addQuadCurve(to: pt(160.4, 135.4), control: pt(169.6, 138.7))
            inner.addQuadCurve(to: pt(140.6, 131.8), control: pt(151.1, 132))
            inner.addQuadCurve(to: pt(127, 120.6), control: pt(130, 131.5))
            inner.addQuadCurve(to: pt(125, 98.4), control: pt(123.9, 109.6))
            inner.addQuadCurve(to: pt(135.6, 83.8), control: pt(126, 87.3))
            inner.addQuadCurve(to: pt(153.5, 78.1), control: pt(145.2, 80.4))
            inner.addQuadCurve(to: pt(171.4, 78.8), control: pt(161.7, 75.8))
            inner.addQuadCurve(to: pt(181.7, 92.6), control: pt(181, 81.8))
            inner.addQuadCurve(to: pt(180.4, 111.9), control: pt(182.4, 103.4))
            inner.closeSubpath()
            return inner
        }()),
        Patch(paint: .sky, base: {
            var base = Path()
            base.move(to: pt(268.8, 153.7))
            base.addQuadCurve(to: pt(261.8, 164.2), control: pt(265.6, 159.5))
            base.addQuadCurve(to: pt(252.4, 172.2), control: pt(258, 168.9))
            base.addQuadCurve(to: pt(240.1, 175.3), control: pt(246.8, 175.6))
            base.addQuadCurve(to: pt(227.3, 172.4), control: pt(233.4, 175))
            base.addQuadCurve(to: pt(217.6, 164.7), control: pt(221.2, 169.8))
            base.addQuadCurve(to: pt(214.8, 153.8), control: pt(214, 159.6))
            base.addQuadCurve(to: pt(217, 143.2), control: pt(215.6, 148))
            base.addQuadCurve(to: pt(220.2, 132.6), control: pt(218.4, 138.4))
            base.addQuadCurve(to: pt(228.1, 125.9), control: pt(221.9, 126.9))
            base.addQuadCurve(to: pt(240.4, 123.4), control: pt(234.3, 124.9))
            base.addQuadCurve(to: pt(251.2, 125.6), control: pt(246.4, 122))
            base.addQuadCurve(to: pt(259.5, 133.5), control: pt(256.1, 129.3))
            base.addQuadCurve(to: pt(267.5, 142.9), control: pt(263, 137.7))
            base.addQuadCurve(to: pt(268.8, 153.7), control: pt(272.1, 148))
            base.closeSubpath()
            return base
        }(), inner: {
            var inner = Path()
            inner.move(to: pt(259.9, 150.1))
            inner.addQuadCurve(to: pt(253.8, 158.2), control: pt(258.2, 154.8))
            inner.addQuadCurve(to: pt(244, 159.9), control: pt(249.5, 161.7))
            inner.addQuadCurve(to: pt(232.7, 157), control: pt(238.6, 158.1))
            inner.addQuadCurve(to: pt(228.1, 150.6), control: pt(226.8, 155.8))
            inner.addQuadCurve(to: pt(228.8, 140.6), control: pt(229.4, 145.4))
            inner.addQuadCurve(to: pt(233.2, 133.7), control: pt(228.1, 135.8))
            inner.addQuadCurve(to: pt(243.8, 130.4), control: pt(238.2, 131.6))
            inner.addQuadCurve(to: pt(253.9, 132.6), control: pt(249.4, 129.2))
            inner.addQuadCurve(to: pt(260, 140.7), control: pt(258.4, 135.9))
            inner.addQuadCurve(to: pt(259.9, 150.1), control: pt(261.6, 145.4))
            inner.closeSubpath()
            return inner
        }()),
        Patch(paint: .peach, base: {
            var base = Path()
            base.move(to: pt(84.1, 75.2))
            base.addQuadCurve(to: pt(81.2, 82.8), control: pt(81.8, 78.4))
            base.addQuadCurve(to: pt(77, 87.8), control: pt(80.6, 87.1))
            base.addQuadCurve(to: pt(69.8, 89.4), control: pt(73.3, 88.6))
            base.addQuadCurve(to: pt(63.6, 87.6), control: pt(66.3, 90.3))
            base.addQuadCurve(to: pt(57.9, 82.6), control: pt(60.9, 85))
            base.addQuadCurve(to: pt(54.3, 76.1), control: pt(54.9, 80.2))
            base.addQuadCurve(to: pt(54.6, 68), control: pt(53.6, 72))
            base.addQuadCurve(to: pt(57.5, 60.5), control: pt(55.5, 64.1))
            base.addQuadCurve(to: pt(62.9, 55.3), control: pt(59.4, 57))
            base.addQuadCurve(to: pt(69.6, 55.3), control: pt(66.3, 53.5))
            base.addQuadCurve(to: pt(76.5, 57.4), control: pt(73, 57.1))
            base.addQuadCurve(to: pt(81, 61.6), control: pt(80, 57.8))
            base.addQuadCurve(to: pt(84.2, 68.7), control: pt(82, 65.4))
            base.addQuadCurve(to: pt(84.1, 75.2), control: pt(86.5, 72))
            base.closeSubpath()
            return base
        }(), inner: {
            var inner = Path()
            inner.move(to: pt(80.2, 73.8))
            inner.addQuadCurve(to: pt(78, 79.4), control: pt(80.8, 77.2))
            inner.addQuadCurve(to: pt(72.4, 79.7), control: pt(75.2, 81.6))
            inner.addQuadCurve(to: pt(67.6, 76.4), control: pt(69.5, 77.8))
            inner.addQuadCurve(to: pt(64.6, 72.7), control: pt(65.7, 75))
            inner.addQuadCurve(to: pt(63.1, 66.8), control: pt(63.5, 70.3))
            inner.addQuadCurve(to: pt(65.6, 61.4), control: pt(62.8, 63.4))
            inner.addQuadCurve(to: pt(71.9, 59.2), control: pt(68.5, 59.4))
            inner.addQuadCurve(to: pt(76.9, 62.1), control: pt(75.3, 59))
            inner.addQuadCurve(to: pt(79.1, 67.7), control: pt(78.6, 65.1))
            inner.addQuadCurve(to: pt(80.2, 73.8), control: pt(79.6, 70.3))
            inner.closeSubpath()
            return inner
        }()),
    ]

    /// The ground, the sheet, the magnifier, the question mark and two specks.
    static let lines: Path = {
        var path = Path()
        path.move(to: pt(40, 214))
        path.addCurve(to: pt(290, 213), control1: pt(130, 212), control2: pt(220, 215))

        // The magnifier: its lens, a glint, and the handle.
        path.addEllipse(in: CGRect(x: 207, y: 119, width: 62, height: 62))
        path.move(to: pt(220, 138))
        path.addCurve(to: pt(239, 126), control1: pt(224, 130), control2: pt(231, 126))
        path.move(to: pt(259, 173))
        path.addLine(to: pt(280, 195))
        path.addCurve(to: pt(291, 195), control1: pt(283, 198), control2: pt(288, 198))
        path.addCurve(to: pt(291, 184), control1: pt(294, 192), control2: pt(294, 187))
        path.addLine(to: pt(270, 162))

        // The question mark, and the specks around.
        path.move(to: pt(61, 64))
        path.addCurve(to: pt(80, 63), control1: pt(61, 51), control2: pt(80, 51))
        path.addCurve(to: pt(70, 82), control1: pt(80, 71), control2: pt(70, 72))
        path.move(to: pt(266, 58))
        path.addLine(to: pt(266, 70))
        path.move(to: pt(260, 64))
        path.addLine(to: pt(272, 64))
        path.addEllipse(in: CGRect(x: 58.5, y: 156.5, width: 7, height: 7))

        path.addPath(sheet.applying(tilt))
        return path
    }()

    /// The sheet with its folded corner and two lines of writing, laid a little crooked.
    private static let sheet: Path = {
        var path = Path()
        path.move(to: pt(100, 40))
        path.addLine(to: pt(182, 40))
        path.addLine(to: pt(200, 58))
        path.addLine(to: pt(200, 175))
        path.addCurve(to: pt(195, 180), control1: pt(200, 178), control2: pt(198, 180))
        path.addLine(to: pt(105, 180))
        path.addCurve(to: pt(100, 175), control1: pt(102, 180), control2: pt(100, 178))
        path.closeSubpath()
        path.move(to: pt(182, 40))
        path.addLine(to: pt(182, 53))
        path.addCurve(to: pt(187, 58), control1: pt(182, 56), control2: pt(184, 58))
        path.addLine(to: pt(200, 58))
        path.move(to: pt(116, 78))
        path.addLine(to: pt(168, 78))
        path.move(to: pt(116, 96))
        path.addLine(to: pt(154, 96))
        return path
    }()

    /// The third line, only begun: dashes.
    static let blankLine: Path = {
        var path = Path()
        path.move(to: pt(116, 114))
        path.addLine(to: pt(140, 114))
        return path.applying(tilt)
    }()

    /// The question mark's dot.
    static let dot = Path(ellipseIn: CGRect(x: 68.4, y: 91.4, width: 3.2, height: 3.2))

    /// Six degrees to the left, about the sheet's middle.
    private static let tilt = CGAffineTransform(translationX: 150, y: 110)
        .rotated(by: -6 * .pi / 180)
        .translatedBy(x: -150, y: -110)
}

private func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
    CGPoint(x: x, y: y)
}
