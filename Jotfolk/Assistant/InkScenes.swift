import SwiftUI
import JotfolkDesign

// Pictures for the quiet moments of the app, all in one style: ink lines like the Glyphfolk
// icons, one weight with round ends, and under them patches of watercolor in the menus' paints
// (`InkPaint`) that don't quite keep to the lines. Drawn as shapes on a grid, so they stay sharp
// at any size, and they follow light and dark mode: the lines are `Theme.ink`, so they turn
// light on dark backgrounds, and the paints have their own dark tones.

/// One picture: its grid, its patches of paint and its lines.
struct InkScene: Sendable {
    struct Patch: Sendable {
        let paint: InkPaint
        let base: Path
        let inner: Path
    }

    let grid: CGSize
    let patches: [Patch]
    let lines: Path
    /// Lines drawn in short dashes, like writing only begun.
    var dashed = Path()
    /// Small dots of ink, filled.
    var dots = Path()

    /// The line on the grid.
    static let weight: CGFloat = 2.4
}

struct InkSceneView: View {
    let scene: InkScene
    let width: CGFloat

    var body: some View {
        Canvas { context, size in
            let unit = size.width / scene.grid.width
            context.scaleBy(x: unit, y: unit)

            // The paint first, a little soft at the edges like wet paper.
            context.drawLayer { paint in
                paint.addFilter(.blur(radius: 0.9))
                for patch in scene.patches {
                    paint.fill(patch.base, with: .color(patch.paint.fill.opacity(0.55)))
                    paint.fill(patch.inner, with: .color(patch.paint.fill.opacity(0.35)))
                    paint.stroke(patch.base, with: .color(patch.paint.rim.opacity(0.45)), lineWidth: 1.6)
                }
            }

            // Then the ink on top.
            let ink = GraphicsContext.Shading.color(Theme.ink)
            let line = StrokeStyle(lineWidth: InkScene.weight, lineCap: .round, lineJoin: .round)
            context.stroke(scene.lines, with: ink, style: line)
            var dashed = line
            dashed.dash = [2, 8]
            context.stroke(scene.dashed, with: ink, style: dashed)
            context.fill(scene.dots, with: ink)
        }
        .frame(width: width, height: width * scene.grid.height / scene.grid.width)
        .accessibilityHidden(true)
    }
}

/// Over "No Results": a sheet with almost nothing on it, a magnifier that found nothing and a
/// loose question mark. At 180 points the line comes out a little under 1.5.
struct NoResultsInk: View {
    var width: CGFloat = 180

    var body: some View {
        InkSceneView(scene: .noResults, width: width)
    }
}

/// Before the first page: a desk with an open notebook, a pencil, a mug and a plant.
struct EmptyPagesInk: View {
    var width: CGFloat = 260

    var body: some View {
        InkSceneView(scene: .desk, width: width)
    }
}

/// Home before the first page: a pile of books with reading glasses on top and a clock on the wall.
struct EmptyHomeInk: View {
    var width: CGFloat = 240

    var body: some View {
        InkSceneView(scene: .study, width: width)
    }
}

// MARK: - The pictures

extension InkScene {
    static let noResults: InkScene = {
        // The sheet, six degrees to the left about its middle.
        let tilt = rotation(-6, about: pt(150, 110))
        var sheet = Path()
        sheet.move(to: pt(100, 40))
        sheet.addLine(to: pt(182, 40))
        sheet.addLine(to: pt(200, 58))
        sheet.addLine(to: pt(200, 175))
        sheet.addCurve(to: pt(195, 180), control1: pt(200, 178), control2: pt(198, 180))
        sheet.addLine(to: pt(105, 180))
        sheet.addCurve(to: pt(100, 175), control1: pt(102, 180), control2: pt(100, 178))
        sheet.closeSubpath()
        sheet.move(to: pt(182, 40))
        sheet.addLine(to: pt(182, 53))
        sheet.addCurve(to: pt(187, 58), control1: pt(182, 56), control2: pt(184, 58))
        sheet.addLine(to: pt(200, 58))
        sheet.move(to: pt(116, 78))
        sheet.addLine(to: pt(168, 78))
        sheet.move(to: pt(116, 96))
        sheet.addLine(to: pt(154, 96))
        var blank = Path()
        blank.move(to: pt(116, 114))
        blank.addLine(to: pt(140, 114))

        var path = Path()
        // The ground.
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

        return InkScene(
            grid: CGSize(width: 320, height: 240),
            patches: [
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
            ],
            lines: path,
            dashed: blank.applying(tilt),
            dots: Path(ellipseIn: CGRect(x: 68.4, y: 91.4, width: 3.2, height: 3.2))
        )
    }()

    static let desk: InkScene = {
        var path = Path()
        // The desk.
        path.move(to: pt(24, 262))
        path.addCurve(to: pt(456, 261), control1: pt(120, 260), control2: pt(300, 263))
        // The notebook, open, with lines of writing and a little checklist.
        path.move(to: pt(140, 248))
        path.addLine(to: pt(236, 258))
        path.addLine(to: pt(236, 178))
        path.addLine(to: pt(148, 166))
        path.closeSubpath()
        path.move(to: pt(236, 258))
        path.addLine(to: pt(338, 244))
        path.addLine(to: pt(330, 162))
        path.addLine(to: pt(236, 178))
        path.move(to: pt(140, 248))
        path.addCurve(to: pt(142, 256), control1: pt(136, 252), control2: pt(138, 256))
        path.addLine(to: pt(236, 264))
        path.addLine(to: pt(340, 252))
        path.addCurve(to: pt(340, 244), control1: pt(344, 251), control2: pt(344, 246))
        path.move(to: pt(162, 186))
        path.addLine(to: pt(218, 193))
        path.move(to: pt(160, 202))
        path.addLine(to: pt(222, 209))
        path.move(to: pt(158, 218))
        path.addLine(to: pt(206, 223))
        path.move(to: pt(157, 233))
        path.addLine(to: pt(214, 239))
        for (x, y) in [(252.0, 186.0), (254.0, 207.0), (256.0, 228.0)] {
            let box = CGRect(x: x, y: y, width: 11, height: 11)
            path.addPath(Path(roundedRect: box, cornerRadius: 2.5).applying(rotation(-8, about: pt(box.midX, box.midY))))
        }
        path.move(to: pt(254, 191))
        path.addLine(to: pt(257, 194))
        path.addLine(to: pt(263, 187))
        path.move(to: pt(272, 190))
        path.addLine(to: pt(314, 184))
        path.move(to: pt(256, 212))
        path.addLine(to: pt(259, 215))
        path.addLine(to: pt(265, 208))
        path.move(to: pt(274, 211))
        path.addLine(to: pt(318, 205))
        path.move(to: pt(276, 232))
        path.addLine(to: pt(306, 228))
        // The pencil.
        path.move(to: pt(276, 276))
        path.addLine(to: pt(346, 248))
        path.addLine(to: pt(352, 258))
        path.addLine(to: pt(282, 286))
        path.closeSubpath()
        path.move(to: pt(346, 248))
        path.addLine(to: pt(364, 246))
        path.addLine(to: pt(352, 258))
        path.move(to: pt(358, 247))
        path.addLine(to: pt(364, 246))
        path.addLine(to: pt(360, 251))
        path.move(to: pt(286, 273))
        path.addLine(to: pt(292, 284))
        // The mug and its steam.
        path.move(to: pt(56, 200))
        path.addLine(to: pt(98, 200))
        path.addLine(to: pt(94, 252))
        path.addCurve(to: pt(84, 260), control1: pt(93, 258), control2: pt(89, 260))
        path.addLine(to: pt(70, 260))
        path.addCurve(to: pt(60, 252), control1: pt(65, 260), control2: pt(61, 258))
        path.closeSubpath()
        path.move(to: pt(98, 212))
        path.addCurve(to: pt(96, 236), control1: pt(112, 210), control2: pt(114, 234))
        path.move(to: pt(68, 186))
        path.addCurve(to: pt(68, 162), control1: pt(62, 178), control2: pt(74, 172))
        path.move(to: pt(82, 184))
        path.addCurve(to: pt(82, 160), control1: pt(76, 176), control2: pt(88, 170))
        // The plant.
        path.move(to: pt(370, 222))
        path.addLine(to: pt(416, 222))
        path.addLine(to: pt(410, 260))
        path.addLine(to: pt(376, 260))
        path.closeSubpath()
        path.move(to: pt(366, 222))
        path.addLine(to: pt(420, 222))
        path.move(to: pt(393, 222))
        path.addCurve(to: pt(396, 140), control1: pt(392, 196), control2: pt(392, 170))
        path.move(to: pt(393, 196))
        path.addCurve(to: pt(370, 166), control1: pt(376, 194), control2: pt(368, 180))
        path.addCurve(to: pt(393, 196), control1: pt(384, 168), control2: pt(394, 180))
        path.closeSubpath()
        path.move(to: pt(394, 178))
        path.addCurve(to: pt(418, 146), control1: pt(410, 174), control2: pt(420, 160))
        path.addCurve(to: pt(394, 178), control1: pt(404, 148), control2: pt(394, 160))
        path.closeSubpath()
        path.move(to: pt(395, 152))
        path.addCurve(to: pt(398, 114), control1: pt(386, 140), control2: pt(388, 124))
        path.addCurve(to: pt(395, 152), control1: pt(406, 126), control2: pt(404, 142))
        path.closeSubpath()
        // Specks.
        path.move(to: pt(212, 76))
        path.addLine(to: pt(212, 86))
        path.move(to: pt(207, 81))
        path.addLine(to: pt(217, 81))
        path.move(to: pt(178, 104))
        path.addLine(to: pt(178, 111))
        path.move(to: pt(174.5, 107.5))
        path.addLine(to: pt(181.5, 107.5))
        path.addEllipse(in: CGRect(x: 243, y: 95, width: 6, height: 6))

        return InkScene(
            grid: CGSize(width: 480, height: 320),
            patches: [
                Patch(paint: .sky, base: {
                    var base = Path()
                    base.move(to: pt(343.3, 223.1))
                    base.addQuadCurve(to: pt(330.9, 238.6), control: pt(353.4, 232.2))
                    base.addQuadCurve(to: pt(288.9, 249.4), control: pt(308.4, 244.9))
                    base.addQuadCurve(to: pt(246.8, 258.7), control: pt(269.4, 253.8))
                    base.addQuadCurve(to: pt(203.5, 259.8), control: pt(224.1, 263.5))
                    base.addQuadCurve(to: pt(170.8, 249.3), control: pt(182.8, 256.1))
                    base.addQuadCurve(to: pt(146.3, 235.2), control: pt(158.8, 242.5))
                    base.addQuadCurve(to: pt(138.7, 218.1), control: pt(133.9, 227.8))
                    base.addQuadCurve(to: pt(160.9, 200.7), control: pt(143.6, 208.3))
                    base.addQuadCurve(to: pt(198.4, 186.7), control: pt(178.2, 193))
                    base.addQuadCurve(to: pt(243, 179.1), control: pt(218.7, 180.5))
                    base.addQuadCurve(to: pt(291, 179.2), control: pt(267.3, 177.7))
                    base.addQuadCurve(to: pt(322.7, 189.4), control: pt(314.8, 180.7))
                    base.addQuadCurve(to: pt(331.9, 206), control: pt(330.6, 198.1))
                    base.addQuadCurve(to: pt(343.3, 223.1), control: pt(333.1, 213.9))
                    base.closeSubpath()
                    return base
                }(), inner: {
                    var inner = Path()
                    inner.move(to: pt(317.8, 219.3))
                    inner.addQuadCurve(to: pt(299, 232.6), control: pt(316.3, 226.9))
                    inner.addQuadCurve(to: pt(262.8, 236.6), control: pt(281.8, 238.4))
                    inner.addQuadCurve(to: pt(223.5, 234.7), control: pt(243.7, 234.8))
                    inner.addQuadCurve(to: pt(199.2, 227.5), control: pt(203.3, 234.6))
                    inner.addQuadCurve(to: pt(195.4, 212.3), control: pt(195.1, 220.4))
                    inner.addQuadCurve(to: pt(214.9, 198.4), control: pt(195.6, 204.2))
                    inner.addQuadCurve(to: pt(254, 194.5), control: pt(234.2, 192.6))
                    inner.addQuadCurve(to: pt(291.8, 197.6), control: pt(273.8, 196.5))
                    inner.addQuadCurve(to: pt(314.6, 205.2), control: pt(309.9, 198.7))
                    inner.addQuadCurve(to: pt(317.8, 219.3), control: pt(319.2, 211.8))
                    inner.closeSubpath()
                    return inner
                }()),
                Patch(paint: .honey, base: {
                    var base = Path()
                    base.move(to: pt(121.5, 242.9))
                    base.addQuadCurve(to: pt(113.7, 255.2), control: pt(118.6, 249.8))
                    base.addQuadCurve(to: pt(102.1, 263.3), control: pt(108.9, 260.5))
                    base.addQuadCurve(to: pt(87.6, 267.5), control: pt(95.3, 266))
                    base.addQuadCurve(to: pt(72.7, 265.8), control: pt(79.9, 269.1))
                    base.addQuadCurve(to: pt(62.9, 255.5), control: pt(65.4, 262.5))
                    base.addQuadCurve(to: pt(59, 242.2), control: pt(60.3, 248.5))
                    base.addQuadCurve(to: pt(56.9, 228.8), control: pt(57.7, 236))
                    base.addQuadCurve(to: pt(62.6, 217.7), control: pt(56.1, 221.6))
                    base.addQuadCurve(to: pt(75.4, 211.9), control: pt(69.1, 213.8))
                    base.addQuadCurve(to: pt(88.2, 209.3), control: pt(81.7, 210))
                    base.addQuadCurve(to: pt(101.1, 210.9), control: pt(94.7, 208.6))
                    base.addQuadCurve(to: pt(111.2, 218.5), control: pt(107.5, 213.1))
                    base.addQuadCurve(to: pt(119.6, 229.9), control: pt(114.9, 223.8))
                    base.addQuadCurve(to: pt(121.5, 242.9), control: pt(124.3, 236))
                    base.closeSubpath()
                    return base
                }(), inner: {
                    var inner = Path()
                    inner.move(to: pt(111.9, 238.2))
                    inner.addQuadCurve(to: pt(103.4, 247.4), control: pt(108.3, 243.5))
                    inner.addQuadCurve(to: pt(91.6, 251.8), control: pt(98.6, 251.2))
                    inner.addQuadCurve(to: pt(81.8, 246.8), control: pt(84.7, 252.3))
                    inner.addQuadCurve(to: pt(76.4, 237.1), control: pt(78.9, 241.2))
                    inner.addQuadCurve(to: pt(74.7, 227.7), control: pt(74, 233))
                    inner.addQuadCurve(to: pt(80.5, 219.4), control: pt(75.4, 222.5))
                    inner.addQuadCurve(to: pt(91.7, 216.7), control: pt(85.7, 216.4))
                    inner.addQuadCurve(to: pt(101.7, 220.6), control: pt(97.8, 217))
                    inner.addQuadCurve(to: pt(110.6, 228.6), control: pt(105.7, 224.2))
                    inner.addQuadCurve(to: pt(111.9, 238.2), control: pt(115.5, 233))
                    inner.closeSubpath()
                    return inner
                }()),
                Patch(paint: .sage, base: {
                    var base = Path()
                    base.move(to: pt(428.8, 172))
                    base.addQuadCurve(to: pt(419.4, 185.3), control: pt(423, 178.4))
                    base.addQuadCurve(to: pt(410.5, 194.8), control: pt(415.8, 192.3))
                    base.addQuadCurve(to: pt(399.6, 198.1), control: pt(405.3, 197.3))
                    base.addQuadCurve(to: pt(389, 195.1), control: pt(394, 199))
                    base.addQuadCurve(to: pt(383.6, 181.9), control: pt(384, 191.2))
                    base.addQuadCurve(to: pt(385.1, 164), control: pt(383.1, 172.5))
                    base.addQuadCurve(to: pt(389, 147.4), control: pt(387, 155.5))
                    base.addQuadCurve(to: pt(395.7, 133.9), control: pt(391, 139.2))
                    base.addQuadCurve(to: pt(405.6, 125.5), control: pt(400.4, 128.6))
                    base.addQuadCurve(to: pt(415.9, 123.2), control: pt(410.8, 122.4))
                    base.addQuadCurve(to: pt(424.5, 128.9), control: pt(421, 123.9))
                    base.addQuadCurve(to: pt(430.5, 140.7), control: pt(428, 134))
                    base.addQuadCurve(to: pt(433.8, 156.5), control: pt(433, 147.4))
                    base.addQuadCurve(to: pt(428.8, 172), control: pt(434.5, 165.6))
                    base.closeSubpath()
                    return base
                }(), inner: {
                    var inner = Path()
                    inner.move(to: pt(422.5, 164.6))
                    inner.addQuadCurve(to: pt(414.8, 176.3), control: pt(418.8, 170))
                    inner.addQuadCurve(to: pt(406.4, 179.4), control: pt(410.8, 182.6))
                    inner.addQuadCurve(to: pt(397.9, 172.4), control: pt(402, 176.2))
                    inner.addQuadCurve(to: pt(394.7, 160.6), control: pt(393.9, 168.6))
                    inner.addQuadCurve(to: pt(398.4, 146), control: pt(395.5, 152.7))
                    inner.addQuadCurve(to: pt(406.2, 136.3), control: pt(401.4, 139.2))
                    inner.addQuadCurve(to: pt(415.5, 134.3), control: pt(411, 133.3))
                    inner.addQuadCurve(to: pt(423.3, 139.8), control: pt(420, 135.3))
                    inner.addQuadCurve(to: pt(426.4, 151.8), control: pt(426.7, 144.3))
                    inner.addQuadCurve(to: pt(422.5, 164.6), control: pt(426.2, 159.2))
                    inner.closeSubpath()
                    return inner
                }()),
                Patch(paint: .peach, base: {
                    var base = Path()
                    base.move(to: pt(430.2, 250.2))
                    base.addQuadCurve(to: pt(423.5, 258.5), control: pt(426.4, 254.4))
                    base.addQuadCurve(to: pt(414.2, 263.3), control: pt(420.6, 262.7))
                    base.addQuadCurve(to: pt(401.7, 265), control: pt(407.7, 263.9))
                    base.addQuadCurve(to: pt(390.5, 263.5), control: pt(395.6, 266))
                    base.addQuadCurve(to: pt(381.8, 257.5), control: pt(385.4, 260.9))
                    base.addQuadCurve(to: pt(376.6, 250.1), control: pt(378.1, 254.2))
                    base.addQuadCurve(to: pt(374.7, 241.3), control: pt(375, 246))
                    base.addQuadCurve(to: pt(378.4, 232.5), control: pt(374.4, 236.5))
                    base.addQuadCurve(to: pt(389.5, 228.7), control: pt(382.4, 228.5))
                    base.addQuadCurve(to: pt(402.7, 226.7), control: pt(396.5, 228.9))
                    base.addQuadCurve(to: pt(413, 228.5), control: pt(408.9, 224.5))
                    base.addQuadCurve(to: pt(421.8, 235), control: pt(417.1, 232.5))
                    base.addQuadCurve(to: pt(430.2, 241.8), control: pt(426.5, 237.6))
                    base.addQuadCurve(to: pt(430.2, 250.2), control: pt(433.9, 246))
                    base.closeSubpath()
                    return base
                }(), inner: {
                    var inner = Path()
                    inner.move(to: pt(418.4, 246.8))
                    inner.addQuadCurve(to: pt(414.3, 253.5), control: pt(416.8, 249.6))
                    inner.addQuadCurve(to: pt(406.3, 255.6), control: pt(411.9, 257.4))
                    inner.addQuadCurve(to: pt(395.6, 252.4), control: pt(400.7, 253.7))
                    inner.addQuadCurve(to: pt(390.6, 247.6), control: pt(390.5, 251.2))
                    inner.addQuadCurve(to: pt(391.1, 240.7), control: pt(390.7, 244))
                    inner.addQuadCurve(to: pt(395.7, 234.9), control: pt(391.6, 237.3))
                    inner.addQuadCurve(to: pt(404.8, 233.6), control: pt(399.8, 232.5))
                    inner.addQuadCurve(to: pt(415.9, 235.3), control: pt(409.9, 234.7))
                    inner.addQuadCurve(to: pt(421, 240), control: pt(422, 235.9))
                    inner.addQuadCurve(to: pt(418.4, 246.8), control: pt(420.1, 244))
                    inner.closeSubpath()
                    return inner
                }()),
                Patch(paint: .honey, base: {
                    var base = Path()
                    base.move(to: pt(365, 256.9))
                    base.addQuadCurve(to: pt(358.2, 264.1), control: pt(363.7, 260))
                    base.addQuadCurve(to: pt(344.2, 272.5), control: pt(352.6, 268.2))
                    base.addQuadCurve(to: pt(325.9, 280.1), control: pt(335.7, 276.7))
                    base.addQuadCurve(to: pt(308.9, 284.3), control: pt(316.1, 283.4))
                    base.addQuadCurve(to: pt(297.5, 284.7), control: pt(301.6, 285.1))
                    base.addQuadCurve(to: pt(289.5, 283.8), control: pt(293.3, 284.4))
                    base.addQuadCurve(to: pt(287.8, 280.4), control: pt(285.7, 283.2))
                    base.addQuadCurve(to: pt(294.5, 274.5), control: pt(290, 277.7))
                    base.addQuadCurve(to: pt(304.3, 267.6), control: pt(299.1, 271.4))
                    base.addQuadCurve(to: pt(318.2, 261.3), control: pt(309.4, 263.8))
                    base.addQuadCurve(to: pt(336.3, 255.6), control: pt(327, 258.7))
                    base.addQuadCurve(to: pt(350.8, 252.7), control: pt(345.6, 252.4))
                    base.addQuadCurve(to: pt(361.1, 253.5), control: pt(356, 253))
                    base.addQuadCurve(to: pt(365, 256.9), control: pt(366.3, 253.9))
                    base.closeSubpath()
                    return base
                }(), inner: {
                    var inner = Path()
                    inner.move(to: pt(349.6, 262.4))
                    inner.addQuadCurve(to: pt(341.8, 268.6), control: pt(345.6, 265.5))
                    inner.addQuadCurve(to: pt(330.1, 273.9), control: pt(338.1, 271.8))
                    inner.addQuadCurve(to: pt(315.7, 277.4), control: pt(322, 276))
                    inner.addQuadCurve(to: pt(303.9, 279.1), control: pt(309.4, 278.8))
                    inner.addQuadCurve(to: pt(304, 275.9), control: pt(298.3, 279.5))
                    inner.addQuadCurve(to: pt(313.6, 269.5), control: pt(309.6, 272.3))
                    inner.addQuadCurve(to: pt(324.6, 264.7), control: pt(317.6, 266.6))
                    inner.addQuadCurve(to: pt(340.3, 259.7), control: pt(331.5, 262.8))
                    inner.addQuadCurve(to: pt(351.3, 258), control: pt(349.1, 256.7))
                    inner.addQuadCurve(to: pt(349.6, 262.4), control: pt(353.5, 259.4))
                    inner.closeSubpath()
                    return inner
                }()),
                Patch(paint: .peach, base: {
                    var base = Path()
                    base.move(to: pt(232.4, 94.7))
                    base.addQuadCurve(to: pt(229.3, 98.3), control: pt(232.3, 97.4))
                    base.addQuadCurve(to: pt(224.7, 101.7), control: pt(226.3, 99.3))
                    base.addQuadCurve(to: pt(220.3, 102.9), control: pt(223, 104.1))
                    base.addQuadCurve(to: pt(214.5, 101.8), control: pt(217.6, 101.7))
                    base.addQuadCurve(to: pt(210.2, 99.4), control: pt(211.4, 101.9))
                    base.addQuadCurve(to: pt(208.1, 94.4), control: pt(209, 96.9))
                    base.addQuadCurve(to: pt(208.7, 89.8), control: pt(207.3, 92))
                    base.addQuadCurve(to: pt(211.6, 85.9), control: pt(210, 87.6))
                    base.addQuadCurve(to: pt(215.4, 83.2), control: pt(213.2, 84.2))
                    base.addQuadCurve(to: pt(220.2, 81.7), control: pt(217.6, 82.3))
                    base.addQuadCurve(to: pt(224.6, 82.8), control: pt(222.7, 81.1))
                    base.addQuadCurve(to: pt(229.1, 85.7), control: pt(226.4, 84.6))
                    base.addQuadCurve(to: pt(232.1, 89.4), control: pt(231.7, 86.8))
                    base.addQuadCurve(to: pt(232.4, 94.7), control: pt(232.5, 92))
                    base.closeSubpath()
                    return base
                }(), inner: {
                    var inner = Path()
                    inner.move(to: pt(228.8, 93))
                    inner.addQuadCurve(to: pt(225.9, 96), control: pt(228, 95))
                    inner.addQuadCurve(to: pt(221.7, 96.3), control: pt(223.7, 97))
                    inner.addQuadCurve(to: pt(218, 94.9), control: pt(219.6, 95.7))
                    inner.addQuadCurve(to: pt(214.5, 92.5), control: pt(216.5, 94))
                    inner.addQuadCurve(to: pt(214.5, 89.3), control: pt(212.6, 90.9))
                    inner.addQuadCurve(to: pt(217.7, 86), control: pt(216.4, 87.8))
                    inner.addQuadCurve(to: pt(221.5, 84.1), control: pt(219, 84.3))
                    inner.addQuadCurve(to: pt(225.2, 85.8), control: pt(224.1, 83.8))
                    inner.addQuadCurve(to: pt(227.9, 89.4), control: pt(226.2, 87.9))
                    inner.addQuadCurve(to: pt(228.8, 93), control: pt(229.5, 90.9))
                    inner.closeSubpath()
                    return inner
                }()),
            ],
            lines: path
        )
    }()

    static let study: InkScene = {
        var path = Path()
        // The table.
        path.move(to: pt(30, 230))
        path.addCurve(to: pt(370, 229), control1: pt(130, 228), control2: pt(280, 231))
        // Three books in a pile, each with its spine and a line on the cover.
        path.move(to: pt(82, 182))
        path.addLine(to: pt(302, 178))
        path.addCurve(to: pt(302, 216), control1: pt(312, 178), control2: pt(314, 216))
        path.addLine(to: pt(84, 218))
        path.closeSubpath()
        path.move(to: pt(96, 181))
        path.addCurve(to: pt(96, 217), control1: pt(92, 192), control2: pt(92, 206))
        path.move(to: pt(110, 196))
        path.addLine(to: pt(280, 194))
        path.move(to: pt(98, 144))
        path.addLine(to: pt(292, 140))
        path.addCurve(to: pt(292, 177), control1: pt(302, 140), control2: pt(304, 176))
        path.addLine(to: pt(100, 180))
        path.closeSubpath()
        path.move(to: pt(276, 141))
        path.addCurve(to: pt(276, 177), control1: pt(272, 152), control2: pt(272, 166))
        path.move(to: pt(118, 160))
        path.addLine(to: pt(250, 158))
        path.move(to: pt(114, 106))
        path.addLine(to: pt(278, 102))
        path.addCurve(to: pt(278, 137), control1: pt(288, 102), control2: pt(290, 136))
        path.addLine(to: pt(116, 140))
        path.closeSubpath()
        path.move(to: pt(128, 105))
        path.addCurve(to: pt(128, 139), control1: pt(124, 116), control2: pt(124, 128))
        // A bookmark in the top book.
        path.move(to: pt(220, 104))
        path.addLine(to: pt(220, 84))
        path.addLine(to: pt(230, 92))
        path.addLine(to: pt(240, 84))
        path.addLine(to: pt(240, 103))
        // Two short strokes from the pile down to the table.
        path.move(to: pt(150, 230))
        path.addLine(to: pt(150, 218))
        path.move(to: pt(260, 230))
        path.addLine(to: pt(260, 216))
        // Reading glasses on top.
        path.addEllipse(in: CGRect(x: 155, y: 69, width: 26, height: 26))
        path.addEllipse(in: CGRect(x: 187, y: 69, width: 26, height: 26))
        path.move(to: pt(181, 80))
        path.addCurve(to: pt(187, 80), control1: pt(184, 76), control2: pt(188, 76))
        path.move(to: pt(155, 80))
        path.addLine(to: pt(144, 76))
        path.move(to: pt(213, 80))
        path.addLine(to: pt(224, 76))
        // A clock on the wall.
        path.addEllipse(in: CGRect(x: 298, y: 44, width: 44, height: 44))
        path.move(to: pt(320, 52))
        path.addLine(to: pt(320, 66))
        path.addLine(to: pt(330, 72))

        return InkScene(
            grid: CGSize(width: 400, height: 280),
            patches: [
                Patch(paint: .peach, base: {
                    var base = Path()
                    base.move(to: pt(327.4, 210.8))
                    base.addQuadCurve(to: pt(304.2, 219.9), control: pt(320.6, 215.7))
                    base.addQuadCurve(to: pt(260.6, 226.2), control: pt(287.7, 224.1))
                    base.addQuadCurve(to: pt(204.8, 227.7), control: pt(233.6, 228.3))
                    base.addQuadCurve(to: pt(154.8, 224.2), control: pt(176, 227.2))
                    base.addQuadCurve(to: pt(120.7, 217.6), control: pt(133.5, 221.2))
                    base.addQuadCurve(to: pt(93.7, 210), control: pt(107.9, 214))
                    base.addQuadCurve(to: pt(83.1, 201.1), control: pt(79.5, 206))
                    base.addQuadCurve(to: pt(110.4, 193.6), control: pt(86.7, 196.3))
                    base.addQuadCurve(to: pt(157.2, 189.5), control: pt(134, 190.9))
                    base.addQuadCurve(to: pt(204.7, 187.6), control: pt(180.4, 188.2))
                    base.addQuadCurve(to: pt(257.2, 187.8), control: pt(229, 187.1))
                    base.addQuadCurve(to: pt(297.9, 192.8), control: pt(285.3, 188.4))
                    base.addQuadCurve(to: pt(322.4, 201.6), control: pt(310.5, 197.2))
                    base.addQuadCurve(to: pt(327.4, 210.8), control: pt(334.2, 206))
                    base.closeSubpath()
                    return base
                }(), inner: {
                    var inner = Path()
                    inner.move(to: pt(282.2, 207.6))
                    inner.addQuadCurve(to: pt(260.8, 213.7), control: pt(279.2, 211.2))
                    inner.addQuadCurve(to: pt(219.9, 215.2), control: pt(242.4, 216.2))
                    inner.addQuadCurve(to: pt(175.6, 212.9), control: pt(197.3, 214.2))
                    inner.addQuadCurve(to: pt(151.2, 207.7), control: pt(154, 211.5))
                    inner.addQuadCurve(to: pt(157.9, 201), control: pt(148.4, 204))
                    inner.addQuadCurve(to: pt(182.5, 196), control: pt(167.5, 198.1))
                    inner.addQuadCurve(to: pt(221.2, 192.2), control: pt(197.5, 193.9))
                    inner.addQuadCurve(to: pt(266.8, 193.2), control: pt(244.9, 190.6))
                    inner.addQuadCurve(to: pt(286.9, 199.8), control: pt(288.8, 195.7))
                    inner.addQuadCurve(to: pt(282.2, 207.6), control: pt(285.1, 204))
                    inner.closeSubpath()
                    return inner
                }()),
                Patch(paint: .sky, base: {
                    var base = Path()
                    base.move(to: pt(312.6, 170.9))
                    base.addQuadCurve(to: pt(295.2, 179.7), control: pt(310.9, 175.7))
                    base.addQuadCurve(to: pt(253.2, 183.7), control: pt(279.5, 183.7))
                    base.addQuadCurve(to: pt(204.3, 185), control: pt(226.9, 183.6))
                    base.addQuadCurve(to: pt(165.3, 183.1), control: pt(181.8, 186.4))
                    base.addQuadCurve(to: pt(130.5, 177.2), control: pt(148.7, 179.8))
                    base.addQuadCurve(to: pt(106.2, 170.3), control: pt(112.4, 174.7))
                    base.addQuadCurve(to: pt(102.1, 161.3), control: pt(100.1, 166))
                    base.addQuadCurve(to: pt(118, 152.4), control: pt(104.2, 156.6))
                    base.addQuadCurve(to: pt(157.4, 147.4), control: pt(131.9, 148.1))
                    base.addQuadCurve(to: pt(204.9, 147.5), control: pt(183, 146.6))
                    base.addQuadCurve(to: pt(248.3, 149.5), control: pt(226.8, 148.5))
                    base.addQuadCurve(to: pt(279.7, 154.4), control: pt(269.7, 150.6))
                    base.addQuadCurve(to: pt(302, 162.1), control: pt(289.7, 158.2))
                    base.addQuadCurve(to: pt(312.6, 170.9), control: pt(314.4, 166))
                    base.closeSubpath()
                    return base
                }(), inner: {
                    var inner = Path()
                    inner.move(to: pt(279.4, 167.4))
                    inner.addQuadCurve(to: pt(255, 173.1), control: pt(271.1, 170.9))
                    inner.addQuadCurve(to: pt(218.7, 175.2), control: pt(238.9, 175.3))
                    inner.addQuadCurve(to: pt(179.5, 173.3), control: pt(198.5, 175.1))
                    inner.addQuadCurve(to: pt(159.2, 167.8), control: pt(160.4, 171.6))
                    inner.addQuadCurve(to: pt(159.2, 160.2), control: pt(157.9, 164))
                    inner.addQuadCurve(to: pt(181.6, 155.8), control: pt(160.6, 156.4))
                    inner.addQuadCurve(to: pt(219.7, 154.6), control: pt(202.7, 155.3))
                    inner.addQuadCurve(to: pt(254.1, 155.5), control: pt(236.6, 153.9))
                    inner.addQuadCurve(to: pt(279.6, 160.5), control: pt(271.6, 157.1))
                    inner.addQuadCurve(to: pt(279.4, 167.4), control: pt(287.6, 164))
                    inner.closeSubpath()
                    return inner
                }()),
                Patch(paint: .sage, base: {
                    var base = Path()
                    base.move(to: pt(290.2, 130.2))
                    base.addQuadCurve(to: pt(275.6, 136.7), control: pt(292.9, 134.4))
                    base.addQuadCurve(to: pt(241.3, 140.6), control: pt(258.4, 139.1))
                    base.addQuadCurve(to: pt(204.6, 143.3), control: pt(224.3, 142.1))
                    base.addQuadCurve(to: pt(168.1, 142.1), control: pt(185, 144.4))
                    base.addQuadCurve(to: pt(143.5, 136.3), control: pt(151.2, 139.8))
                    base.addQuadCurve(to: pt(122, 129.4), control: pt(135.9, 132.7))
                    base.addQuadCurve(to: pt(112.3, 121.7), control: pt(108.1, 126))
                    base.addQuadCurve(to: pt(129.5, 113.7), control: pt(116.5, 117.4))
                    base.addQuadCurve(to: pt(162.9, 108.1), control: pt(142.4, 110.1))
                    base.addQuadCurve(to: pt(205.3, 106.8), control: pt(183.3, 106.1))
                    base.addQuadCurve(to: pt(248.8, 108.6), control: pt(227.2, 107.4))
                    base.addQuadCurve(to: pt(272.6, 114.6), control: pt(270.4, 109.9))
                    base.addQuadCurve(to: pt(281.1, 122.7), control: pt(274.8, 119.4))
                    base.addQuadCurve(to: pt(290.2, 130.2), control: pt(287.4, 126))
                    base.closeSubpath()
                    return base
                }(), inner: {
                    var inner = Path()
                    inner.move(to: pt(271.5, 127.4))
                    inner.addQuadCurve(to: pt(249.8, 132.9), control: pt(264, 130.6))
                    inner.addQuadCurve(to: pt(216.1, 135.5), control: pt(235.7, 135.1))
                    inner.addQuadCurve(to: pt(188.7, 132.5), control: pt(196.5, 135.9))
                    inner.addQuadCurve(to: pt(175.4, 126.6), control: pt(180.9, 129.1))
                    inner.addQuadCurve(to: pt(175, 121.7), control: pt(169.9, 124.2))
                    inner.addQuadCurve(to: pt(191.3, 117.6), control: pt(180, 119.2))
                    inner.addQuadCurve(to: pt(216.7, 116), control: pt(202.5, 116))
                    inner.addQuadCurve(to: pt(241.5, 117.7), control: pt(230.9, 116.1))
                    inner.addQuadCurve(to: pt(265.6, 121.8), control: pt(252.2, 119.4))
                    inner.addQuadCurve(to: pt(271.5, 127.4), control: pt(279, 124.2))
                    inner.closeSubpath()
                    return inner
                }()),
                Patch(paint: .honey, base: {
                    var base = Path()
                    base.move(to: pt(356.8, 76.4))
                    base.addQuadCurve(to: pt(350.7, 85.6), control: pt(356.8, 82.9))
                    base.addQuadCurve(to: pt(339.9, 90.4), control: pt(344.6, 88.3))
                    base.addQuadCurve(to: pt(329.9, 92.7), control: pt(335.1, 92.4))
                    base.addQuadCurve(to: pt(318.8, 92.2), control: pt(324.8, 92.9))
                    base.addQuadCurve(to: pt(310.7, 85.9), control: pt(312.9, 91.5))
                    base.addQuadCurve(to: pt(306.4, 75.2), control: pt(308.5, 80.4))
                    base.addQuadCurve(to: pt(303.6, 63.5), control: pt(304.4, 70))
                    base.addQuadCurve(to: pt(308.5, 53.6), control: pt(302.9, 56.9))
                    base.addQuadCurve(to: pt(319, 46.7), control: pt(314.2, 50.2))
                    base.addQuadCurve(to: pt(330.1, 42.8), control: pt(323.9, 43.2))
                    base.addQuadCurve(to: pt(341, 46.4), control: pt(336.3, 42.4))
                    base.addQuadCurve(to: pt(349.2, 54.7), control: pt(345.7, 50.3))
                    base.addQuadCurve(to: pt(354.8, 64.5), control: pt(352.8, 59))
                    base.addQuadCurve(to: pt(356.8, 76.4), control: pt(356.9, 70))
                    base.closeSubpath()
                    return base
                }(), inner: {
                    var inner = Path()
                    inner.move(to: pt(345.4, 71.3))
                    inner.addQuadCurve(to: pt(341.7, 79.4), control: pt(344.6, 75.2))
                    inner.addQuadCurve(to: pt(332.9, 84.2), control: pt(338.8, 83.7))
                    inner.addQuadCurve(to: pt(324.6, 79.8), control: pt(327.1, 84.7))
                    inner.addQuadCurve(to: pt(318, 71.2), control: pt(322.1, 74.9))
                    inner.addQuadCurve(to: pt(317, 63), control: pt(314, 67.4))
                    inner.addQuadCurve(to: pt(324.5, 57), control: pt(320, 58.5))
                    inner.addQuadCurve(to: pt(333.2, 55.2), control: pt(329, 55.4))
                    inner.addQuadCurve(to: pt(342.1, 56.5), control: pt(337.5, 54.9))
                    inner.addQuadCurve(to: pt(346.4, 62.8), control: pt(346.8, 58.1))
                    inner.addQuadCurve(to: pt(345.4, 71.3), control: pt(346.1, 67.4))
                    inner.closeSubpath()
                    return inner
                }()),
            ],
            lines: path
        )
    }()
}

private func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
    CGPoint(x: x, y: y)
}

/// A turn of `degrees` (to the right when positive, as on screen) about `center`.
private func rotation(_ degrees: CGFloat, about center: CGPoint) -> CGAffineTransform {
    CGAffineTransform(translationX: center.x, y: center.y)
        .rotated(by: degrees * .pi / 180)
        .translatedBy(x: -center.x, y: -center.y)
}
