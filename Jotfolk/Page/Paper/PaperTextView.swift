#if os(iOS)
import JotfolkCore
import JotfolkDesign
import SwiftUI
import UIKit

/// The document itself: one text from beginning to end, as in Word, across the screen or on its
/// sheets. The words are laid out by the galley; here is what's done to them with the fingers and the
/// keys, and what goes over and under them.
final class PaperTextView: UITextView, UITextViewDelegate {
    let model: PaperModel
    private var galley: PaperGalley { model.galley }

    /// How big the sheets are; nil, as wide as fits.
    private(set) var zoom: CGFloat?
    private var fitted: Fit?
    private struct Fit: Equatable { var width: CGFloat, height: CGFloat, sight: PaperSight, zoom: CGFloat?, setup: PaperSetup, letters: UIContentSizeCategory }

    private var backs: [Int: PaperBack] = [:]
    private var spots: [PaperSpotView.Key: PaperSpotView] = [:]
    private var places: [UUID: UIView] = [:]
    private var pictureFrame: PaperPictureFrame?
    private(set) var field: PaperCellField?
    private var isQuiet = false
    private var lastSelection = NSRange(location: 0, length: 0)
    private var going: Task<Void, Never>?
    private var pagesKnown = 1
    private var pinch: (zoom: CGFloat, at: CGPoint)?
    private var fading: Task<Void, Never>?

    /// Above the first sheet and beside it.
    private static let margin: CGFloat = 14
    private static let gutter: CGFloat = 20

    init(model: PaperModel) {
        self.model = model
        super.init(frame: .zero, textContainer: model.galley.container)
        delegate = self
        backgroundColor = .clear
        isEditable = model.canEdit
        isSelectable = true
        alwaysBounceVertical = true
        contentInsetAdjustmentBehavior = .never
        keyboardDismissMode = .interactive
        allowsEditingTextAttributes = model.canEdit
        supportsAdaptiveImageGlyph = false
        allowedWritingToolsResultOptions = .plainText
        tintColor = UIColor(Theme.accent)
        accessibilityLabel = String(localized: "Document")
        // The app has its own row of tools over the keyboard.
        inputAssistantItem.leadingBarButtonGroups = []
        inputAssistantItem.trailingBarButtonGroups = []
        let pinching = UIPinchGestureRecognizer(target: self, action: #selector(pinched))
        pinching.name = "paper"
        addGestureRecognizer(pinching)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: PaperTextView, _: UITraitCollection) in view.setNeedsLayout() }
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: PaperTextView, _: UITraitCollection) in view.redress() }
        redress()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var undoManager: UndoManager? { model.undo }

    private var isOnSheets: Bool { model.sight == .sheets }

    private func redress() {
        // The sheets are white by day and by night; the keyboard isn't.
        keyboardAppearance = traitCollection.userInterfaceStyle == .dark ? .dark : .light
        for back in backs.values { back.redress(isDark: traitCollection.userInterfaceStyle == .dark) }
        galley.redrawAll()
    }

    // MARK: - Fitting

    /// The room between a sheet's text and the view's top and left.
    private func fit() {
        guard bounds.width > 40 else { return }
        let new = Fit(width: bounds.width, height: bounds.height, sight: model.sight, zoom: zoom, setup: model.setup, letters: traitCollection.preferredContentSizeCategory)
        guard new != fitted else { return }
        let old = fitted
        fitted = new
        // A keyboard that comes up takes height, and nothing has to be set again for it.
        if let old, old.width == new.width, old.sight == new.sight, old.zoom == new.zoom, old.setup == new.setup, old.letters == new.letters { inset(); sizeUp(); return }
        if old == nil { relay() } else { holding { relay() } }
    }

    private func relay() {
        let ink = ink()
        inset(ink)
        willRelay(always: true)
        galley.set(galley.lines, ink: ink)
        pagesKnown = max(1, galley.pages)
        for back in backs.values { back.removeFromSuperview() }
        backs = [:]
        clearSpots()
        didRelay()
    }

    private func ink() -> PaperInk {
        let setup = model.setup
        guard isOnSheets else {
            let size = UIFontMetrics(forTextStyle: .body).scaledValue(for: 17, compatibleWith: traitCollection)
            return PaperInk(writing: setup, width: min(bounds.width - Self.gutter * 2, Theme.readingWidth), size: min(size, 42))
        }
        return PaperInk(sheets: setup, scale: scale)
    }

    /// As wide as the view lets it, without growing past what's comfortable on a big one.
    var fitScale: CGFloat {
        let side: CGFloat = bounds.width < 500 ? 8 : 32
        return min(max((bounds.width - side * 2) / model.setup.paper.width, 0.2), 1.3)
    }
    var scale: CGFloat { max(zoom ?? fitScale, fitScale * 0.98) }
    /// The sizes a pinch settles on.
    private var stops: [CGFloat?] { [nil] + [1, 1.5, 2].filter { $0 > fitScale * 1.06 } }

    private func inset(_ given: PaperInk? = nil) {
        let ink = given ?? galley.ink
        let new: UIEdgeInsets
        if ink.isPaper {
            let sheet = model.setup.paper.width * ink.scale
            let left = max((bounds.width - sheet) / 2, 8)
            new = UIEdgeInsets(top: Self.margin + model.setup.margins.top * ink.scale, left: left + model.setup.margins.left * ink.scale, bottom: 0, right: 0)
        } else {
            new = UIEdgeInsets(top: 18, left: max((bounds.width - ink.width) / 2, 0), bottom: 0, right: 0)
        }
        if textContainerInset != new { textContainerInset = new }
    }

    /// The whole text again with another look, another paper or another size.
    func restyle() {
        guard fitted != nil else { return }
        fitted = nil
        holding { fit() }
    }

    /// Seen the other way.
    func turn() {
        guard fitted != nil else { return }
        let still = UIAccessibility.isReduceMotionEnabled
        let old = snapshotView(afterScreenUpdates: false)
        holding { fit() }
        // One gives way to the other.
        guard let old, let superview, !still else { return }
        old.frame = frame
        superview.addSubview(old)
        UIView.animate(withDuration: 0.24, animations: { old.alpha = 0 }, completion: { _ in old.removeFromSuperview() })
    }

    override var contentSize: CGSize {
        get { super.contentSize }
        set {
            guard fitted != nil else { super.contentSize = newValue; return }
            let wanted = wantedSize
            if super.contentSize != wanted { super.contentSize = wanted }
        }
    }

    private var wantedSize: CGSize {
        let ink = galley.ink
        guard ink.isPaper else {
            let end = galley.manager.usedRect(for: galley.container).maxY
            let known = galley.pending == nil ? end : max(end, super.contentSize.height - textContainerInset.top - tail)
            return CGSize(width: bounds.width, height: textContainerInset.top + known + tail)
        }
        let sheet = model.setup.paper.width * ink.scale
        return CGSize(width: max(bounds.width, sheet + 16), height: Self.margin * 2 + CGFloat(pagesKnown) * galley.pitch - 18)
    }

    /// Room to write the last line in the middle of the screen, not at its foot.
    private var tail: CGFloat { max(120, (fitted?.height ?? 600) * 0.4) }

    private func sizeUp() {
        if galley.pending == nil { pagesKnown = galley.pages } else { pagesKnown = max(pagesKnown, galley.pages) }
        contentSize = .zero
        if isOnSheets, model.pages != pagesKnown, galley.pending == nil { model.pages = pagesKnown }
        setNeedsLayout()
    }

    // MARK: - Laying out long texts piece by piece

    /// Only what's in sight and a little more has to be right at once.
    func willRelay(always: Bool = false) {
        guard galley.storage.length > 16_000 || always else { return }
        galley.hold(at: max(contentOffset.y, 0) + max(bounds.height, 600) * 2)
    }

    func didRelay() {
        sizeUp()
        guard galley.pending != nil else { galley.goOn(by: 0); galley.countHeadings(); return }
        going?.cancel()
        going = Task { [weak self] in
            // Not while the keys are going: a letter's place first.
            try? await Task.sleep(for: .milliseconds(180))
            while let self, !Task.isCancelled, galley.pending != nil {
                galley.goOn(by: 4000)
                sizeUp()
                try? await Task.sleep(for: .milliseconds(8))
            }
            guard let self, !Task.isCancelled else { return }
            galley.countHeadings()
            sizeUp()
        }
    }

    // MARK: - Keeping still

    /// Changes the text without it being the person's doing.
    func quietly(_ work: () -> Void) {
        let was = isQuiet
        isQuiet = true
        inputDelegate?.textWillChange(self)
        work()
        inputDelegate?.textDidChange(self)
        isQuiet = was
    }

    /// What's in sight stays where it is while the text changes above it, or as a whole.
    func holding(_ work: () -> Void) {
        let selection = selection, isAtTop = contentOffset.y <= -adjustedContentInset.top + 1
        let anchor = isAtTop && !isFirstResponder ? nil : anchor()
        quietly(work)
        select(selection)
        sizeUp()
        guard let anchor, let index = galley.index(of: anchor.line) else {
            if isAtTop { contentOffset = CGPoint(x: contentOffset.x, y: -adjustedContentInset.top) }
            return
        }
        let top = rowTop(galley.starts[index] + min(anchor.offset, galley.range(of: index).length)) + textContainerInset.top
        let least = -adjustedContentInset.top, most = max(contentSize.height + adjustedContentInset.bottom - bounds.height, least)
        contentOffset = CGPoint(x: min(contentOffset.x, max(contentSize.width - bounds.width, 0)), y: min(max(top - anchor.y, least), most))
    }

    /// Something to come back to: the caret if it's seen, or else the first line in sight.
    private func anchor() -> (line: UUID, offset: Int, y: CGFloat)? {
        guard galley.storage.length > 0, fitted != nil, galley.lines.count > 0 else { return nil }
        func from(_ offset: Int) -> (UUID, Int, CGFloat) {
            let index = galley.line(at: offset)
            return (galley.lines[index].id, offset - galley.starts[index], rowTop(offset) + textContainerInset.top - contentOffset.y)
        }
        if isFirstResponder, galley.pending.map({ selectedRange.location < $0 }) ?? true {
            let caret = from(selectedRange.location)
            if caret.2 > adjustedContentInset.top - 10, caret.2 < bounds.height - adjustedContentInset.bottom { return caret }
        }
        let y = contentOffset.y + adjustedContentInset.top - textContainerInset.top
        return from(galley.manager.characterIndex(for: CGPoint(x: 1, y: max(y, 0) + 1), in: galley.container, fractionOfDistanceBetweenInsertionPoints: nil))
    }

    private func rowTop(_ offset: Int) -> CGFloat {
        galley.finish(through: offset)
        guard offset < galley.storage.length else { return 0 }
        return galley.manager.lineFragmentRect(forGlyphAt: galley.manager.glyphIndexForCharacter(at: offset), effectiveRange: nil).minY
    }

    // MARK: - The selection

    var selection: PaperSelection {
        func spot(_ offset: Int) -> PaperSpot {
            let index = galley.line(at: min(offset, galley.end))
            return PaperSpot(line: galley.lines[index].id, offset: min(offset, galley.end) - galley.starts[index])
        }
        let range = selectedRange
        return PaperSelection(start: spot(range.location), end: spot(NSMaxRange(range)))
    }

    func select(_ selection: PaperSelection, scrolls: Bool = false) {
        func offset(_ spot: PaperSpot) -> Int? {
            galley.index(of: spot.line).map { galley.starts[$0] + min(spot.offset, galley.range(of: $0).length) }
        }
        let start = offset(selection.start) ?? offset(selection.end) ?? min(selectedRange.location, galley.end), end = max(offset(selection.end) ?? start, start)
        let range = NSRange(location: start, length: end - start)
        let was = isQuiet
        isQuiet = true
        if selectedRange != range { selectedRange = range }
        isQuiet = was
        lastSelection = range
        model.didMove(byTyping: false)
        if scrolls { reveal(range) }
        setNeedsLayout()
    }

    /// Brings a part of the text to where it's seen.
    func reveal(_ range: NSRange, animated: Bool = true) {
        galley.finish(through: NSMaxRange(range))
        sizeUp()
        layoutIfNeeded()
        let row = rowTop(range.location) + textContainerInset.top
        let top = contentOffset.y + adjustedContentInset.top, foot = contentOffset.y + bounds.height - adjustedContentInset.bottom
        let glyph = galley.manager.glyphIndexForCharacter(at: min(range.location, galley.end)), height = galley.manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).height
        let x = galley.manager.location(forGlyphAt: glyph).x + textContainerInset.left
        var to = contentOffset
        // Out of sight, it comes to a third of the way down; near an edge, only what's needed.
        if row < top - bounds.height || row > foot + bounds.height || range.length > 0 && (row < top || row + height > foot) {
            to.y = row - adjustedContentInset.top - (foot - top) * 0.3
        } else if row < top + 4 { to.y = row - adjustedContentInset.top - 12 } else if row + height > foot - 8 { to.y = row + height + 16 - bounds.height + adjustedContentInset.bottom }
        if contentSize.width > bounds.width, x < to.x + 20 || x > to.x + bounds.width - 40 { to.x = min(max(x - bounds.width * 0.3, 0), contentSize.width - bounds.width) }
        to.y = min(max(to.y, -adjustedContentInset.top), max(contentSize.height + adjustedContentInset.bottom - bounds.height, -adjustedContentInset.top))
        if to != contentOffset { setContentOffset(to, animated: animated && !UIAccessibility.isReduceMotionEnabled) }
    }

    func keepCaretInSight() {
        guard isFirstResponder else { if let field { scrollRectToVisible(field.frame.insetBy(dx: 0, dy: -20), animated: false) }; return }
        layoutIfNeeded()
        reveal(NSRange(location: NSMaxRange(selectedRange), length: 0), animated: false)
    }

    /// Goes to a line and leaves it near the top.
    func go(to id: UUID) {
        guard let index = galley.index(of: id) else { return }
        galley.finish(through: galley.starts[index])
        sizeUp()
        let y = rowTop(galley.starts[index]) + textContainerInset.top - adjustedContentInset.top - 24
        let most = max(contentSize.height + adjustedContentInset.bottom - bounds.height, -adjustedContentInset.top)
        setContentOffset(CGPoint(x: contentOffset.x, y: min(max(y, -adjustedContentInset.top), most)), animated: !UIAccessibility.isReduceMotionEnabled)
    }

    /// The caret at a place of the text, in the window.
    func point(at offset: Int) -> CGPoint? {
        guard offset <= galley.end else { return nil }
        galley.finish(through: offset)
        let glyph = galley.manager.glyphIndexForCharacter(at: offset)
        let row = galley.manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil), at = galley.manager.location(forGlyphAt: glyph)
        return convert(CGPoint(x: row.minX + at.x + textContainerInset.left, y: row.maxY - 8 + textContainerInset.top), to: nil)
    }

    /// The text ends where the last line does: the end after it is the galley's own.
    override var endOfDocument: UITextPosition { position(from: super.beginningOfDocument, offset: galley.end) ?? super.endOfDocument }

    override func selectAll(_ sender: Any?) { selectedRange = NSRange(location: 0, length: galley.end) }

    override func caretRect(for position: UITextPosition) -> CGRect {
        let rect = super.caretRect(for: position)
        guard model.picked == nil else { return .zero }
        // As tall as the letters, not as the space between lines.
        let offset = offset(from: beginningOfDocument, to: position), index = galley.line(at: min(max(offset, 0), galley.end)), line = galley.lines[index]
        guard line.object == nil else { return rect }
        let font = galley.ink.font(of: galley.ink.style(of: line), model.typing ?? line.rich.marks(at: max(offset - galley.starts[index] - 1, 0))), height = min(font.lineHeight, rect.height)
        return CGRect(x: rect.minX, y: rect.maxY - height, width: 2, height: height)
    }

    override func selectionRects(for range: UITextRange) -> [UITextSelectionRect] {
        model.picked == nil ? super.selectionRects(for: range) : []
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        guard !isQuiet, fitted != nil else { return }
        var range = selectedRange
        let end = galley.end
        if NSMaxRange(range) > end { range = NSRange(location: min(range.location, end), length: max(end - min(range.location, end), 0)) }
        if range.length == 0, markedTextRange == nil {
            let index = galley.line(at: range.location)
            if galley.lines[index].object != nil {
                // There's no writing beside a thing: the caret takes it whole, and goes on past it.
                let start = galley.starts[index], whole = NSRange(location: start, length: 1)
                if lastSelection == whole, range.location > start, index + 1 < galley.lines.count {
                    range = NSRange(location: galley.starts[index + 1], length: 0)
                } else if lastSelection == whole, range.location == start, index > 0 {
                    range = NSRange(location: galley.starts[index] - 1, length: 0)
                } else {
                    range = whole
                }
            }
        }
        if range != selectedRange {
            isQuiet = true
            selectedRange = range
            isQuiet = false
        }
        // A letter just typed moves the caret one on: that isn't going somewhere else.
        let isTyping = model.typing != nil && range.length == 0 && abs(range.location - lastSelection.location) <= 1 && isInserting
        lastSelection = range
        model.didMove(byTyping: isTyping)
        setNeedsLayout()
    }

    private var isInserting = false

    // MARK: - Writing

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        guard model.canEdit else { return false }
        let range = NSRange(location: min(range.location, galley.end), length: max(0, min(NSMaxRange(range), galley.end) - min(range.location, galley.end)))
        // Letters being composed go straight in: they're settled when they're done.
        if markedTextRange != nil { model.willEdit(.typing); return true }
        if !model.canType(text, in: range) { return false }
        model.willEdit(text.isEmpty ? .erasing : .typing)
        return true
    }

    /// The keyboard has already asked whether it may; what writes by other ways hasn't.
    override func insertText(_ text: String) {
        guard model.canEdit else { return }
        if markedTextRange == nil {
            let range = NSRange(location: min(selectedRange.location, galley.end), length: min(NSMaxRange(selectedRange), galley.end) - min(selectedRange.location, galley.end))
            guard model.canType(text, in: range) else { return }
            if range != selectedRange { selectedRange = range }
            model.willEdit(.typing)
        }
        isInserting = true
        super.insertText(text)
        isInserting = false
    }

    override func deleteBackward() {
        guard model.canEdit else { return }
        if markedTextRange == nil, model.erase(backward: true) { return }
        super.deleteBackward()
    }

    func textViewDidChange(_ textView: UITextView) {
        guard !isQuiet else { return }
        model.settle()
        if text.isEmpty { setNeedsLayout() }
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
        model.endCell()
        model.didBegin()
    }

    func textViewDidEndEditing(_ textView: UITextView) { model.didEnd() }

    func textViewWritingToolsDidEnd(_ textView: UITextView) { model.settle() }

    // MARK: Keys

    override func toggleBoldface(_ sender: Any?) { model.toggle(.bold) }
    override func toggleItalics(_ sender: Any?) { model.toggle(.italic) }
    override func toggleUnderline(_ sender: Any?) { model.toggle(.underline) }

    override var keyCommands: [UIKeyCommand]? {
        guard model.canEdit else { return super.keyCommands }
        func key(_ title: String.LocalizationValue, _ input: String, _ flags: UIKeyModifierFlags, _ value: String) -> UIKeyCommand {
            let command = UIKeyCommand(title: String(localized: title), action: #selector(pressed), input: input, modifierFlags: flags, propertyList: value)
            command.wantsPriorityOverSystemBehavior = true
            return command
        }
        return (super.keyCommands ?? []) + [
            key("Left", "l", [.command, .shift], "left"), key("Center", "e", [.command, .shift], "center"),
            key("Right", "r", [.command, .shift], "right"), key("Justified", "j", [.command, .shift], "justify"),
            key("Text", "0", [.command, .alternate], "body"), key("Heading 1", "1", [.command, .alternate], "heading1"),
            key("Heading 2", "2", [.command, .alternate], "heading2"), key("Heading 3", "3", [.command, .alternate], "heading3"),
            key("Page Break", "\r", .command, "break"), key("New Line", "\r", .shift, "line"),
            key("Less Indent", "\t", .shift, "outdent"), key("More Indent", "\t", [], "indent"),
        ]
    }

    @objc private func pressed(_ command: UIKeyCommand) {
        guard let value = command.propertyList as? String else { return }
        switch value {
        case "break": model.breakPage()
        case "line": model.softBreak()
        case "outdent": model.indent(by: -1)
        case "indent": model.tab()
        default: if let align = PaperAlign(rawValue: value) { model.align(align) } else if let role = PaperRole(rawValue: value) { model.style(role) }
        }
    }

    // MARK: Copy and paste

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)) { return model.canEdit && PaperClip.hasSomething }
        if model.picked != nil { return action == #selector(copy(_:)) || (model.canEdit && [#selector(cut(_:)), #selector(delete(_:))].contains(action)) }
        return super.canPerformAction(action, withSender: sender)
    }

    override func copy(_ sender: Any?) { PaperClip.put(model.selected(), galley.ink.setup, model.pictures) }

    override func cut(_ sender: Any?) {
        guard model.canEdit, selectedRange.length > 0 else { return }
        copy(sender)
        model.replaceSelection(with: [])
    }

    override func delete(_ sender: Any?) { if model.canEdit { model.replaceSelection(with: []) } }

    override func paste(_ sender: Any?) {
        guard model.canEdit else { return }
        model.paste(PaperClip.take(model.pictures))
    }

    func textDraggableView(_ view: any UIView & UITextDraggable, itemsForDrag request: any UITextDragRequest) -> [UIDragItem] {
        // Words can be carried to another place; a table or a picture only cut and pasted.
        let start = offset(from: beginningOfDocument, to: request.dragRange.start), end = offset(from: beginningOfDocument, to: request.dragRange.end)
        let lines = galley.lines[galley.line(at: start)...galley.line(at: end)]
        return lines.allSatisfy(\.isWords) ? request.suggestedItems : []
    }

    // MARK: - Sizes with two fingers

    @objc private func pinched(_ pinch: UIPinchGestureRecognizer) {
        guard isOnSheets else { return }
        switch pinch.state {
        case .began:
            let at = pinch.location(in: self)
            self.pinch = (scale, CGPoint(x: at.x - bounds.midX, y: at.y - bounds.midY))
        case .changed:
            guard let start = self.pinch else { return }
            // Past the ends it gives, but less and less.
            let wanted = start.zoom * pinch.scale, low = fitScale, high = max(2, fitScale)
            let to = wanted < low ? low * pow(wanted / low, 0.4) : wanted > high ? high * pow(wanted / high, 0.4) : wanted
            layer.sublayerTransform = grow(to / start.zoom, at: start.at)
        case .ended, .cancelled, .failed:
            guard let start = self.pinch else { return }
            let wanted = start.zoom * pinch.scale * (pinch.velocity > 1.5 ? 1.15 : pinch.velocity < -1.5 ? 0.87 : 1)
            let stop = pinch.state == .ended ? stops.min { abs(log(($0 ?? fitScale) / wanted)) < abs(log(($1 ?? fitScale) / wanted)) } ?? nil : zoom
            settle(on: stop, from: start)
        default: break
        }
    }

    private func grow(_ by: CGFloat, at: CGPoint) -> CATransform3D {
        CATransform3DScale(CATransform3DMakeTranslation(at.x * (1 - by), at.y * (1 - by), 0), by, by, 1)
    }

    /// The last of the way by itself, and then the letters are set at that size: drawn, not stretched.
    private func settle(on stop: CGFloat?, from start: (zoom: CGFloat, at: CGPoint)) {
        let by = (stop ?? fitScale) / start.zoom, at = CGPoint(x: start.at.x + bounds.midX, y: start.at.y + bounds.midY)
        let end = { [self] in
            layer.sublayerTransform = CATransform3DIdentity
            pinch = nil
            guard zoom != stop else { return }
            // The point between the fingers stays between them.
            let sheet = CGPoint(x: at.x - textContainerInset.left, y: at.y - textContainerInset.top), page = floor(sheet.y / galley.pitch), inPage = sheet.y - page * galley.pitch
            let place = CGPoint(x: at.x - contentOffset.x, y: at.y - contentOffset.y)
            zoom = stop
            quietly { fit() }
            select(selection)
            sizeUp()
            let to = CGPoint(x: sheet.x * by + textContainerInset.left - place.x, y: page * galley.pitch + inPage * by + textContainerInset.top - place.y)
            contentOffset = CGPoint(x: min(max(to.x, 0), max(contentSize.width - bounds.width, 0)),
                                    y: min(max(to.y, -adjustedContentInset.top), max(contentSize.height + adjustedContentInset.bottom - bounds.height, -adjustedContentInset.top)))
            layoutIfNeeded()
        }
        guard !UIAccessibility.isReduceMotionEnabled else { end(); return }
        let target = grow(by, at: start.at), spring = CASpringAnimation(perceptualDuration: 0.26, bounce: 0)
        spring.keyPath = "sublayerTransform"
        spring.fromValue = layer.sublayerTransform
        spring.toValue = target
        CATransaction.begin()
        CATransaction.setCompletionBlock(end)
        layer.sublayerTransform = target
        layer.add(spring, forKey: "zoom")
        CATransaction.commit()
    }

    #if DEBUG
    func zoom(to stop: CGFloat?) { settle(on: stop, from: (scale, .zero)) }
    #endif

    // MARK: - What goes over and under the words

    override func layoutSubviews() {
        fit()
        super.layoutSubviews()
        guard fitted != nil else { return }
        widen()
        // Scrolled past what has a place yet: the rest of the way now.
        if galley.pending != nil, contentOffset.y + bounds.height - textContainerInset.top > galley.limit {
            galley.goOn(by: contentOffset.y + bounds.height * 2 - galley.limit)
            sizeUp()
        }
        arrange()
    }

    /// The view the system draws the words in is as wide as this one: on a sheet wider than the screen
    /// the ends of the rows would be cut.
    private func widen() {
        let ours: [UIView] = Array(backs.values) + Array(spots.values) + Array(places.values) + [field, pictureFrame].compactMap { $0 }
        guard contentSize.width > bounds.width else { return }
        for canvas in subviews where canvas.frame.minX == 0 && canvas.frame.width < contentSize.width && canvas.frame.height > bounds.height && !ours.contains(where: { $0 === canvas }) {
            canvas.frame.size.width = contentSize.width
            for inside in canvas.subviews where inside.frame.minX == 0 && inside.frame.height == canvas.frame.height { inside.frame.size.width = contentSize.width }
        }
    }

    /// The part of the text in sight, in its own measures.
    private var sight: CGRect { CGRect(x: 0, y: contentOffset.y - textContainerInset.top, width: galley.ink.width, height: bounds.height) }

    private func arrange() {
        arrangeBacks()
        guard galley.storage.length > 0 else { return }
        let glyphs = galley.manager.glyphRange(forBoundingRectWithoutAdditionalLayout: sight.insetBy(dx: 0, dy: -40), in: galley.container)
        let characters = galley.manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let first = galley.line(at: characters.location), last = max(first, galley.line(at: max(NSMaxRange(characters) - 1, 0)))
        arrangeSpots(first...last)
        arrangePlaces(first...last)
        arrangeField()
        arrangePicture()
    }

    private func arrangeBacks() {
        guard isOnSheets, galley.pitch > 0 else {
            if !backs.isEmpty { for back in backs.values { back.removeFromSuperview() }; backs = [:] }
            return
        }
        let ink = galley.ink, size = CGSize(width: model.setup.paper.width * ink.scale, height: model.setup.paper.height * ink.scale)
        let left = textContainerInset.left - model.setup.margins.left * ink.scale
        let first = max(0, Int((contentOffset.y - Self.margin) / galley.pitch)), last = min(pagesKnown - 1, Int((contentOffset.y + bounds.height) / galley.pitch))
        for (page, back) in backs where page < first || page > last { back.removeFromSuperview(); backs[page] = nil }
        if first <= last {
            for page in first...last {
                let frame = CGRect(x: left, y: Self.margin + CGFloat(page) * galley.pitch, width: size.width, height: size.height)
                let back = backs[page] ?? {
                    let new = PaperBack()
                    insertSubview(new, at: 0)
                    backs[page] = new
                    return new
                }()
                back.show(page, of: pagesKnown, ink, isDark: traitCollection.userInterfaceStyle == .dark)
                if back.frame != frame { back.frame = frame }
            }
        }
        let middle = min(max(Int((contentOffset.y + adjustedContentInset.top + (bounds.height - adjustedContentInset.top - adjustedContentInset.bottom) * 0.4 - Self.margin) / galley.pitch), 0), max(pagesKnown - 1, 0))
        if model.pageShown != middle { model.pageShown = middle }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard isTracking || isDecelerating, isOnSheets else { return }
        if !model.isScrolling { model.isScrolling = true }
        fading?.cancel()
        fading = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.9))
            if !Task.isCancelled { self?.model.isScrolling = false }
        }
    }

    // MARK: Things to touch

    private func clearSpots() {
        for spot in spots.values { spot.removeFromSuperview() }
        spots = [:]
        for place in places.values { place.removeFromSuperview() }
        places = [:]
    }

    /// Over each box, table or picture in sight there's something that takes the touch in its place.
    private func arrangeSpots(_ seen: ClosedRange<Int>) {
        var wanted: [PaperSpotView.Key: CGRect] = [:]
        let inset = textContainerInset
        for index in seen {
            let line = galley.lines[index]
            if galley.pending.map({ galley.starts[index] >= $0 }) ?? false { break }
            if line.type == .todo, line.isWords, model.canEdit, let box = galley.manager.markerFrame(index, galley) {
                wanted[.init(line: line.id, kind: .box)] = box.insetBy(dx: -max(6, (40 - box.width) / 2), dy: -max(4, (36 - box.height) / 2)).offsetBy(dx: inset.left, dy: inset.top)
            } else if line.object != nil || line.isFixed {
                wanted[.init(line: line.id, kind: .thing)] = galley.frame(of: index).offsetBy(dx: inset.left, dy: inset.top)
            }
        }
        for (key, spot) in spots where wanted[key] == nil { spot.removeFromSuperview(); spots[key] = nil }
        for (key, frame) in wanted {
            let spot = spots[key] ?? {
                let new = PaperSpotView(key) { [weak self] in self?.touched(key, at: $0) }
                if let field { insertSubview(new, belowSubview: field) } else { addSubview(new) }
                spots[key] = new
                return new
            }()
            if spot.frame != frame { spot.frame = frame }
        }
    }

    /// A touch on a thing isn't one on the text under it.
    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        if recognizer.name != "paper", !(recognizer is UIPanGestureRecognizer) {
            let at = recognizer.location(in: self)
            if spots.values.contains(where: { $0.frame.contains(at) }) || field?.frame.contains(at) == true || pictureFrame?.takes(at) == true { return false }
        }
        return super.gestureRecognizerShouldBegin(recognizer)
    }

    private func touched(_ key: PaperSpotView.Key, at point: CGPoint) {
        guard let index = galley.index(of: key.line) else { return }
        if key.kind == .box { tick(index); return }
        let line = galley.lines[index], top = galley.frame(of: index).minY + textContainerInset.top, plan = galley.plan(of: line.id)
        let row = plan?.tops.lastIndex { top + $0 <= point.y } ?? 0
        switch line.object {
        case .table:
            guard model.canEdit, let figure = galley.figure(index) as? PaperTableFigure else { return }
            var x = point.x - textContainerInset.left, column = 0
            while column + 1 < figure.widths.count, x > figure.widths[column] { x -= figure.widths[column]; column += 1 }
            model.begin(PaperCell(line: line.id, row: min(row, figure.table.rowCount - 1), column: column))
        case .contents:
            if let heading = (galley.figure(index) as? PaperContentsFigure)?.heading(row) { go(to: heading.id) } else { pick(index) }
        case .formula: if model.canEdit { model.asks = .formula(line.id) }
        case .picture where line.type == .canvas, .sheets: model.open(line.id)
        case .picture, .rule: pick(index)
        case nil: model.open(line.id)
        }
    }

    private func pick(_ index: Int) {
        guard model.canEdit else { return }
        model.endCell()
        let line = galley.lines[index].id
        select(PaperSelection(start: PaperSpot(line: line, offset: 0), end: PaperSpot(line: line, offset: 1)))
    }

    /// The box is filled and the tick drawn in it, and the words are crossed out behind.
    private func tick(_ index: Int) {
        let line = galley.lines[index]
        guard let box = galley.manager.markerFrame(index, galley)?.offsetBy(dx: textContainerInset.left, dy: textContainerInset.top) else { return }
        if Haptics.isEnabled { UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.75) }
        model.tick(line.id)
        guard !line.isChecked, !UIAccessibility.isReduceMotionEnabled, let index = galley.index(of: line.id), galley.lines[index].isChecked else { return }
        let fill = CAShapeLayer(), mark = CAShapeLayer(), ink = galley.ink
        galley.manager.ticking = line.id
        galley.redraw(index)
        fill.frame = box
        fill.path = UIBezierPath(roundedRect: CGRect(origin: .zero, size: box.size), cornerRadius: box.width * 0.26).cgPath
        fill.fillColor = ink.color(Theme.accent).resolvedColor(with: traitCollection).cgColor
        mark.path = PaperLayoutManager.tick(in: CGRect(origin: .zero, size: box.size))
        mark.strokeColor = UIColor.white.cgColor
        mark.fillColor = nil
        mark.lineWidth = box.width * 0.12
        mark.lineCap = .round
        mark.lineJoin = .round
        fill.addSublayer(mark)
        layer.addSublayer(fill)
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self else { return }
            if galley.manager.ticking == line.id { galley.manager.ticking = nil }
            if let index = galley.index(of: line.id) { galley.redraw(index) }
            // Once the drawn one is in its place.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { fill.removeFromSuperlayer() }
        }
        let pop = CASpringAnimation(perceptualDuration: 0.3, bounce: 0.35)
        pop.keyPath = "transform.scale"
        pop.fromValue = 0.6
        pop.toValue = 1
        fill.add(pop, forKey: "pop")
        let draw = CABasicAnimation(keyPath: "strokeEnd")
        draw.fromValue = 0
        draw.toValue = 1
        draw.duration = 0.26
        draw.timingFunction = CAMediaTimingFunction(name: .easeOut)
        mark.add(draw, forKey: "draw")
        CATransaction.commit()
    }

    /// While an agent is out, each line in sight says which block it is, for its cursor to stand on it.
    private func arrangePlaces(_ seen: ClosedRange<Int>) {
        guard let stage = model.stage, stage.actors.contains(where: \.isOut) else {
            if !places.isEmpty { for place in places.values { place.removeFromSuperview() }; places = [:] }
            return
        }
        let wanted = Set(seen.map { galley.lines[$0].id })
        for (id, place) in places where !wanted.contains(id) { place.removeFromSuperview(); places[id] = nil }
        for index in seen {
            let id = galley.lines[index].id, frame = galley.frame(of: index).offsetBy(dx: textContainerInset.left, dy: textContainerInset.top)
            let place = places[id] ?? {
                let new = UIView()
                new.isUserInteractionEnabled = false
                insertSubview(new, at: 0)
                stage.anchors.add(new, .block(model.home(id), in: model.page.uuid))
                places[id] = new
                return new
            }()
            if place.frame != frame { place.frame = frame }
        }
    }

    // MARK: A cell

    func show(_ cell: PaperCell) {
        guard let index = galley.index(of: cell.line), let figure = galley.figure(index) as? PaperTableFigure else { return }
        let old = field?.cell
        let field = field ?? {
            let new = PaperCellField(model: model)
            addSubview(new)
            self.field = new
            return new
        }()
        if let old, old != cell { (galley.index(of: old.line).map(galley.figure) as? PaperTableFigure)?.writing = nil }
        galley.keep(widths: figure.widths, for: cell.line)
        field.cell = cell
        refresh(cell)
        field.selectedRange = NSRange(location: (field.text as NSString).length, length: 0)
        if !field.isFirstResponder { field.becomeFirstResponder() }
        let frame = field.frame.insetBy(dx: 0, dy: -24)
        let foot = contentOffset.y + bounds.height - adjustedContentInset.bottom
        if frame.maxY > foot || frame.minY < contentOffset.y + adjustedContentInset.top { scrollRectToVisible(frame, animated: true) }
    }

    /// The table changed: the field is where its cell is now, with what it says.
    func refresh(_ cell: PaperCell) {
        guard let field, field.cell == cell, let index = galley.index(of: cell.line), case .table(let table) = galley.lines[index].object,
              cell.row < table.rowCount, cell.column < table.columnCount, let figure = galley.figure(index) as? PaperTableFigure else { model.endCell(); return }
        figure.writing = (cell.row, cell.column)
        let look = PaperTableFigure.attributes(table, cell.row, cell.column, figure.size, galley.ink)
        field.set(table[cell.row, cell.column], look, pad: figure.pad, accent: galley.ink.color(Theme.accent))
        arrangeField()
        galley.redraw(index)
    }

    /// Its columns are shared out again: there's one more, or one less.
    func galleyForgetsWidths(_ line: UUID) { galley.keep(widths: nil, for: line) }

    private func arrangeField() {
        guard let field, let index = galley.index(of: field.cell.line), let figure = galley.figure(index) as? PaperTableFigure, let plan = galley.plan(of: field.cell.line),
              field.cell.row < plan.tops.count, field.cell.column < figure.widths.count else { return }
        let top = galley.frame(of: index).minY + textContainerInset.top + plan.tops[field.cell.row]
        let frame = figure.frame(column: field.cell.column, in: CGRect(x: textContainerInset.left, y: top, width: galley.ink.width, height: figure.heights[field.cell.row]))
        if field.frame != frame { field.frame = frame }
    }

    func hideCell(_ cell: PaperCell) {
        let old = field
        field = nil
        galley.keep(widths: nil, for: cell.line)
        if let index = galley.index(of: cell.line) { holding { galley.reset(index, to: galley.lines[index]) } }
        old?.removeFromSuperview()
        if !isFirstResponder { model.didEnd() }
    }

    // MARK: A picture

    private func arrangePicture() {
        guard let id = model.picked, model.canEdit, let index = galley.index(of: id) else {
            pictureFrame?.removeFromSuperview()
            pictureFrame = nil
            return
        }
        let row = galley.frame(of: index).offsetBy(dx: textContainerInset.left, dy: textContainerInset.top)
        let frame = (galley.figure(index) as? PaperPhotoFigure)?.frame(in: row) ?? row
        let view = pictureFrame ?? {
            let new = PaperPictureFrame()
            addSubview(new)
            pictureFrame = new
            return new
        }()
        view.show(frame, resizes: galley.figure(index) is PaperPhotoFigure) { [weak self] width, isDone in
            guard let self else { return }
            model.widen(id, to: width / galley.ink.width, isDone: isDone)
            arrangePicture()
        }
    }
}
#endif
