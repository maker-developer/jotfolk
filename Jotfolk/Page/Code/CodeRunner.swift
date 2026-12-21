import JotfolkCore
import JotfolkData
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
        let repository = PageRepository(context: context)
        let code = block.plainText
        let state = state
        let sources = editor.page.modelContext == nil ? [] : Self.sources(for: editor.page)
        let names = sources.map(\.name)
        var wanted = Set(CodeTables.mentioned(in: code, of: names.filter { $0.count > 1 }))
        if CodeTables.readsChosen(code, language: language), let chosen = state.source { wanted.insert(chosen) }
        var tables: [String: SheetTable] = [:]
        for source in sources where wanted.contains(source.name) {
            tables[source.name] = repository.codeTable(source, titleColumn: String(localized: "Name"), spanish: SheetWords.isSpanish)
        }
        let job = CodeJob(code: code, tables: tables, names: names, source: state.source, inputs: state.inputs, spanish: SheetWords.isSpanish, today: DueDay(.now, calendar: .current).string)
        withAnimation(.snappy) { isRunning = true }
        Task {
            let result = switch language {
            case .sql: await Task.detached(priority: .userInitiated) { CodeSQL.run(job) }.value
            case .python: await PythonSandbox.shared.run(job)
            default: await CodeSandbox.shared.run(job)
            }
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
