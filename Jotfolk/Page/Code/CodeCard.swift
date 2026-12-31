import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI

/// A code block in a page. Code the device can run has a play button; its questions become
/// controls and its answers show underneath. A ready-made function shows only those, with its
/// code a tap away.
struct CodeCard<Code: View>: View {
    @Bindable var block: Block
    let editor: PageEditor
    @ViewBuilder let code: Code
    @Environment(\.isEnabled) private var isEnabled
    @State private var runner: CodeRunner?
    @State private var isOpen = false
    @Namespace private var zoom

    var body: some View {
        let state = block.codeRun
        let recipe = state?.recipe.flatMap(CodeRecipe.init(rawValue:))
        let runs = block.effectiveCodeLanguage.runs
        let showsCode = state?.showsCode ?? (recipe == nil)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                if let recipe {
                    RecipeHeader(recipe: recipe, runner: runner, showsCode: showsCode) { isOpen = true }
                    if showsCode { code.padding(.top, Theme.Space.s).transition(.opacity) }
                } else {
                    HStack(spacing: Theme.Space.s) {
                        CodeBlockHeader(block: block, editor: editor)
                        #if os(iOS)
                        Button { isOpen = true } label: {
                            ControlSymbol(.maximize, size: Theme.Icon.s).foregroundStyle(Theme.graphite).frame(width: 28, height: 30).contentShape(.rect)
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(Text("Open Full Screen"))
                        #endif
                        if runs, let runner { RunButton(runner: runner) }
                    }
                    code
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            if runs || state?.result != nil, let runner { CodeAnswers(runner: runner) }
        }
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        .cardZoomSource(zoom, radius: Theme.Radius.card)
        .onAppear {
            guard runner == nil else { return }
            let runner = CodeRunner(block: block, editor: editor)
            self.runner = runner
            // A function just added answers by itself.
            if recipe != nil, isEnabled, state?.result == nil { runner.run() }
        }
        .modifier(AsksJot(runner: runner))
        #if os(iOS)
        .opensWhole($isOpen, from: zoom, canPullDown: false) { CodeCover(block: block, editor: editor, canEdit: isEnabled) }
        #if DEBUG
        // Screenshots: `-codeRunAll` runs every one.
        .task { if ProcessInfo.processInfo.arguments.contains("-codeRunAll") { try? await Task.sleep(for: .milliseconds(300)); runner?.run() } }
        // Screenshots: `-codeOpen` opens the first one whole.
        .onAppear { if ProcessInfo.processInfo.arguments.contains("-codeOpen"), editor.blocks.first(where: { $0.type == .code })?.uuid == block.uuid { isOpen = true } }
        #endif
        #endif
        .jfFeedback(trigger: runner?.finished ?? 0) { _, _ in block.codeRun?.result?.failed == true ? .jfSelect : .jfSuccess }
    }
}

/// The assistant's sheet over code in a page.
struct AsksJot: ViewModifier {
    let runner: CodeRunner?
    /// It stands beside the code instead.
    var isBeside = false
    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(get: { runner?.jot.isOpen == true && !isBeside }, set: { runner?.jot.isOpen = $0 }), onDismiss: { if runner?.jot.isOpen == false { runner?.jot.stop() } }) {
            if let runner { CodeJotSheet(jot: runner.jot, runner: runner) }
        }
    }
}

/// Run, and a turning ring while it does.
private struct RunButton: View {
    let runner: CodeRunner
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button { runner.run() } label: {
            HStack(spacing: 5) {
                if runner.isRunning { ProgressView().controlSize(.mini).tint(Theme.onAccent) } else { GlyphIcon(.play, size: 13, weight: GlyphStroke.control) }
                Text("Run").font(.system(size: Theme.Size.label, weight: .semibold))
            }
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .glassEffect(.regular.tint(Theme.accent).interactive(), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(runner.isRunning || !isEnabled || runner.block.plainText.isEmpty)
        .keyboardShortcut(.return, modifiers: .command)
        .accessibilityLabel(Text("Run"))
    }
}

/// A ready-made function's name over its paint, and the way to its code.
private struct RecipeHeader: View {
    let recipe: CodeRecipe
    let runner: CodeRunner?
    let showsCode: Bool
    let onOpen: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            RecipeMark(recipe: recipe, size: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(recipe.name).font(.system(.headline)).foregroundStyle(Theme.ink)
                Text(recipe.purpose).font(.jfLabel).foregroundStyle(Theme.graphite).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if let runner, isEnabled {
                if runner.isRunning { ProgressView().controlSize(.small) }
                Menu {
                    Button { runner.run() } label: { Label("Run Again", glyph: .refresh) }
                    Button { runner.toggleCode() } label: { Label(showsCode ? "Hide Code" : "Show Code", glyph: .code) }
                    #if os(iOS)
                    Button(action: onOpen) { Label("Open Full Screen", glyph: .maximize) }
                    #endif
                    Button { Clipboard.copy(runner.block.plainText) } label: { Label("Copy Code", glyph: .copy) }
                    Divider()
                    Button(role: .destructive) { runner.editor.delete(runner.block) } label: { Label("Delete", glyph: .trash) }
                } label: {
                    GlyphIcon(.moreHorizontal, size: 24, weight: GlyphStroke.control)
                        .foregroundStyle(Theme.ink2)
                        .frame(width: 34, height: 34)
                        .contentShape(.rect)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .accessibilityLabel(Text("More"))
            }
        }
    }
}

struct RecipeMark: View {
    let recipe: CodeRecipe
    let size: CGFloat

    var body: some View {
        GlyphIcon(recipe.glyph, size: size * 0.5, weight: GlyphStroke.control)
            .foregroundStyle(Theme.ink)
            .frame(width: size, height: size)
            .background { InkBlob(variant: CodeRecipe.allCases.firstIndex(of: recipe) ?? 0).fill(recipe.paint.chart.opacity(0.3)) }
            .accessibilityHidden(true)
    }
}

/// Under the code: its data, its questions as controls, and what it showed.
struct CodeAnswers: View {
    @Bindable var runner: CodeRunner
    /// Without its own card, when it has a place of its own.
    var isPlain = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let state = runner.state
        let readsData = CodeTables.readsChosen(runner.block.plainText, language: runner.block.effectiveCodeLanguage)
        let result = state.result
        if readsData || result != nil {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                if readsData || result?.inputs.isEmpty == false {
                    VStack(alignment: .leading, spacing: Theme.Space.s) {
                        if readsData { SourceRow(runner: runner) }
                        ForEach(result?.inputs ?? []) { input in
                            InputRow(input: input) { runner.answer(input.name, $0) }
                        }
                    }
                    .disabled(!isEnabled)
                }
                if let result { ResultView(result: result, runner: runner) }
            }
            .padding(isPlain ? 0 : 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isPlain ? .clear : Theme.card, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
            .padding(isPlain ? 0 : 3)
            .opacity(runner.isRunning ? 0.75 : 1)
        }
    }
}

/// Which of the person's data it reads.
private struct SourceRow: View {
    let runner: CodeRunner
    @State private var sources: [CodeSource] = []

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            Text("Data").foregroundStyle(Theme.graphite)
            Spacer(minLength: Theme.Space.s)
            Menu {
                let here = sources.filter(\.isHere), rest = sources.filter { !$0.isHere }
                if !here.isEmpty { Section("On This Page") { ForEach(here, content: button) } }
                Section { ForEach(rest.prefix(40), content: button) }
            } label: {
                HStack(spacing: 6) {
                    GlyphIcon(sources.first { $0.name == runner.state.source }?.glyph ?? .table, size: 15, weight: GlyphStroke.control)
                    Text(verbatim: runner.state.source ?? String(localized: "Choose…")).lineLimit(1)
                    ControlSymbol(.chevronDown, size: Theme.Icon.xs)
                }
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(Theme.accentWash, in: .capsule)
                .contentShape(.capsule)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Data"))
            .accessibilityValue(Text(verbatim: runner.state.source ?? ""))
        }
        .font(.system(.subheadline, weight: .medium))
        .onAppear { sources = CodeRunner.sources(for: runner.editor.page) }
        .onChange(of: runner.finished) { sources = CodeRunner.sources(for: runner.editor.page) }
    }

    private func button(_ source: CodeSource) -> some View {
        Button { runner.choose(source.name) } label: { Label { Text(verbatim: source.name) } icon: { source.glyph.image } }
    }
}

extension CodeSource {
    var glyph: Glyph {
        switch kind {
        case .database: .layoutList
        case .sheet: .spreadsheet
        case .table: .table
        case .example: .sparkle
        }
    }
}

/// One question of the code, as the control that suits it.
struct InputRow: View {
    let input: CodeInput
    /// Without its slider, where there's little room.
    var isShort = false
    let onChange: (RunValue) -> Void
    @State private var draft = ""
    @FocusState private var isWriting: Bool

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: Theme.Space.s) {
                Text(verbatim: input.name).foregroundStyle(Theme.graphite).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Theme.Space.s)
                control
            }
            .frame(minHeight: 36)
            if !isShort, input.kind == .number, let low = input.min, let high = input.max, high > low {
                Slider(value: Binding(get: { min(max(number, low), high) }, set: { set($0) }), in: low...high)
                    .tint(Theme.accent)
                    .accessibilityLabel(Text(verbatim: input.name))
                    .accessibilityValue(Text(verbatim: shown))
            }
        }
        .font(.system(.subheadline, weight: .medium))
        .onAppear { draft = shown }
        .onChange(of: input.value) { if !isWriting { draft = shown } }
        .onChange(of: isWriting) { if !isWriting { draft = shown } }
    }

    private var number: Double { input.value.number ?? 0 }
    private var step: Double { input.step.map { $0 > 0 ? $0 : 1 } ?? 1 }
    private var shown: String {
        if case .number(let value) = input.value { return value.formatted(.number.grouping(.never).precision(.fractionLength(0...4))) }
        return input.value.shown()
    }

    private func set(_ value: Double) {
        // On the step's marks, without the crumbs of decimals.
        var value = ((value / step).rounded() * step * 1e6).rounded() / 1e6
        if let low = input.min { value = max(value, low) }
        if let high = input.max { value = min(value, high) }
        isWriting = false
        onChange(.number(value))
    }

    @ViewBuilder
    private var control: some View {
        switch input.kind {
        case .number:
            HStack(spacing: 0) {
                nudge(.minus, "Less", -step)
                TextField("", text: $draft)
                    .multilineTextAlignment(.center)
                    .monospacedDigit()
                    .textFieldStyle(.plain)
                    .focused($isWriting)
                    #if os(iOS)
                    .keyboardType((input.min ?? -1) < 0 ? .numbersAndPunctuation : .decimalPad)
                    #endif
                    .frame(width: 78)
                    .onChange(of: draft) {
                        guard isWriting, let value = SheetNumber.parse(draft)?.value else { return }
                        onChange(.number(value))
                    }
                    .accessibilityLabel(Text(verbatim: input.name))
                nudge(.plus, "More", step)
            }
            .foregroundStyle(Theme.ink)
            .background(Theme.well.opacity(0.7), in: .capsule)
        case .text:
            TextField("", text: $draft)
                .multilineTextAlignment(.trailing)
                .textFieldStyle(.plain)
                .focused($isWriting)
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 12)
                .frame(maxWidth: 240, minHeight: 34)
                .background(Theme.well.opacity(0.7), in: .capsule)
                .onChange(of: draft) { if isWriting { onChange(.text(draft)) } }
                .accessibilityLabel(Text(verbatim: input.name))
        case .choice:
            Menu {
                Picker("", selection: Binding(get: { input.value.shown() }, set: { onChange(.text($0)) })) {
                    ForEach(input.options ?? [], id: \.self) { Text(verbatim: $0).tag($0) }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(verbatim: input.value.shown()).lineLimit(1)
                    ControlSymbol(.chevronDown, size: Theme.Icon.xs)
                }
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(Theme.well.opacity(0.7), in: .capsule)
                .contentShape(.capsule)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: input.name))
            .accessibilityValue(Text(verbatim: input.value.shown()))
        case .toggle:
            Toggle("", isOn: Binding(get: { input.value == .bool(true) }, set: { onChange(.bool($0)) }))
                .labelsHidden()
                .tint(Theme.accent)
                .accessibilityLabel(Text(verbatim: input.name))
        }
    }

    private func nudge(_ glyph: Glyph, _ name: LocalizedStringKey, _ delta: Double) -> some View {
        Button { set(number + delta) } label: {
            GlyphIcon(glyph, size: 14, weight: GlyphStroke.control).frame(width: 34, height: 34).contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(Text(name))
    }
}

/// What the code showed, in its order; figures one after another share a row.
struct ResultView: View {
    let result: CodeResult
    let runner: CodeRunner
    @Environment(\.isEnabled) private var isEnabled

    private struct Part: Identifiable {
        let id: Int
        var outputs: [CodeOutput]
    }

    private var parts: [Part] {
        var parts: [Part] = []
        for (index, output) in result.outputs.enumerated() {
            if output.kind == .metric, parts.last?.outputs.last?.kind == .metric { parts[parts.count - 1].outputs.append(output) } else { parts.append(Part(id: index, outputs: [output])) }
        }
        return parts
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            ForEach(parts) { part in
                let output = part.outputs[0]
                switch output.kind {
                case .metric: figures(part.outputs)
                case .text:
                    Text(verbatim: output.text ?? "")
                        .font(.jfBody)
                        .foregroundStyle(Theme.ink)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                case .error: problem(output)
                case .chart:
                    SheetChartCard(chart: SheetChart(kind: output.chart ?? .bars, title: output.title ?? "", range: SheetRange("A1")!, x: 0, y: 0),
                                   data: SheetChartData(labels: output.labels ?? [], series: (output.series ?? []).map { .init(name: $0.name, values: $0.values) }))
                        .frame(height: 236)
                case .table: ResultTable(output: output, runner: runner)
                }
            }
            if result.outputs.isEmpty {
                Text("It ran, but showed nothing. Use show(…) to see something here.").font(.jfSecondary).foregroundStyle(Theme.graphite)
            }
            // A result stays as it was until it's run again, so it says from when it is.
            HStack(spacing: 4) {
                Text("Updated")
                Text(result.at, format: .relative(presentation: .named))
            }
            .font(.caption)
            .foregroundStyle(Theme.graphite)
        }
    }

    private func figures(_ outputs: [CodeOutput]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: Theme.Space.m, alignment: .topLeading)], alignment: .leading, spacing: Theme.Space.m) {
            ForEach(outputs.indices, id: \.self) { index in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: outputs[index].title ?? "").font(.jfLabel).foregroundStyle(Theme.graphite)
                    Text(verbatim: outputs[index].value?.shown() ?? "–")
                        .font(.system(.title2, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .contentTransition(.numericText())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func problem(_ output: CodeOutput) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let line = output.line {
                if let show = runner.showLine {
                    Button { show(line) } label: {
                        HStack(spacing: 4) { Text("Line \(line)"); ControlSymbol(.arrowUpRight, size: Theme.Icon.xs) }.contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .font(.jfLabel).foregroundStyle(Theme.overdue)
                } else {
                    Text("Line \(line)").font(.jfLabel).foregroundStyle(Theme.overdue)
                }
            }
            Text(verbatim: output.text ?? "").font(.jfSecondary).foregroundStyle(Theme.ink).textSelection(.enabled)
            if isEnabled, runner.canAsk {
                Button { runner.jot.fix() } label: {
                    HStack(spacing: 6) {
                        GlyphIcon(.bulbLit, size: 16, weight: GlyphStroke.control)
                        Text("Fix").font(.system(.subheadline, weight: .semibold))
                    }
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 14)
                    .frame(height: 34)
                    .background(Theme.accentWash, in: .capsule)
                    .contentShape(.capsule)
                }
                .buttonStyle(.pressable)
                .padding(.top, 6)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.overdue.opacity(0.09), in: .rect(cornerRadius: Theme.Radius.control, style: .continuous))
    }
}

/// Rows and columns the code showed. They can be kept as a spreadsheet.
private struct ResultTable: View {
    let output: CodeOutput
    let runner: CodeRunner
    @Environment(\.isEnabled) private var isEnabled
    @State private var showsAll = false
    @State private var kept = false

    private static let few = 8

    private func keep() {
        guard !kept else { return }
        withAnimation(.snappy) { runner.editor.keepAsSheet(output, from: runner.block); kept = true }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation(.snappy) { kept = false }
        }
    }

    var body: some View {
        let columns = output.columns ?? [], rows = output.rows ?? []
        let shown = showsAll ? rows : Array(rows.prefix(Self.few))
        let numeric = columns.indices.map { column in rows.contains { column < $0.count && $0[column].number != nil } }
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack {
                if let title = output.title { Text(verbatim: title).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Theme.ink) }
                Spacer(minLength: 0)
                if isEnabled, !rows.isEmpty, runner.canKeep {
                    Button { keep() } label: {
                        HStack(spacing: 5) {
                            GlyphIcon(kept ? .check : .spreadsheet, size: 14, weight: GlyphStroke.control)
                            Text(kept ? "Kept in the Note" : "Keep as Spreadsheet")
                        }
                        .font(.jfLabel)
                        .foregroundStyle(Theme.accent)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                }
            }
            if rows.isEmpty {
                Text("No rows.").font(.jfSecondary).foregroundStyle(Theme.graphite)
            } else {
                ScrollView(.horizontal) {
                    Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 0) {
                        GridRow {
                            ForEach(columns.indices, id: \.self) { index in
                                Text(verbatim: columns[index]).font(.jfLabel).foregroundStyle(Theme.graphite)
                                    .lineLimit(1)
                                    .gridColumnAlignment(numeric[index] ? .trailing : .leading)
                                    .padding(.vertical, 7)
                            }
                        }
                        ForEach(shown.indices, id: \.self) { row in
                            Theme.line.frame(height: 0.5).gridCellUnsizedAxes(.horizontal)
                            GridRow {
                                ForEach(columns.indices, id: \.self) { column in
                                    Text(verbatim: column < shown[row].count ? shown[row][column].shown() : "")
                                        .font(.system(.subheadline)).monospacedDigit().foregroundStyle(Theme.ink)
                                        .lineLimit(2).frame(maxWidth: 240, alignment: numeric[column] ? .trailing : .leading).fixedSize()
                                        .padding(.vertical, 8)
                                }
                            }
                        }
                    }
                    .padding(.bottom, 2)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                if rows.count > Self.few {
                    Button { withAnimation(.snappy) { showsAll.toggle() } } label: {
                        Text(showsAll ? "Show Less" : "Show All \(rows.count)").font(.jfLabel).foregroundStyle(Theme.accent).contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                }
                if let more = output.more, showsAll { Text("And \(more) more rows.").font(.caption).foregroundStyle(Theme.graphite) }
            }
        }
    }
}
