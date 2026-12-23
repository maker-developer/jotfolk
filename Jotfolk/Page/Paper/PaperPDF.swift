#if os(iOS)
import JotfolkCore
import JotfolkDesign
import SwiftUI
import UIKit

/// A document laid on its sheets as a PDF, the same as on screen.
@MainActor
enum PaperPDF {
    static func data(_ document: PaperDocument) -> Data {
        let pictures = PaperPictures()
        let galley = PaperGalley(ink: PaperInk(sheets: document.setup, scale: 1), pictures: pictures)
        galley.isPrinting = true
        galley.set(PaperLine.lines(of: document, pictures))
        return data(galley, title: document.title)
    }

    /// Its letters stay letters, what points somewhere can be touched, and its headings are the file's
    /// own index.
    static func data(_ galley: PaperGalley, title: String) -> Data {
        galley.finish()
        galley.countHeadings()
        let setup = galley.ink.setup, paper = CGRect(x: 0, y: 0, width: setup.paper.width, height: setup.paper.height)
        let origin = CGPoint(x: setup.margins.left, y: setup.margins.top), pages = galley.pages
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: title, kCGPDFContextCreator as String: "Jotfolk"]
        let starts = galley.pageStarts(), links = links(galley)
        var data = Data()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            data = UIGraphicsPDFRenderer(bounds: paper, format: format).pdfData { renderer in
                let context = renderer.cgContext
                for page in 0..<pages {
                    renderer.beginPage()
                    context.saveGState()
                    context.clip(to: paper)
                    PaperMargin.draw(page, of: pages, galley.ink, in: paper)
                    let top = CGFloat(page) * galley.pitch, place = CGPoint(x: origin.x, y: origin.y - top)
                    let glyphs = galley.manager.glyphRange(forBoundingRectWithoutAdditionalLayout: CGRect(x: 0, y: top, width: galley.ink.width, height: galley.room), in: galley.container)
                    galley.manager.drawBackground(forGlyphRange: glyphs, at: place)
                    galley.manager.drawGlyphs(forGlyphRange: glyphs, at: place)
                    context.restoreGState()
                    for link in links where link.page == page { context.setURL(link.url as CFURL, for: link.rect.offsetBy(dx: place.x, dy: place.y).applying(context.ctm)) }
                    point(galley, page, place, context)
                }
                outline(galley, starts, context)
            }
        }
        return data
    }

    /// The rows of the table of contents lead to their headings.
    private static func point(_ galley: PaperGalley, _ page: Int, _ place: CGPoint, _ context: CGContext) {
        guard galley.lines.contains(where: { $0.object == .contents }) else { return }
        for (index, line) in galley.lines.enumerated() {
            if line.isHeading, galley.headingPage(line.id) == page {
                let frame = galley.frame(of: index)
                context.addDestination(line.id.uuidString as CFString, at: CGPoint(x: frame.minX + place.x, y: frame.minY + place.y).applying(context.ctm))
            } else if line.object == .contents, let plan = galley.plan(of: line.id), let figure = galley.figure(index) as? PaperContentsFigure {
                let frame = galley.frame(of: index)
                for (row, y) in plan.tops.enumerated() where galley.page(at: frame.minY + y) == page {
                    guard let heading = figure.heading(row) else { continue }
                    let rect = CGRect(x: place.x, y: place.y + frame.minY + y, width: frame.width, height: figure.heights[row])
                    context.setDestination(heading.id.uuidString as CFString, for: rect.applying(context.ctm))
                }
            }
        }
    }

    /// The addresses written in the text.
    private static func links(_ galley: PaperGalley) -> [(page: Int, rect: CGRect, url: URL)] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        var links: [(Int, CGRect, URL)] = []
        let text = galley.storage.string
        detector.enumerateMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length)) { match, _, _ in
            guard let match, let url = match.url else { return }
            let glyphs = galley.manager.glyphRange(forCharacterRange: match.range, actualCharacterRange: nil)
            galley.manager.enumerateEnclosingRects(forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: galley.container) { rect, _ in
                links.append((galley.page(at: rect.minY), rect, url))
            }
        }
        return links
    }

    /// The file's index: each heading, inside the one it's under.
    private static func outline(_ galley: PaperGalley, _ starts: [Int], _ context: CGContext) {
        final class Entry { var title: String, page: Int, level: Int, inside: [Entry] = []; init(_ title: String, _ page: Int, _ level: Int) { self.title = title; self.page = page; self.level = level } }
        let root = Entry("", 1, 0)
        var way = [root]
        for (index, line) in galley.lines.enumerated() where line.isHeading && !line.text.isEmpty {
            let level = line.type == .heading1 ? 1 : line.type == .heading2 ? 2 : 3
            let entry = Entry(line.text.replacingOccurrences(of: "\n", with: " "), galley.page(of: index) + 1, level)
            while way.count > 1, way[way.count - 1].level >= level { way.removeLast() }
            way[way.count - 1].inside.append(entry)
            way.append(entry)
        }
        guard !root.inside.isEmpty else { return }
        func said(_ entry: Entry) -> [String: Any] {
            var result: [String: Any] = [kCGPDFOutlineTitle as String: entry.title, kCGPDFOutlineDestination as String: entry.page]
            if !entry.inside.isEmpty { result[kCGPDFOutlineChildren as String] = entry.inside.map(said) }
            return result
        }
        CGPDFContextSetOutline(context, [kCGPDFOutlineChildren as String: root.inside.map(said)] as CFDictionary)
    }
}

/// What a sheet has outside its text: the header, the footer and its number.
@MainActor
enum PaperMargin {
    static func draw(_ page: Int, of pages: Int, _ ink: PaperInk, in paper: CGRect) {
        let setup = ink.setup, scale = ink.scale
        guard page > 0 || !setup.skipsFirst else { return }
        let font = ink.font(ink.style(.body).face, max(ink.bodySize - 2, 7) * scale), color = PaperInk.plain(0x676A71)
        func line(_ text: String, _ place: NSTextAlignment, _ middle: CGFloat, _ width: CGFloat) {
            guard !text.isEmpty else { return }
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = place
            paragraph.lineBreakMode = .byTruncatingTail
            let left = paper.minX + setup.margins.left * scale, room = paper.width - (setup.margins.left + setup.margins.right) * scale
            let x = place == .right ? left + room - width : place == .center ? left + (room - width) / 2 : left
            (text as NSString).draw(with: CGRect(x: x, y: paper.minY + middle - font.lineHeight / 2, width: width, height: font.lineHeight + 1),
                                    options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph], context: nil)
        }
        let room = paper.width - (setup.margins.left + setup.margins.right) * scale, number = setup.number == .none ? "" : String(page + 1)
        let top = setup.margins.top * scale / 2, foot = paper.height - setup.margins.bottom * scale / 2
        line(setup.header, .natural, top, setup.number == .headerRight ? room * 0.85 : room)
        line(setup.footer, .natural, foot, setup.number == .none ? room : setup.number == .footerRight ? room * 0.85 : room * 0.42)
        switch setup.number {
        case .none: break
        case .footerCenter: line(number, .center, foot, room * 0.16)
        case .footerRight: line(number, .right, foot, room * 0.15)
        case .headerRight: line(number, .right, top, room * 0.15)
        }
    }
}
#endif
