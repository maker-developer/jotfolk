#if os(iOS)
import JotfolkCore
import JotfolkData
import JotfolkDesign
import Observation
import SwiftUI

/// What a page's menu asks of the code it shows.
enum CodeRequest: Equatable { case find, bigger, smaller, foldAll, unfoldAll, comment, guide, explain, line(Int) }

/// One piece of code being written on the whole screen: its text view, what it offers to
/// finish, and its run.
@Observable
final class CodeModel {
    let block: Block
    let editor: PageEditor
    let runner: CodeRunner
    let canEdit: Bool
    /// Ordinary code of a note, which runs; false for a file of a web project.
    let isNote: Bool

    @ObservationIgnored weak var view: CodeTextView?
    private(set) var isWriting = false
    private(set) var canUndo = false
    private(set) var canRedo = false
    private(set) var suggestions: CodeSuggestions?
    /// The one the arrows of a keyboard are on.
    var chosen = 0
    /// True once the arrows moved: Return takes it then.
    @ObservationIgnored private var hasMoved = false
    /// Where the caret is on the screen's view, for what floats beside it.
    private(set) var caret: CGRect = .zero
    private(set) var line = 1
    private(set) var lineCount = 1
    /// The lines selected, from 1, while there's something selected.
    private(set) var picked: ClosedRange<Int>?
    var showsGuide = false

    @ObservationIgnored private var thinking: Task<Void, Never>?
    @ObservationIgnored private var sources: [CodeSource] = []
    @ObservationIgnored private var columns: [String: [String]] = [:]

    init(block: Block, editor: PageEditor, canEdit: Bool, isNote: Bool) {
        self.block = block
        self.editor = editor
        self.canEdit = canEdit
        self.isNote = isNote
        runner = CodeRunner(block: block, editor: editor)
        runner.canAsk = canEdit
        runner.write = { [weak self] code in
            guard let view = self?.view, view.isEditable else { return false }
            view.resignFirstResponder()
            view.rewrite(code)
            return true
        }
        runner.showLine = { [weak self] line in self?.view?.show(line: line) }
    }

    var language: CodeLanguage { block.effectiveCodeLanguage }
    var runs: Bool { isNote && language.runs }
    /// Where the assistant can write: code that runs, or a note's that isn't written yet.
    var asks: Bool { isNote && canEdit && (language.runs || block.plainText.isEmpty) }
    /// The line of the last error, until something is written.
    var errorLine: Int? { runs ? runner.state.result?.outputs.last { $0.kind == .error }?.line : nil }

    // MARK: - From the text view

    func wrote(_ text: String, rich: RichText?) {
        guard block.modelContext != nil else { return }
        editor.textDidChange(block, to: text, rich: rich)
        think()
    }

    func look() {
        guard let view else { return }
        set(\.isWriting, view.isFirstResponder)
        set(\.canUndo, view.undoManager?.canUndo ?? false)
        set(\.canRedo, view.undoManager?.canRedo ?? false)
        set(\.line, view.caretLine + 1)
        set(\.lineCount, view.lineCount)
        set(\.picked, view.pickedLines)
        if suggestions != nil { set(\.caret, view.caretFrame) }
    }

    /// Only a real change redraws what reads it.
    private func set<Value: Equatable>(_ path: ReferenceWritableKeyPath<CodeModel, Value>, _ value: Value) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    // MARK: - Suggestions

    func forget() {
        thinking?.cancel()
        if suggestions != nil { suggestions = nil }
    }

    /// Looks for what could finish the word, once the keys rest.
    func think(all: Bool = false) {
        thinking?.cancel()
        thinking = Task {
            try? await Task.sleep(for: .milliseconds(all ? 0 : 70))
            guard !Task.isCancelled, let view, view.isFirstResponder, view.selectedRange.length == 0, view.markedTextRange == nil else { return }
            let code = view.text ?? ""
            if runs, sources.isEmpty { sources = CodeRunner.sources(for: editor.page) }
            let names = sources.map(\.name)
            let chosenName = runner.state.source
            let near = runs ? CodeTables.mentioned(in: code, of: names.filter { $0.count > 1 }) + [chosenName].compactMap(\.self) : []
            for name in near where columns[name] == nil { columns[name] = read(name) }
            let caret = view.selectedRange.location, language = language, data = columns, isNote = isNote, isSpanish = SheetWords.isSpanish
            let own = chosenName.flatMap { columns[$0] } ?? []
            let found = await Task.detached(priority: .userInitiated) {
                CodeSuggestions.at(caret, in: code, language: language, data: data, order: names, chosen: own, isNote: isNote, spanish: isSpanish, all: all)
            }.value
            guard !Task.isCancelled, view.text == code, view.selectedRange.location == caret else { return }
            chosen = 0
            hasMoved = false
            suggestions = found
            if found != nil { self.caret = view.caretFrame }
        }
    }

    private func read(_ name: String) -> [String] {
        guard let context = block.modelContext, let source = sources.first(where: { $0.name == name }) else { return [] }
        return PageRepository(context: context).codeTable(source, titleColumn: String(localized: "Name"), spanish: SheetWords.isSpanish)?.columns ?? []
    }

    func accept(_ item: CodeSuggestion? = nil) {
        guard let view, let suggestions, suggestions.items.indices.contains(chosen) else { return }
        let edit = suggestions.edit(item ?? suggestions.items[chosen], in: view.text ?? "")
        self.suggestions = nil
        view.apply(edit)
        // Between quotes there's more to offer: the names of the data.
        if edit.text.hasSuffix("\"\")") { think(all: true) } else { forget() }
    }

    /// The arrows, Return, Tab and Escape of a keyboard while something is offered. False lets
    /// the key do what it does.
    func key(_ input: String) -> Bool {
        guard let suggestions else { return false }
        switch input {
        case UIKeyCommand.inputDownArrow: chosen = (chosen + 1) % suggestions.items.count; hasMoved = true
        case UIKeyCommand.inputUpArrow: chosen = (chosen + suggestions.items.count - 1) % suggestions.items.count; hasMoved = true
        case "\t": accept()
        case "\r": if hasMoved { accept() } else { return false }
        case UIKeyCommand.inputEscape: forget()
        default: return false
        }
        return true
    }

    // MARK: - Doing

    func run() {
        guard runs, !runner.isRunning, !block.plainText.isEmpty else { return }
        forget()
        view?.resignFirstResponder()
        runner.run()
    }

    /// Opens the assistant over what's selected, or all of it.
    func openJot() {
        let part = asks && !block.plainText.isEmpty ? picked : nil
        view?.resignFirstResponder()
        if part != nil, !runner.jot.isWorking { runner.jot.forget() }
        runner.jot.part = part
        runner.jot.isOpen = true
    }

    func undo() { view?.undoManager?.undo() }
    func redo() { view?.undoManager?.redo() }

    /// Writes a sign as the keyboard would.
    func type(_ text: String) { view?.type(text) }

    func edit(_ change: (String, Range<Int>, CodeLanguage) -> CodeEdit?) {
        guard canEdit, let view, let edit = change(view.text ?? "", Range(view.selectedRange) ?? 0..<0, language) else { return }
        view.apply(edit)
    }

    func insert(_ function: CodeFunction) {
        guard let view else { return }
        let text = view.text as NSString
        let caret = view.selectedRange.location
        // On a line of its own.
        let line = text.lineRange(for: NSRange(location: caret, length: 0))
        let words = text.substring(with: line).trimmingCharacters(in: .newlines)
        let isBlank = words.allSatisfy(\.isWhitespace)
        let at = isBlank ? caret : line.location + words.utf16.count
        let written = (isBlank ? "" : "\n") + function.example(spanish: SheetWords.isSpanish)
        let end = at + written.utf16.count
        view.apply(CodeEdit(range: at..<at, text: written, selection: end..<end))
    }

    func take(_ request: CodeRequest) {
        switch request {
        case .find:
            // Nothing it finds stays folded away.
            view?.unfoldAll()
            view?.findInteraction?.presentFindNavigator(showingReplace: canEdit)
        case .bigger: view?.size += 1
        case .smaller: view?.size -= 1
        case .foldAll: view?.foldAll()
        case .unfoldAll: view?.unfoldAll()
        case .comment: edit { CodeTyping.toggleComment(in: $0, selection: $1, language: $2) }
        case .guide: showsGuide = true
        case .explain:
            openJot()
            runner.jot.explain()
        case .line(let line): view?.show(line: line)
        }
    }
}
#endif
