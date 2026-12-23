#if os(iOS)
import JotfolkCore
import UIKit

/// Where an item's words are written: over it, in its own type, size and color, laid out by the
/// same lines that draw it, so nothing jumps when it opens or closes.
final class SlideField: UITextView, UITextViewDelegate {
    private let model: DeckModel
    private let lines: SlideLines
    private let words_: NSTextStorage
    private var style = SlideTextStyle(face: .helvetica, size: 24)
    private var palette = DeckTheme.paper.palette
    private var room = CGSize.zero
    /// The size the words have in the end: the slide's, made smaller when they don't fit.
    private var fitted = 1.0
    private var isRestyling = false
    private var isClosed = false
    /// How the line without words goes, and what's typed next.
    private var pen = SlidePen()

    var zoom: CGFloat = 1 { didSet { if abs(zoom - oldValue) > 0.001 { repaint() } } }

    init(model: DeckModel) {
        self.model = model
        lines = SlideLines()
        words_ = NSTextStorage()
        let container = NSTextContainer(size: CGSize(width: 100, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = false
        container.lineFragmentPadding = 0
        lines.usesFontLeading = false
        lines.addTextContainer(container)
        words_.addLayoutManager(lines)
        super.init(frame: .zero, textContainer: container)
        delegate = self
        backgroundColor = .clear
        textContainerInset = .zero
        isScrollEnabled = false
        clipsToBounds = false
        layer.masksToBounds = false
        autocorrectionType = .default
        inlinePredictionType = .no
        allowsEditingTextAttributes = false
        textDragInteraction?.isEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) isn't used") }

    // MARK: - Opening and closing

    func begin(_ item: SlideItem, _ painter: SlidePainter, zoom: CGFloat) {
        self.zoom = zoom
        take(item, painter)
        let words = item.paragraphs.isEmpty ? [SlideParagraph("", marker: SlideItem.marker(item.role))] : item.paragraphs
        pen.level = words.last?.level ?? 0
        pen.marker = words.last?.marker ?? .none
        fitted = SlideWords.laid(words, style, palette, in: room).scale
        isRestyling = true
        words_.setAttributedString(SlideText.string(words, style: style, palette: palette, scale: scale))
        isRestyling = false
        selectedRange = NSRange(location: words_.length, length: 0)
        readPen()
        let isDark = SlideInk.isDark(palette.background)
        keyboardAppearance = .default
        tintColor = UIColor(slide: SlideInk.over(palette.background) == SlideInk.over(palette.accent) || isDark ? palette.ink : palette.accent)
    }

    func close() { isClosed = true; delegate = nil }

    private func take(_ item: SlideItem, _ painter: SlidePainter) {
        style = painter.style(item)
        palette = painter.palette
        room = SlidePainter.room(item, in: painter.frame(item)).size
        lines.markerColor = UIColor(slide: SlideWords.marker(style, palette))
    }

    private var scale: Double { fitted * Double(zoom) }

    /// The words as the slide keeps them.
    var words: [SlideParagraph] { SlideText.paragraphs(from: words_, last: (pen.level, pen.marker)) }

    /// How wide their box is on screen: what their lines are laid out for.
    func fit(width: CGFloat) {
        guard abs(textContainer.size.width - width) > 0.01 else { return }
        textContainer.size = CGSize(width: width, height: CGFloat.greatestFiniteMagnitude)
    }

    /// How tall they are, on screen.
    var tall: CGFloat {
        let used = SlideWords.used(lines, textContainer).height
        let line = SlideText.font(style.face, style.size * scale, bold: style.isBold, italic: style.isItalic).lineHeight * style.line
        return max(used, line)
    }

    // MARK: - How it looks

    /// The item changed around the words: another size, color, box or theme.
    func restyle(_ item: SlideItem, _ painter: SlidePainter) {
        let old = (style, palette, room)
        take(item, painter)
        guard old.0 != style || old.1 != palette || old.2 != room else { return }
        refit()
        repaint()
    }

    private func refit() { fitted = SlideWords.laid(words, style, palette, in: room).scale }

    /// Gives every run the look its marks ask for, at the size it's seen. Not while a letter is
    /// still being put together (Japanese, Chinese, accents).
    private func repaint() {
        guard !isClosed, markedTextRange == nil else { return }
        isRestyling = true
        words_.beginEditing()
        let whole = words_.string as NSString
        var start = 0
        while start < whole.length {
            let line = whole.paragraphRange(for: NSRange(location: start, length: 0))
            let level = words_.attribute(.slideLevel, at: line.location, effectiveRange: nil) as? Int ?? pen.level
            let marker = (words_.attribute(.slideMarker, at: line.location, effectiveRange: nil) as? String).flatMap(SlideParagraph.Marker.init) ?? pen.marker
            var runs: [(NSRange, Int)] = []
            words_.enumerateAttribute(.slideMarks, in: line) { value, range, _ in runs.append((range, value as? Int ?? 0)) }
            for (range, marks) in runs {
                words_.setAttributes(SlideText.attributes(marks: TextMarks(rawValue: marks), level: level, marker: marker, style: style, palette: palette, scale: scale), range: range)
            }
            start = NSMaxRange(line)
        }
        words_.endEditing()
        isRestyling = false
        setTyping()
    }

    private func setTyping() {
        let next = SlideText.attributes(marks: pen.marks, level: pen.level, marker: pen.marker, style: style, palette: palette, scale: scale)
        typingAttributes = next
        lines.last = (pen.level, pen.marker)
        lines.lastAttributes = next
        setNeedsDisplay()
    }

    /// How the words at the cursor are, for the keys to say so.
    private func readPen() {
        let range = selectedRange, whole = words_.string as NSString
        let line = whole.paragraphRange(for: NSRange(location: min(range.location, whole.length), length: 0))
        if line.length > 0, line.location < whole.length {
            pen.level = words_.attribute(.slideLevel, at: line.location, effectiveRange: nil) as? Int ?? 0
            pen.marker = (words_.attribute(.slideMarker, at: line.location, effectiveRange: nil) as? String).flatMap(SlideParagraph.Marker.init) ?? .none
        }
        if range.length > 0 {
            pen.marks = TextMarks(rawValue: words_.attribute(.slideMarks, at: range.location, effectiveRange: nil) as? Int ?? 0)
        } else if range.location > line.location, range.location <= whole.length {
            pen.marks = TextMarks(rawValue: words_.attribute(.slideMarks, at: range.location - 1, effectiveRange: nil) as? Int ?? 0)
        } else if line.length == 0 { /* an empty last line goes on as the one before */ } else {
            pen.marks = TextMarks(rawValue: words_.attribute(.slideMarks, at: line.location, effectiveRange: nil) as? Int ?? 0)
        }
        pen.isRange = range.length > 0
        pen.size = pen.marks.size ?? style.size * SlideText.shrink(pen.level)
        setTyping()
        if model.pen != pen { model.pen = pen }
    }

    func placeCaret(at point: CGPoint, in view: UIView) {
        let local = convert(point, from: view)
        guard let position = closestPosition(to: local) else { return }
        selectedTextRange = textRange(from: position, to: position)
    }

    // MARK: - Writing

    func textViewDidChange(_ textView: UITextView) {
        guard !isClosed, !isRestyling else { return }
        // What came in without its marks (dictation, a correction) takes those of its neighbor.
        words_.enumerateAttribute(.slideMarks, in: NSRange(location: 0, length: words_.length)) { value, range, _ in
            if value == nil { words_.addAttributes([.slideMarks: pen.marks.rawValue, .slideLevel: pen.level, .slideMarker: pen.marker.rawValue], range: range) }
        }
        refit()
        repaint()
        model.wrote(words)
        readPen()
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        guard !isClosed, !isRestyling, markedTextRange == nil else { return }
        readPen()
        model.canvas?.reveal()
    }

    func textViewDidEndEditing(_ textView: UITextView) { if !isClosed { DispatchQueue.main.async { [model] in model.stopWriting() } } }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        if text == "\t" { indent(1); return false }
        let whole = words_.string as NSString, line = whole.paragraphRange(for: NSRange(location: min(range.location, whole.length), length: 0))
        let body = whole.substring(with: line).trimmingCharacters(in: .newlines)
        // Return on a bullet with nothing on it leaves the list, a level at a time.
        if text == "\n", range.length == 0, body.isEmpty, pen.marker != .none { back(); return false }
        // "- " and "1. " at the start of a line begin a list.
        if text == " ", range.length == 0, pen.marker == .none, range.location - line.location == body.count, ["-", "*", "•", "1.", "1)"].contains(body) {
            words_.deleteCharacters(in: NSRange(location: line.location, length: (body as NSString).length))
            selectedRange = NSRange(location: line.location, length: 0)
            mark(body.hasPrefix("1") ? .number : .bullet)
            return false
        }
        return true
    }

    override func deleteBackward() {
        let whole = words_.string as NSString, range = selectedRange
        let line = whole.paragraphRange(for: NSRange(location: min(range.location, whole.length), length: 0))
        if range.length == 0, range.location == line.location, pen.marker != .none || pen.level > 0 { back(); return }
        super.deleteBackward()
    }

    /// Out a level, and then out of the list.
    private func back() { if pen.level > 0 { indent(-1) } else { mark(.none) } }

    override func paste(_ sender: Any?) {
        guard let text = UIPasteboard.general.string else { return }
        // Only the words: they take the look of where they land.
        insertText(text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\t", with: " "))
    }

    // MARK: - From the keys

    private func change(_ range: NSRange, _ edit: (TextMarks) -> TextMarks) {
        guard range.length > 0 else {
            pen.marks = edit(pen.marks)
            pen.size = pen.marks.size ?? style.size * SlideText.shrink(pen.level)
            setTyping()
            model.pen = pen
            return
        }
        var runs: [(NSRange, Int)] = []
        words_.enumerateAttribute(.slideMarks, in: range) { value, part, _ in runs.append((part, value as? Int ?? 0)) }
        isRestyling = true
        for (part, marks) in runs { words_.addAttribute(.slideMarks, value: edit(TextMarks(rawValue: marks)).rawValue, range: part) }
        isRestyling = false
        settle()
    }

    private func settle() {
        let range = selectedRange
        refit()
        repaint()
        selectedRange = range
        model.wrote(words)
        readPen()
    }

    func toggle(_ mark: TextMarks) {
        let isOn = pen.marks.contains(mark)
        change(selectedRange) { marks in
            var marks = marks
            if isOn { marks.remove(mark) } else { marks.insert(mark) }
            return marks
        }
    }

    func color(_ color: OptionColor?) { change(selectedRange) { $0.with(color, background: false) } }

    /// The picked words, or all of them when none are.
    func resize(by step: Double) {
        if selectedRange.length > 0 {
            let size = max(8, pen.size + step)
            change(selectedRange) { $0.with(size: size) }
        } else if let id = model.writing {
            let size = min(max(8, style.size + step), 300)
            model.live { $0[id]?.size = size }
        }
    }

    private func eachLine(_ edit: (inout SlidePen) -> Void) {
        let whole = words_.string as NSString, range = whole.paragraphRange(for: selectedRange)
        edit(&pen)
        var start = range.location
        isRestyling = true
        while start < NSMaxRange(range) {
            let line = whole.paragraphRange(for: NSRange(location: start, length: 0))
            var one = SlidePen()
            one.level = words_.attribute(.slideLevel, at: line.location, effectiveRange: nil) as? Int ?? 0
            one.marker = (words_.attribute(.slideMarker, at: line.location, effectiveRange: nil) as? String).flatMap(SlideParagraph.Marker.init) ?? .none
            edit(&one)
            words_.addAttributes([.slideLevel: one.level, .slideMarker: one.marker.rawValue], range: line)
            start = NSMaxRange(line)
        }
        isRestyling = false
        settle()
    }

    func indent(_ step: Int) { eachLine { $0.level = min(max($0.level + step, 0), 4) } }
    func mark(_ marker: SlideParagraph.Marker) { eachLine { $0.marker = marker } }

    override var keyCommands: [UIKeyCommand]? {
        func key(_ input: String, _ flags: UIKeyModifierFlags, _ action: Selector) -> UIKeyCommand {
            let command = UIKeyCommand(input: input, modifierFlags: flags, action: action)
            command.wantsPriorityOverSystemBehavior = true
            return command
        }
        return [key("\t", [], #selector(moreKey)), key("\t", .shift, #selector(lessKey)), key(UIKeyCommand.inputEscape, [], #selector(doneKey)), key("\r", .command, #selector(doneKey)),
                key("b", .command, #selector(boldKey)), key("i", .command, #selector(italicKey)), key("u", .command, #selector(underlineKey))]
    }

    @objc private func moreKey() { indent(1) }
    @objc private func lessKey() { indent(-1) }
    @objc private func doneKey() { model.stopWriting() }
    @objc private func boldKey() { toggle(.bold) }
    @objc private func italicKey() { toggle(.italic) }
    @objc private func underlineKey() { toggle(.underline) }
}
#endif
