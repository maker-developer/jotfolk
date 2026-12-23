#if os(iOS)
import JotfolkCore
import UIKit

/// Where the caret or one end of the selection is, by the line it's in: it stays true when other lines
/// come and go.
struct PaperSpot: Hashable {
    var line: UUID
    var offset: Int
}

/// The selection, by its two ends.
struct PaperSelection: Hashable {
    var start: PaperSpot
    var end: PaperSpot
}

/// The one memory of what was done to a document: words, looks, tables and paper alike, in the order
/// it was done. It's the text view's own undo manager, so the three-finger gestures, the shake and ⌘Z
/// go through it like the buttons. SwiftData's isn't used here: it would undo blocks under the text.
final class PaperUndo: UndoManager {
    enum Kind { case typing, erasing, cell, other }

    struct Step {
        var change: PaperChange?
        /// The paper, when it's what changed: as it was, and as it is.
        var setup: (before: PaperSetup, after: PaperSetup)?
        var before: PaperSelection?
        var after: PaperSelection?
        var kind = Kind.other
        var at = Date.now
    }

    private(set) var done: [Step] = []
    private(set) var undone: [Step] = []
    /// Puts a step back, or does it again. False when the document has gone another way since.
    var apply: (Step, _ isUndo: Bool) -> Bool = { _, _ in false }
    var onChange: () -> Void = {}
    private var isBusy = false
    private static let most = 400

    override var canUndo: Bool { !done.isEmpty }
    override var canRedo: Bool { !undone.isEmpty }
    override var isUndoing: Bool { isBusy }

    override func undo() {
        guard !isBusy, let step = done.popLast() else { return }
        isBusy = true
        if apply(step, true) { undone.append(step) } else { forget() }
        isBusy = false
        onChange()
    }

    override func redo() {
        guard !isBusy, let step = undone.popLast() else { return }
        isBusy = true
        if apply(step, false) { done.append(step) } else { forget() }
        isBusy = false
        onChange()
    }

    /// The text view undoes itself with this one for lack of another: nothing of it is kept.
    override func registerUndo(withTarget target: Any, selector: Selector, object: Any?) {}
    override func removeAllActions() {}
    override func removeAllActions(withTarget target: Any) {}

    func forget() { done = []; undone = []; onChange() }

    /// The letters typed one after another in a line are one thing to undo, up to a pause or a few words.
    func add(_ step: Step) {
        undone = []
        // Trying a color, or writing the header: each letter isn't a step.
        if let new = step.setup, step.change == nil, let last = done.last, let old = last.setup, last.change == nil, step.at.timeIntervalSince(last.at) < 1.6 {
            done[done.count - 1].setup = (old.before, new.after)
            done[done.count - 1].at = step.at
        } else if step.kind != .other, let last = done.last, last.kind == step.kind, last.setup == nil, step.setup == nil, let old = last.change, let new = step.change,
           step.at.timeIntervalSince(last.at) < 1.6, old.index == new.index, old.after.count == 1, new.before.count == 1, new.after.count == 1,
           old.after[0].id == new.before[0].id, new.before[0].id == new.after[0].id, step.kind == .cell || !starts(new, after: old), last.after == step.before {
            done[done.count - 1].change = PaperChange(index: old.index, before: old.before, after: new.after)
            done[done.count - 1].after = step.after
            done[done.count - 1].at = step.at
        } else {
            done.append(step)
            if done.count > Self.most { done.removeFirst(done.count - Self.most) }
        }
        onChange()
    }

    /// A new word after a good many letters is a new step.
    private func starts(_ new: PaperChange, after old: PaperChange) -> Bool {
        let length = abs(new.after[0].text.utf16.count - old.before.reduce(0) { $0 + $1.text.utf16.count })
        guard length > 28 else { return false }
        return new.before[0].text.last?.isWhitespace == true || new.after[0].text.last?.isWhitespace == true
    }
}

extension PaperChange {
    /// This change and one made right after it, as one. `now` are the lines once both are done.
    func then(_ next: PaperChange, now: [PaperLine]) -> PaperChange {
        let mine = index..<index + after.count, theirs = next.index..<next.index + next.before.count
        let low = min(mine.lowerBound, theirs.lowerBound), high = max(mine.upperBound, theirs.upperBound)
        // What there was between one and the other, which neither touched.
        let middle: [PaperLine] = (low..<high).map { at in
            if mine.contains(at) { return after[at - index] }
            if theirs.contains(at) { return next.before[at - next.index] }
            return now[at < next.index ? at : at + next.after.count - next.before.count]
        }
        var was = middle, isNow = middle
        was.replaceSubrange(mine.lowerBound - low..<mine.upperBound - low, with: before)
        isNow.replaceSubrange(theirs.lowerBound - low..<theirs.upperBound - low, with: next.after)
        return PaperChange(index: low, before: was, after: isNow)
    }

    var isNothing: Bool { before == after }

    /// Without the lines at either end that stayed the same, but never empty: it's found by its lines.
    var trimmed: PaperChange {
        var result = self
        while result.before.count > 1, result.after.count > 1, result.before.first == result.after.first {
            result.before.removeFirst(); result.after.removeFirst(); result.index += 1
        }
        while result.before.count > 1, result.after.count > 1, result.before.last == result.after.last { result.before.removeLast(); result.after.removeLast() }
        return result
    }
}
#endif
