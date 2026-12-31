#if os(iOS)
import JotfolkCore
import JotfolkDesign
import SwiftUI
import UIKit

/// Draws a document's text and all that goes with it: the panels under code and notes, the marks of
/// the lists in the margin, tables, pictures, and what's found.
final class PaperLayoutManager: NSLayoutManager {
    nonisolated(unsafe) weak var galley: PaperGalley?
    /// Places in the text, each the start of a sheet when it's seen without sheets.
    @MainActor var turns: [Int] = []
    /// What's being looked for, and the one it's on.
    @MainActor var found: [NSRange] = []
    @MainActor var current: NSRange?
    /// Lines whose words an agent is about to write: how many of their letters are seen.
    @MainActor var covered: [UUID: Int] = [:]
    /// A box that's being ticked is drawn by the one who animates it.
    @MainActor var ticking: UUID?

    nonisolated override func drawBackground(forGlyphRange glyphs: NSRange, at origin: CGPoint) {
        MainActor.assumeIsolated {
            guard let galley, let context = UIGraphicsGetCurrentContext(), !galley.lines.isEmpty else { return }
            let seen = seen(glyphs, galley)
            panels(seen, origin, galley, context)
            marks(glyphs, origin, galley, context)
            if !galley.ink.isPaper { turns(seen, origin, galley, context) }
        }
        super.drawBackground(forGlyphRange: glyphs, at: origin)
    }

    nonisolated override func drawGlyphs(forGlyphRange glyphs: NSRange, at origin: CGPoint) {
        let covers = MainActor.assumeIsolated { self.covers(glyphs) }
        if covers.isEmpty { super.drawGlyphs(forGlyphRange: glyphs, at: origin) } else {
            for part in covers where part.length > 0 { super.drawGlyphs(forGlyphRange: part, at: origin) }
        }
        MainActor.assumeIsolated {
            guard let galley, let context = UIGraphicsGetCurrentContext(), !galley.lines.isEmpty else { return }
            for index in seen(glyphs, galley) {
                let line = galley.lines[index]
                if line.object != nil { thing(index, origin, galley, context) } else if line.isList, covered[line.id] != 0 { marker(index, origin, galley, context) }
            }
        }
    }

    /// The lines of a stretch of glyphs.
    @MainActor private func seen(_ glyphs: NSRange, _ galley: PaperGalley) -> ClosedRange<Int> {
        let characters = characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let first = galley.line(at: characters.location)
        return first...max(first, galley.line(at: max(NSMaxRange(characters) - 1, characters.location)))
    }

    /// The parts of a stretch that show, when some of it is still to be written.
    @MainActor private func covers(_ glyphs: NSRange) -> [NSRange] {
        guard !covered.isEmpty, let galley else { return [] }
        var parts: [NSRange] = [], at = glyphs.location
        for index in seen(glyphs, galley) {
            guard let shown = covered[galley.lines[index].id] else { continue }
            let range = galley.range(of: index)
            let hidden = NSIntersectionRange(glyphRange(forCharacterRange: NSRange(location: range.location + min(shown, range.length), length: max(range.length - shown, 0)), actualCharacterRange: nil), glyphs)
            guard hidden.length > 0 else { continue }
            parts.append(NSRange(location: at, length: max(hidden.location - at, 0)))
            at = NSMaxRange(hidden)
        }
        guard !parts.isEmpty else { return [] }
        parts.append(NSRange(location: at, length: max(NSMaxRange(glyphs) - at, 0)))
        // Nothing of it shows: said with one empty part, since none would mean all of it.
        return parts
    }

    /// The color behind marked words hugs them, instead of filling all the space between lines.
    nonisolated override func fillBackgroundRectArray(_ rects: UnsafePointer<CGRect>, count: Int, forCharacterRange range: NSRange, color: UIColor) {
        guard let context = UIGraphicsGetCurrentContext(), range.length > 0, let font = textStorage?.attribute(.font, at: range.location, effectiveRange: nil) as? UIFont else {
            return super.fillBackgroundRectArray(rects, count: count, forCharacterRange: range, color: color)
        }
        context.setFillColor(color.cgColor)
        for rect in UnsafeBufferPointer(start: rects, count: count) {
            let height = min(font.lineHeight * 1.08, rect.height)
            context.fill(CGRect(x: rect.minX, y: rect.maxY - height, width: rect.width, height: height))
        }
    }

    // MARK: - Under the words

    /// One panel for the lines of code, or of a note, that follow each other; on each sheet its own.
    @MainActor private func panels(_ seen: ClosedRange<Int>, _ origin: CGPoint, _ galley: PaperGalley, _ context: CGContext) {
        let lines = galley.lines, ink = galley.ink
        var index = seen.lowerBound
        while index <= seen.upperBound {
            guard lines[index].hasPanel else { index += 1; continue }
            var first = index, last = index
            while first > 0, lines[first - 1].hasPanel, lines[first - 1].type == lines[index].type { first -= 1 }
            while last + 1 < lines.count, lines[last + 1].hasPanel, lines[last + 1].type == lines[index].type { last += 1 }
            var parts: [(page: Int, rect: CGRect)] = []
            // Only what's near is measured: a long piece of code is taller than the screen.
            let from = max(first, seen.lowerBound - 1), to = min(last, seen.upperBound + 1)
            for one in from...to {
                let glyphs = glyphRange(forCharacterRange: NSRange(location: galley.starts[one], length: galley.range(of: one).length + 1), actualCharacterRange: nil)
                enumerateLineFragments(forGlyphRange: glyphs) { rect, _, _, _, _ in
                    let page = galley.page(at: rect.minY)
                    if let known = parts.last, known.page == page { parts[parts.count - 1].rect = known.rect.union(rect) } else { parts.append((page, rect)) }
                }
            }
            let left = ink.insets(lines[index]).left - max(ink.space(ink.style(lines[index].role).inset), ink.space(8))
            let pad = ink.panelPad, radius = ink.space(5)
            context.setFillColor(ink.panel.cgColor)
            for (place, part) in parts.enumerated() {
                var rect = CGRect(x: left, y: part.rect.minY - pad, width: ink.width - left + (left < 0 ? -left : 0), height: part.rect.height + pad * 2)
                // More of it above or below, out of sight: no round corners there.
                if place == 0, from > first { rect.origin.y -= 200; rect.size.height += 200 }
                if place == parts.count - 1, to < last { rect.size.height += 200 }
                context.addPath(UIBezierPath(roundedRect: rect.offsetBy(dx: origin.x, dy: origin.y), cornerRadius: radius).cgPath)
                context.fillPath()
            }
            index = last + 1
        }
    }

    @MainActor private func marks(_ glyphs: NSRange, _ origin: CGPoint, _ galley: PaperGalley, _ context: CGContext) {
        guard !found.isEmpty, let container = textContainers.first else { return }
        let characters = characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        for range in found where NSIntersectionRange(range, characters).length > 0 {
            let accent = galley.ink.color(Theme.accent).withAlphaComponent(range == current ? 0.42 : 0.16)
            enumerateEnclosingRects(forGlyphRange: glyphRange(forCharacterRange: range, actualCharacterRange: nil), withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container) { rect, _ in
                context.setFillColor(accent.cgColor)
                context.addPath(UIBezierPath(roundedRect: rect.offsetBy(dx: origin.x, dy: origin.y).insetBy(dx: -1, dy: 0), cornerRadius: Theme.Radius.mark).cgPath)
                context.fillPath()
            }
        }
    }

    /// Across the screen, a fine dashed line where a new sheet begins.
    @MainActor private func turns(_ seen: ClosedRange<Int>, _ origin: CGPoint, _ galley: PaperGalley, _ context: CGContext) {
        let from = galley.starts[seen.lowerBound], to = galley.starts[seen.upperBound] + galley.range(of: seen.upperBound).length
        for turn in turns where turn >= from && turn <= to {
            let index = galley.line(at: turn), glyph = glyphIndexForCharacter(at: turn)
            var y = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
            if turn == galley.starts[index] { y -= galley.lead(index) / 2 }
            context.saveGState()
            context.setStrokeColor(galley.ink.quiet.withAlphaComponent(0.35).cgColor)
            context.setLineWidth(0.75)
            context.setLineDash(phase: 0, lengths: [3, 4])
            context.move(to: CGPoint(x: origin.x, y: origin.y + y))
            context.addLine(to: CGPoint(x: origin.x + galley.ink.width, y: origin.y + y))
            context.strokePath()
            context.restoreGState()
        }
    }

    // MARK: - Beside the words, and instead of them

    /// Where a line's bullet, number or box goes: in the margin its words leave, level with them.
    @MainActor func markerFrame(_ index: Int, _ galley: PaperGalley) -> CGRect? {
        let line = galley.lines[index]
        guard line.isList, galley.starts[index] < galley.storage.length else { return nil }
        let glyph = glyphIndexForCharacter(at: galley.starts[index])
        guard textContainer(forGlyphAt: glyph, effectiveRange: nil, withoutAdditionalLayout: true) != nil else { return nil }
        let row = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil), at = location(forGlyphAt: glyph)
        let ink = galley.ink, font = ink.font(of: ink.style(of: line)), side = font.pointSize * 0.98, gap = ink.space(ink.bodySize * 0.55)
        let middle = row.minY + at.y - font.capHeight / 2
        let x = Self.isRightToLeft(line.text) ? row.maxX - galley.ink.insets(line).left + gap : row.minX + at.x - gap - side
        return CGRect(x: x, y: middle - side / 2, width: side, height: side)
    }

    @MainActor private func marker(_ index: Int, _ origin: CGPoint, _ galley: PaperGalley, _ context: CGContext) {
        guard let frame = markerFrame(index, galley)?.offsetBy(dx: origin.x, dy: origin.y) else { return }
        let line = galley.lines[index], ink = galley.ink, style = ink.style(of: line), font = ink.font(of: style), color = ink.color(style.color)
        let isMirrored = Self.isRightToLeft(line.text)
        switch line.type {
        case .numbered:
            let words = NSAttributedString(string: "\(galley.numbers[index] ?? 1).", attributes: [.font: font, .foregroundColor: color]), width = ceil(words.size().width)
            words.draw(at: CGPoint(x: isMirrored ? frame.minX : frame.maxX - width, y: frame.midY + font.capHeight / 2 - font.ascender))
        case .todo:
            guard ticking != line.id else { return }
            Self.box(frame, isChecked: line.isChecked, ink, context)
        default:
            // Filled and hollow by turns, as each goes further in.
            let side = font.pointSize * 0.34, dot = CGRect(x: isMirrored ? frame.minX + side * 0.4 : frame.maxX - side * 1.4, y: frame.midY + font.capHeight / 2 - font.xHeight / 2 - side / 2, width: side, height: side)
            if line.indent.isMultiple(of: 2) {
                context.setFillColor(color.cgColor)
                context.fillEllipse(in: dot)
            } else {
                context.setStrokeColor(color.cgColor)
                context.setLineWidth(max(0.7, side * 0.18))
                context.strokeEllipse(in: dot.insetBy(dx: side * 0.09, dy: side * 0.09))
            }
        }
    }

    /// A to-do's box, ticked or not.
    @MainActor static func box(_ frame: CGRect, isChecked: Bool, _ ink: PaperInk, _ context: CGContext) {
        let line = max(0.8, frame.width * 0.09), path = UIBezierPath(roundedRect: frame.insetBy(dx: line / 2, dy: line / 2), cornerRadius: frame.width * 0.26).cgPath
        context.addPath(path)
        guard isChecked else {
            context.setStrokeColor(ink.quiet.cgColor)
            context.setLineWidth(line)
            context.strokePath()
            return
        }
        context.setFillColor(ink.color(Theme.accent).cgColor)
        context.fillPath()
        context.addPath(tick(in: frame))
        context.setStrokeColor(UIColor.white.cgColor)
        context.setLineWidth(frame.width * 0.12)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.strokePath()
    }

    static func tick(in frame: CGRect) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: frame.minX + frame.width * 0.27, y: frame.minY + frame.height * 0.52))
        path.addLine(to: CGPoint(x: frame.minX + frame.width * 0.43, y: frame.minY + frame.height * 0.68))
        path.addLine(to: CGPoint(x: frame.minX + frame.width * 0.73, y: frame.minY + frame.height * 0.34))
        return path
    }

    @MainActor private func thing(_ index: Int, _ origin: CGPoint, _ galley: PaperGalley, _ context: CGContext) {
        guard let plan = galley.plan(of: galley.lines[index].id) else { return }
        let top = lineFragmentRect(forGlyphAt: glyphIndexForCharacter(at: galley.starts[index]), effectiveRange: nil).minY
        let figure = galley.figure(index), clip = context.boundingBoxOfClipPath
        for y in plan.again {
            let rect = CGRect(x: origin.x, y: origin.y + top + y, width: galley.ink.width, height: figure.heights[0])
            if rect.insetBy(dx: -2, dy: -2).intersects(clip) { figure.draw(0, in: rect, context) }
        }
        for (row, y) in plan.tops.enumerated() where row < figure.heights.count {
            let rect = CGRect(x: origin.x, y: origin.y + top + y, width: galley.ink.width, height: figure.heights[row])
            if rect.insetBy(dx: -2, dy: -2).intersects(clip) { figure.draw(row, in: rect, context) }
        }
    }

    /// Whether a line is read from the right: it is if its first letter is.
    static func isRightToLeft(_ text: String) -> Bool {
        for scalar in text.unicodeScalars.prefix(40) {
            switch scalar.value {
            case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF: return true
            case 0x41...0x5A, 0x61...0x7A, 0xC0...0x024F, 0x0370...0x058F, 0x0900...0xFAFF: return false
            default: continue
            }
        }
        return false
    }
}
#endif
