#if os(iOS)
import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI
import UIKit

/// How the whole document looks and the paper it's on. Everything is applied as it's chosen, on the
/// document behind, and can be undone like anything else.
struct PaperSetupSheet: View {
    let model: PaperModel

    private var setup: PaperSetup { model.setup }

    private func change(_ work: (inout PaperSetup) -> Void) {
        var new = model.setup
        work(&new)
        model.set(new)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    looks
                    VStack(alignment: .leading, spacing: Theme.Space.m) {
                        accents
                        Theme.line.frame(height: 0.5)
                        row("Font") {
                            Menu {
                                Toggle(isOn: Binding(get: { setup.face == nil }, set: { _ in change { $0.face = nil } })) { Text("The Look's Own") }
                                Divider()
                                ForEach(PaperFace.offered, id: \.self) { face in
                                    Toggle(isOn: Binding(get: { setup.face == face }, set: { _ in change { $0.face = face } })) { Text(verbatim: face.name) }
                                }
                            } label: { value(Text(verbatim: setup.style(.body).face.name)) }
                        }
                        row("Text Size") {
                            HStack(spacing: 2) {
                                step(.minus, "Smaller Text") { resize(-0.5) }
                                Text(verbatim: setup.style(.body).size.formatted(.number.precision(.fractionLength(0...1))))
                                    .font(.jfBody.weight(.medium)).monospacedDigit().contentTransition(.numericText()).frame(minWidth: 40)
                                step(.plus, "Bigger Text") { resize(0.5) }
                            }
                        }
                        row("Line Spacing") {
                            choices([1, 1.15, 1.5, 2], isOn: { abs(setup.style(.body).line - $0) < 0.01 }) { Text(verbatim: $0.formatted()) } pick: { value in
                                change { $0.line = abs(($0.look.style(.body).line) - value) < 0.01 ? nil : value }
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: Theme.Space.m) {
                        title("Paper")
                        choices(PaperSize.allCases, isOn: { setup.size == $0 }) { Text($0.name) } pick: { size in change { $0.size = size } }
                        row("Orientation") {
                            choices([false, true], isOn: { setup.isLandscape == $0 }) { isWide in
                                RoundedRectangle(cornerRadius: Theme.Radius.mark).strokeBorder(lineWidth: 1.5).frame(width: isWide ? 20 : 14, height: isWide ? 14 : 20)
                                    .accessibilityLabel(isWide ? Text("Landscape") : Text("Portrait"))
                            } pick: { isWide in change { $0.isLandscape = isWide } }
                        }
                        row("Margins") {
                            choices([PaperMargins.narrow, .normal, .wide], isOn: { setup.margins == $0 }) { margins in
                                margins == .narrow ? Text("Narrow Margins") : margins == .wide ? Text("Wide Margins") : Text("Normal Margins")
                            } pick: { margins in change { $0.margins = margins } }
                        }
                    }
                    VStack(alignment: .leading, spacing: Theme.Space.m) {
                        title("On Every Page")
                        field("Header", text: Binding(get: { setup.header }, set: { text in change { $0.header = text } }))
                        field("Footer", text: Binding(get: { setup.footer }, set: { text in change { $0.footer = text } }))
                        row("Page Number") {
                            Menu {
                                ForEach(PaperNumber.allCases, id: \.self) { place in
                                    Toggle(isOn: Binding(get: { setup.number == place }, set: { _ in change { $0.number = place } })) { Text(place.name) }
                                }
                            } label: { value(Text(setup.number.name)) }
                        }
                        Toggle(isOn: Binding(get: { setup.skipsFirst }, set: { on in change { $0.skipsFirst = on } })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("The First Page Is a Cover").font(.jfBody).foregroundStyle(Theme.ink)
                                Text("Without header, footer or number").font(.footnote).foregroundStyle(Theme.graphite)
                            }
                        }
                        .tint(Theme.accent)
                    }
                }
                .padding(.vertical, Theme.Space.l)
                .padding(.bottom, Theme.Space.xl)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.page)
            .navigationTitle("Look and Paper")
            .navigationBarTitleDisplayMode(.inline)
            .sheetClose()
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { model.undo.undo() } label: { Label("Undo", glyph: .undo) }
                        .tint(Theme.ink)
                        .disabled(!model.canUndo)
                }
            }
        }
        .jfFeedback(.jfSelect, trigger: setup.look)
        .jfFeedback(.jfSelect, trigger: setup.accent)
        .jfFeedback(.jfSelect, trigger: setup.size)
    }

    private func resize(_ by: Double) {
        let now = setup.style(.body).size, own = setup.look.style(.body).size, new = min(max(now + by, 8), 24)
        change { $0.bodySize = new == own ? nil : new }
    }

    // MARK: - The looks

    /// Each look with the person's own first lines.
    private var looks: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                ForEach(PaperLook.allCases, id: \.self) { look in
                    let isOn = setup.look == look
                    Button { pick(look) } label: {
                        VStack(spacing: 6) {
                            PaperMiniature(lines: model.lines, setup: dressed(look), pictures: model.pictures)
                                .clipShape(.rect(cornerRadius: Theme.Radius.control))
                                .overlay { RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(isOn ? Theme.accent : Theme.line, lineWidth: isOn ? 2.5 : 1) }
                            Text(look.name)
                                .font(.system(size: Theme.Size.label, weight: isOn ? .semibold : .regular))
                                .foregroundStyle(isOn ? Theme.accent : Theme.ink)
                        }
                    }
                    .buttonStyle(.pressableCard)
                    .accessibilityLabel(Text(look.name))
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .padding(.horizontal, Theme.Space.l)
        }
        .scrollIndicators(.hidden)
    }

    private func dressed(_ look: PaperLook) -> PaperSetup {
        var new = setup
        new.look = look
        return new
    }

    /// A look comes with its own letters and spaces; the color, if one was chosen, stays.
    private func pick(_ look: PaperLook) {
        change { $0.look = look; $0.face = nil; $0.bodySize = nil; $0.line = nil }
    }

    // MARK: - The accent

    private static let accents: [UInt32] = [0x2552A5, 0x1F7A6D, 0x2E7D4F, 0xB0482B, 0xA63A50, 0x7A2E2E, 0x6A4BA3, 0x8A6A1F, 0x1A1A1A]

    private var accents: some View {
        HStack(spacing: 0) {
            ForEach([nil] + Self.accents.map(Optional.init), id: \.self) { (hex: UInt32?) in
                let isOn = setup.accent == hex
                Button { change { $0.accent = hex } } label: {
                    Group {
                        if let hex { Circle().fill(Color(uiColor: PaperInk.plain(hex))).overlay { Circle().strokeBorder(Theme.line, lineWidth: hex == 0x1A1A1A ? 1 : 0) } } else {
                            Circle().strokeBorder(Theme.line, lineWidth: 1.5).overlay { GlyphIcon(.close, size: 12, weight: 2).foregroundStyle(Theme.graphite) }
                        }
                    }
                    .frame(width: 24, height: 24)
                    .padding(4)
                    .overlay { Circle().strokeBorder(isOn ? Theme.accent : .clear, lineWidth: 2) }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(hex == nil ? Text("The Look's Own") : Text("Accent Color"))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(.horizontal, Theme.Space.s)
    }

    // MARK: - Its rows

    private func title(_ name: LocalizedStringKey) -> some View {
        Text(name).font(.jfSecondary).foregroundStyle(Theme.graphite).padding(.horizontal, Theme.Space.l).accessibilityAddTraits(.isHeader)
    }

    private func row(_ name: LocalizedStringKey, @ViewBuilder _ content: () -> some View) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.m) { Text(name).font(.jfBody).foregroundStyle(Theme.ink).fixedSize(); Spacer(minLength: Theme.Space.s); content().fixedSize() }
            VStack(alignment: .leading, spacing: Theme.Space.s) { Text(name).font(.jfBody).foregroundStyle(Theme.ink); content() }
        }
        .padding(.horizontal, Theme.Space.l)
        .frame(minHeight: 40)
    }

    private func value(_ text: Text) -> some View {
        HStack(spacing: 4) {
            text.font(.jfBody).lineLimit(1)
            GlyphIcon(.chevronDown, size: 13, weight: 2)
        }
        .foregroundStyle(Theme.accent)
        .frame(minHeight: 40)
        .contentShape(.rect)
    }

    private func step(_ glyph: Glyph, _ name: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) { GlyphIcon(glyph, size: 16, weight: 2).foregroundStyle(Theme.ink).frame(width: 40, height: 36).background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.control)) }
            .buttonStyle(.pressable)
            .accessibilityLabel(Text(name))
    }

    private func choices<Value: Hashable>(_ values: [Value], isOn: @escaping (Value) -> Bool, @ViewBuilder label: @escaping (Value) -> some View, pick: @escaping (Value) -> Void) -> some View {
        HStack(spacing: 4) {
            ForEach(values, id: \.self) { value in
                let on = isOn(value)
                Button { pick(value) } label: {
                    label(value)
                        .font(.system(size: Theme.Size.control, weight: on ? .semibold : .regular))
                        .foregroundStyle(on ? Theme.accent : Theme.ink)
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(on ? Theme.accentWash : Theme.paper, in: .rect(cornerRadius: Theme.Radius.control))
                        .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.horizontal, values.count > 3 && Value.self == PaperSize.self ? Theme.Space.l : 0)
    }

    private func field(_ name: LocalizedStringKey, text: Binding<String>) -> some View {
        TextField(name, text: text)
            .font(.jfBody)
            .textFieldStyle(.plain)
            .padding(.horizontal, Theme.Space.m)
            .frame(minHeight: 44)
            .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.control))
            .padding(.horizontal, Theme.Space.l)
    }
}

extension PaperLook {
    var name: LocalizedStringKey {
        switch self {
        case .modern: "Modern"
        case .classic: "Classic"
        case .editorial: "Editorial"
        case .academic: "Academic"
        case .plain: "Simple"
        }
    }
}

extension PaperSize {
    var name: LocalizedStringKey {
        switch self {
        case .a4: "A4"
        case .letter: "Letter Paper"
        case .legal: "Legal"
        case .a5: "A5"
        }
    }
}

extension PaperNumber {
    var name: LocalizedStringKey {
        switch self {
        case .none: "None"
        case .footerCenter: "Bottom Center"
        case .footerRight: "Bottom Right"
        case .headerRight: "Top Right"
        }
    }
}

/// The first sheet of a document, very small: the same that comes out on paper.
struct PaperMiniature: View {
    let lines: [PaperLine]
    let setup: PaperSetup
    let pictures: PaperPictures
    var width: CGFloat = 104
    @State private var image: UIImage?

    var body: some View {
        // Always standing up, so the five are alike; it's cut where the sheet would go on.
        ZStack(alignment: .top) {
            Color.white
            if let image { Image(uiImage: image).resizable().scaledToFill() }
        }
        .frame(width: width, height: width * 1.36, alignment: .top)
        .clipped()
        .task(id: setup) { image = Self.draw(lines, setup, pictures, width) }
        .accessibilityHidden(true)
    }

    /// What there's little of is filled in, for a look to be seen.
    private static func draw(_ lines: [PaperLine], _ setup: PaperSetup, _ pictures: PaperPictures, _ width: CGFloat) -> UIImage {
        var first = Array(lines.prefix(16)).filter { !$0.isEmpty }
        if first.count < 3 {
            first += [.words(.paragraph, String(localized: "Title"), role: .title), .words(.paragraph, String(localized: "Subtitle"), role: .subtitle), .words(.heading1, String(localized: "Heading 1")),
                      .words(.paragraph, String(localized: "This is how a paragraph of your document will look, with its letters, its colors and the space between its lines.")),
                      .words(.heading2, String(localized: "Heading 2")),
                      .words(.paragraph, String(localized: "This is how a paragraph of your document will look, with its letters, its colors and the space between its lines."))]
        }
        var small = setup
        // Narrower margins than it has: at this size what counts is the text.
        small.margins = PaperMargins(top: 44, bottom: 20, left: 40, right: 40)
        small.isLandscape = false
        // Twice its size on paper, or nothing could be told.
        let paper = CGSize(width: 420, height: 420 * 1.36), scale = width / paper.width
        small.size = .a5
        let galley = PaperGalley(ink: PaperInk(sheets: small, scale: scale), pictures: pictures)
        galley.isPrinting = true
        galley.hold(at: width * 1.6)
        galley.set(first)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: width * 1.36), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: width * 1.36))
            let glyphs = galley.manager.glyphRange(forBoundingRectWithoutAdditionalLayout: CGRect(x: 0, y: 0, width: galley.ink.width, height: galley.room), in: galley.container)
            let origin = CGPoint(x: 40 * scale, y: 44 * scale)
            galley.manager.drawBackground(forGlyphRange: glyphs, at: origin)
            galley.manager.drawGlyphs(forGlyphRange: glyphs, at: origin)
        }
    }
}

/// A formula in LaTeX, seen as it's written.
struct PaperFormulaSheet: View {
    @State var source: String
    let save: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFocused: Bool

    private static let signs: [(String, String)] = [
        ("a/b", #"\frac{}{}"#), ("x²", "^{}"), ("xᵢ", "_{}"), ("√", #"\sqrt{}"#), ("π", #"\pi "#), ("∑", #"\sum_{}^{} "#), ("∫", #"\int_{}^{} "#), ("±", #"\pm "#), ("×", #"\times "#),
        ("≤", #"\leq "#), ("≥", #"\geq "#), ("≠", #"\neq "#), ("→", #"\to "#), ("∞", #"\infty "#), ("α", #"\alpha "#), ("β", #"\beta "#), ("Δ", #"\Delta "#), ("θ", #"\theta "#), ("λ", #"\lambda "#), ("μ", #"\mu "#),
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: Theme.Space.m) {
                ScrollView(.horizontal) {
                    Group {
                        if source.trimmingCharacters(in: .whitespaces).isEmpty { Text("Preview").font(.jfSecondary).foregroundStyle(Theme.graphite) } else { MathView(source, size: 26) }
                    }
                    .padding(Theme.Space.l)
                }
                .scrollIndicators(.hidden)
                .frame(maxWidth: .infinity, minHeight: 110)
                .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card))
                TextField("LaTeX, like \\frac{a}{b} or x^2", text: $source, axis: .vertical)
                    .font(.system(.body, design: .monospaced))
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($isFocused)
                    .padding(Theme.Space.m)
                    .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.control))
                ScrollView(.horizontal) {
                    HStack(spacing: Theme.Space.s) {
                        ForEach(Self.signs, id: \.0) { name, words in
                            Button { source += words } label: { Text(verbatim: name).font(.jfBody).foregroundStyle(Theme.ink).frame(minWidth: 44, minHeight: 40).background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.control)) }
                                .buttonStyle(.pressable)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                Spacer(minLength: 0)
            }
            .padding(Theme.Space.l)
            .background(Theme.page)
            .navigationTitle("Formula")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { save(source.trimmingCharacters(in: .whitespacesAndNewlines)); dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { isFocused = true }
    }
}
#endif
