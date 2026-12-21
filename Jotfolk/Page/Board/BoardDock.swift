#if os(iOS)
import JotfolkCore
import JotfolkDesign
import PencilKit
import SwiftUI

/// The instruments, standing in a tray of glass; the one in hand rises out of it.
struct BoardDock: View {
    @Bindable var model: BoardModel
    let isCompact: Bool
    /// How many paints stay at hand beside the instruments.
    var paints = 7
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let tray: CGFloat = 60
    private static let stand: CGFloat = 78

    var body: some View {
        HStack(alignment: .bottom, spacing: isCompact ? 2 : 10) {
            hand
            if isCompact {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        instruments(spacing: 5).padding(.horizontal, 6)
                    }
                    .onAppear { proxy.scrollTo(model.tool.id, anchor: .center) }
                    .onChange(of: model.tool) { withAnimation(Theme.Motion.quick) { proxy.scrollTo(model.tool.id) } }
                }
                // They slide in under the glass's edges.
                .mask {
                    HStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 10)
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 10)
                    }
                }
                well
            } else {
                line
                instruments(spacing: 9)
                line
                HStack(spacing: 2) { quick(paints); well }
            }
            plus
        }
        .padding(.horizontal, isCompact ? 6 : 12)
        .frame(height: Self.stand, alignment: .bottom)
        .glassEffect(.regular, in: Tray(height: Self.tray))
        .fixedSize(horizontal: !isCompact, vertical: true)
    }

    /// The glass is only as tall as the tray: what stands in it pokes out over the top.
    private struct Tray: Shape {
        let height: CGFloat
        func path(in rect: CGRect) -> Path {
            Path(roundedRect: CGRect(x: rect.minX, y: rect.maxY - height, width: rect.width, height: height), cornerRadius: height / 2, style: .continuous)
        }
    }

    private var line: some View {
        Capsule().fill(Theme.ink.opacity(0.12)).frame(width: 1, height: 30).frame(height: Self.tray)
    }

    /// Picks things up instead of drawing.
    private var hand: some View {
        let isOn = model.tool == .select
        return Button { model.tool = isOn ? .instrument(model.kit.last) : .select } label: {
            Image(systemName: isOn ? "cursorarrow.motionlines" : "cursorarrow")
                .font(.system(size: 19, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(isOn ? Color(uiColor: BoardPaint.hex(0xFFFAEF)) : Theme.ink)
                .frame(width: 44, height: 44)
                .background { if isOn { InkBlob(variant: 1).fill(PageFormat.database.paint).padding(1).transition(.scale(scale: 0.5).combined(with: .opacity)) } }
                .frame(height: Self.tray)
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .animation(reduceMotion ? nil : Theme.Motion.lively, value: isOn)
        .accessibilityLabel(Text("Select and Move"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func instruments(spacing: CGFloat) -> some View {
        HStack(alignment: .bottom, spacing: spacing) {
            ForEach(BoardInstrument.allCases) { instrument in
                stand(.instrument(instrument), .instrument(instrument), instrument.name, load: Color(uiColor: model.kit[instrument].ui))
            }
            stand(.eraser, .eraser, "Eraser", load: .clear)
            stand(.lasso, .lasso, "Lasso", load: .clear)
        }
    }

    private func stand(_ tool: BoardTool, _ kind: InstrumentArt.Kind, _ name: LocalizedStringKey, load: Color) -> some View {
        let isOn = model.tool == tool
        return Button {
            if isOn, tool != .lasso {
                model.showsAdd = false
                model.showsInk.toggle()
            } else {
                model.tool = tool
                if model.showsInk, tool == .lasso { model.showsInk = false }
            }
        } label: {
            InstrumentArt(kind: kind, load: load)
                .offset(y: isOn ? 2 : 25)
                .frame(width: InstrumentArt.size.width, height: Self.stand, alignment: .top)
                // The glass's lower edge hides where they stand.
                .clipShape(Rectangle().offset(y: -3))
                .shadow(color: .black.opacity(isOn ? 0.18 : 0), radius: 5, x: 1, y: 2)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .animation(reduceMotion ? nil : .spring(duration: 0.36, bounce: 0.36), value: isOn)
        .id(tool.id)
        .accessibilityLabel(Text(name))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityHint(isOn ? Text("Opens its color and size") : Text(verbatim: ""))
    }

    private func quick(_ count: Int) -> some View {
        ForEach(Array(BoardPalette.quick.prefix(count).enumerated()), id: \.element) { index, color in
            Button { model.color(color) } label: {
                PaintDrop(color: Color(uiColor: BoardPaint.hex(color)), isOn: model.ink.color == color, side: 25, variant: index)
                    .frame(width: 34, height: Self.tray)
                    .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(Text("Color \(index + 1)"))
        }
    }

    /// The paint in use; opens the palette.
    private var well: some View {
        Button {
            model.showsAdd = false
            if case .instrument = model.tool {} else { model.tool = .instrument(model.kit.last) }
            model.showsInk.toggle()
        } label: {
            ZStack {
                Circle().strokeBorder(AngularGradient(colors: [0xDC5F40, 0xF2C22E, 0x3B9767, 0x4A7BD4, 0x7C64CC, 0xDB6389, 0xDC5F40].map { Color(uiColor: BoardPaint.hex($0)) }, center: .center), lineWidth: 3)
                    .frame(width: 36, height: 36)
                PaintDrop(color: Color(uiColor: model.ink.ui), isOn: false, side: 20)
            }
            .frame(width: 44, height: Self.tray)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text("Palette"))
    }

    private var plus: some View {
        Button {
            model.showsInk = false
            model.showsAdd.toggle()
        } label: {
            GlyphIcon(.plus, size: 25, weight: 1.9)
                .rotationEffect(.degrees(model.showsAdd ? 45 : 0))
                .foregroundStyle(Theme.ink)
                .frame(width: 44, height: Self.tray)
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(model.showsAdd ? Text("Close") : Text("Add to the Drawing"))
    }
}

extension BoardTool: Identifiable {
    var id: String {
        switch self {
        case .select: "select"
        case .instrument(let instrument): instrument.rawValue
        case .eraser: "eraser"
        case .lasso: "lasso"
        }
    }
}

// MARK: - The palette

/// How the instrument in hand is loaded: a line of it, its size, its strength, its paint.
struct BoardInkPanel: View {
    @Bindable var model: BoardModel

    var body: some View {
        VStack(spacing: Theme.Space.m) {
            if model.tool == .eraser { eraser } else { ink }
        }
        .padding(Theme.Space.l)
        .frame(width: 344)
    }

    // MARK: Ink

    @ViewBuilder
    private var ink: some View {
        let instrument = model.instrument
        HStack(alignment: .firstTextBaseline) {
            Text(instrument.name).font(.headline).foregroundStyle(Theme.ink)
            Spacer()
            Button { model.isRulerOn.toggle() } label: {
                Label("Ruler", systemImage: "ruler")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(model.isRulerOn ? Theme.onAccent : Theme.ink)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(model.isRulerOn ? Theme.accent : Theme.ink.opacity(0.07), in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(.pressable)
            .accessibilityAddTraits(model.isRulerOn ? .isSelected : [])
        }
        InkSample(instrument: instrument, load: model.ink)
            .frame(height: 64)
        sizes(model.ink.size) { model.ink.size = $0 }
        HStack(spacing: Theme.Space.m) {
            Image(systemName: "drop").foregroundStyle(Theme.graphite)
            Slider(value: $model.ink.strength, in: 0.15...1)
                .tint(Color(uiColor: model.ink.ui))
                .accessibilityLabel(Text("Strength"))
            Image(systemName: "drop.fill").foregroundStyle(Theme.ink2)
        }
        .font(.system(size: 14, weight: .semibold))
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 8), spacing: 6) {
            ForEach(Array(BoardPalette.colors.enumerated()), id: \.element) { index, color in
                Button { model.color(color) } label: {
                    PaintDrop(color: Color(uiColor: BoardPaint.hex(color)), isOn: model.ink.color == color, side: 29, variant: index)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(Text("Color \(index + 1)"))
                .accessibilityAddTraits(model.ink.color == color ? .isSelected : [])
            }
        }
        HStack {
            ColorPicker(selection: custom, supportsOpacity: false) {
                Text("Your Own Color").font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
            }
        }
        if UIDevice.current.userInterfaceIdiom == .pad {
            Toggle(isOn: $model.kit.drawsWithFinger) {
                Text("Draw with a Finger").font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
            }
            .tint(Theme.accent)
        }
    }

    private var custom: Binding<Color> {
        Binding(get: { Color(uiColor: model.ink.ui) }, set: { new in
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
            UIColor(new).getRed(&r, green: &g, blue: &b, alpha: nil)
            func byte(_ value: CGFloat) -> UInt32 { UInt32(max(0, min(255, (value * 255).rounded()))) }
            model.color(byte(r) << 16 | byte(g) << 8 | byte(b))
        })
    }

    private func sizes(_ current: Int, choose: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 0) {
            ForEach(0..<5) { size in
                Button { choose(size) } label: {
                    Circle()
                        .fill(Theme.ink.opacity(size == current ? 1 : 0.32))
                        .frame(width: [5, 9, 14, 20, 27][size], height: [5, 9, 14, 20, 27][size])
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background { if size == current { InkBlob(variant: size).fill(Theme.ink.opacity(0.09)).frame(width: 42, height: 40) } }
                        .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(Text("Size \(size + 1)"))
                .accessibilityAddTraits(size == current ? .isSelected : [])
            }
        }
    }

    // MARK: Eraser

    @ViewBuilder
    private var eraser: some View {
        Text("Eraser").font(.headline).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
        Picker("Eraser", selection: $model.kit.erasesWhole) {
            Text("Whole Strokes").tag(true)
            Text("Bit by Bit").tag(false)
        }
        .pickerStyle(.segmented)
        if !model.kit.erasesWhole { sizes(model.kit.eraserSize) { model.kit.eraserSize = $0 } }
        if model.hasInk {
            Button(role: .destructive) {
                model.remember()
                model.setInk(PKDrawing())
                model.showsInk = false
                Sounds.delete()
            } label: {
                Text("Erase All the Ink").font(.subheadline.weight(.medium)).foregroundStyle(Theme.overdue).frame(maxWidth: .infinity, minHeight: 36).contentShape(.rect)
            }
            .buttonStyle(.pressable)
        }
    }

    /// A line of an instrument, pressed harder in the middle.
    static func sample(_ instrument: BoardInstrument, _ load: BoardInk, start: CGPoint, width: CGFloat, most: CGFloat = 200) -> PKStroke {
        let size = min(most, instrument.widths[min(4, load.size)])
        let swing = most < 200 ? max(3, 13 - size * 0.24) : 13
        let points = (0...44).map { step -> PKStrokePoint in
            let t = CGFloat(step) / 44
            let press = 0.45 + 0.55 * sin(t * .pi)
            let thick = instrument == .ink || instrument == .pencil || instrument == .reed ? size * press : size
            return PKStrokePoint(location: CGPoint(x: start.x + width * t, y: start.y + sin(t * 2.2 * .pi) * swing), timeOffset: Double(t), size: CGSize(width: thick, height: thick),
                                 opacity: load.strength * (instrument == .pencil ? press : 1), force: press, azimuth: 0.8, altitude: .pi / 3.4)
        }
        return PKStroke(ink: PKInk(instrument.type, color: load.ui.withAlphaComponent(load.strength)), path: PKStrokePath(controlPoints: points, creationDate: .now))
    }
}

/// The real ink, as it will come out.
private struct InkSample: View {
    let instrument: BoardInstrument
    let load: BoardInk
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        GeometryReader { proxy in
            Image(uiImage: image(proxy.size)).resizable()
        }
        .accessibilityHidden(true)
    }

    private func image(_ size: CGSize) -> UIImage {
        let stroke = BoardInkPanel.sample(instrument, load, start: CGPoint(x: 26, y: size.height / 2), width: max(10, size.width - 52), most: 40)
        var image = UIImage()
        UITraitCollection(userInterfaceStyle: colorScheme == .dark ? .dark : .light).performAsCurrent {
            image = PKDrawing(strokes: [stroke]).image(from: CGRect(origin: .zero, size: size), scale: displayScale)
        }
        return image
    }
}

// MARK: - What can be added

struct BoardAddPanel: View {
    let model: BoardModel
    let onPhoto: () -> Void
    let onCamera: () -> Void
    let onPage: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: Theme.Space.m) {
                tile("Note", .init(.note, frame: box(60, 60), paint: .honey)) { model.addNote() }
                tile("Text", .init(.text, frame: box(60, 44), text: "Aa", paint: .ink, fontSize: 40)) { model.addText() }
                arrowTile
                tile("Section", .init(.section, frame: box(110, 84), paint: .teal)) { model.addSection() }
                tile("Photo", .init(.picture, frame: box(86, 74), paint: .coral)) { onPhoto() }
                symbol("Camera", .camera, .rose) { onCamera() }
                symbol("Page", .fileText, .sky) { onPage() }
                symbol("Paste", .clipboardList, .violet) { model.paste() }
            }
            HStack(spacing: 0) {
                ForEach(Array(BoardShape.allCases.enumerated()), id: \.element) { index, shape in
                    Button { add { model.addShape(shape) } } label: {
                        BoardMini(board: Board(items: [BoardItem(.shape, frame: box(shape == .pill ? 74 : 60, shape == .pill || shape == .rectangle ? 42 : 60), paint: [.sky, .sage, .coral, .violet, .teal, .honey][index], shape: shape)]))
                            .frame(maxWidth: .infinity, minHeight: 34, maxHeight: 34)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(Text(shape.name))
                }
            }
            .padding(.top, Theme.Space.m)
            .overlay(alignment: .top) { Capsule().fill(Theme.ink.opacity(0.1)).frame(height: 1) }
        }
        .padding(Theme.Space.l)
        .frame(width: 344)
    }

    private func box(_ width: Double, _ height: Double) -> BoardRect { BoardRect(x: 0, y: 0, width: width, height: height) }

    private func add(_ action: () -> Void) {
        model.showsAdd = false
        action()
    }

    private var arrowTile: some View {
        Button { add { model.addArrow() } } label: {
            label("Arrow") { BoardMini(board: Board(items: [.arrow(from: BoardPoint(0, 40), to: BoardPoint(64, 0), paint: .violet)])) }
        }
        .buttonStyle(.pressable)
    }

    private func tile(_ name: LocalizedStringKey, _ item: BoardItem, action: @escaping () -> Void) -> some View {
        Button { add(action) } label: { label(name) { BoardMini(board: Board(items: [item])) } }.buttonStyle(.pressable)
    }

    private func symbol(_ name: LocalizedStringKey, _ glyph: Glyph, _ paint: BoardPaint, action: @escaping () -> Void) -> some View {
        Button { add(action) } label: {
            label(name) {
                GlyphIcon(glyph, size: 24, weight: GlyphStroke.control)
                    .foregroundStyle(Color(uiColor: paint.words))
                    .frame(width: 44, height: 42)
                    .background { InkBlob(variant: glyph.rawValue.count).fill(Color(uiColor: paint.coat)) }
            }
        }
        .buttonStyle(.pressable)
    }

    private func label<Art: View>(_ name: LocalizedStringKey, @ViewBuilder art: () -> Art) -> some View {
        VStack(spacing: 6) {
            art().frame(width: 58, height: 46)
            Text(name)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
    }
}
#endif
