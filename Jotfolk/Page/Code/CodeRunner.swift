import JotfolkCore
import JotfolkData
import SwiftData
import SwiftUI

/// Runs one code block and keeps what it gave in the note.
@MainActor
@Observable
final class CodeRunner {
    let block: Block
    let editor: PageEditor
    private(set) var isRunning = false
    /// Bumps with each result, for its touch of the hand.
    private(set) var finished = 0
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var turn = 0
    /// Takes the person to a line of the code, where the screen can.
    @ObservationIgnored var showLine: ((Int) -> Void)?
    /// Whether a result can become a spreadsheet of its page.
    @ObservationIgnored var canKeep = true

    /// Whether the assistant may write in it.
    @ObservationIgnored var canAsk = true
    /// Writes code where it's being edited, so it can be undone there; the note itself otherwise.
    @ObservationIgnored var write: ((String) -> Bool)?
    @ObservationIgnored private(set) lazy var jot = CodeJot(runner: self)

    init(block: Block, editor: PageEditor) {
        self.block = block
        self.editor = editor
    }

    static func sources(for page: Page) -> [CodeSource] {
        guard let context = page.modelContext else { return [] }
        return PageRepository(context: context).codeSources(
            for: page,
            untitled: String(localized: "Untitled"),
            tableName: String(localized: "Table"),
            exampleName: String(localized: "Example")
        )
    }

    /// The nearest data a ready-made function can work over, else the example.
    static func source(for recipe: CodeRecipe, in page: Page) -> String? {
        guard recipe.usesData, let context = page.modelContext else { return nil }
        let repository = PageRepository(context: context)
        let sources = sources(for: page)
        return (sources.prefix(30).first { source in
            repository.codeTable(source, titleColumn: String(localized: "Name"), spanish: SheetWords.isSpanish).map(recipe.fits) ?? false
        } ?? sources.last)?.name
    }

    var state: CodeRunState { block.codeRun ?? CodeRunState() }

    func run() {
        pending?.cancel()
        turn += 1
        let mine = turn
        guard let context = block.modelContext else { return }
        let language = block.effectiveCodeLanguage
        guard language.runs else { return }
        let state = state
        let job = job(block.plainText, language: language, source: state.source, inputs: state.inputs, context: context)
        withAnimation(.snappy) { isRunning = true }
        Task {
            let result = await Self.execute(job, language: language)
            // A later run answers instead.
            guard mine == turn, block.modelContext != nil else { return }
            var state = self.state
            state.result = result
            withAnimation(.snappy) {
                editor.saveRun(state, in: block)
                isRunning = false
            }
            finished += 1
        }
    }

    /// The code with the data it names, ready to run.
    private func job(_ code: String, language: CodeLanguage, source: String?, inputs: [String: RunValue], context: ModelContext) -> CodeJob {
        let repository = PageRepository(context: context)
        let sources = editor.page.modelContext == nil ? [] : Self.sources(for: editor.page)
        let names = sources.map(\.name)
        var wanted = Set(CodeTables.mentioned(in: code, of: names.filter { $0.count > 1 }))
        if CodeTables.readsChosen(code, language: language), let chosen = source { wanted.insert(chosen) }
        var tables: [String: SheetTable] = [:]
        for source in sources where wanted.contains(source.name) {
            tables[source.name] = repository.codeTable(source, titleColumn: String(localized: "Name"), spanish: SheetWords.isSpanish)
        }
        return CodeJob(code: code, tables: tables, names: names, source: source, inputs: inputs, spanish: SheetWords.isSpanish, today: DueDay(.now, calendar: .current).string)
    }

    private static func execute(_ job: CodeJob, language: CodeLanguage) async -> CodeResult {
        switch language {
        case .sql: await Task.detached(priority: .userInitiated) { CodeSQL.run(job) }.value
        case .python: await PythonSandbox.shared.run(job)
        default: await CodeSandbox.shared.run(job)
        }
    }

    // MARK: - For the assistant

    /// Runs code that isn't in the note, and keeps nothing of it.
    func trial(_ code: String, language: CodeLanguage, source: String?) async -> CodeResult {
        guard let context = block.modelContext else { return CodeResult(outputs: []) }
        return await Self.execute(job(code, language: language, source: source, inputs: state.inputs, context: context), language: language)
    }

    /// The data the assistant hears of: what's chosen, what's on this page and what the words
    /// name; without any of those, the latest there is.
    func nearData(for words: String) -> (chosen: String?, sketches: [CodeTableSketch], tables: [SheetTable]) {
        guard let context = block.modelContext else { return (nil, [], []) }
        let repository = PageRepository(context: context)
        let sources = editor.page.modelContext == nil ? [] : Self.sources(for: editor.page)
        let named = Set(CodeTables.mentioned(in: words, of: sources.map(\.name).filter { $0.count > 2 }))
        var near = sources.filter { $0.name == state.source || $0.isHere || named.contains($0.name) }
        if near.isEmpty { near = Array(sources.filter { $0.kind != .example }.prefix(5)) }
        if near.isEmpty { near = Array(sources.suffix(1)) }
        let chosen = state.source ?? near.first { named.contains($0.name) }?.name ?? near.first?.name
        near = Array(near.filter { $0.name == chosen } + near.filter { $0.name != chosen }).prefix(8).map(\.self)
        var sketches: [CodeTableSketch] = [], tables: [SheetTable] = []
        for source in near {
            guard let table = repository.codeTable(source, titleColumn: String(localized: "Name"), spanish: SheetWords.isSpanish) else { continue }
            tables.append(table)
            sketches.append(CodeTableSketch(name: source.name, table: table, isChosen: source.name == chosen))
        }
        return (chosen, sketches, tables)
    }

    /// Puts accepted code in the note and runs it.
    func take(_ code: String, language: CodeLanguage, source: String?) {
        if block.effectiveCodeLanguage != language || block.codeLanguage == nil { editor.setCodeLanguage(language, for: block) }
        if write?(code) != true { editor.textDidChange(block, to: code) }
        if state.source == nil, let source, CodeTables.readsChosen(code, language: language) { change { $0.source = source } }
        run()
    }

    func answer(_ name: String, _ value: RunValue) {
        guard state.inputs[name] != value else { return }
        change { state in
            state.inputs[name] = value
            if let index = state.result?.inputs.firstIndex(where: { $0.name == name }) { state.result?.inputs[index].value = value }
        }
        pending?.cancel()
        // Once the finger or the keyboard rests.
        pending = Task {
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled else { return }
            run()
        }
    }

    /// Other data: what was chosen for the last one no longer fits.
    func choose(_ source: String) {
        guard state.source != source else { return }
        change { $0.source = source; $0.inputs = [:] }
        run()
    }

    func toggleCode() { withAnimation(.snappy) { change { $0.showsCode = !($0.showsCode ?? ($0.recipe == nil)) } } }
    func clear() { withAnimation(.snappy) { change { $0.result = nil } } }

    private func change(_ edit: (inout CodeRunState) -> Void) {
        var state = state
        edit(&state)
        editor.saveRun(state, in: block)
    }
}
