import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

extension VerticalAlignment {
    /// The line formulas balance on: through the middle of plain symbols and along fraction
    /// bars, so `x = ½` sits level.
    private enum MathAxis: AlignmentID {
        static func defaultValue(in d: ViewDimensions) -> CGFloat { d[VerticalAlignment.center] }
    }

    static let mathAxis = VerticalAlignment(MathAxis.self)
}

/// A LaTeX formula drawn natively.
struct MathView: View {
    let node: MathNode
    var size: CGFloat = 20
    var color: Color = Theme.ink

    init(_ source: String, size: CGFloat = 20, color: Color = Theme.ink) {
        self.node = MathParser.parse(source)
        self.size = size
        self.color = color
    }

    var body: some View {
        MathNodeView(node: node, size: size)
            .foregroundStyle(color)
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(node.spoken))
    }
}

private struct MathNodeView: View {
    let node: MathNode
    let size: CGFloat

    /// Scripts and limits are drawn smaller, but never unreadably small.
    private var small: CGFloat { max(size * 0.68, 9) }

    var body: some View {
        switch node {
        case .symbol(let text):
            Text(text)
                .font(.system(size: size, design: .serif))
                .padding(.horizontal, Self.isRelation(text) ? size * 0.18 : 0)
        case .variable(let text):
            Text(text)
                .font(.system(size: size, design: .serif).italic())
        case .text(let text):
            Text(text)
                .font(.system(size: size, design: .serif))
                .padding(.horizontal, MathParser.functions.contains(text) ? size * 0.08 : 0)
        case .row(let items):
            HStack(alignment: .mathAxis, spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    MathNodeView(node: item, size: size)
                }
            }
        case .fraction(let top, let bottom):
            VStack(spacing: size * 0.12) {
                MathNodeView(node: top, size: size * 0.86)
                Rectangle()
                    .frame(height: max(1, size * 0.055))
                    .alignmentGuide(.mathAxis) { d in d[VerticalAlignment.center] }
                MathNodeView(node: bottom, size: size * 0.86)
            }
            .fixedSize()
            .padding(.horizontal, size * 0.12)
        case .root(let inner, let index):
            HStack(alignment: .bottom, spacing: 0) {
                if let index {
                    MathNodeView(node: index, size: small * 0.8)
                        .padding(.bottom, size * 0.5)
                        .padding(.trailing, -size * 0.25)
                }
                MathNodeView(node: inner, size: size)
                    .padding(.top, size * 0.16)
                    .padding(.leading, size * 0.62)
                    .padding(.trailing, size * 0.06)
                    .overlay { RadicalShape().stroke(style: StrokeStyle(lineWidth: max(1, size * 0.055), lineCap: .round, lineJoin: .round)) }
                    .alignmentGuide(.mathAxis) { d in d[VerticalAlignment.center] + size * 0.08 }
            }
        case .scripts(let base, let sup, let sub):
            HStack(alignment: .mathAxis, spacing: size * 0.04) {
                MathNodeView(node: base, size: size)
                VStack(alignment: .leading, spacing: size * 0.06) {
                    if let sup { MathNodeView(node: sup, size: small) }
                    if let sub { MathNodeView(node: sub, size: small) }
                }
                .alignmentGuide(.mathAxis) { d in
                    switch (sup != nil, sub != nil) {
                    case (true, true): d.height / 2
                    case (true, false): d.height + size * 0.05
                    default: -size * 0.05
                    }
                }
            }
        case .bigOperator(let symbol, let upper, let lower):
            let isWord = symbol.count > 1
            VStack(spacing: 0) {
                if let upper { MathNodeView(node: upper, size: small) }
                Text(symbol)
                    .font(.system(size: isWord ? size : size * 1.45, design: .serif))
                    .alignmentGuide(.mathAxis) { d in d[VerticalAlignment.center] }
                if let lower { MathNodeView(node: lower, size: small) }
            }
            .padding(.horizontal, size * 0.12)
        case .fenced(let open, let close, let inner):
            let width = size * 0.34
            MathNodeView(node: inner, size: size)
                .padding(.vertical, size * 0.06)
                .padding(.leading, open.isEmpty ? 0 : width + size * 0.06)
                .padding(.trailing, close.isEmpty ? 0 : width + size * 0.06)
                .overlay(alignment: .leading) {
                    if !open.isEmpty { FenceShape(symbol: open, isOpening: true).stroke(style: fenceStroke).frame(width: width) }
                }
                .overlay(alignment: .trailing) {
                    if !close.isEmpty { FenceShape(symbol: close, isOpening: false).stroke(style: fenceStroke).frame(width: width) }
                }
        case .accent(let mark, let inner):
            VStack(spacing: -size * 0.32) {
                Text(mark)
                    .font(.system(size: size * 0.8, design: .serif))
                MathNodeView(node: inner, size: size)
                    .alignmentGuide(.mathAxis) { d in d[VerticalAlignment.center] }
            }
        }
    }

    private var fenceStroke: StrokeStyle {
        StrokeStyle(lineWidth: max(1, size * 0.06), lineCap: .round, lineJoin: .round)
    }

    private static func isRelation(_ text: String) -> Bool {
        ["=", "+", "−", "±", "∓", "×", "÷", "·", "<", ">", "≤", "≥", "≠", "≈", "≡", "→", "←",
         "⇒", "⇔", "↔", "⇌", "∈", "∉", "⊂", "⊆", "∪", "∩", "∝", "∼"].contains(text)
    }
}

/// The root sign: a short tick, a long stroke down, then up and along the top.
private struct RadicalShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let h = rect.height
        let w = min(rect.width, h * 0.62)
        path.move(to: CGPoint(x: rect.minX + w * 0.05, y: rect.minY + h * 0.58))
        path.addLine(to: CGPoint(x: rect.minX + w * 0.28, y: rect.minY + h * 0.5))
        path.addLine(to: CGPoint(x: rect.minX + w * 0.55, y: rect.maxY - h * 0.04))
        path.addLine(to: CGPoint(x: rect.minX + w * 0.92, y: rect.minY + h * 0.04))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + h * 0.04))
        return path
    }
}

/// Brackets that stretch to the height of what they hold.
private struct FenceShape: Shape {
    let symbol: String
    let isOpening: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let inset = rect.width * 0.2
        let near = isOpening ? rect.maxX - inset : rect.minX + inset
        let far = isOpening ? rect.minX + inset : rect.maxX - inset
        switch symbol {
        case "[", "]", "⌊", "⌋", "⌈", "⌉":
            let top = symbol != "⌊" && symbol != "⌋"
            let bottom = symbol != "⌈" && symbol != "⌉"
            path.move(to: CGPoint(x: near, y: top ? rect.minY : rect.minY))
            if top { path.move(to: CGPoint(x: near, y: rect.minY)); path.addLine(to: CGPoint(x: far, y: rect.minY)) }
            else { path.move(to: CGPoint(x: far, y: rect.minY)) }
            path.addLine(to: CGPoint(x: far, y: rect.maxY))
            if bottom { path.addLine(to: CGPoint(x: near, y: rect.maxY)) }
        case "|", "‖":
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            if symbol == "‖" {
                path.move(to: CGPoint(x: rect.midX + rect.width * 0.3, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.midX + rect.width * 0.3, y: rect.maxY))
            }
        case "{", "}":
            let mid = rect.midY
            path.move(to: CGPoint(x: near, y: rect.minY))
            path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.12), control: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: mid - rect.height * 0.08))
            path.addQuadCurve(to: CGPoint(x: far, y: mid), control: CGPoint(x: rect.midX, y: mid))
            path.addQuadCurve(to: CGPoint(x: rect.midX, y: mid + rect.height * 0.08), control: CGPoint(x: rect.midX, y: mid))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - rect.height * 0.12))
            path.addQuadCurve(to: CGPoint(x: near, y: rect.maxY), control: CGPoint(x: rect.midX, y: rect.maxY))
        case "⟨", "⟩":
            path.move(to: CGPoint(x: near, y: rect.minY))
            path.addLine(to: CGPoint(x: far, y: rect.midY))
            path.addLine(to: CGPoint(x: near, y: rect.maxY))
        default:
            // Parentheses.
            path.move(to: CGPoint(x: near, y: rect.minY))
            path.addQuadCurve(to: CGPoint(x: near, y: rect.maxY), control: CGPoint(x: far - (near - far) * 0.35, y: rect.midY))
        }
        return path
    }
}

// MARK: - Equation block

/// A formula on its own line. Tap to edit its LaTeX with a live preview.
struct EquationBlockView: View {
    let block: Block
    let editor: PageEditor
    @State private var isEditing = false

    var body: some View {
        Button { isEditing = true } label: {
            Group {
                if block.plainText.trimmingCharacters(in: .whitespaces).isEmpty {
                    Label("Tap to write a formula", systemImage: "function")
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        MathView(block.plainText, size: 21)
                            .padding(.vertical, Theme.Space.s)
                            .padding(.horizontal, Theme.Space.m)
                            .frame(minWidth: 1, alignment: .center)
                    }
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .contextMenu {
            Button { isEditing = true } label: { Label("Edit Formula", glyph: .pencil) }
            Button(role: .destructive) { editor.delete(block) } label: { Label("Delete", glyph: .trash) }
        }
        .sheet(isPresented: $isEditing) {
            EquationEditor(source: block.plainText) { editor.textDidChange(block, to: $0) }
        }
        .onAppear {
            if editor.equationToEdit == block.uuid {
                editor.equationToEdit = nil
                isEditing = true
            }
        }
    }
}

/// Write LaTeX and see it drawn as you type, with buttons for the pieces that are hard to
/// type on a phone keyboard.
private struct EquationEditor: View {
    @State var source: String
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFocused: Bool

    private let snippets: [(label: String, insert: String)] = [
        ("a/b", #"\frac{}{}"#), ("x²", "^{}"), ("xᵢ", "_{}"), ("√", #"\sqrt{}"#), ("π", #"\pi "#),
        ("∑", #"\sum_{}^{} "#), ("∫", #"\int_{}^{} "#), ("±", #"\pm "#), ("×", #"\times "#),
        ("≤", #"\leq "#), ("≥", #"\geq "#), ("≠", #"\neq "#), ("→", #"\to "#), ("∞", #"\infty "#),
        ("α", #"\alpha "#), ("β", #"\beta "#), ("Δ", #"\Delta "#), ("θ", #"\theta "#), ("λ", #"\lambda "#),
        ("μ", #"\mu "#), ("( )", #"\left(  \right)"#), ("lim", #"\lim_{x \to } "#), ("abc", #"\text{}"#),
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: Theme.Space.m) {
                ScrollView(.horizontal, showsIndicators: false) {
                    Group {
                        if source.trimmingCharacters(in: .whitespaces).isEmpty {
                            Text("Preview").font(.jfSecondary).foregroundStyle(Theme.graphite)
                        } else {
                            MathView(source, size: 26)
                        }
                    }
                    .padding(Theme.Space.l)
                }
                .frame(maxWidth: .infinity, minHeight: 110)
                .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card))

                TextField("LaTeX, like \\frac{a}{b} or x^2", text: $source, axis: .vertical)
                    .font(.system(.body, design: .monospaced))
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .lineLimit(2...6)
                    .padding(Theme.Space.m)
                    .background(Theme.well, in: .rect(cornerRadius: Theme.Radius.control))
                    .focused($isFocused)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Space.xs) {
                        ForEach(snippets, id: \.label) { snippet in
                            Button {
                                source += snippet.insert
                            } label: {
                                Text(snippet.label)
                                    .font(.system(size: 16, design: .serif))
                                    .foregroundStyle(Theme.ink)
                                    .padding(.horizontal, 12)
                                    .frame(height: 38)
                                    .background(Theme.card, in: .capsule)
                                    .overlay(Capsule().strokeBorder(Theme.line))
                            }
                            .buttonStyle(.pressable)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(Theme.Space.l)
            .navigationTitle("Formula")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onSave(source.trimmingCharacters(in: .whitespacesAndNewlines))
                        dismiss()
                    }
                }
            }
            .onAppear { isFocused = true }
        }
        .presentationDetents([.medium, .large])
    }
}
