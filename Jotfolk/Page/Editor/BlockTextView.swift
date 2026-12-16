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
        context.coordinator.apply()
        editor.register(context.coordinator, for: block.uuid)
        return view
    }

    func updateUIView(_ view: BlockUITextView, context: Context) {
        context.coordinator.parent = self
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

        // MARK: Styling

        /// The attributes for plain text in this block, before any inline marks.
        private func baseAttributes() -> [NSAttributedString.Key: Any] {
            let type = block.type
            let isChecked = type == .todo && block.isChecked
            var attributes: [NSAttributedString.Key: Any] = [
                .font: BlockStyle.platformFont(type),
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

        /// Colors the code in a code block; text the person colored keeps its color.
        private func highlight(_ text: NSMutableAttributedString) {
            let code = text.string
            for token in CodeHighlighter.tokens(in: code, language: block.effectiveCodeLanguage) where token.range.upperBound <= text.length {
                let range = NSRange(location: token.range.lowerBound, length: token.range.count)
                let marks = TextMarks(rawValue: (text.attribute(.jotMarks, at: range.location, effectiveRange: nil) as? Int) ?? 0)
                guard marks.color == nil else { continue }
                text.addAttribute(.foregroundColor, value: UIColor(CodeColors.color(token.kind)), range: range)
            }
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
            let font = BlockStyle.platformFont(type)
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
            view.placeholderLabel.text = BlockStyle.placeholder(type)
            view.placeholderLabel.font = font
            view.showsPlaceholderWhenIdle = type != .paragraph
            view.updatePlaceholder()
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
            editor.backspaceAtStart(of: block)
        }

        // MARK: UITextViewDelegate

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            if text == "@" {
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
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            let range = textView.selectedRange
            let marks = range.length > 0
                ? currentRich(of: textView).marks(at: range.location)
                : TextMarks(rawValue: (textView.typingAttributes[.jotMarks] as? Int) ?? 0)
            editor.selectionDidChange(in: block, length: range.length, marks: marks)
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            editor.didBeginEditing(block)
            view?.updatePlaceholder()
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            editor.didEndEditing(block)
            view?.updatePlaceholder()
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
        placeholderLabel.frame = CGRect(x: 0, y: 0, width: bounds.width, height: placeholderLabel.font.lineHeight)
    }

    func updatePlaceholder() {
        placeholderLabel.isHidden = !text.isEmpty || !(isFirstResponder || showsPlaceholderWhenIdle)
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
