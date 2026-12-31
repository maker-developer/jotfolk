#if os(iOS)
import JotfolkCore
import JotfolkDesign
import SwiftUI
import UIKit

// The small views that go with a document's text: a sheet of paper under it, and over it what takes
// the touches the text shouldn't.

/// A sheet: white by day and a little dimmed by night, with a soft shadow, and what's in its margins.
final class PaperBack: UIView {
    private let top = Margin(), bottom = Margin()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.1
        layer.shadowRadius = 7
        layer.shadowOffset = CGSize(width: 0, height: 2)
        addSubview(top)
        addSubview(bottom)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func redress(isDark: Bool) {
        backgroundColor = isDark ? UIColor(white: 0.9, alpha: 1) : .white
        layer.shadowOpacity = isDark ? 0 : 0.1
    }

    func show(_ page: Int, of pages: Int, _ ink: PaperInk, isDark: Bool) {
        if backgroundColor == nil { redress(isDark: isDark) }
        top.show(page, pages, ink)
        bottom.show(page, pages, ink)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.shadowPath = UIBezierPath(rect: bounds).cgPath
        guard let ink = top.ink else { return }
        let above = ink.setup.margins.top * ink.scale, below = ink.setup.margins.bottom * ink.scale
        top.place(CGRect(x: 0, y: 0, width: bounds.width, height: above), of: bounds.size)
        bottom.place(CGRect(x: 0, y: bounds.height - below, width: bounds.width, height: below), of: bounds.size)
    }

    /// Only the margin is drawn: a whole sheet, large, would take as much memory as a photo.
    private final class Margin: UIView {
        private(set) var ink: PaperInk?
        private var page = 0, pages = 0, sheet = CGSize.zero

        override init(frame: CGRect) {
            super.init(frame: frame)
            isOpaque = false
            backgroundColor = .clear
            contentMode = .redraw
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        func show(_ page: Int, _ pages: Int, _ ink: PaperInk) {
            guard page != self.page || pages != self.pages || ink !== self.ink else { return }
            self.page = page
            self.pages = pages
            self.ink = ink
            setNeedsDisplay()
        }

        func place(_ frame: CGRect, of sheet: CGSize) {
            self.sheet = sheet
            if self.frame != frame { self.frame = frame }
        }

        override func draw(_ rect: CGRect) {
            guard let ink else { return }
            PaperMargin.draw(page, of: pages, ink, in: CGRect(x: 0, y: -frame.minY, width: sheet.width, height: sheet.height))
        }
    }
}

/// Takes a touch in place of the text: over a box, a table, a picture.
final class PaperSpotView: UIView {
    struct Key: Hashable {
        enum Kind { case box, thing }
        var line: UUID
        var kind: Kind
    }

    private let action: (CGPoint) -> Void

    init(_ key: Key, action: @escaping (CGPoint) -> Void) {
        self.action = action
        super.init(frame: .zero)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.name = "paper"
        addGestureRecognizer(tap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    @objc private func tapped(_ tap: UITapGestureRecognizer) { action(tap.location(in: superview)) }
}

/// Around the picture that's chosen, with a handle at each side to make it wider.
final class PaperPictureFrame: UIView {
    private let left = UIView(), right = UIView()
    private var change: (CGFloat, _ isDone: Bool) -> Void = { _, _ in }
    private var start: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.borderWidth = 2
        for handle in [left, right] {
            handle.backgroundColor = UIColor(Theme.accent)
            handle.layer.cornerRadius = 4
            handle.layer.borderWidth = 1.5
            handle.layer.borderColor = UIColor.white.cgColor
            handle.isUserInteractionEnabled = false
            addSubview(handle)
        }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(dragged))
        pan.name = "paper"
        addGestureRecognizer(pan)
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ frame: CGRect, resizes: Bool, change: @escaping (CGFloat, _ isDone: Bool) -> Void) {
        self.change = change
        left.isHidden = !resizes
        right.isHidden = !resizes
        layer.borderColor = UIColor(Theme.accent).resolvedColor(with: traitCollection).cgColor
        let frame = frame.insetBy(dx: -2, dy: -2)
        if self.frame != frame { self.frame = frame }
        let height = min(40, frame.height * 0.5)
        left.frame = CGRect(x: -3, y: (bounds.height - height) / 2, width: 8, height: height)
        right.frame = CGRect(x: bounds.width - 5, y: (bounds.height - height) / 2, width: 8, height: height)
    }

    /// Only its handles take touches: the rest is the picture's.
    func takes(_ point: CGPoint) -> Bool { hit(convert(point, from: superview)) != nil }

    private func hit(_ point: CGPoint) -> UIView? { [left, right].first { !$0.isHidden && $0.frame.insetBy(dx: -16, dy: -14).contains(point) } }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { hit(point) != nil }

    @objc private func dragged(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began: start = hit(pan.location(in: self)) === left ? -bounds.width : bounds.width
        case .changed, .ended, .cancelled:
            // Its middle stays, so what one side moves the other does too.
            let moved = pan.translation(in: superview).x * (start < 0 ? -2 : 2)
            change(max(abs(start) + moved, 40), pan.state != .changed)
        default: break
        }
    }
}

/// The cell of a table while it's written in, in its own place and with its own look.
final class PaperCellField: UITextView, UITextViewDelegate {
    var cell = PaperCell(line: UUID(), row: 0, column: 0)
    private let model: PaperModel
    private var isSetting = false

    init(model: PaperModel) {
        self.model = model
        super.init(frame: .zero, textContainer: nil)
        delegate = self
        isScrollEnabled = false
        textContainer.lineFragmentPadding = 0
        layer.borderWidth = 1.5
        inputAssistantItem.leadingBarButtonGroups = []
        inputAssistantItem.trailingBarButtonGroups = []
        backgroundColor = .clear
        tintColor = UIColor(Theme.accent)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var undoManager: UndoManager? { model.undo }

    func set(_ words: String, _ look: [NSAttributedString.Key: Any], pad: CGSize, accent: UIColor) {
        layer.borderColor = accent.resolvedColor(with: traitCollection).cgColor
        keyboardAppearance = traitCollection.userInterfaceStyle == .dark ? .dark : .light
        let inset = UIEdgeInsets(top: pad.height, left: pad.width, bottom: 0, right: pad.width - 1)
        if textContainerInset != inset { textContainerInset = inset }
        accessibilityLabel = String(localized: "Row \(cell.row + 1), column \(cell.column + 1)")
        // What's being composed isn't touched.
        if markedTextRange == nil, text != words || typingAttributes[.font] as? UIFont != look[.font] as? UIFont {
            isSetting = true
            let place = selectedRange
            attributedText = NSAttributedString(string: words, attributes: look)
            selectedRange = NSRange(location: min(place.location, (words as NSString).length), length: 0)
            isSetting = false
        }
        typingAttributes = look
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        switch text {
        case "\n": model.nextRow(); return false
        case "\t": model.nextColumn(1); return false
        default:
            guard text.contains(where: \.isNewline) else { return true }
            // A cell is one paragraph.
            insertText(text.split(whereSeparator: \.isNewline).joined(separator: " "))
            return false
        }
    }

    override func insertText(_ text: String) {
        switch text {
        case "\n": model.nextRow()
        case "\t": model.nextColumn(1)
        default: super.insertText(text)
        }
    }

    func textViewDidChange(_ textView: UITextView) {
        guard !isSetting, markedTextRange == nil else { return }
        model.write(text, in: cell)
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        // To another cell it goes with the keyboard still up.
        if model.cell == cell { model.endCell() }
    }

    override var keyCommands: [UIKeyCommand]? {
        let back = UIKeyCommand(input: "\t", modifierFlags: .shift, action: #selector(goBack)), next = UIKeyCommand(input: "\t", modifierFlags: [], action: #selector(goOn))
        let out = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(leave))
        for key in [back, next, out] { key.wantsPriorityOverSystemBehavior = true }
        return [back, next, out]
    }

    @objc private func goBack() { model.nextColumn(-1) }
    @objc private func goOn() { model.nextColumn(1) }
    @objc private func leave() { model.endCell() }
}
#endif
