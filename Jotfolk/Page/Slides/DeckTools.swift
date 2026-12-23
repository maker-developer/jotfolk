#if os(iOS)
import JotfolkCore
import JotfolkDesign
import PencilKit
import SwiftUI

/// The tools at the foot: about the slide, or about what's picked on it.
struct DeckTools: View {
    @Bindable var model: DeckModel
    @Binding var panel: DeckPanel?
    /// Whether the notes are under the slide, where there's room for them to stay.
    var notesShown: Binding<Bool>?
    /// They have no place of their own: a tool opens them.
    var opensNotes = false
    let onSetup: () -> Void
    let onEdit: (SlideItem) -> Void
    let onReplace: (UUID) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 2) {
                tool(.undo, "Undo", isEnabled: model.canUndo) { model.undo() }
                tool(.redo, "Redo", isEnabled: model.canRedo) { model.redo() }
                divider
                if model.selection.isEmpty { ofSlide } else { ofItems }
            }
            .padding(.horizontal, Theme.Space.s)
        }
        .scrollIndicators(.hidden)
        .frame(height: 48)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    @ViewBuilder
    private var ofSlide: some View {
        open(.add, .plus, "Add")
        open(.layout, .layout, "Layout")
        symbol("paintpalette", "Theme", isOn: false) { panel = nil; onSetup() }.agentButton("Theme", press: onSetup)
        open(.background, symbol: "rectangle.fill", "Background")
        open(.transition, symbol: "square.on.square", "Transition")
        tool(.pencil, "Draw", isOn: false) { panel = nil; model.isDrawing = true }
        if let notesShown {
            tool(.fileText, "Notes", isOn: notesShown.wrappedValue) { notesShown.wrappedValue.toggle() }
        } else if opensNotes { open(.notes, .fileText, "Notes") }
    }

    @ViewBuilder
    private var ofItems: some View {
        let picked = model.picked, single = model.single
        if let single {
            switch single.kind {
            case .text, .shape:
                tool(.textCursor, "Write") { model.write(in: single.id) }
                open(.text, .type, "Words")
            case .table, .chart: tool(.pencil, "Edit") { onEdit(single) }
            case .picture:
                tool(.images, "Replace") { onReplace(single.id) }
                symbol(single.fits ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left", single.fits ? "Fill the Frame" : "Show the Whole Photo") { model.editPicked { $0.fits.toggle() } }
            case .line: EmptyView()
            }
        }
        if picked.contains(where: { $0.kind != .picture }) { colorTool(picked) }
        open(.frame, symbol: "square.dashed", "Border and Opacity")
        open(.arrange, symbol: "square.3.layers.3d", "Arrange")
        open(.entrance, symbol: "cursorarrow.rays", "Entrance")
        divider
        tool(.copy, "Duplicate") { model.duplicatePicked() }
        tool(.trash, "Delete") { model.deletePicked() }
    }

    private func colorTool(_ picked: [SlideItem]) -> some View {
        let palette = model.painter(density: 1).palette, first = picked.first { $0.kind != .picture }
        let paint = first.flatMap { $0.kind == .line ? $0.stroke : $0.fill ?? $0.paint } ?? first.map { model.setup.style(of: $0, in: model.slide.layout).paint } ?? .theme(.ink)
        return Button { toggle(.color) } label: {
            DeckToolFace(isOn: panel == .color) {
                InkBlob(variant: 1).fill(Color(uiColor: UIColor(slide: paint.value(palette)))).overlay { InkBlob(variant: 1).stroke(Theme.ink.opacity(0.18), lineWidth: 0.8) }.frame(width: 23, height: 22)
            }
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text("Color"))
        .accessibilityAddTraits(panel == .color ? .isSelected : [])
    }

    private var divider: some View { Theme.line.frame(width: 1, height: 20).padding(.horizontal, 5) }

    private func toggle(_ one: DeckPanel) { panel = panel == one ? nil : one }

    private func open(_ one: DeckPanel, _ glyph: Glyph, _ name: LocalizedStringResource) -> some View {
        tool(glyph, name, isOn: panel == one) { toggle(one) }.agentButton(name) { panel = one }
    }

    private func open(_ one: DeckPanel, symbol: String, _ name: LocalizedStringResource) -> some View {
        self.symbol(symbol == "rectangle.fill" ? "rectangle" : symbol, name, isOn: panel == one) { toggle(one) }.agentButton(name) { panel = one }
    }

    private func tool(_ glyph: Glyph, _ name: LocalizedStringResource, isOn: Bool = false, isEnabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) { DeckToolFace(isOn: isOn) { GlyphIcon(glyph, size: 20, weight: GlyphStroke.control) } }
            .buttonStyle(.pressable)
            .disabled(!isEnabled)
            .opacity(isEnabled ? 1 : 0.32)
            .accessibilityLabel(Text(name))
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func symbol(_ symbol: String, _ name: LocalizedStringResource, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { DeckToolFace(isOn: isOn) { Image(systemName: symbol).font(.system(size: 16.5, weight: .medium)) } }
            .buttonStyle(.pressable)
            .accessibilityLabel(Text(name))
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - The panels

struct DeckPanelView: View {
    @Bindable var model: DeckModel
    let panel: DeckPanel
    let onClose: () -> Void
    let onPhoto: () -> Void
    let onCamera: () -> Void
    let onFile: () -> Void
    let onEdit: (SlideItem) -> Void

    private var title: LocalizedStringKey {
        switch panel {
        case .newSlide: "New Slide"
        case .layout: "Layout"
        case .add: "Add"
        case .background: "Background"
        case .transition: "Transition"
        case .notes: "Notes"
        case .color: "Color"
        case .text: "Words"
        case .frame: "Border and Opacity"
        case .arrange: "Arrange"
        case .entrance: "Entrance"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: onClose) { GlyphIcon(.close, size: 18, weight: GlyphStroke.control).foregroundStyle(Theme.graphite).frame(width: 44, height: 40).contentShape(.rect) }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(Text("Close"))
            }
            .padding(.leading, Theme.Space.l)
            .padding(.trailing, Theme.Space.xs)
            if panel == .notes { DeckNotes(model: model) } else {
                ScrollView {
                    content
                        .padding(.horizontal, Theme.Space.l)
                        .padding(.bottom, Theme.Space.l)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .background(Theme.page)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    @ViewBuilder
    private var content: some View {
        switch panel {
        case .newSlide: SlideLayoutGrid(model: model, current: nil) { model.addSlide($0) }
        case .layout: SlideLayoutGrid(model: model, current: model.slide.layout) { model.relayout($0) }
        case .add: add
        case .background: background
        case .transition: transition
        case .notes: EmptyView()
        case .color: color
        case .text: text
        case .frame: frame
        case .arrange: arrange
        case .entrance: entrance
        }
    }

    private var palette: DeckPalette { model.painter(density: 1).palette }

    // MARK: Adding

    private func place(_ action: @escaping () -> Void) -> () -> Void { { onClose(); action() } }

    private var add: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 68), spacing: Theme.Space.s)], spacing: Theme.Space.m) {
                tile(.type, "Text", .accent, place { model.addText() })
                tile(.image, "Photo", .second, place(onPhoto))
                tile(.camera, "Camera", .second, place(onCamera))
                tile(.folder, "Files", .second, place(onFile))
                tile(.table, "Table", .third, place { model.addTable(); if let item = model.single { onEdit(item) } })
                tile(.barChart, "Chart", .third, place { model.addChart(); if let item = model.single { onEdit(item) } })
                tile(.pencil, "Draw", .fourth, place { model.isDrawing = true })
                if model.canPaste { tile(.clipboardList, "Paste", .fourth, place { model.paste() }) }
            }
            HStack(spacing: 0) {
                ForEach(Array(BoardShape.allCases.enumerated()), id: \.element) { index, shape in
                    Button(action: place { model.addShape(shape) }) { ShapeMini(shape: shape, paint: palette.series[index % 4]).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect) }
                        .accessibilityLabel(Text(shape.name))
                }
                Button(action: place { model.addLine(hasHead: false) }) { ShapeMini(shape: nil, paint: palette.soft).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect) }.accessibilityLabel(Text("Line"))
                Button(action: place { model.addLine(hasHead: true) }) { ShapeMini(shape: nil, hasHead: true, paint: palette.soft).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect) }.accessibilityLabel(Text("Arrow"))
            }
            .buttonStyle(.pressable)
        }
    }

    private func tile(_ glyph: Glyph, _ name: LocalizedStringResource, _ slot: SlidePaint.Slot, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { StarterTile(glyph: glyph, name: LocalizedStringKey(name.key), paint: Color(uiColor: UIColor(slide: palette[slot])), variant: name.key.count) }
            .buttonStyle(.pressable)
            .agentButton(name, press: action)
    }

    // MARK: The slide

    private var background: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            SlideSwatches(chosen: model.slide.background, palette: model.setup.palette(model.slide.layout), none: "The Theme's") { paint, isLive in
                if isLive { model.live { $0.background = paint } } else { model.edit { $0.background = paint } }
            } onEnd: { model.settle() }
        }
    }

    private var transition: some View {
        let chosen = model.slide.transition
        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: Theme.Space.s)], spacing: Theme.Space.s) {
                chip(Text("As the Rest"), isOn: chosen == nil) { model.edit { $0.transition = nil } }
                ForEach(SlideChange.allCases, id: \.self) { one in chip(Text(one.name), isOn: chosen == one) { model.edit { $0.transition = one } } }
            }
            Text((chosen ?? model.setup.transition).purpose).font(.footnote).foregroundStyle(Theme.graphite)
        }
    }

    private func chip(_ name: Text, isOn: Bool, action: @escaping () -> Void) -> some View { DeckChip(name: name, isOn: isOn, action: action) }

    // MARK: What's picked

    @ViewBuilder
    private var color: some View {
        let picked = model.picked, palette = palette
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            if picked.contains(where: { $0.kind == .line }) {
                part("Line") { swatches(picked.first { $0.kind == .line }?.stroke, palette, nil) { item, paint in item.kind == .line ? { $0.stroke = paint } : nil } }
            }
            if picked.contains(where: { $0.kind == .shape }) {
                part("Fill Color") { swatches(picked.first { $0.kind == .shape }?.fill, palette, "No Color") { item, paint in item.kind == .shape ? { $0.fill = paint } : nil } }
            }
            if picked.contains(where: { $0.kind == .text || $0.kind == .shape && !$0.isEmpty && !$0.text.isEmpty || $0.kind == .table }) {
                part("Words") { swatches(picked.first { $0.kind != .line }?.paint, palette, "Automatic") { item, paint in item.kind != .line && item.kind != .picture ? { $0.paint = paint } : nil } }
            }
            if picked.contains(where: { $0.kind == .text || $0.kind == .table }) {
                part("Behind") { swatches(picked.first { $0.kind == .text || $0.kind == .table }?.fill, palette, "No Color") { item, paint in item.kind == .text || item.kind == .table ? { $0.fill = paint } : nil } }
            }
            if picked.allSatisfy({ $0.kind == .chart }) {
                Text("A chart takes the colors of the theme.").font(.footnote).foregroundStyle(Theme.graphite)
            }
        }
    }

    /// Colors for the picked things a change is about.
    private func swatches(_ chosen: SlidePaint?, _ palette: DeckPalette, _ none: LocalizedStringKey?, change: @escaping (SlideItem, SlidePaint?) -> ((inout SlideItem) -> Void)?) -> some View {
        SlideSwatches(chosen: chosen, palette: palette, none: none) { paint, isLive in
            let apply: (inout SlideItem) -> Void = { item in if let edit = change(item, paint) { edit(&item) } }
            if isLive { model.livePicked(apply) } else { model.editPicked(apply) }
        } onEnd: { model.settle() }
    }

    private var text: some View {
        let item = model.single ?? SlideItem(.text), style = model.painter(density: 1).style(item)
        return VStack(alignment: .leading, spacing: Theme.Space.l) {
            HStack(spacing: Theme.Space.m) {
                Menu {
                    Picker("Font", selection: Binding(get: { style.face }, set: { face in model.editPicked { $0.face = face } })) { ForEach(PaperFace.offered, id: \.self) { Text(verbatim: $0.name).tag($0) } }
                } label: {
                    HStack { Text(verbatim: style.face.name).lineLimit(1); Spacer(minLength: 4); GlyphIcon(.chevronDown, size: 14, weight: GlyphStroke.control) }
                        .font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink).padding(.horizontal, Theme.Space.m).frame(maxWidth: .infinity, minHeight: 40).background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.control)).contentShape(.rect)
                }
                .accessibilityLabel(Text("Font"))
                DeckStepper(name: "Size", value: Int(style.size.rounded())) { step in model.editPicked { $0.size = min(max(8, style.size + Double(step) * (style.size >= 60 ? 6 : 2)), 300) } }
            }
            HStack(spacing: Theme.Space.s) {
                DeckChip(name: Text("Bold"), isOn: style.isBold) { model.editPicked { $0.isBold = !style.isBold } }
                DeckIconPicker(items: [(PaperAlign.left, "text.alignleft", "Left"), (.center, "text.aligncenter", "Center"), (.right, "text.alignright", "Right")], chosen: style.align) { one in model.editPicked { $0.align = one } }
                DeckIconPicker(items: [(SlideAnchor.top, "arrow.up.to.line", "Top"), (.middle, "arrow.up.and.down", "Middle"), (.bottom, "arrow.down.to.line", "Bottom")], chosen: style.anchor) { one in model.editPicked { $0.anchor = one } }
            }
            if item.size != nil || item.face != nil || item.isBold != nil || item.align != nil || item.anchor != nil || item.paint != nil {
                Button("As in the Theme") { model.editPicked { $0.size = nil; $0.face = nil; $0.isBold = nil; $0.align = nil; $0.anchor = nil; $0.paint = nil } }.buttonStyle(.pressable).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.accent)
            }
        }
    }

    private var frame: some View {
        let first = model.picked.first ?? SlideItem(.shape), isLine = first.kind == .line
        return VStack(alignment: .leading, spacing: Theme.Space.l) {
            slider("Opacity", first.opacity, 0.1...1, say: { "\(Int(($0 * 100).rounded())) %" }) { value in model.livePicked { $0.opacity = value > 0.985 ? 1 : value } }
            if first.kind != .chart, first.kind != .table {
                slider(isLine ? "Thickness" : "Border", isLine && first.strokeWidth == 0 ? 3 : first.strokeWidth, isLine ? 1...20 : 0...16, say: { "\(Int($0.rounded()))" }) { value in
                    model.livePicked { item in
                        item.strokeWidth = value.rounded()
                        if item.stroke == nil, item.strokeWidth > 0 { item.stroke = .theme(.ink) }
                        if item.strokeWidth == 0, item.kind != .line { item.stroke = nil }
                    }
                }
                if first.strokeWidth > 0, !isLine {
                    SlideSwatches(chosen: first.stroke, palette: palette, none: nil) { paint, isLive in
                        if isLive { model.livePicked { $0.stroke = paint } } else { model.editPicked { $0.stroke = paint } }
                    } onEnd: { model.settle() }
                }
                if first.strokeWidth > 0 || isLine {
                    HStack(spacing: Theme.Space.s) {
                        if first.kind != .picture { DeckChip(name: Text("Dashed"), isOn: first.isDashed) { model.editPicked { $0.isDashed = !first.isDashed } } }
                        if isLine { DeckChip(name: Text("Arrowhead"), isOn: first.hasHead) { model.editPicked { $0.hasHead = !first.hasHead } } }
                    }
                }
            }
            if first.kind == .picture || first.kind == .shape && first.shape == .rectangle || first.kind == .text && first.fill != nil {
                slider("Rounded Corners", first.corner, 0...80, say: { "\(Int($0.rounded()))" }) { value in model.livePicked { $0.corner = value.rounded() } }
            }
        }
    }

    private func slider(_ name: LocalizedStringKey, _ value: Double, _ range: ClosedRange<Double>, say: (Double) -> String, change: @escaping (Double) -> Void) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text(name).foregroundStyle(Theme.graphite)
                Spacer()
                Text(verbatim: say(value)).monospacedDigit().foregroundStyle(Theme.ink)
            }
            .font(.system(size: 14, weight: .medium))
            Slider(value: Binding(get: { value }, set: change), in: range) { Text(name) } onEditingChanged: { if !$0 { model.settle() } }.tint(Theme.accent)
        }
    }

    private var arrange: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            HStack(alignment: .top, spacing: Theme.Space.s) {
                button("square.3.layers.3d.top.filled", "To Front", saysName: true) { model.raise(toFront: true) }
                button("square.2.layers.3d.top.filled", "Forward", saysName: true) { model.raise(by: 1) }
                button("square.2.layers.3d.bottom.filled", "Backward", saysName: true) { model.raise(by: -1) }
                button("square.3.layers.3d.bottom.filled", "To Back", saysName: true) { model.raise(toFront: false) }
            }
            HStack(spacing: Theme.Space.s) {
                button("align.horizontal.left", "Left") { model.align(.left) }
                button("align.horizontal.center", "Center") { model.align(.center) }
                button("align.horizontal.right", "Right") { model.align(.right) }
                button("align.vertical.top", "Top") { model.align(.top) }
                button("align.vertical.center", "Middle") { model.align(.middle) }
                button("align.vertical.bottom", "Bottom") { model.align(.bottom) }
            }
            if model.picked.contains(where: { $0.role != nil && ($0.frame != nil || $0.angle != 0) }) {
                Button("Back to Its Place") { model.backToPlace() }.buttonStyle(.pressable).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.accent)
            }
        }
    }

    private func button(_ symbol: String, _ name: LocalizedStringKey, saysName: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.ink2).frame(maxWidth: .infinity, minHeight: 42).background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.control))
                if saysName { Text(name).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.graphite).lineLimit(1).minimumScaleFactor(0.8) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(name))
    }

    private var entrance: some View {
        let first = model.picked.first ?? SlideItem(.text), hasLines = model.picked.contains { ($0.kind == .text || $0.kind == .shape) && $0.paragraphs.count > 1 }
        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.s) {
                DeckChip(name: Text("With the Slide"), isOn: first.step == nil) { model.editPicked { $0.step = nil; $0.stepsLines = false } }
                DeckChip(name: Text("With a Touch"), isOn: first.step != nil && !first.stepsLines) { comesIn(first, byLine: false) }
                if hasLines { DeckChip(name: Text("Line by Line"), isOn: first.step != nil && first.stepsLines) { comesIn(first, byLine: true) } }
            }
            if let step = first.step {
                HStack {
                    Text("With touch number").font(.system(size: 15)).foregroundStyle(Theme.ink2)
                    Spacer()
                    DeckStepper(name: "Touch", value: step) { by in model.editPicked { $0.step = min(max((($0.step ?? step) + by), 1), 40) } }
                }
            }
        }
    }

    /// Something new to come in goes after what already does.
    private func comesIn(_ first: SlideItem, byLine: Bool) {
        let others = Slide(layout: .blank, items: model.slide.items.filter { !model.selection.contains($0.id) }).steps
        model.editPicked { $0.step = $0.step ?? others + 1; $0.stepsLines = byLine && $0.paragraphs.count > 1 }
    }

    private func part<Content: View>(_ name: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(name).font(.footnote.weight(.semibold)).foregroundStyle(Theme.graphite)
            content()
        }
    }
}

// MARK: - Parts

/// Words to choose among, one on.
struct DeckChip: View {
    let name: Text
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            name.font(.system(size: 14, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(isOn ? Theme.accent : Theme.ink)
                .padding(.horizontal, Theme.Space.m).frame(maxWidth: .infinity, minHeight: 40)
                .background(isOn ? Theme.accentWash : Theme.paper, in: .rect(cornerRadius: Theme.Radius.control)).contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct DeckIconPicker<Value: Hashable>: View {
    let items: [(Value, String, LocalizedStringKey)]
    let chosen: Value
    let pick: (Value) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.0) { value, symbol, name in
                Button { pick(value) } label: {
                    Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(chosen == value ? Theme.accent : Theme.ink2).frame(maxWidth: .infinity, minHeight: 40).contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(Text(name))
                .accessibilityAddTraits(chosen == value ? .isSelected : [])
            }
        }
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.control))
    }
}

struct DeckStepper: View {
    let name: LocalizedStringKey
    let value: Int
    let change: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            side(.minus) { change(-1) }
            Text(verbatim: "\(value)").font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(Theme.ink).frame(minWidth: 30).contentTransition(.numericText())
            side(.plus) { change(1) }
        }
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.control))
        .accessibilityElement()
        .accessibilityLabel(Text(name))
        .accessibilityValue(Text(verbatim: "\(value)"))
        .accessibilityAdjustableAction { change($0 == .increment ? 1 : -1) }
    }

    private func side(_ glyph: Glyph, action: @escaping () -> Void) -> some View {
        Button(action: action) { GlyphIcon(glyph, size: 16, weight: GlyphStroke.control).foregroundStyle(Theme.ink2).frame(width: 38, height: 40).contentShape(.rect) }.buttonStyle(.pressable)
    }
}

/// The theme's colors first, and any other after them. Colors of the theme change with it.
struct SlideSwatches: View {
    let chosen: SlidePaint?
    let palette: DeckPalette
    /// What there being none is called, when it can be.
    let none: LocalizedStringKey?
    /// A color, and whether it's still being looked for.
    let pick: (SlidePaint?, Bool) -> Void
    let onEnd: () -> Void
    @State private var ending: Task<Void, Never>?

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 38), spacing: 0)], alignment: .leading, spacing: 4) {
            if let none {
                Button { pick(nil, false) } label: {
                    Circle().strokeBorder(Theme.ink.opacity(0.2), lineWidth: 1).overlay { Image(systemName: "line.diagonal").font(.system(size: 14)).foregroundStyle(Theme.graphite) }.frame(width: 30, height: 30).modifier(Ring(isOn: chosen == nil))
                }
                .accessibilityLabel(Text(none))
                .accessibilityAddTraits(chosen == nil ? .isSelected : [])
            }
            ForEach([SlidePaint.Slot.accent, .second, .third, .fourth, .ink, .soft, .surface, .background], id: \.self) { slot in
                Button { pick(.theme(slot), false) } label: { dot(palette[slot]).modifier(Ring(isOn: chosen == .theme(slot))) }
                    .accessibilityLabel(Text(slot.name))
                    .accessibilityAddTraits(chosen == .theme(slot) ? .isSelected : [])
            }
            ColorPicker(selection: Binding(get: { Color(uiColor: UIColor(slide: chosen?.value(palette) ?? palette.accent)) }, set: { color in
                pick(.hex(UIColor(color).slideValue), true)
                // The picker doesn't say when it's done: a moment still is.
                ending?.cancel()
                ending = Task { try? await Task.sleep(for: .milliseconds(600)); if !Task.isCancelled { onEnd() } }
            }), supportsOpacity: false) { Text("Your Own Color") }
                .labelsHidden()
                .modifier(Ring(isOn: isOwn))
        }
        .buttonStyle(.pressable)
    }

    private var isOwn: Bool { if case .hex = chosen { true } else { false } }
    private func dot(_ color: UInt32) -> some View { Circle().fill(Color(uiColor: UIColor(slide: color))).overlay { Circle().strokeBorder(Theme.ink.opacity(0.14), lineWidth: 1) }.frame(width: 30, height: 30) }

    private struct Ring: ViewModifier {
        let isOn: Bool
        func body(content: Content) -> some View { content.padding(4).overlay { if isOn { Circle().strokeBorder(Theme.accent, lineWidth: 2) } }.frame(width: 38, height: 40).contentShape(.rect) }
    }
}

extension SlidePaint.Slot {
    var name: LocalizedStringKey {
        switch self {
        case .background: "Background"
        case .ink: "Words"
        case .soft: "Soft Words"
        case .surface: "Surface"
        case .accent: "Accent"
        case .second: "Second Color"
        case .third: "Third Color"
        case .fourth: "Fourth Color"
        }
    }
}

/// A shape or a line, small, for what can be added.
struct ShapeMini: View {
    let shape: BoardShape?
    var hasHead = false
    let paint: UInt32

    var body: some View {
        Canvas { context, size in
            context.withCGContext { cg in
                let side: CGFloat = 24, rect = CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side)
                var item = SlideItem(shape == nil ? .line : .shape)
                item.shape = shape ?? .rectangle
                item.fill = .hex(paint)
                item.stroke = .hex(paint)
                item.strokeWidth = shape == nil ? 2.5 : 0
                item.isRising = true
                item.hasHead = hasHead
                item.corner = 4
                SlidePainter(setup: DeckSetup(), slide: Slide(layout: .blank)).paint(item, on: shape == .pill || shape == .rectangle ? rect.insetBy(dx: -2, dy: 5) : rect, in: cg)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The layouts as small drawings in the presentation's own theme.
struct SlideLayoutGrid: View {
    let model: DeckModel
    let current: SlideLayout?
    let pick: (SlideLayout) -> Void

    private static let order: [SlideLayout] = [.title, .content, .twoColumns, .comparison, .pictureRight, .pictureLeft, .pictureFull, .number, .quote, .chart, .table, .section, .titleOnly, .blank, .closing]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96, maximum: 130), spacing: Theme.Space.s)], spacing: Theme.Space.m) {
            ForEach(Self.order, id: \.self) { layout in
                Button { pick(layout) } label: {
                    VStack(spacing: 3) {
                        GeometryReader { room in SlideThumb(shot: SlideShot(slide: Slide(layout: layout), setup: model.setup), width: room.size.width - 7, isBare: true).slideEdge(isOn: layout == current, corner: 6) }
                            .aspectRatio(model.setup.shape.width / model.setup.shape.height, contentMode: .fit)
                        Text(layout.name).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.ink2).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityAddTraits(layout == current ? .isSelected : [])
            }
        }
    }
}

extension SlideLayout {
    var name: LocalizedStringKey {
        switch self {
        case .title: "Cover"
        case .section: "Section"
        case .content: "Title and List"
        case .twoColumns: "Two Columns"
        case .comparison: "Comparison"
        case .pictureRight: "Photo on the Right"
        case .pictureLeft: "Photo on the Left"
        case .pictureFull: "Full Photo"
        case .number: "Big Number"
        case .quote: "Quote"
        case .table: "Table"
        case .chart: "Chart"
        case .titleOnly: "Only a Title"
        case .closing: "Closing"
        case .blank: "Blank"
        }
    }
}

extension SlideChange {
    var name: LocalizedStringKey {
        switch self {
        case .none: "At Once"
        case .dissolve: "Dissolve"
        case .push: "Push"
        case .cover: "Cover Over"
        case .zoom: "Zoom"
        case .morph: "Morph"
        }
    }

    var purpose: LocalizedStringKey {
        switch self {
        case .none: "One slide gives way to the next at once."
        case .dissolve: "This slide appears over the one before."
        case .push: "This slide pushes the one before out."
        case .cover: "This slide comes in over the one before."
        case .zoom: "This slide comes closer as the one before goes."
        case .morph: "What both slides have travels from one to the other. Duplicate a slide and move its things."
        }
    }
}

// MARK: - Drawing by hand

/// The pens, while the slide is drawn on.
struct DeckInkRow: View {
    let model: DeckModel
    @State private var pen = Pen.pen
    @State private var color: SlidePaint.Slot = .accent
    @State private var size = 1

    enum Pen { case pen, marker, eraser }

    var body: some View {
        let palette = model.painter(density: 1).palette
        HStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    tool("pencil.tip", "Pen", pen == .pen) { pen = .pen }
                    tool("highlighter", "Marker", pen == .marker) { pen = .marker }
                    tool("eraser", "Eraser", pen == .eraser) { pen = .eraser }
                    Theme.line.frame(width: 1, height: 20).padding(.horizontal, 5)
                    ForEach([SlidePaint.Slot.accent, .second, .third, .fourth, .ink], id: \.self) { slot in
                        Button { color = slot; if pen == .eraser { pen = .pen } } label: {
                            Circle().fill(Color(uiColor: UIColor(slide: palette[slot]))).overlay { Circle().strokeBorder(Theme.ink.opacity(0.14), lineWidth: 1) }.frame(width: 26, height: 26).padding(4)
                                .overlay { if color == slot, pen != .eraser { Circle().strokeBorder(Theme.accent, lineWidth: 2) } }.frame(width: 40, height: 44).contentShape(.rect)
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(Text(slot.name))
                    }
                    Theme.line.frame(width: 1, height: 20).padding(.horizontal, 5)
                    ForEach(0..<3) { one in
                        Button { size = one } label: {
                            Circle().fill(Theme.ink.opacity(size == one ? 1 : 0.3)).frame(width: [6, 10, 16][one], height: [6, 10, 16][one]).frame(width: 34, height: 44).contentShape(.rect)
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(Text("Size \(one + 1)"))
                    }
                    Theme.line.frame(width: 1, height: 20).padding(.horizontal, 5)
                    Button { model.undo() } label: { DeckToolFace { GlyphIcon(.undo, size: 20, weight: GlyphStroke.control) } }.buttonStyle(.pressable).disabled(!model.canUndo).opacity(model.canUndo ? 1 : 0.32).accessibilityLabel(Text("Undo"))
                }
                .padding(.horizontal, Theme.Space.s)
            }
            .scrollIndicators(.hidden)
            Button("Done") { model.isDrawing = false }.font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.accent).buttonStyle(.pressable).padding(.horizontal, Theme.Space.l).frame(minHeight: 48)
        }
        .frame(height: 50)
        .overlay(alignment: .top) { Theme.line.frame(height: 0.5) }
        .onAppear { take(palette) }
        .onChange(of: pen) { take(palette) }
        .onChange(of: color) { take(palette) }
        .onChange(of: size) { take(palette) }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func take(_ palette: DeckPalette) { model.canvas?.ink = Self.tool(pen, palette[color], size) }

    static func tool(_ pen: Pen, _ color: UInt32, _ size: Int) -> PKTool {
        switch pen {
        case .pen: PKInkingTool(.pen, color: UIColor(slide: color), width: [3, 6, 12][size])
        case .marker: PKInkingTool(.marker, color: UIColor(slide: color), width: [14, 24, 40][size])
        case .eraser: PKEraserTool(.vector)
        }
    }

    private func tool(_ symbol: String, _ name: LocalizedStringKey, _ isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { DeckToolFace(isOn: isOn) { Image(systemName: symbol).font(.system(size: 17, weight: .medium)) } }.buttonStyle(.pressable).accessibilityLabel(Text(name)).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
#endif
