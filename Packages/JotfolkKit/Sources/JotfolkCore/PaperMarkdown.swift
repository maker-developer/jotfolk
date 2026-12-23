import Foundation

/// A document's words as an AI writes them: Markdown, with a few marks for what only paper has.
/// `#`, `##` and `###` are its headings; a line that is only `[toc]` lists them, `[page]` starts a
/// new sheet and `---` draws a rule; a line that begins with `{center}`, `{right}`, `{justify}`,
/// `{title}`, `{subtitle}` or `{caption}` is that.
public enum PaperMarkdown {
    public static func parts(_ text: String, as type: BlockType = .paragraph) -> [PaperPart] {
        var parts: [PaperPart] = []
        var chunk: [String] = []
        var breaks = false, isCode = false

        func add(_ part: PaperPart) {
            guard breaks else { parts.append(part); return }
            // The new sheet starts with whatever comes; what can't say so gets an empty line that does.
            if case .paragraph(var paragraph) = part {
                paragraph.look.breaksPage = true
                parts.append(.paragraph(paragraph))
            } else {
                parts.append(.paragraph(PaperParagraph(.paragraph, "", look: ParagraphLook(breaksPage: true))))
                parts.append(part)
            }
            breaks = false
        }
        func flush() {
            defer { chunk = [] }
            for line in MarkdownBlocks.lines(chunk.joined(separator: "\n"), as: type, exactHeadings: true) {
                if line.type == .table {
                    if let table = TableContent(markdown: line.text) { add(.table(table)) }
                    continue
                }
                var paragraph = PaperParagraph(line.type.hasText ? line.type : .paragraph, line.text, rich: line.rich, indent: line.indent, isChecked: line.isChecked)
                read(&paragraph)
                add(.paragraph(paragraph))
            }
        }
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") { isCode.toggle() }
            guard !isCode else { chunk.append(raw); continue }
            switch line.lowercased() {
            case "[toc]", "[contents]": flush(); add(.contents)
            case "[page]", "[pagebreak]", "\\pagebreak", "\\newpage": flush(); breaks = true
            case "---", "***", "___": flush(); add(.rule)
            case _ where line.hasPrefix("$$") && line.hasSuffix("$$") && line.count > 4:
                flush(); add(.equation(String(line.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespaces), nil))
            default: chunk.append(raw)
            }
        }
        flush()
        if breaks { parts.append(.paragraph(PaperParagraph(.paragraph, "", look: ParagraphLook(breaksPage: true)))) }
        return parts
    }

    /// Takes the marks at the start of a line and gives the paragraph what they say.
    static func read(_ paragraph: inout PaperParagraph) {
        while paragraph.text.hasPrefix("{"), let end = paragraph.text.firstIndex(of: "}") {
            switch paragraph.text[paragraph.text.index(after: paragraph.text.startIndex)..<end].lowercased() {
            case "center": paragraph.look.align = .center
            case "right": paragraph.look.align = .right
            case "left": paragraph.look.align = .left
            case "justify": paragraph.look.align = .justify
            case "title": paragraph.look.role = .title
            case "subtitle": paragraph.look.role = .subtitle
            case "caption": paragraph.look.role = .caption
            default: return
            }
            var from = paragraph.text.index(after: end)
            while from < paragraph.text.endIndex, paragraph.text[from] == " " { from = paragraph.text.index(after: from) }
            let cut = paragraph.text[..<from].utf16.count, length = paragraph.text.utf16.count
            paragraph.rich = paragraph.rich.slice(cut..<length)
            paragraph.text = String(paragraph.text[from...])
        }
        // The marks may come before the heading's own: "{center} ## Annex".
        if paragraph.type == .paragraph, let line = MarkdownBlocks.lines(paragraph.text, exactHeadings: true).first, [.heading1, .heading2, .heading3].contains(line.type) {
            paragraph.type = line.type
            paragraph.text = line.text
            paragraph.rich = line.rich
        }
    }
}

extension PaperParagraph {
    /// As `PaperMarkdown` would write it, for an AI to read.
    public var mark: String {
        var mark = look.role.map { "{\($0.rawValue)} " } ?? ""
        if let align = look.align { mark += "{\(align.rawValue)} " }
        return mark
    }
}

extension PaperDocument {
    /// Its words as Markdown, for an AI to read and to take elsewhere.
    public var markdown: String {
        let paragraphs = parts.compactMap { if case .paragraph(let one) = $0 { one } else { nil } }
        let numbers = BlockEditing.listNumbers(paragraphs.map { BlockEditing.Shape($0.type, indent: $0.indent) })
        var lines: [String] = [], index = 0, wasList = false
        for part in parts {
            var line = "", isList = false
            switch part {
            case .paragraph(let paragraph):
                defer { index += 1 }
                let pad = String(repeating: "  ", count: paragraph.indent), text = paragraph.text
                isList = [.bulleted, .numbered, .todo, .toggle].contains(paragraph.type)
                line = switch paragraph.type {
                case .heading1: "# " + text
                case .heading2: "## " + text
                case .heading3: "### " + text
                case .bulleted, .toggle: pad + "- " + text
                case .numbered: pad + "\(numbers[index] ?? 1). " + text
                case .todo: pad + "- [\(paragraph.isChecked ? "x" : " ")] " + text
                case .quote, .callout: "> " + text
                case .code: "```\n\(text)\n```"
                default: paragraph.look.role == .title ? "# " + text : text
                }
                if text.isEmpty { continue }
            case .table(let table): line = table.markdown
            case .picture(let picture): line = picture.words.isEmpty ? "[picture]" : "[picture: \(picture.words)]"
            case .rule: line = "---"
            case .contents: continue
            case .equation(let formula, _): line = "$$\(formula)$$"
            }
            if !(isList && wasList), !lines.isEmpty { lines.append("") }
            lines.append(line)
            wasList = isList
        }
        return lines.joined(separator: "\n")
    }
}
