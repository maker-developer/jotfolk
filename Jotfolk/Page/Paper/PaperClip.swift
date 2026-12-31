#if os(iOS)
import JotfolkCore
import UIKit
import UniformTypeIdentifiers

/// What goes to the pasteboard and what comes from it. It leaves in several ways, for each app to take the
/// best it knows; it comes in with what it is (a heading, a list, a table, bold) and takes this
/// document's look, not the one it had.
@MainActor
enum PaperClip {
    static let ours = "com.jotfolk.paper"

    /// Something this document's own way, whole.
    private struct Piece: Codable {
        var type: BlockType, text: String, rich: RichText, indent: Int, isChecked: Bool, look: ParagraphLook
        var table: TableContent?, formula: String?, photo: PaperPhoto?, bytes: Data?, stills: [PaperStill]?
    }

    static var hasSomething: Bool {
        let board = UIPasteboard.general
        return board.hasStrings || board.hasImages || board.contains(pasteboardTypes: [ours, UTType.html.identifier, UTType.rtf.identifier, UTType.flatRTFD.identifier])
    }

    static func put(_ lines: [PaperLine], _ setup: PaperSetup, _ pictures: PaperPictures) {
        guard !lines.isEmpty else { return }
        let pieces = lines.map { line in
            var piece = Piece(type: line.type, text: line.text, rich: line.rich, indent: line.indent, isChecked: line.isChecked, look: line.look)
            switch line.object {
            case .table(let table): piece.table = table
            case .formula(let source): piece.formula = source
            case .picture(let photo): piece.photo = photo; piece.bytes = pictures.bytes(photo.key); piece.type = .image
            case .sheets(let stills): piece.stills = stills
            case .rule, .contents: break
            case nil: if line.isFixed { piece.type = .paragraph }
            }
            return piece
        }
        var item: [String: Any] = [UTType.utf8PlainText.identifier: plain(lines)]
        item[UTType.html.identifier] = PaperHTML.html(lines) { pictures.bytes($0) }
        if let data = try? JSONEncoder().encode(pieces) { item[ours] = data }
        let ink = PaperInk(sheets: setup, scale: 1), words = NSMutableAttributedString()
        for line in lines where line.object == nil { words.append(ink.text(line) { _ in NSTextAttachment() }) }
        for key in [NSAttributedString.Key.jotMarks, .paperStamp] { words.removeAttribute(key, range: NSRange(location: 0, length: words.length)) }
        // Only words: other apps look at this one first, and would lose the tables and the pictures.
        if lines.allSatisfy({ $0.object == nil && !$0.isList }), words.length > 0,
           let rtf = try? words.data(from: NSRange(location: 0, length: words.length - 1), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]) { item[UTType.rtf.identifier] = rtf }
        if lines.count == 1, case .picture(let photo) = lines[0].object, let bytes = pictures.bytes(photo.key) { item[bytes.first == 0x89 ? UTType.png.identifier : UTType.jpeg.identifier] = bytes }
        UIPasteboard.general.items = [item]
    }

    static func plain(_ lines: [PaperLine]) -> String {
        let numbers = BlockEditing.listNumbers(lines.map { BlockEditing.Shape($0.isList ? $0.type : .paragraph, indent: $0.indent) })
        return lines.enumerated().map { index, line in
            let lead = String(repeating: "\t", count: line.isList ? line.indent : 0)
            switch line.object {
            case .table(let table): return table.rows.map { $0.joined(separator: "\t") }.joined(separator: "\n")
            case .sheets(let stills): return stills.flatMap(\.table.rows).map { $0.joined(separator: "\t") }.joined(separator: "\n")
            case .formula(let source): return source
            case .picture(let photo): return photo.words
            case .rule: return "———"
            case .contents: return ""
            case nil:
                switch line.type {
                case .bulleted, .toggle: return lead + "• " + line.text
                case .numbered: return lead + "\(numbers[index] ?? 1). " + line.text
                case .todo: return lead + (line.isChecked ? "☑ " : "☐ ") + line.text
                default: return line.text
                }
            }
        }.joined(separator: "\n")
    }

    static func take(_ pictures: PaperPictures) -> [PaperLine] {
        let board = UIPasteboard.general
        if let data = board.data(forPasteboardType: ours), let pieces = try? JSONDecoder().decode([Piece].self, from: data) {
            return pieces.map { piece in
                var line = PaperLine(type: piece.type, text: piece.text, rich: piece.rich, indent: piece.indent, isChecked: piece.isChecked, look: piece.look)
                if let table = piece.table { line.object = .table(table) } else if let formula = piece.formula { line.object = .formula(formula) } else if let stills = piece.stills {
                    // A copy of a spreadsheet is a table: there's no other spreadsheet behind it.
                    line = .thing(.table(stills.first?.table ?? .empty()))
                } else if var photo = piece.photo {
                    if let bytes = piece.bytes { photo.key = pictures.keep(bytes) }
                    line.object = .picture(photo)
                } else if piece.type == .divider { line.object = .rule } else if piece.type == .tableOfContents { line.object = .contents }
                return line
            }
        }
        if board.hasImages, !board.hasStrings, let image = board.image, let data = ImageData.prepared(image) { return [photo(data, pictures)].compactMap { $0 } }
        if let data = board.data(forPasteboardType: UTType.html.identifier), let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) {
            let lines = PaperHTML.lines(html) { photo($0, pictures) }
            if !lines.isEmpty { return joinedEnd(lines, board.string) }
        }
        for (type, kind) in [(UTType.flatRTFD, NSAttributedString.DocumentType.rtfd), (UTType.rtf, .rtf)] {
            if let data = board.data(forPasteboardType: type.identifier), let words = try? NSAttributedString(data: data, options: [.documentType: kind], documentAttributes: nil), words.length > 0 {
                return lines(of: words, pictures)
            }
        }
        if let text = board.string { return lines(ofPlain: text) }
        if let image = board.image, let data = ImageData.prepared(image) { return [photo(data, pictures)].compactMap { $0 } }
        return []
    }

    /// One paragraph that's only a piece of one keeps the space it was copied with.
    private static func joinedEnd(_ lines: [PaperLine], _ plain: String?) -> [PaperLine] {
        guard lines.count == 1, var line = lines.first, line.isWords, let plain, !plain.contains("\n"), plain.trimmingCharacters(in: .whitespaces) == line.text else { return lines }
        if plain.hasSuffix(" ") { line.text += " " }
        if plain.hasPrefix(" ") { line = PaperLine.words(line.type, " ").joined(line) }
        return [line]
    }

    static func photo(_ data: Data, _ pictures: PaperPictures) -> PaperLine? {
        guard let small = data.count > 3_000_000 ? ImageData.prepared(data) : data, let size = PaperPictures.pixels(small) else { return nil }
        return .thing(.picture(PaperPhoto(key: pictures.keep(small), width: size.width, height: size.height)))
    }

    // MARK: - Plain and rich text

    /// Plain text as paragraphs, and Markdown as what it stands for.
    static func lines(ofPlain text: String) -> [PaperLine] {
        let text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if text.contains("\n") || text.hasPrefix("#"), MarkdownBlocks.containsMarkdown(text) || text.contains("\n|") || text.hasPrefix("|") {
            return MarkdownBlocks.lines(text, exactHeadings: true).map { line in
                if line.type == .table, let table = TableContent(markdown: line.text) { return .thing(.table(table)) }
                let type: BlockType = line.type.hasText ? line.type : .paragraph
                return PaperLine(type: type, text: line.text, rich: line.rich, indent: line.indent, isChecked: line.isChecked)
            }
        }
        // An empty row between paragraphs is the space they already have.
        var rows = text.components(separatedBy: "\n")
        while rows.count > 1, rows.last?.isEmpty == true { rows.removeLast() }
        if rows.count > 1 { rows = rows.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
        // Columns from a spreadsheet.
        if rows.count > 1, rows.allSatisfy({ $0.contains("\t") }) {
            let cells = rows.map { $0.components(separatedBy: "\t") }
            if Set(cells.map(\.count)).count == 1 { return [.thing(.table(TableContent(rows: cells)))] }
        }
        return rows.map { .words(.paragraph, $0) }
    }

    /// Rich text for what it is: what's larger than the rest is a heading, what has a mark before it an item.
    static func lines(of words: NSAttributedString, _ pictures: PaperPictures) -> [PaperLine] {
        var sizes: [CGFloat: Int] = [:]
        words.enumerateAttribute(.font, in: NSRange(location: 0, length: words.length)) { value, range, _ in if let font = value as? UIFont { sizes[font.pointSize, default: 0] += range.length } }
        let body = sizes.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? 12, string = words.string as NSString
        var lines: [PaperLine] = [], at = 0
        while at < string.length {
            let whole = string.paragraphRange(for: NSRange(location: at, length: 0))
            at = NSMaxRange(whole)
            var range = whole
            while range.length > 0, let last = Unicode.Scalar(string.character(at: NSMaxRange(range) - 1)), CharacterSet.whitespacesAndNewlines.contains(last) { range.length -= 1 }
            guard range.length > 0 else { continue }
            var line = PaperLine(), units: [TextMarks] = [], largest: CGFloat = 0
            let style = words.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle
            var photos: [PaperLine] = []
            words.enumerateAttributes(in: range) { look, stretch, _ in
                if let mark = look[.attachment] as? NSTextAttachment {
                    if let data = mark.contents ?? mark.fileWrapper?.regularFileContents ?? mark.image?.jpegData(compressionQuality: 0.85), let photo = photo(data, pictures) { photos.append(photo) }
                    return
                }
                let font = look[.font] as? UIFont, traits = font?.fontDescriptor.symbolicTraits ?? []
                largest = max(largest, font?.pointSize ?? body)
                var marks = TextMarks()
                if traits.contains(.traitBold) { marks.insert(.bold) }
                if traits.contains(.traitItalic) { marks.insert(.italic) }
                if (look[.underlineStyle] as? Int ?? 0) != 0, look[.link] == nil { marks.insert(.underline) }
                if (look[.strikethroughStyle] as? Int ?? 0) != 0 { marks.insert(.strikethrough) }
                if let raised = look[.baselineOffset] as? CGFloat, raised != 0 { marks.insert(raised > 0 ? .superscript : .subscript) }
                line.text += string.substring(with: stretch).replacingOccurrences(of: "\u{2028}", with: "\n")
                units += Array(repeating: marks, count: stretch.length)
            }
            if let mark = line.text.range(of: #"^\t*([•◦▪∙·●○■\-–—*]|\d{1,3}[.)]|[a-z][.)])[\t ]\s*"#, options: .regularExpression), style?.textLists.isEmpty == false || line.text[mark].contains("\t") {
                let sign = line.text[mark], isNumber = sign.contains(where: \.isNumber) || sign.contains(")") || sign.contains(".")
                units.removeFirst(sign.utf16.count)
                line.text.removeSubrange(mark)
                line.type = isNumber ? .numbered : .bulleted
                line.indent = min(max((style?.textLists.count ?? 1) - 1, 0), BlockEditing.maxIndent)
            } else if largest >= body * 1.12, line.text.utf16.count < 160 {
                line.type = largest >= body * 1.6 ? .heading1 : largest >= body * 1.25 ? .heading2 : .heading3
                units = units.map { $0.subtracting(.bold) }
            }
            line.rich = RichText(perUnit: units)
            line.look.align = switch style?.alignment { case .center: .center; case .right: .right; case .justified: .justify; default: nil }
            if !line.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { lines.append(line) }
            lines += photos
        }
        return lines
    }

    static func parts(_ lines: [PaperLine], _ pictures: PaperPictures) -> [PaperPart] {
        lines.compactMap { line in
            switch line.object {
            case .table(let table): .table(table)
            case .rule: .rule
            case .contents: .contents
            case .formula(let source): .equation(source, nil)
            case .sheets(let stills): stills.first.map { .table($0.table) }
            case .picture(let photo):
                pictures.bytes(photo.key).map { .picture(PaperPicture(data: $0, mime: $0.first == 0x89 ? "image/png" : "image/jpeg", width: photo.width, height: photo.height, share: line.look.width, align: line.look.align ?? .center, words: photo.words)) }
            case nil: .paragraph(PaperParagraph(line.type, line.text, rich: line.rich, indent: line.indent, isChecked: line.isChecked, look: line.look))
            }
        }
    }
}
#endif
