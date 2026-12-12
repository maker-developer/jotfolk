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

        init(_ parent: BlockTextView) {
            self.parent = parent
        }

        private var block: Block { parent.block }
        private var editor: PageEditor { parent.editor }

        // MARK: Styling

        func apply() {
            guard let view else { return }
            let type = block.type
            let isChecked = type == .todo && block.isChecked
            let font = BlockStyle.platformFont(type)
            let color = UIColor(BlockStyle.textColor(type, isChecked: isChecked))
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            if isChecked {
                attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                attributes[.strikethroughColor] = UIColor(Theme.graphite)
            }
            let key = "\(type.rawValue)|\(isChecked)|\(font.pointSize)"
            let textChanged = view.text != block.plainText && view.markedTextRange == nil
            if textChanged || key != styleKey {
                let selection = view.selectedRange
                view.attributedText = NSAttributedString(string: block.plainText, attributes: attributes)
                let length = (block.plainText as NSString).length
                let location = min(selection.location, length)
                view.selectedRange = NSRange(location: location, length: min(selection.length, length - location))
                styleKey = key
            }
            view.typingAttributes = attributes
            view.placeholderLabel.text = BlockStyle.placeholder(type)
            view.placeholderLabel.font = font
            view.showsPlaceholderWhenIdle = type != .paragraph
            view.updatePlaceholder()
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
            editor.textDidChange(block, to: textView.text)
            view?.updatePlaceholder()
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
        .foregroundStyle(BlockStyle.textColor(block.type, isChecked: isChecked))
        .strikethrough(isChecked, color: Theme.graphite)
        .focused($isFocused)
        .onKeyPress(.return, phases: .down) { press in
            guard !press.modifiers.contains(.shift), block.type != .code else { return .ignored }
            let text = block.plainText
            let caret = caretIndex(in: text) ?? text.endIndex
            editor.returnPressed(in: block, before: String(text[..<caret]), after: String(text[caret...]))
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
