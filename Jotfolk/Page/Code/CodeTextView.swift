#if os(iOS)
import JotfolkCore
import JotfolkDesign
import SwiftUI
import UIKit

/// The code itself: numbered lines that wrap under their own indentation, colored as they're
/// written, with pieces that fold away.
final class CodeTextView: UITextView, UITextViewDelegate, @preconcurrency NSLayoutManagerDelegate, @preconcurrency NSTextStorageDelegate {
    private let model: CodeModel
    private let storage = NSTextStorage()
    private let gutter = CodeGutter()
    private let band = UIView()
    private let errorBand = UIView()
    private let pair = [UIView(), UIView()]

    private(set) var starts = [0]
    private var tokens: [CodeHighlighter.Token] = []
    private(set) var folds: [CodeFold] = []
    /// The first lines of what's folded away.
    private(set) var folded: Set<Int> = []
    /// The lines that don't show.
    private var tucked = IndexSet()
    private var lastText = ""
    /// What changed since the colors were last worked out, and in the edit going on.
    private var pending: (range: NSRange, delta: Int)?
    private var latest: (range: NSRange, delta: Int)?
    /// The text read once for all: colors, folds and pairs. Nil while it's behind what's written.
    private var reading: CodeReading?
    private var isReading = false
    /// Past this a text is read aside, so the keys never wait for it.
    private static let short = 6_000
    private var isLoading = false
    private var needsStyle = true

    static let sizeKey = "codeTextSize"

    init(model: CodeModel) {
        self.model = model
        // The older layout: it can give a line no height, which is how pieces fold.
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        super.init(frame: .zero, textContainer: container)
        layout.delegate = self
        storage.delegate = self
        delegate = self

        backgroundColor = .clear
        alwaysBounceVertical = true
        contentInsetAdjustmentBehavior = .never
        keyboardDismissMode = .interactive
        autocorrectionType = .no
        autocapitalizationType = .none
        spellCheckingType = .no
        smartQuotesType = .no
        smartDashesType = .no
        smartInsertDeleteType = .no
        inlinePredictionType = .no
        writingToolsBehavior = .none
        isFindInteractionEnabled = true
        isEditable = model.canEdit
        inputAssistantItem.leadingBarButtonGroups = []
        inputAssistantItem.trailingBarButtonGroups = []
        tintColor = UIColor(Theme.accent)
        accessibilityLabel = String(localized: "Code")

        for (view, color) in [(band, UIColor(Theme.accent).withAlphaComponent(0.07)), (errorBand, UIColor(Theme.overdue).withAlphaComponent(0.12))] {
            view.backgroundColor = color
            view.isUserInteractionEnabled = false
            view.isHidden = true
            insertSubview(view, at: 0)
        }
        for view in pair {
            view.backgroundColor = UIColor(Theme.accent).withAlphaComponent(0.2)
            view.layer.cornerRadius = 4
            view.isUserInteractionEnabled = false
            view.isHidden = true
            insertSubview(view, at: 2)
        }
        gutter.owner = self
        addSubview(gutter)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: CodeTextView, _: UITraitCollection) in view.restyle() }
        load()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Its look

    /// Points, before the person's text size.
    var size: CGFloat {
        get {
            let kept = UserDefaults.standard.double(forKey: Self.sizeKey)
            return kept > 0 ? kept : 14
        }
        set {
            UserDefaults.standard.set(Double(min(max(newValue, 9), 26)), forKey: Self.sizeKey)
            restyle()
        }
    }

    private var codeFont = UIFont.monospacedSystemFont(ofSize: 14, weight: .regular)
    private var space: CGFloat = 8

    private var base: [NSAttributedString.Key: Any] {
        [.font: codeFont, .foregroundColor: UIColor(Theme.ink)]
    }

    private func restyle() {
        needsStyle = true
        load()
    }

    /// Shows the block's text, when it isn't what's already here.
    func load() {
        let text = model.block.plainText
        guard needsStyle || text != self.text else { return }
        codeFont = UIFontMetrics(forTextStyle: .body).scaledFont(for: .monospacedSystemFont(ofSize: size, weight: .regular), maximumPointSize: 34)
        space = (" " as NSString).size(withAttributes: [.font: codeFont]).width
        let selection = selectedRange
        isLoading = true
        if text != self.text { folded = [] }
        attributedText = NSAttributedString(string: text, attributes: base)
        typingAttributes = base
        needsStyle = false
        pending = nil
        latest = nil
        lastText = text
        starts = CodeFold.lineStarts(text)
        tokens = []
        read()
        color(NSRange(location: 0, length: storage.length), full: true)
        let length = storage.length
        selectedRange = NSRange(location: min(selection.location, length), length: 0)
        isLoading = false
        refold()
        arrange()
    }

    /// The language changed: the same text in other colors.
    func recolor() {
        read()
        color(NSRange(location: 0, length: storage.length), full: true)
        refold()
        arrange()
    }

    private func read() {
        let made = CodeReading(text, language: model.language)
        reading = made
        folds = made.folds
    }

    /// Reads a long text aside, and again if it changed meanwhile.
    private func readAside() {
        guard !isReading else { return }
        isReading = true
        Task { [weak self] in
            while let self {
                let code = lastText, language = model.language
                let made = await Task.detached(priority: .userInitiated) { CodeReading(code, language: language) }.value
                guard code == lastText, language == model.language, markedTextRange == nil else {
                    if markedTextRange != nil { try? await Task.sleep(for: .milliseconds(120)) }
                    continue
                }
                isReading = false
                reading = made
                folds = made.folds
                if let pending { color(pending.range, delta: pending.delta) }
                refold()
                arrange()
                return
            }
        }
    }

    /// Colors what an edit changed, from where the pieces stop being the same to where they are again.
    private func color(_ edited: NSRange, delta: Int = 0, full: Bool = false) {
        guard let new = reading?.tokens else { return }
        var low = edited.location, high = NSMaxRange(edited)
        if full {
            low = 0
            high = storage.length
        } else {
            let old = tokens
            var first = 0
            while first < min(old.count, new.count), old[first] == new[first], new[first].range.upperBound < low { first += 1 }
            var last = 0
            while last < min(old.count, new.count) - first {
                let a = old[old.count - 1 - last], b = new[new.count - 1 - last]
                guard a.kind == b.kind, a.range.lowerBound + delta == b.range.lowerBound, a.range.upperBound + delta == b.range.upperBound, b.range.lowerBound > high else { break }
                last += 1
            }
            for token in new[first..<new.count - last] { low = min(low, token.range.lowerBound); high = max(high, token.range.upperBound) }
            for token in old[first..<old.count - last] {
                low = min(low, token.range.lowerBound)
                if token.range.upperBound > edited.location { high = max(high, token.range.upperBound + delta) }
            }
        }
        tokens = new
        let line = starts[CodeFold.line(of: min(low, storage.length), in: starts)]
        let range = NSRange(location: line, length: min(max(high, line), storage.length) - line)
        storage.beginEditing()
        storage.setAttributes(base, range: range)
        for token in new where token.range.upperBound > range.location && token.range.lowerBound < NSMaxRange(range) && token.range.upperBound <= storage.length {
            storage.addAttribute(.foregroundColor, value: UIColor(CodeColors.color(token.kind)), range: NSRange(token.range))
        }
        hang(range)
        storage.endEditing()
        pending = nil
    }

    /// A long line goes on under its own indentation, two steps in.
    private func hang(_ range: NSRange) {
        let string = storage.string as NSString
        var index = CodeFold.line(of: range.location, in: starts)
        while index < starts.count, starts[index] <= NSMaxRange(range) {
            let start = starts[index], end = index + 1 < starts.count ? starts[index + 1] : string.length
            var lead = 0, at = start
            while at < end {
                let unit = string.character(at: at)
                if unit == 32 { lead += 1 } else if unit == 9 { lead += 4 } else { break }
                at += 1
            }
            let style = NSMutableParagraphStyle()
            style.headIndent = CGFloat(min(lead, 24) + 2) * space
            style.lineSpacing = (codeFont.pointSize * 0.24).rounded()
            style.lineBreakStrategy = []
            style.tabStops = []
            style.defaultTabInterval = space * 4
            if end > start { storage.addAttribute(.paragraphStyle, value: style, range: NSRange(location: start, length: end - start)) }
            index += 1
        }
    }

    // MARK: - Writing

    func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorage.EditActions, range editedRange: NSRange, changeInLength delta: Int) {
        guard !isLoading, editedMask.contains(.editedCharacters) else { return }
        pending = joined(pending, editedRange, delta)
        latest = joined(latest, editedRange, delta)
    }

    /// Several in a row count as one that covers them all.
    private func joined(_ old: (range: NSRange, delta: Int)?, _ editedRange: NSRange, _ delta: Int) -> (range: NSRange, delta: Int) {
        guard let old else { return (editedRange, delta) }
        let low = min(old.range.location, editedRange.location)
        let high = max(NSMaxRange(old.range) + (editedRange.location <= NSMaxRange(old.range) ? delta : 0), NSMaxRange(editedRange))
        return (NSRange(location: low, length: max(high - low, 0)), old.delta + delta)
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        guard markedTextRange == nil, undoManager?.isUndoing != true, undoManager?.isRedoing != true else { return true }
        let selection = Range(selectedRange) ?? 0..<0
        let edit: CodeEdit? = if text.isEmpty {
            range.length == 1 && selection.isEmpty && NSMaxRange(range) == selection.lowerBound ? around(selection) { CodeTyping.backspace(in: $0, selection: $1, language: model.language) } : nil
        } else if range == selectedRange {
            around(selection) { CodeTyping.typed(text, in: $0, selection: $1, language: model.language) }
        } else { nil }
        guard let edit else { return true }
        apply(edit)
        return false
    }

    /// Works out an edit from the lines near the caret alone, when the text is long.
    private func around(_ selection: Range<Int>, _ work: (String, Range<Int>) -> CodeEdit?) -> CodeEdit? {
        guard storage.length > Self.short, selection.count < Self.short, selection.upperBound <= storage.length else { return work(text, selection) }
        var low = starts[max(CodeFold.line(of: selection.lowerBound, in: starts) - 80, 0)]
        // Not from the middle of a comment.
        if let token = tokens.first(where: { $0.range.upperBound > low }), token.range.lowerBound < low { low = token.range.lowerBound }
        let last = CodeFold.line(of: selection.upperBound, in: starts) + 40
        let high = last < starts.count ? starts[last] : storage.length
        let piece = (storage.string as NSString).substring(with: NSRange(location: low, length: high - low))
        guard var edit = work(piece, selection.lowerBound - low..<selection.upperBound - low) else { return nil }
        edit.range = edit.range.lowerBound + low..<edit.range.upperBound + low
        edit.selection = edit.selection.lowerBound + low..<edit.selection.upperBound + low
        return edit
    }

    /// Writes a change as if typed, so it can be undone.
    func apply(_ edit: CodeEdit) {
        guard isEditable, edit.range.upperBound <= storage.length,
              let from = position(from: beginningOfDocument, offset: edit.range.lowerBound),
              let to = position(from: beginningOfDocument, offset: edit.range.upperBound),
              let range = textRange(from: from, to: to) else { return }
        if !edit.range.isEmpty || !edit.text.isEmpty { replace(range, withText: edit.text) }
        changed()
        selectedRange = NSRange(edit.selection)
        scrollRangeToVisible(selectedRange)
        model.think()
    }

    /// Puts other code in place of all there is, to the letter: `replace` would go through the
    /// keyboard, which can curl its quotes while a sheet with a text field is closing.
    func rewrite(_ code: String) {
        guard isEditable, let old = text, old != code else { return }
        undoManager?.registerUndo(withTarget: self) { $0.rewrite(old) }
        unfoldAll()
        storage.replaceCharacters(in: NSRange(location: 0, length: storage.length), with: NSAttributedString(string: code, attributes: base))
        changed()
        selectedRange = NSRange(location: 0, length: 0)
        setContentOffset(CGPoint(x: 0, y: -adjustedContentInset.top), animated: false)
    }

    func type(_ sign: String) {
        guard isEditable else { return }
        let selection = Range(selectedRange) ?? 0..<0
        if let edit = around(selection, { CodeTyping.typed(sign, in: $0, selection: $1, language: model.language) }) { apply(edit) } else { insertText(sign) }
    }

    func textViewDidChange(_ textView: UITextView) { changed() }

    private func changed() {
        guard markedTextRange == nil, let text, text != lastText else { return }
        let edit = latest ?? (NSRange(location: 0, length: storage.length), (text as NSString).length - (lastText as NSString).length)
        let oldCount = starts.count, before = CodeFold.line(of: min(edit.range.location, (lastText as NSString).length), in: starts)
        lastText = text
        starts = CodeFold.lineStarts(text)
        let by = starts.count - oldCount
        // What's folded further down moves with its line.
        if by != 0 { folded = Set(folded.compactMap { $0 <= before ? $0 : ($0 + by > before ? $0 + by : nil) }) }
        latest = nil
        if storage.length <= Self.short || (by != 0 && !folded.isEmpty) {
            read()
            let whole = pending ?? edit
            color(whole.range, delta: whole.delta)
            refold()
        } else {
            reading = nil
            if by != 0 { folds = folds.compactMap { $0.line < before ? $0 : ($0.line + by > before ? CodeFold(line: $0.line + by, last: $0.last + by) : nil) } }
            storage.beginEditing()
            hang(edit.range)
            storage.endEditing()
            readAside()
        }
        typingAttributes = base
        arrange()
        model.wrote(text, rich: shifted(edit))
        model.look()
    }

    /// Catches up with a change nobody told of, and draws it as it is.
    private func settle() {
        guard markedTextRange == nil else { return }
        changed()
        arrange()
        model.look()
    }

    /// Colors the person gave some words by hand in the note stay on them.
    private func shifted(_ edit: (range: NSRange, delta: Int)) -> RichText? {
        let rich = model.block.rich
        guard !rich.runs.isEmpty else { return nil }
        let start = edit.range.location, oldEnd = NSMaxRange(edit.range) - edit.delta
        return RichText(runs: rich.runs.compactMap { run in
            var low = run.location, high = run.location + run.length
            low = low >= oldEnd ? low + edit.delta : min(low, start)
            high = high >= oldEnd ? high + edit.delta : min(high, start)
            return high > low ? RichText.Run(location: low, length: high - low, marks: run.marks) : nil
        })
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        guard !isLoading else { return }
        // It's told of the caret before the text is: the lines aren't known yet, so it waits its turn.
        guard lastText == text else {
            DispatchQueue.main.async { [weak self] in self?.settle() }
            return
        }
        reveal(caretLine)
        if let suggestions = model.suggestions, selectedRange.length > 0 || selectedRange.location < suggestions.range.lowerBound || selectedRange.location > suggestions.range.upperBound { model.forget() }
        arrange()
        model.look()
    }

    func textViewDidBeginEditing(_ textView: UITextView) { arrange(); model.look() }
    func textViewDidEndEditing(_ textView: UITextView) { model.forget(); arrange(); model.look() }

    // MARK: - Where things are

    var lineCount: Int { starts.count }
    var caretLine: Int { CodeFold.line(of: min(selectedRange.location, storage.length), in: starts) }

    /// The lines what's selected touches, from 1.
    var pickedLines: ClosedRange<Int>? {
        guard selectedRange.length > 0, NSMaxRange(selectedRange) <= storage.length else { return nil }
        return CodeFold.line(of: selectedRange.location, in: starts) + 1...CodeFold.line(of: NSMaxRange(selectedRange) - 1, in: starts) + 1
    }

    func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
        guard model.asks, range.length > 0 else { return nil }
        let ask = UIAction(title: String(localized: "Assistant"), image: UIImage(systemName: "lightbulb")) { [weak self] _ in self?.model.openJot() }
        return UIMenu(children: [ask] + suggestedActions)
    }

    /// The caret, in the view's window onto the text.
    var caretFrame: CGRect {
        guard let position = selectedTextRange?.start else { return .zero }
        return caretRect(for: position).offsetBy(dx: -contentOffset.x, dy: -contentOffset.y)
    }

    /// Where a line is drawn, all its rows.
    private func frame(of line: Int) -> CGRect? {
        guard starts.indices.contains(line), !tucked.contains(line) else { return nil }
        let start = starts[line], end = line + 1 < starts.count ? starts[line + 1] : storage.length
        if start == storage.length {
            var rect = layoutManager.extraLineFragmentRect
            if rect.height == 0 { rect = CGRect(x: 0, y: 0, width: 0, height: codeFont.lineHeight) }
            return rect.offsetBy(dx: 0, dy: textContainerInset.top)
        }
        let glyphs = layoutManager.glyphRange(forCharacterRange: NSRange(location: start, length: end - start), actualCharacterRange: nil)
        guard glyphs.length > 0 else { return nil }
        let first = layoutManager.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        let last = layoutManager.lineFragmentRect(forGlyphAt: NSMaxRange(glyphs) - 1, effectiveRange: nil)
        return first.union(last).offsetBy(dx: 0, dy: textContainerInset.top)
    }

    /// Puts the numbers, the caret's line and the lit brackets where they belong.
    func arrange() {
        guard lastText == text || markedTextRange != nil else { return }
        let digits = max(2, String(lineCount).count)
        let numbers = UIFont.monospacedDigitSystemFont(ofSize: max(9, codeFont.pointSize * 0.76), weight: .regular)
        let width = ceil(CGFloat(digits) * ("0" as NSString).size(withAttributes: [.font: numbers]).width) + 34
        let inset = UIEdgeInsets(top: 10, left: width, bottom: 24, right: 14)
        if textContainerInset != inset { textContainerInset = inset }

        let current = isFirstResponder && selectedRange.length == 0 ? caretLine : nil
        place(band, on: current)
        place(errorBand, on: model.errorLine.map { $0 - 1 })
        gutter.font = numbers
        gutter.current = current
        gutter.error = model.errorLine.map { $0 - 1 }

        let lit = isFirstResponder && selectedRange.length == 0 ? reading?.pair(at: selectedRange.location) : nil
        for (view, at) in zip(pair, [lit?.0, lit?.1]) {
            guard let at, !tucked.contains(CodeFold.line(of: at, in: starts)) else { view.isHidden = true; continue }
            let glyphs = layoutManager.glyphRange(forCharacterRange: NSRange(location: at, length: 1), actualCharacterRange: nil)
            var rect = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer).offsetBy(dx: textContainerInset.left, dy: textContainerInset.top)
            rect.size.height = codeFont.lineHeight
            view.frame = rect.insetBy(dx: -1, dy: 0)
            view.isHidden = false
        }
        setNeedsLayout()
    }

    private func place(_ view: UIView, on line: Int?) {
        guard let line, let rect = frame(of: line) else { view.isHidden = true; return }
        let spacing = (codeFont.pointSize * 0.24).rounded()
        let frame = CGRect(x: 0, y: rect.minY - spacing / 2, width: bounds.width, height: rect.height)
        if view.isHidden || UIAccessibility.isReduceMotionEnabled || isDragging { view.frame = frame } else if view.frame != frame {
            UIView.animate(withDuration: 0.14, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) { view.frame = frame }
        }
        view.isHidden = false
    }

    private var lastWidth: CGFloat = 0

    override func layoutSubviews() {
        super.layoutSubviews()
        gutter.left = textContainerInset.left
        gutter.frame = CGRect(x: 0, y: bounds.minY, width: bounds.width, height: bounds.height)
        gutter.setNeedsDisplay()
        if bounds.width != lastWidth {
            lastWidth = bounds.width
            DispatchQueue.main.async { [weak self] in self?.arrange() }
        }
        if model.suggestions != nil { DispatchQueue.main.async { [weak self] in self?.model.look() } }
    }

    /// The lines on screen: their number, where they start, and whether they can be folded.
    fileprivate func visibleLines() -> [(line: Int, y: CGFloat, end: CGFloat)] {
        let window = CGRect(x: 0, y: bounds.minY - textContainerInset.top - 40, width: bounds.width, height: bounds.height + 80)
        var found: [(Int, CGFloat, CGFloat)] = []
        let glyphs = layoutManager.glyphRange(forBoundingRect: window, in: textContainer)
        if glyphs.length > 0 {
            layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { rect, used, _, range, _ in
                let at = self.layoutManager.characterIndexForGlyph(at: range.location)
                let line = CodeFold.line(of: at, in: self.starts)
                guard self.starts[line] == at, !self.tucked.contains(line) else {
                    if !found.isEmpty, found[found.count - 1].0 == line { found[found.count - 1].2 = used.maxX + self.textContainerInset.left }
                    return
                }
                found.append((line, rect.minY + self.textContainerInset.top, used.maxX + self.textContainerInset.left))
            }
        }
        let last = lineCount - 1
        if starts[last] == storage.length, !tucked.contains(last) {
            let y = storage.length == 0 ? 0 : layoutManager.extraLineFragmentRect.minY
            found.append((last, y + textContainerInset.top, textContainerInset.left))
        }
        return found
    }

    /// Takes the caret to a line, from an error or the page's menu.
    func show(line: Int) {
        guard starts.indices.contains(line - 1) else { return }
        reveal(line - 1)
        let end = line < starts.count ? starts[line] - 1 : storage.length
        selectedRange = NSRange(location: end, length: 0)
        scrollRangeToVisible(selectedRange)
        if isEditable { becomeFirstResponder() }
    }

    // MARK: - Folding

    fileprivate func canFold(_ line: Int) -> Bool { folds.contains { $0.line == line } }

    func toggleFold(_ line: Int) {
        guard canFold(line) else { return }
        if folded.remove(line) == nil {
            folded.insert(line)
            // The caret doesn't stay inside.
            if let fold = folds.first(where: { $0.line == line }), (line + 1...fold.last).contains(caretLine) {
                refold()
                selectedRange = NSRange(location: starts[line + 1] - 1, length: 0)
            }
        }
        UISelectionFeedbackGenerator().selectionChanged()
        refold()
        arrange()
        model.look()
    }

    func foldAll() {
        folded = Set(folds.map(\.line))
        let line = caretLine
        refold()
        if tucked.contains(line), let outer = folds.first(where: { $0.line < line && $0.last >= line }) { selectedRange = NSRange(location: starts[outer.line + 1] - 1, length: 0) }
        arrange()
    }

    func unfoldAll() {
        folded = []
        refold()
        arrange()
    }

    /// Opens whatever hides a line.
    private func reveal(_ line: Int) {
        guard tucked.contains(line) else { return }
        for fold in folds where fold.line < line && fold.last >= line { folded.remove(fold.line) }
        refold()
    }

    /// Works out what can fold and what's hidden, and lays out again what changed.
    private func refold() {
        folded.formIntersection(folds.map(\.line))
        var now = IndexSet()
        for fold in folds where folded.contains(fold.line) { now.insert(integersIn: fold.line + 1...fold.last) }
        guard now != tucked else { return }
        let changed = now.symmetricDifference(tucked)
        tucked = now
        for lines in changed.rangeView {
            let low = min(lines.lowerBound, starts.count - 1), high = min(lines.upperBound, starts.count)
            let range = NSRange(location: starts[low], length: (high < starts.count ? starts[high] : storage.length) - starts[low])
            guard range.length > 0 else { continue }
            layoutManager.invalidateGlyphs(forCharacterRange: range, changeInLength: 0, actualCharacterRange: nil)
            layoutManager.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
        }
        layoutManager.ensureLayout(for: textContainer)
        setNeedsLayout()
    }

    func layoutManager(_ layoutManager: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>, properties: UnsafePointer<NSLayoutManager.GlyphProperty>, characterIndexes: UnsafePointer<Int>, font: UIFont, forGlyphRange range: NSRange) -> Int {
        guard !tucked.isEmpty else { return 0 }
        var changed = Array(UnsafeBufferPointer(start: properties, count: range.length))
        var isHidden = false
        for index in 0..<range.length where tucked.contains(CodeFold.line(of: characterIndexes[index], in: starts)) && !changed[index].contains(.controlCharacter) {
            changed[index] = .null
            isHidden = true
        }
        guard isHidden else { return 0 }
        layoutManager.setGlyphs(glyphs, properties: &changed, characterIndexes: characterIndexes, font: font, forGlyphRange: range)
        return range.length
    }

    func layoutManager(_ layoutManager: NSLayoutManager, shouldSetLineFragmentRect rect: UnsafeMutablePointer<CGRect>, lineFragmentUsedRect used: UnsafeMutablePointer<CGRect>, baselineOffset: UnsafeMutablePointer<CGFloat>, in textContainer: NSTextContainer, forGlyphRange range: NSRange) -> Bool {
        guard !tucked.isEmpty, tucked.contains(CodeFold.line(of: layoutManager.characterIndexForGlyph(at: range.location), in: starts)) else { return false }
        rect.pointee.size.height = 0.01
        used.pointee.size.height = 0.01
        baselineOffset.pointee = 0
        return true
    }

    // MARK: - A keyboard's shortcuts

    override var keyCommands: [UIKeyCommand]? {
        guard isEditable else { return super.keyCommands }
        func command(_ input: String, _ flags: UIKeyModifierFlags = [], _ action: Selector, _ title: String = "") -> UIKeyCommand {
            let made = UIKeyCommand(title: title, action: action, input: input, modifierFlags: flags)
            made.wantsPriorityOverSystemBehavior = true
            return made
        }
        var all = [
            command("\t", [], #selector(tab)), command("\t", .shift, #selector(backTab)),
            command("/", .command, #selector(comment), String(localized: "Comment")),
            command(UIKeyCommand.inputUpArrow, .alternate, #selector(lineUp), String(localized: "Move Line Up")),
            command(UIKeyCommand.inputDownArrow, .alternate, #selector(lineDown), String(localized: "Move Line Down")),
            command("d", [.command, .shift], #selector(copyLine), String(localized: "Duplicate Line")),
            command("\r", .command, #selector(runCode), String(localized: "Run")),
            command(" ", .control, #selector(suggest)),
        ]
        if model.suggestions != nil {
            all += [UIKeyCommand.inputUpArrow, UIKeyCommand.inputDownArrow, UIKeyCommand.inputEscape, "\r"].map { command($0, [], #selector(offered)) }
        }
        return all
    }

    @objc private func tab() { if !model.key("\t") { model.edit { CodeTyping.indent(in: $0, selection: $1, language: $2) } } }
    @objc private func backTab() { model.edit { CodeTyping.outdent(in: $0, selection: $1, language: $2) } }
    @objc private func comment() { model.take(.comment) }
    @objc private func lineUp() { model.edit { code, range, _ in CodeTyping.move(in: code, selection: range, down: false) } }
    @objc private func lineDown() { model.edit { code, range, _ in CodeTyping.move(in: code, selection: range, down: true) } }
    @objc private func copyLine() { model.edit { code, range, _ in CodeTyping.duplicate(in: code, selection: range) } }
    @objc private func runCode() { model.run() }
    @objc private func suggest() { model.think(all: true) }
    @objc private func offered(_ command: UIKeyCommand) {
        guard let input = command.input, !model.key(input) else { return }
        if input == "\r" { type("\n") }
    }
}

/// The numbers down the left, and an arrow by what folds.
private final class CodeGutter: UIView {
    weak var owner: CodeTextView?
    var font = UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    var current: Int?
    var error: Int?
    /// Where the numbers end and the code begins.
    var left: CGFloat = 40
    /// The dots after a folded line, which open it.
    private var dots: [(line: Int, frame: CGRect)] = []

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.contains(point) && (point.x < left - 4 || dots.contains { $0.frame.insetBy(dx: -8, dy: -8).contains(point) })
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: CodeGutter, _: UITraitCollection) in view.setNeedsDisplay() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        guard let owner else { return }
        if let dot = dots.first(where: { $0.frame.insetBy(dx: -8, dy: -8).contains(tap.location(in: self)) }) { return owner.toggleFold(dot.line) }
        let y = tap.location(in: self).y + frame.minY
        if let line = owner.visibleLines().last(where: { $0.y <= y })?.line { owner.toggleFold(line) }
    }

    override func draw(_ rect: CGRect) {
        guard let owner, let code = owner.typingAttributes[.font] as? UIFont else { return }
        dots = []
        for (line, top, end) in owner.visibleLines() {
            let y = top - frame.minY
            guard y > -60, y < bounds.height else { continue }
            let isOn = line == current, isWrong = line == error
            let text = "\(line + 1)" as NSString
            let color = isWrong ? UIColor(Theme.overdue) : isOn ? UIColor(Theme.ink) : UIColor(Theme.graphite).withAlphaComponent(0.6)
            let attributes: [NSAttributedString.Key: Any] = [.font: isOn || isWrong ? UIFont.monospacedDigitSystemFont(ofSize: font.pointSize, weight: .semibold) : font, .foregroundColor: color]
            let size = text.size(withAttributes: attributes)
            text.draw(at: CGPoint(x: left - 20 - size.width, y: y + code.ascender - font.ascender), withAttributes: attributes)
            guard owner.canFold(line) else { continue }
            let isFolded = owner.folded.contains(line)
            let center = CGPoint(x: left - 10, y: y + code.lineHeight / 2)
            let arrow = UIBezierPath()
            if isFolded {
                arrow.move(to: CGPoint(x: center.x - 1.8, y: center.y - 3.6)); arrow.addLine(to: CGPoint(x: center.x + 1.8, y: center.y)); arrow.addLine(to: CGPoint(x: center.x - 1.8, y: center.y + 3.6))
            } else {
                arrow.move(to: CGPoint(x: center.x - 3.6, y: center.y - 1.8)); arrow.addLine(to: CGPoint(x: center.x, y: center.y + 1.8)); arrow.addLine(to: CGPoint(x: center.x + 3.6, y: center.y - 1.8))
            }
            arrow.lineWidth = 1.5
            arrow.lineCapStyle = .round
            arrow.lineJoinStyle = .round
            (isFolded ? UIColor(Theme.accent) : UIColor(Theme.graphite).withAlphaComponent(0.55)).setStroke()
            arrow.stroke()
            guard isFolded else { continue }
            let pill = CGRect(x: min(end + 6, bounds.width - 34), y: y + code.lineHeight / 2 - 8, width: 28, height: 16)
            dots.append((line, pill))
            UIColor(Theme.accent).withAlphaComponent(0.14).setFill()
            UIBezierPath(roundedRect: pill, cornerRadius: 8).fill()
            UIColor(Theme.accent).setFill()
            for step in -1...1 { UIBezierPath(ovalIn: CGRect(x: pill.midX + CGFloat(step) * 6 - 1.4, y: pill.midY - 1.4, width: 2.8, height: 2.8)).fill() }
        }
    }
}
#endif
