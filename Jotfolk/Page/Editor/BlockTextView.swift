import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

#if os(iOS)
import UIKit

/// The editable text of one block.
///
/// On iPhone and iPad this wraps a `UITextView`: it is the only text input that reports
/// Backspace on an empty line, which the editor needs to merge blocks. It sizes itself to its
/// text and never scrolls; the page scrolls instead.
struct BlockTextView: UIViewRepresentable {
    let block: Block
    let editor: PageEditor
    /// Words the find bar found in this block, and the one it is on.
    var found: [Range<Int>] = []
    var current: Range<Int>?

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> BlockUITextView {
        let view = BlockUITextView()
        view.delegate = context.coordinator
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.adjustsFontForContentSizeCategory = true
        view.keyboardDismissMode = .none
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.onBackspaceAtStart = { [weak coordinator = context.coordinator] in
            coordinator?.backspaceAtStart()
        }
        context.coordinator.view = view
        view.showsLineNumbers = context.environment.isCodeFile && block.type == .code
        context.coordinator.apply()
        editor.register(context.coordinator, for: block.uuid)
        if context.environment[AppModel.self]?.stage.unwritten.contains(block.uuid) == true { context.coordinator.coverWords() }
        return view
    }

    func updateUIView(_ view: BlockUITextView, context: Context) {
        context.coordinator.parent = self
        view.showsLineNumbers = context.environment.isCodeFile && block.type == .code
        context.coordinator.apply()
    }

    static func dismantleUIView(_ view: BlockUITextView, coordinator: Coordinator) {
        coordinator.parent.editor.unregister(coordinator, for: coordinator.parent.block.uuid)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: BlockUITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        let fitting = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: max(ceil(fitting.height), BlockStyle.lineHeight(block.type)))
    }

    final class Coordinator: NSObject, UITextViewDelegate, BlockTextInput {
        var parent: BlockTextView
        weak var view: BlockUITextView?
        /// What the text was last styled with, to restyle only when it changes.
        private var styleKey: String?
        /// While a to-do's line is being drawn through it, the text waits without its
        /// strikethrough; the real one takes over when the line is done.
        private var isHoldingStrike = false

        init(_ parent: BlockTextView) {
            self.parent = parent
        }

        private var block: Block { parent.block }
        private var editor: PageEditor { parent.editor }

        // MARK: Written by an agent

        var wordCount: Int { block.plainText.utf16.count }

        func coverWords() { view?.alpha = 0 }

        func showWords() {
            view?.alpha = 1
            view?.layer.mask = nil
        }

        /// The words are all there from the start, so nothing under them moves: only what's seen
        /// of them grows, up to the letter the cursor is on.
        func uncover(_ part: Double) -> CGPoint? {
            guard let view, view.window != nil else { return nil }
            let count = (view.text as NSString).length, at = min(count, Int((Double(count) * part).rounded()))
            guard let position = view.position(from: view.beginningOfDocument, offset: at) else { showWords(); return nil }
            let caret = view.caretRect(for: position)
            guard caret.minY.isFinite, caret.minX.isFinite else { showWords(); return nil }
            if part >= 1 {
                showWords()
            } else {
                let mask = view.layer.mask as? CAShapeLayer ?? CAShapeLayer()
                let path = CGMutablePath()
                path.addRect(CGRect(x: -20, y: -20, width: view.bounds.width + 40, height: caret.minY + 20))
                path.addRect(CGRect(x: -20, y: caret.minY, width: caret.minX + 20, height: caret.height + 2))
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                mask.path = path
                view.layer.mask = mask
                view.alpha = 1
                CATransaction.commit()
            }
            return view.convert(CGPoint(x: caret.midX, y: caret.midY), to: nil)
        }

        // MARK: Styling

        /// The block's font; a code file's a size smaller, so more of each line fits.
        private var blockFont: UIFont {
            let base = BlockStyle.platformFont(block.type)
            guard block.type == .code, view?.showsLineNumbers == true else { return base }
            return base.withSize((base.pointSize * 0.87).rounded())
        }

        /// The attributes for plain text in this block, before any inline marks.
        private func baseAttributes() -> [NSAttributedString.Key: Any] {
            let type = block.type
            let isChecked = type == .todo && block.isChecked
            var attributes: [NSAttributedString.Key: Any] = [
                .font: blockFont,
                .foregroundColor: UIColor(BlockStyle.textColor(type, isChecked: isChecked)),
            ]
            let kern = BlockStyle.kern(type)
            if kern != 0 { attributes[.kern] = kern }
            if isChecked && !isHoldingStrike {
                attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                attributes[.strikethroughColor] = UIColor(Theme.graphite)
            }
            return attributes
        }

        /// Base attributes plus the look of `marks`. The marks themselves ride along in a custom
        /// attribute so they can be read back after edits.
        private func attributes(_ marks: TextMarks, base: [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
            var attributes = base
            attributes[.jotMarks] = marks.rawValue
            if marks.contains(.bold) || marks.contains(.italic), let font = base[.font] as? UIFont {
                var traits = font.fontDescriptor.symbolicTraits
                if marks.contains(.bold) { traits.insert(.traitBold) }
                if marks.contains(.italic) { traits.insert(.traitItalic) }
                if let descriptor = font.fontDescriptor.withSymbolicTraits(traits) {
                    attributes[.font] = UIFont(descriptor: descriptor, size: font.pointSize)
                }
            }
            if marks.contains(.highlight) {
                attributes[.backgroundColor] = UIColor(Theme.marker)
            }
            if marks.contains(.strikethrough) {
                attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            }
            if marks.contains(.date), let font = attributes[.font] as? UIFont {
                attributes[.foregroundColor] = UIColor(Theme.accent)
                attributes[.font] = UIFont.systemFont(ofSize: font.pointSize, weight: .medium)
            }
            if let color = marks.color {
                attributes[.foregroundColor] = UIColor(color.ink)
            }
            if let background = marks.background {
                attributes[.backgroundColor] = UIColor(background.fill)
            }
            return attributes
        }

        private func attributedText(_ text: String, rich: RichText) -> NSAttributedString {
            let base = baseAttributes()
            let result = NSMutableAttributedString(string: text, attributes: attributes([], base: base))
            let length = result.length
            for run in rich.runs where run.location < length {
                let range = NSRange(location: run.location, length: min(run.length, length - run.location))
                result.setAttributes(attributes(run.marks, base: base), range: range)
            }
            if block.type == .code { highlight(result) }
            // Words found by the find bar; only the look changes, not the marks.
            for found in parent.found where found.upperBound <= length {
                let isCurrent = parent.current == found
                result.addAttribute(
                    .backgroundColor,
                    value: UIColor(Theme.accent.opacity(isCurrent ? 0.42 : 0.16)),
                    range: NSRange(location: found.lowerBound, length: found.count)
                )
            }
            return result
        }

        /// Colors the code in a code block; text the person colored keeps its color. A long line
        /// that wraps goes on under its own indentation, a little further in, as in Xcode.
        private func highlight(_ text: NSMutableAttributedString) {
            let code = text.string
            hangIndents(text)
            for token in CodeHighlighter.tokens(in: code, language: block.effectiveCodeLanguage) where token.range.upperBound <= text.length {
                let range = NSRange(location: token.range.lowerBound, length: token.range.count)
                let marks = TextMarks(rawValue: (text.attribute(.jotMarks, at: range.location, effectiveRange: nil) as? Int) ?? 0)
                guard marks.color == nil else { continue }
                text.addAttribute(.foregroundColor, value: UIColor(CodeColors.color(token.kind)), range: range)
            }
        }

        /// Each line's wrapped part starts under the line's own indentation plus two spaces.
        private func hangIndents(_ text: NSMutableAttributedString) {
            let string = text.string as NSString
            guard string.length > 0 else { return }
            let font = blockFont
            let space = (" " as NSString).size(withAttributes: [.font: font]).width
            var location = 0
            while location < string.length {
                let line = string.lineRange(for: NSRange(location: location, length: 0))
                var lead = 0
                var index = line.location
                while index < NSMaxRange(line) {
                    let character = string.character(at: index)
                    if character == 0x20 { lead += 1 } else if character == 0x09 { lead += 4 } else { break }
                    index += 1
                }
                let style = NSMutableParagraphStyle()
                style.headIndent = CGFloat(min(lead, 24) + 2) * space
                // Break where the words do, without pushing words down to balance the lines.
                style.lineBreakStrategy = []
                // Text can't break before a period or a comma, even after a space, so a line
                // like `[.digit(7), .digit(8)]` has nowhere to break but after its indentation,
                // which would leave an empty row: those lines break at any character instead.
                if !Self.hasWordBreak(string, in: NSRange(location: index, length: NSMaxRange(line) - index)) {
                    style.lineBreakMode = .byCharWrapping
                }
                text.addAttribute(.paragraphStyle, value: style, range: line)
                location = NSMaxRange(line)
            }
        }

        /// A space followed by something a line can start with: somewhere to wrap a line.
        private static func hasWordBreak(_ string: NSString, in range: NSRange) -> Bool {
            let noStart = Set(" .,;:)]}!?/\t\n".utf16)
            var index = range.location
            let end = NSMaxRange(range) - 1
            while index < end {
                if string.character(at: index) == 0x20, !noStart.contains(string.character(at: index + 1)) { return true }
                index += 1
            }
            return false
        }

        /// Recolors a code block in place while the person types, keeping the caret and undo.
        private func rehighlight(_ textView: UITextView) {
            guard block.type == .code, textView.markedTextRange == nil else { return }
            let storage = textView.textStorage
            let whole = NSRange(location: 0, length: storage.length)
            let base = UIColor(BlockStyle.textColor(.code, isChecked: false))
            storage.beginEditing()
            storage.enumerateAttribute(.jotMarks, in: whole) { value, range, _ in
                let marks = TextMarks(rawValue: (value as? Int) ?? 0)
                if marks.color == nil { storage.addAttribute(.foregroundColor, value: base, range: range) }
            }
            highlight(storage)
            storage.endEditing()
            // What is typed next starts plain again.
            textView.typingAttributes[.foregroundColor] = base
        }

        /// What the find bar highlights in this block, so the text restyles when it changes.
        private var findKey: String {
            parent.found.isEmpty ? "" : "\(parent.found)|\(String(describing: parent.current))"
        }

        /// The marks currently in the text view.
        private func currentRich(of view: UITextView) -> RichText {
            let text = view.attributedText ?? NSAttributedString()
            var runs: [RichText.Run] = []
            text.enumerateAttribute(.jotMarks, in: NSRange(location: 0, length: text.length)) { value, range, _ in
                let marks = TextMarks(rawValue: (value as? Int) ?? 0)
                if !marks.isEmpty {
                    runs.append(RichText.Run(location: range.location, length: range.length, marks: marks))
                }
            }
            return RichText(runs: runs).normalized(textLength: text.length)
        }

        func apply() {
            guard let view else { return }
            let type = block.type
            let font = blockFont
            let language = type == .code ? block.effectiveCodeLanguage.rawValue : ""
            let key = "\(type.rawValue)|\(block.isChecked)|\(font.pointSize)|\(findKey)|\(language)"
            // Just checked off: draw a line through the words, like crossing out on paper.
            let justChecked = type == .todo && block.isChecked && styleKey == "\(type.rawValue)|false|\(font.pointSize)|\(findKey)|\(language)"
                && !block.plainText.isEmpty && !UIAccessibility.isReduceMotionEnabled
            if justChecked { isHoldingStrike = true }
            let rich = block.rich
            let isComposing = view.markedTextRange != nil
            let outOfSync = view.text != block.plainText || currentRich(of: view) != rich
            if (outOfSync && !isComposing) || key != styleKey {
                let selection = view.selectedRange
                view.attributedText = attributedText(block.plainText, rich: rich)
                let length = (block.plainText as NSString).length
                let location = min(selection.location, length)
                view.selectedRange = NSRange(location: location, length: min(selection.length, length - location))
                if key != styleKey || length == 0 {
                    view.typingAttributes = attributes([], base: baseAttributes())
                }
                styleKey = key
            }
            view.placeholderLabel.text = view.showsLineNumbers ? nil : editor.isList && type != .todo ? String(localized: "Section") : BlockStyle.placeholder(type)
            view.placeholderLabel.font = font
            view.showsPlaceholderWhenIdle = type != .paragraph
            view.updatePlaceholder()
            view.typesCode = type == .code
            view.refreshGutter()
            if justChecked { drawStrike(in: view, font: font) }
        }

        /// Draws a line through each line of text, left to right, then hands over to the real
        /// strikethrough.
        private func drawStrike(in view: UITextView, font: UIFont) {
            view.layoutIfNeeded()
            let path = UIBezierPath()
            if let layout = view.textLayoutManager, let range = layout.textContentManager?.documentRange {
                layout.enumerateTextLayoutFragments(from: range.location, options: [.ensuresLayout]) { fragment in
                    let origin = fragment.layoutFragmentFrame.origin
                    for line in fragment.textLineFragments {
                        let bounds = line.typographicBounds
                        guard bounds.width > 1 else { continue }
                        let baseline = origin.y + bounds.minY + line.glyphOrigin.y
                        let y = baseline - font.xHeight / 2
                        path.move(to: CGPoint(x: origin.x + bounds.minX, y: y))
                        path.addLine(to: CGPoint(x: origin.x + bounds.maxX, y: y))
                    }
                    return true
                }
            }
            let finish = { [weak self, weak view] in
                guard let self else { return }
                self.isHoldingStrike = false
                self.styleKey = nil
                if view != nil { self.apply() }
            }
            guard !path.isEmpty else { finish(); return }
            let layer = CAShapeLayer()
            layer.path = path.cgPath
            layer.strokeColor = UIColor(Theme.graphite).cgColor
            layer.lineWidth = max(1, font.pointSize / 16)
            layer.lineCap = .round
            layer.fillColor = nil
            view.layer.addSublayer(layer)
            CATransaction.begin()
            CATransaction.setCompletionBlock {
                finish()
                layer.removeFromSuperlayer()
            }
            let animation = CABasicAnimation(keyPath: "strokeEnd")
            animation.fromValue = 0
            animation.toValue = 1
            animation.duration = 0.28
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(animation, forKey: "strike")
            CATransaction.commit()
        }

        func toggle(_ mark: TextMarks) {
            guard let view else { return }
            let range = view.selectedRange
            if range.length == 0 {
                // No selection: the mark applies to what is typed next.
                var marks = TextMarks(rawValue: (view.typingAttributes[.jotMarks] as? Int) ?? 0)
                marks.formSymmetricDifference(mark)
                view.typingAttributes = attributes(marks, base: baseAttributes())
                editor.selectionDidChange(in: block, length: 0, marks: marks)
                return
            }
            let text = view.text ?? ""
            let rich = currentRich(of: view).toggling(mark, in: range.location..<(range.location + range.length), textLength: (text as NSString).length)
            view.attributedText = attributedText(text, rich: rich)
            view.selectedRange = range
            editor.textDidChange(block, to: text, rich: rich)
            editor.selectionDidChange(in: block, length: range.length, marks: rich.marks(at: range.location))
        }

        func color(_ color: OptionColor?, background: Bool) {
            guard let view else { return }
            let text = view.text ?? ""
            let length = (text as NSString).length
            var range = view.selectedRange
            if range.length == 0 { range = NSRange(location: 0, length: length) }
            guard range.length > 0 else {
                // An empty block: the colour applies to what is typed next.
                let marks = TextMarks(rawValue: (view.typingAttributes[.jotMarks] as? Int) ?? 0).with(color, background: background)
                view.typingAttributes = attributes(marks, base: baseAttributes())
                return
            }
            let selected = view.selectedRange
            let rich = currentRich(of: view).coloring(color, background: background, in: range.location..<(range.location + range.length), textLength: length)
            view.attributedText = attributedText(text, rich: rich)
            view.selectedRange = selected
            editor.textDidChange(block, to: text, rich: rich)
            editor.selectionDidChange(in: block, length: selected.length, marks: rich.marks(at: range.location))
        }

        // MARK: BlockTextInput

        func focus(caret: Int?) {
            guard let view else { return }
            guard view.window != nil else {
                // Just created: try again once it is on screen.
                DispatchQueue.main.async { [weak self] in self?.focus(caret: caret) }
                return
            }
            if !view.isFirstResponder { view.becomeFirstResponder() }
            let length = (view.text as NSString).length
            view.selectedRange = NSRange(location: min(caret ?? length, length), length: 0)
        }

        func resign() {
            view?.resignFirstResponder()
        }

        func backspaceAtStart() {
            guard view?.showsLineNumbers != true else { return }
            editor.backspaceAtStart(of: block)
        }

        // MARK: UITextViewDelegate

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            if text == "@", block.type != .code {
                // Only at the start of a word, so e-mail addresses don't trigger it.
                let current = textView.text as NSString
                let atWordStart = range.location == 0
                    || current.substring(with: NSRange(location: range.location - 1, length: 1)).rangeOfCharacter(from: .whitespacesAndNewlines) != nil
                if atWordStart {
                    let location = range.location
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }
                        self.editor.mentionTyped(in: self.block, at: location)
                    }
                }
                return true
            }
            guard text.contains("\n"), block.type != .code else { return true }
            let current = textView.text as NSString
            let before = current.substring(to: range.location)
            let after = current.substring(from: range.location + range.length)
            if text == "\n" {
                editor.returnPressed(in: block, before: before, after: after)
            } else {
                editor.paste(in: block, before: before, pasted: text, after: after)
            }
            return false
        }

        func textViewDidChange(_ textView: UITextView) {
            editor.textDidChange(block, to: textView.text, rich: currentRich(of: textView))
            rehighlight(textView)
            view?.updatePlaceholder()
            view?.refreshGutter()
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            let range = textView.selectedRange
            let marks = range.length > 0
                ? currentRich(of: textView).marks(at: range.location)
                : TextMarks(rawValue: (textView.typingAttributes[.jotMarks] as? Int) ?? 0)
            editor.selectionDidChange(in: block, length: range.length, marks: marks)
            view?.refreshGutter()
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            editor.didBeginEditing(block)
            view?.updatePlaceholder()
            view?.refreshGutter()
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            editor.didEndEditing(block)
            view?.updatePlaceholder()
            view?.refreshGutter()
        }
    }
}

extension NSAttributedString.Key {
    /// Jotfolk's inline marks (`TextMarks.rawValue`), stored alongside the visual attributes.
    static let jotMarks = NSAttributedString.Key("com.jotfolk.marks")
}

/// A text view that reports Backspace at its very start and shows a placeholder when empty.
final class BlockUITextView: UITextView {
    var onBackspaceAtStart: (() -> Void)?
    /// Show the hint even without the keyboard (headings, lists); paragraphs only while focused.
    var showsPlaceholderWhenIdle = false
    let placeholderLabel = UILabel()

    override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        placeholderLabel.textColor = UIColor(Theme.graphite).withAlphaComponent(0.7)
        placeholderLabel.adjustsFontForContentSizeCategory = true
        placeholderLabel.isUserInteractionEnabled = false
        addSubview(placeholderLabel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func deleteBackward() {
        if selectedRange.location == 0 && selectedRange.length == 0 {
            onBackspaceAtStart?()
        } else {
            super.deleteBackward()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let left = textContainerInset.left
        placeholderLabel.frame = CGRect(x: left, y: 0, width: max(0, bounds.width - left), height: placeholderLabel.font.lineHeight)
        if showsLineNumbers, gutter.bounds.width != left || gutter.bounds.height != bounds.height || lastLaidOutWidth != bounds.width {
            lastLaidOutWidth = bounds.width
            refreshGutter()
        }
    }

    func updatePlaceholder() {
        placeholderLabel.isHidden = !text.isEmpty || !(isFirstResponder || showsPlaceholderWhenIdle)
    }

    // MARK: Code

    /// Code is typed exactly as written: no autocorrect, capitals, curly quotes or long dashes.
    var typesCode = false {
        didSet {
            guard typesCode != oldValue else { return }
            let off = typesCode
            autocorrectionType = off ? .no : .default
            autocapitalizationType = off ? .none : .sentences
            spellCheckingType = off ? .no : .default
            smartQuotesType = off ? .no : .default
            smartDashesType = off ? .no : .default
            smartInsertDeleteType = off ? .no : .default
            if isFirstResponder { reloadInputViews() }
        }
    }

    /// A file's code: its line numbers in a quiet column at the left, the caret's line a shade
    /// darker, with a faint band behind it that glides from line to line.
    var showsLineNumbers = false {
        didSet {
            guard showsLineNumbers != oldValue else { return }
            if showsLineNumbers {
                insertSubview(currentLineBand, at: 0)
                addSubview(gutter)
            } else {
                gutter.removeFromSuperview()
                currentLineBand.removeFromSuperview()
                textContainerInset.left = 0
            }
            refreshGutter()
        }
    }

    private let gutter = LineNumberGutter()
    private let currentLineBand: UIView = {
        let band = UIView()
        band.isUserInteractionEnabled = false
        band.backgroundColor = UIColor(Theme.accent).withAlphaComponent(0.07)
        band.layer.cornerRadius = 5
        band.layer.cornerCurve = .continuous
        band.alpha = 0
        return band
    }()
    private var lastLaidOutWidth: CGFloat = 0
    private var isRefreshingGutter = false
    private var lastBandLine = 0

    /// Where each line starts, measured from the laid-out text, so wrapped lines keep one number.
    func refreshGutter() {
        guard showsLineNumbers, !isRefreshingGutter else { return }
        isRefreshingGutter = true
        defer { isRefreshingGutter = false }
        let codeFont = font ?? UIFont.monospacedSystemFont(ofSize: 15, weight: .regular)
        let numberFont = UIFont.monospacedDigitSystemFont(ofSize: max(10, codeFont.pointSize * 0.78), weight: .regular)
        let string = text as NSString
        let lineCount = text.reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
        let digitWidth = ("0" as NSString).size(withAttributes: [.font: numberFont]).width
        let width = ceil(CGFloat(max(2, String(lineCount).count)) * digitWidth + 18)
        if textContainerInset.left != width {
            textContainerInset.left = width
            invalidateIntrinsicContentSize()
        }

        // The caret's line, while writing.
        var caretLine = 0
        if isFirstResponder, selectedRange.length == 0 {
            let upTo = string.substring(to: min(selectedRange.location, string.length))
            caretLine = upTo.reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
        }

        var baselines: [CGFloat] = []
        var bandRect: CGRect?
        let top = textContainerInset.top
        if let layout = textLayoutManager, let range = layout.textContentManager?.documentRange, string.length > 0 {
            var lastLine: NSTextLineFragment?
            var lastOrigin = CGPoint.zero
            layout.enumerateTextLayoutFragments(from: range.location, options: [.ensuresLayout]) { fragment in
                let frame = fragment.layoutFragmentFrame
                guard let first = fragment.textLineFragments.first else { return true }
                baselines.append(top + frame.minY + first.typographicBounds.minY + first.glyphOrigin.y)
                if baselines.count == caretLine {
                    // A wrapped line's band covers all of it; the empty line after a final
                    // return isn't part of this one.
                    let rows = fragment.textLineFragments.filter { $0.characterRange.length > 0 || fragment.textLineFragments.count == 1 }
                    let height = rows.reduce(0) { $0 + $1.typographicBounds.height }
                    bandRect = CGRect(x: 0, y: top + frame.minY + first.typographicBounds.minY, width: 0, height: max(height, first.typographicBounds.height))
                }
                lastLine = fragment.textLineFragments.last
                lastOrigin = frame.origin
                return true
            }
            // The empty line after a final return is drawn as an extra line of the last paragraph.
            if baselines.count < lineCount, let line = lastLine {
                baselines.append(top + lastOrigin.y + line.typographicBounds.minY + line.glyphOrigin.y)
                if baselines.count == caretLine {
                    bandRect = CGRect(x: 0, y: top + lastOrigin.y + line.typographicBounds.minY, width: 0, height: line.typographicBounds.height)
                }
            }
        }
        if baselines.isEmpty {
            baselines = [top + codeFont.ascender]
            if caretLine == 1 { bandRect = CGRect(x: 0, y: top, width: 0, height: codeFont.lineHeight) }
        }

        gutter.frame = CGRect(x: 0, y: 0, width: width, height: max(bounds.height, (baselines.last ?? 0) + codeFont.lineHeight))
        gutter.update(baselines: baselines, current: caretLine, font: numberFont, inset: 10)

        if let rect = bandRect {
            let frame = CGRect(x: -6, y: rect.minY - 1, width: bounds.width + 12, height: rect.height + 2)
            let moved = currentLineBand.alpha > 0 && lastBandLine != caretLine
            let apply = { self.currentLineBand.frame = frame; self.currentLineBand.alpha = 1 }
            if moved, !UIAccessibility.isReduceMotionEnabled {
                UIView.animate(withDuration: 0.16, delay: 0, options: [.curveEaseOut, .beginFromCurrentState], animations: apply)
            } else if currentLineBand.alpha == 0, !UIAccessibility.isReduceMotionEnabled {
                currentLineBand.frame = frame
                UIView.animate(withDuration: 0.2) { self.currentLineBand.alpha = 1 }
            } else {
                apply()
            }
            lastBandLine = caretLine
        } else if currentLineBand.alpha > 0 {
            UIView.animate(withDuration: 0.2) { self.currentLineBand.alpha = 0 }
            lastBandLine = 0
        }
    }
}

/// The numbers beside a file's code, right-aligned, the caret's line in ink.
final class LineNumberGutter: UIView {
    private var baselines: [CGFloat] = []
    private var current = 0
    private var numberFont = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    private var trailing: CGFloat = 10

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isAccessibilityElement = false
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (gutter: LineNumberGutter, _: UITraitCollection) in
            gutter.setNeedsDisplay()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func update(baselines: [CGFloat], current: Int, font: UIFont, inset: CGFloat) {
        guard baselines != self.baselines || current != self.current || font != numberFont || inset != trailing else { return }
        self.baselines = baselines
        self.current = current
        numberFont = font
        trailing = inset
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        let quiet = UIColor(Theme.graphite).withAlphaComponent(0.42)
        let lit = UIColor(Theme.ink).withAlphaComponent(0.78)
        let style = NSMutableParagraphStyle()
        style.alignment = .right
        for (index, baseline) in baselines.enumerated() {
            let top = baseline - numberFont.ascender
            guard top < rect.maxY, top + numberFont.lineHeight > rect.minY else { continue }
            let number = index + 1
            let attributes: [NSAttributedString.Key: Any] = [
                .font: numberFont,
                .foregroundColor: number == current ? lit : quiet,
                .paragraphStyle: style,
            ]
            ("\(number)" as NSString).draw(
                in: CGRect(x: 0, y: top, width: bounds.width - trailing, height: numberFont.lineHeight),
                withAttributes: attributes
            )
        }
    }
}

#else

/// The editable text of one block on the Mac: a plain text field that splits on Return and
/// merges on Backspace at its start.
struct BlockTextView: View {
    let block: Block
    let editor: PageEditor
    var found: [Range<Int>] = []
    var current: Range<Int>?

    @State private var selection: TextSelection?
    @FocusState private var isFocused: Bool

    var body: some View {
        let isChecked = block.type == .todo && block.isChecked
        TextField(
            BlockStyle.placeholder(block.type),
            text: Binding(get: { block.plainText }, set: { editor.textDidChange(block, to: $0) }),
            selection: $selection,
            axis: .vertical
        )
        .textFieldStyle(.plain)
        .font(BlockStyle.font(block.type))
        .foregroundStyle(showsHighlight ? Color.clear : BlockStyle.textColor(block.type, isChecked: isChecked))
        .strikethrough(isChecked, color: Theme.graphite)
        .overlay(alignment: .topLeading) {
            // The Mac's text field shows one color, so code reads colored while it rests and
            // plain while it is edited.
            if showsHighlight {
                Text(CodeColors.attributed(block.plainText, language: block.effectiveCodeLanguage))
                    .font(BlockStyle.font(.code))
                    .foregroundStyle(BlockStyle.textColor(.code, isChecked: false))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .allowsHitTesting(false)
            }
        }
        .background {
            // The Mac's text field can't mark words, so a block with a match is tinted.
            if !found.isEmpty {
                RoundedRectangle(cornerRadius: Theme.Radius.mark, style: .continuous)
                    .fill(Theme.accent.opacity(current != nil ? 0.22 : 0.1))
                    .padding(-2)
            }
        }
        .focused($isFocused)
        .onKeyPress(.return, phases: .down) { press in
            guard !press.modifiers.contains(.shift), block.type != .code else { return .ignored }
            let text = block.plainText
            let caret = caretIndex(in: text) ?? text.endIndex
            editor.returnPressed(in: block, before: String(text[..<caret]), after: String(text[caret...]))
            return .handled
        }
        // Tab and ⇧Tab indent and outdent, as in a list; code keeps Tab for itself.
        .onKeyPress(keys: [.tab, KeyEquivalent("\u{19}")], phases: .down) { press in
            guard block.type != .code else { return .ignored }
            if press.modifiers.contains(.shift) || press.key == KeyEquivalent("\u{19}") {
                editor.outdent()
            } else {
                editor.indent()
            }
            return .handled
        }
        .onKeyPress(.delete, phases: .down) { _ in
            let text = block.plainText
            guard caretIndex(in: text) == text.startIndex else { return .ignored }
            editor.backspaceAtStart(of: block)
            return .handled
        }
        .onChange(of: isFocused) {
            if isFocused { editor.didBeginEditing(block) } else { editor.didEndEditing(block) }
        }
        .onChange(of: editor.pendingFocus, initial: true) {
            guard let request = editor.pendingFocus, request.id == block.uuid else { return }
            editor.pendingFocus = nil
            isFocused = true
            let text = block.plainText
            let offset = min(request.caret ?? text.utf16.count, text.utf16.count)
            let index = String.Index(utf16Offset: offset, in: text)
            selection = TextSelection(insertionPoint: index)
        }
    }

    private var showsHighlight: Bool {
        block.type == .code && !isFocused && !block.plainText.isEmpty && block.effectiveCodeLanguage != .plain
    }

    /// The insertion point, or `nil` when a range is selected.
    private func caretIndex(in text: String) -> String.Index? {
        guard let selection else { return nil }
        switch selection.indices {
        case .selection(let range) where range.isEmpty:
            return range.lowerBound
        default:
            return nil
        }
    }
}
#endif
