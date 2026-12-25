import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI

/// The assistant writing or fixing one code block. It tries what it wrote on the device before
/// showing it, and nothing in the note changes until it's accepted.
@MainActor
@Observable
final class CodeJot {
    enum Step: Equatable { case writing, trying, correcting, reading }

    struct Proposal {
        /// The code it was compared with.
        var base: String
        var code: String
        var language: CodeLanguage
        var source: String?
        var words: String
        var diff: LineDiff
        var trial: CodeResult
    }

    unowned let runner: CodeRunner
    /// Its sheet.
    var isOpen = false
    private(set) var step: Step?
    private(set) var request: String?
    private(set) var proposal: Proposal?
    /// The lines it's asked about, from 1; all of it otherwise.
    var part: ClosedRange<Int>?
    /// What each part of the code does, with the code it was said of.
    private(set) var notes: [CodeAssist.Note] = []
    private(set) var explained = ""
    /// What it said when there was no code to give.
    private(set) var words: String?
    private(set) var problem: String?
    /// Bumps with each proposal, for its touch of the hand.
    private(set) var arrived = 0

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var turns: [JSONValue] = []

    /// How many times it may correct code of its own that doesn't run.
    private static let corrections = 2

    init(runner: CodeRunner) { self.runner = runner }

    var isWorking: Bool { step != nil }
    private var isSpanish: Bool { SheetWords.isSpanish }

    func fix() {
        isOpen = true
        guard !isWorking, let error = runner.state.result?.outputs.last(where: { $0.kind == .error }) else { return }
        forget()
        ask(String(localized: "Fix the error"), error: error)
    }

    func ask(_ words: String, error: CodeOutput? = nil) {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, !isWorking, runner.block.modelContext != nil else { return }
        withAnimation(.snappy) {
            request = words
            problem = nil
            self.words = nil
            notes = []
            step = .writing
        }
        let base = runner.block.plainText
        // A change to what it just proposed goes on from there.
        let code = proposal?.code ?? base
        let language = proposal?.language ?? runner.block.effectiveCodeLanguage
        let isBlank = code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let data = runner.nearData(for: words + "\n" + code)
        let failing = error?.text.map { CodeAssist.clean($0, code: code, tables: data.tables) }
        let question = CodeAssist.ask(words, code: isBlank ? "" : code, language: language, error: failing, line: error?.line, part: proposal == nil && error == nil ? part : nil, tables: data.sketches)
        let system = CodeAssist.system(language: language, isOpen: isBlank, spanish: isSpanish)
        turns = Array(turns.suffix(6)) + [Self.turn("user", question)]
        part = nil
        // The runner outlives its answer, even if the screen goes on to other code.
        task = Task { [runner] in
            defer { withExtendedLifetime(runner) {} }
            await work(system: system, base: base, language: language, isBlank: isBlank, source: data.chosen, tables: data.tables)
        }
    }

    /// Tells what the code does, part by part. It changes nothing.
    func explain() {
        let code = runner.block.plainText
        guard !isWorking, !code.isEmpty else { return }
        let part = part
        forget()
        withAnimation(.snappy) {
            request = part == nil ? String(localized: "What does this do?") : String(localized: "What does this part do?")
            step = .reading
        }
        explained = code
        turns = [Self.turn("user", CodeAssist.explain(code, language: runner.block.effectiveCodeLanguage, part: part))]
        task = Task {
            do {
                let text = try await answer(CodeAssist.explainer(spanish: isSpanish))
                try Task.checkCancellation()
                let read = CodeAssist.notes(text, lineCount: code.components(separatedBy: "\n").count)
                turns.append(Self.turn("model", text))
                withAnimation(.snappy) {
                    words = read.summary.isEmpty ? nil : read.summary
                    notes = read.notes
                    step = nil
                }
                arrived += 1
            } catch {
                withAnimation(.snappy) {
                    if !Task.isCancelled, !(error is CancellationError) { problem = error.localizedDescription }
                    step = nil
                }
            }
        }
    }

    private func work(system: String, base: String, language: CodeLanguage, isBlank: Bool, source: String?, tables: [SheetTable]) async {
        do {
            var corrected = 0
            while true {
                let text = try await answer(system)
                try Task.checkCancellation()
                let answer = CodeAssist.read(text)
                turns.append(Self.turn("model", text))
                guard let code = answer.code else {
                    withAnimation(.snappy) {
                        words = answer.words.isEmpty ? String(localized: "The answer came back empty. Try again.") : answer.words
                        step = nil
                    }
                    return
                }
                // The language there was stays, unless there was no code yet.
                let written = isBlank ? answer.language.flatMap { $0.runs ? $0 : nil } ?? (language.runs ? language : .javascript) : language
                withAnimation(.snappy) { step = .trying }
                let trial = await runner.trial(code, language: written, source: source)
                try Task.checkCancellation()
                if corrected < Self.corrections, let error = trial.outputs.last(where: { $0.kind == .error }) {
                    corrected += 1
                    withAnimation(.snappy) { step = .correcting }
                    let said = CodeAssist.clean(error.text ?? "", code: code, tables: tables)
                    turns.append(Self.turn("user", "Running your code gives this error" + (error.line.map { " on line \($0)" } ?? "") + ":\n\(said)\n\nCorrect it and give the whole code again. Keep the sentence about what it does; don't mention this mistake of yours."))
                    continue
                }
                withAnimation(.snappy) {
                    proposal = Proposal(base: base, code: code, language: written, source: source, words: answer.words, diff: LineDiff(old: base, new: code), trial: trial)
                    step = nil
                }
                arrived += 1
                return
            }
        } catch is CancellationError {
            withAnimation(.snappy) { step = nil }
        } catch {
            guard !Task.isCancelled else { return withAnimation(.snappy) { step = nil } }
            withAnimation(.snappy) {
                problem = error.localizedDescription
                step = nil
            }
        }
    }

    private func answer(_ system: String) async throws -> String {
        #if DEBUG
        if let sample = Self.sample(turns.count) { try await Task.sleep(for: .seconds(1)); return sample }
        #endif
        var text = ""
        for try await part in JotClient.live(includeThoughts: true).stream(system: system, contents: turns, tools: .array([]), maxTokens: 6000) where part["thought"]?.boolValue != true {
            text += part["text"]?.stringValue ?? ""
        }
        return text
    }

    private static func turn(_ role: String, _ text: String) -> JSONValue {
        ["role": .string(role), "parts": [["text": .string(text)]]]
    }

    func stop() { task?.cancel() }

    /// Starts afresh; what was proposed is let go.
    func forget() {
        task?.cancel()
        withAnimation(.snappy) {
            turns = []
            request = nil
            proposal = nil
            words = nil
            notes = []
            part = nil
            problem = nil
            step = nil
        }
    }

    /// `stays`: it has a place of its own beside the code.
    func accept(stays: Bool = false) {
        guard let proposal else { return }
        // The note changed meanwhile, from another device: it's shown again against what there is.
        let now = runner.block.plainText
        guard now == proposal.base else {
            withAnimation(.snappy) {
                self.proposal?.base = now
                self.proposal?.diff = LineDiff(old: now, new: proposal.code)
                problem = String(localized: "The code changed meanwhile. Look at the changes again.")
            }
            return
        }
        if !stays { isOpen = false }
        runner.take(proposal.code, language: proposal.language, source: proposal.source)
        forget()
    }

    #if DEBUG
    /// Screenshots: `-codeAnswer` answers without the server, wrong the first time.
    private static func sample(_ turns: Int) -> String? {
        guard ProcessInfo.processInfo.arguments.contains("-codeAnswer") else { return nil }
        if turns == 1, ProcessInfo.processInfo.arguments.contains("explain") || ProcessInfo.processInfo.arguments.contains(where: { $0.hasSuffix(",explain") }) {
            return "Reparte tu sueldo en tres partes y las dibuja.\n1 | Es una nota para ti: el ordenador no la lee.\n2-3 | Te pide dos cosas: cuánto ganas y qué parte quieres para ocio. Por eso salen los controles.\n5 | Calcula cuánto dinero es esa parte y lo enseña en grande.\n6 | Dibuja la rosquilla con lo que va a vivir, a ocio y a ahorrar."
        }
        let total = turns < 3 ? "totl" : "total"
        return "Suma tus gastos por tipo, los dibuja y te avisa si pasas del límite que elijas.\n\n```javascript\n// Cuánto se va en cada tipo\nconst limite = entrada(\"Límite\", 500, { min: 0, max: 5000, step: 50 })\nconst porTipo = {}\nfor (const [tipo, filas] of agrupar(datos(), \"Tipo\")) porTipo[tipo] = suma(filas, \"Importe\")\nconst total = suma(Object.values(porTipo))\n\ncifra(\"Total\", \(total))\ngrafico(\"barras\", porTipo)\nmostrar(total > limite ? \"Te has pasado del límite\" : \"Vas bien\")\n```"
    }
    #endif
}

/// Where the assistant is asked for code, and what it proposes: its lines in green and red, and
/// what they give, to accept or let go.
struct CodeJotSheet: View {
    @Bindable var jot: CodeJot
    let runner: CodeRunner
    /// In a column of its own, on a wide screen.
    var isBeside = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draft = ""
    @State private var detent = PresentationDetent.medium
    @State private var dictation = Dictation()
    @FocusState private var isFocused: Bool

    private var isEmpty: Bool { runner.block.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var failed: Bool { !isEmpty && runner.state.result?.failed == true }

    var body: some View {
        Group {
            if isBeside {
                // The code's own bar is above: another inside it would never settle.
                VStack(spacing: 0) {
                    HStack {
                        Text(verbatim: Crew.shared.jotName).font(.jfHeading3).foregroundStyle(Theme.ink)
                        Spacer()
                        Button { jot.stop(); jot.isOpen = false } label: {
                            GlyphIcon(.close, size: 20, weight: GlyphStroke.control).foregroundStyle(Theme.ink2).frame(width: 44, height: 44).contentShape(.rect)
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(Text("Close"))
                    }
                    .padding(.leading, Theme.Space.l)
                    .padding(.trailing, Theme.Space.s)
                    page
                }
            } else {
                NavigationStack {
                    page
                        .navigationTitle(Text(verbatim: Crew.shared.jotName))
                        #if os(iOS)
                        .navigationBarTitleDisplayMode(.inline)
                        #endif
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } }
                }
                .presentationDetents([.medium, .large], selection: $detent)
                .presentationDragIndicator(.visible)
                // Pulling it down by accident doesn't lose an answer on its way.
                .interactiveDismissDisabled(jot.isWorking)
            }
        }
        // The changes get the room they need.
        .onChange(of: jot.arrived) { withAnimation(reduceMotion ? nil : .snappy) { detent = .large } }
        .jfFeedback(.jfSuccess, trigger: jot.arrived) { _, new in new > 0 }
        .onDisappear { dictation.stop() }
        .onAppear { if jot.request == nil, !failed, !isBeside { isFocused = true } }
    }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                if let request = jot.request {
                    Text(verbatim: request)
                        .font(.jfBody).foregroundStyle(Theme.ink)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Theme.accentWash, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                } else {
                    ideas
                }
                if let step = jot.step { working(step) }
                if let words = jot.words { Text(verbatim: words).font(.jfBody).foregroundStyle(Theme.ink).textSelection(.enabled) }
                ForEach(jot.notes, content: explanation)
                if let problem = jot.problem {
                    Text(verbatim: problem)
                        .font(.jfSecondary).foregroundStyle(Theme.ink)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.overdue.opacity(0.09), in: .rect(cornerRadius: Theme.Radius.control, style: .continuous))
                }
                if let proposal = jot.proposal, !jot.isWorking { offer(proposal).transition(.opacity.combined(with: .offset(y: 8)).jfMotion()) }
            }
            .padding(.horizontal, Theme.Space.l)
            .padding(.vertical, Theme.Space.s)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.page)
        .safeAreaInset(edge: .bottom, spacing: 0) { foot }
    }

    // MARK: - Before asking

    private var suggestions: [LocalizedStringResource] {
        jot.part != nil ? ["Make it simpler", "Let me choose the value"] : isEmpty
            ? ["A chart of my data by category", "How much I spend each month, with a warning past a limit", "A calculator with a slider"]
            : ["Add a chart", "Let me choose what to look at", "Add comments that explain it"]
    }

    private var ideas: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text("Say what you want in your own words. It’s tried here before you see it, and nothing changes until you accept.")
                .font(.jfSecondary).foregroundStyle(Theme.graphite).fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, Theme.Space.xs)
            if failed { idea(Text("Fix the error"), .bulbLit) { jot.fix() } }
            if !isEmpty { idea(jot.part == nil ? Text("Explain it to me") : Text("Explain this part"), .bulb) { isFocused = false; jot.explain() } }
            ForEach(suggestions, id: \.key) { suggestion in
                idea(Text(suggestion), .sparkle) { isFocused = false; jot.ask(String(localized: suggestion)) }
            }
            Text("The AI gets your code, any error and the names of your data and columns, never the rows.")
                .font(.caption).foregroundStyle(Theme.graphite).fixedSize(horizontal: false, vertical: true)
                .padding(.top, Theme.Space.xs)
        }
    }

    private func idea(_ title: Text, _ glyph: Glyph, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.m) {
                GlyphIcon(glyph, size: 19, weight: GlyphStroke.control).foregroundStyle(Theme.accent)
                title.font(.system(.subheadline, weight: .medium)).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(14)
            .jfCard(radius: Theme.Radius.card)
            .contentShape(.rect)
        }
        .buttonStyle(.pressableCard)
    }

    private func working(_ step: CodeJot.Step) -> some View {
        HStack(spacing: Theme.Space.s) {
            ProgressView().controlSize(.small)
            Group {
                switch step {
                case .writing: Text("Writing the code…")
                case .trying: Text("Trying it…")
                case .reading: Text("Reading the code…")
                case .correcting: Text("It didn’t run. Correcting it…")
                }
            }
            .font(.jfSecondary).foregroundStyle(Theme.graphite)
            .contentTransition(.opacity)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - What it explains

    /// Some lines and what they do; a tap goes to them.
    private func explanation(_ note: CodeAssist.Note) -> some View {
        Button {
            guard runner.showLine != nil else { return }
            if !isBeside { dismiss() }
            runner.showLine?(note.lines.lowerBound)
        } label: {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                (note.lines.count == 1 ? Text("Line \(note.lines.lowerBound)") : Text("Lines \(note.lines.lowerBound)–\(note.lines.upperBound)"))
                    .font(.jfLabel).foregroundStyle(Theme.graphite)
                Text(CodeColors.attributed(CodeAssist.lines(note.lines, of: jot.explained) ?? "", language: runner.block.effectiveCodeLanguage))
                    .font(.system(.footnote, design: .monospaced)).foregroundStyle(Theme.ink)
                    .lineLimit(8)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.control, style: .continuous))
                Text(verbatim: note.text).font(.jfBody).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            .padding(14)
            .jfCard(radius: Theme.Radius.card)
            .contentShape(.rect)
        }
        .buttonStyle(.pressableCard)
        .accessibilityElement(children: .combine)
    }

    // MARK: - What it proposes

    private func offer(_ proposal: CodeJot.Proposal) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            if !proposal.words.isEmpty { Text(verbatim: proposal.words).font(.jfBody).foregroundStyle(Theme.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: Theme.Space.s) {
                let works = !proposal.trial.failed
                HStack(spacing: 5) {
                    GlyphIcon(works ? .check : .close, size: 14, weight: GlyphStroke.control)
                    Text(works ? "Tried: it runs" : "Tried: it still fails")
                }
                .font(.jfLabel).foregroundStyle(works ? DiffInk.added : DiffInk.removed)
                Spacer(minLength: 0)
                DiffCounts(added: proposal.diff.added, removed: proposal.diff.removed)
            }
            if proposal.diff.isEmpty {
                Text("The code stays as it is.").font(.jfSecondary).foregroundStyle(Theme.graphite)
            } else {
                DiffView(diff: proposal.diff)
                    .padding(.vertical, Theme.Space.s)
                    .background(Theme.card)
                    .clipShape(.rect(cornerRadius: Theme.Radius.card, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.line, lineWidth: 0.5) }
            }
            Text("What it gives").font(.jfHeading3).foregroundStyle(Theme.ink).padding(.top, Theme.Space.s)
            ResultView(result: proposal.trial, runner: runner).disabled(true)
        }
    }

    // MARK: - Asking, and deciding

    private var foot: some View {
        GlassEffectContainer(spacing: Theme.Space.s) {
            VStack(spacing: Theme.Space.s) {
                if let proposal = jot.proposal, !jot.isWorking, !proposal.diff.isEmpty, !isFocused {
                    HStack(spacing: Theme.Space.s) {
                        Button { jot.forget() } label: { Text("Discard").frame(maxWidth: .infinity).padding(.vertical, 4) }
                            .buttonStyle(.glass).tint(Theme.ink)
                        Button { jot.accept(stays: isBeside) } label: { Label("Accept", glyph: .check).font(.body.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 4) }
                            .buttonStyle(.glassProminent).tint(Theme.accent)
                            .keyboardShortcut(.return, modifiers: .command)
                    }
                }
                if let part = jot.part, !jot.isWorking {
                    Button { withAnimation(.snappy) { jot.part = nil } } label: {
                        HStack(spacing: 6) {
                            part.count == 1 ? Text("Only line \(part.lowerBound)") : Text("Only lines \(part.lowerBound)–\(part.upperBound)")
                            GlyphIcon(.close, size: 13, weight: GlyphStroke.control)
                        }
                        .font(.jfLabel).foregroundStyle(Theme.accent)
                        .padding(.horizontal, 12).frame(height: 32)
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("Asks about all the code"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack(alignment: .bottom, spacing: Theme.Space.s) {
                    TextField(jot.proposal == nil ? "What should it do?" : "Change something…", text: $draft, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.jfBody)
                        .lineLimit(1...5)
                        .focused($isFocused)
                        .padding(.leading, Theme.Space.s)
                        .padding(.vertical, 9)
                        .disabled(jot.isWorking)
                    primary
                }
                .padding(5)
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
                if let problem = dictation.problem { Text(verbatim: problem).font(.caption).foregroundStyle(Theme.graphite) }
            }
        }
        .padding(.horizontal, Theme.Space.m)
        .padding(.bottom, Theme.Space.s)
        .animation(reduceMotion ? nil : .snappy, value: isFocused)
    }

    private var hasDraft: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Stop while it works, the microphone at rest, and send once there are words.
    private var primary: some View {
        let listens = dictation.state == .listening || dictation.state == .starting
        let name: LocalizedStringKey = jot.isWorking ? "Stop" : listens ? "Stop Dictation" : hasDraft ? "Send" : "Dictate"
        return Button {
            if jot.isWorking {
                jot.stop()
            } else if listens {
                dictation.stop()
            } else if hasDraft {
                let words = draft
                draft = ""
                isFocused = false
                jot.ask(words)
            } else {
                Task { await dictation.start(after: draft) { draft = $0 } }
            }
        } label: {
            ZStack {
                if jot.isWorking {
                    RoundedRectangle(cornerRadius: Theme.Radius.mark, style: .continuous).fill(Theme.onAccent).frame(width: 12, height: 12)
                } else if listens {
                    VoiceBars(level: dictation.level).foregroundStyle(Theme.onAccent)
                } else {
                    GlyphIcon(hasDraft ? .arrowUp : .mic, size: 22, weight: GlyphStroke.control).foregroundStyle(hasDraft ? Theme.onAccent : Theme.ink)
                }
            }
            .frame(width: 40, height: 40)
            .background(jot.isWorking || listens || hasDraft ? Theme.accent : .clear, in: .circle)
            .contentShape(.circle)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(name))
    }
}
