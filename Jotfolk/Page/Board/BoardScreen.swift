#if os(iOS)
import JotfolkCore
import JotfolkData
import JotfolkDesign
import PencilKit
import PhotosUI
import SwiftData
import SwiftUI

/// What a page's menu asks of the drawing it shows.
enum BoardRequest: Equatable { case fit, selectAll, paper(PaperStyle), tone(BoardTone) }

/// A drawing, whole: paper with no edges, the instruments below and nothing else in the way.
struct BoardScreen: View {
    let block: Block
    let editor: PageEditor
    var canEdit = true
    @Binding var request: BoardRequest?
    @State private var model: BoardModel?

    var body: some View {
        ZStack {
            Color(block.board.tone.paper).ignoresSafeArea()
            if let model { BoardWorkspace(model: model, request: $request) }
        }
        .ignoresSafeArea(.keyboard)
        .onAppear {
            if model == nil, let canvas = block.canvas { model = BoardModel(block: block, canvas: canvas, editor: editor, canEdit: canEdit) }
        }
        .onChange(of: block.updatedAt) { model?.refresh() }
        .onDisappear {
            model?.stopWriting()
            model?.save()
        }
    }
}

private struct BoardSurface: UIViewRepresentable {
    let model: BoardModel

    func makeUIView(context: Context) -> BoardView {
        let view = BoardView(model: model)
        model.view = view
        return view
    }

    func updateUIView(_ view: BoardView, context: Context) {}
}

private struct BoardWorkspace: View {
    @Bindable var model: BoardModel
    @Binding var request: BoardRequest?

    @Environment(AppModel.self) private var appModel
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glass
    @State private var photos: [PhotosPickerItem] = []
    @State private var picksPhotos = false
    @State private var takesPhoto = false
    @State private var picksPage = false

    private var isCompact: Bool { width == .compact || height == .compact }
    /// While a line is being drawn or words written, the board is all there is.
    private var isQuiet: Bool { model.isDown || model.editing != nil }

    var body: some View {
        ZStack {
            BoardSurface(model: model).ignoresSafeArea()
            GeometryReader { proxy in
                if let frame = model.selectionFrame, !isQuiet, model.canEdit, frame.intersects(CGRect(origin: .zero, size: proxy.size)) {
                    BoardSelectionBar(model: model, onOpen: open)
                        .modifier(Beside(frame: frame.offsetBy(dx: 0, dy: -proxy.safeAreaInsets.top).offsetBy(dx: -proxy.safeAreaInsets.leading, dy: 0), room: proxy.size, foot: isCompact ? 136 : 100))
                        .transition(.scale(scale: 0.9).combined(with: .opacity).jfMotion())
                }
            }
            chrome
        }
        // Fixed papers keep the panels in their own light.
        .environment(\.colorScheme, scheme)
        .animation(reduceMotion ? nil : Theme.Motion.quick, value: model.selectionFrame == nil)
        .animation(reduceMotion ? nil : Theme.Motion.lively, value: model.showsInk)
        .animation(reduceMotion ? nil : Theme.Motion.lively, value: model.showsAdd)
        .animation(Theme.Motion.quick, value: isQuiet)
        .animation(Theme.Motion.standard, value: model.isEmpty)
        .animation(Theme.Motion.standard, value: model.notice != nil)
        .jfFeedback(.jfSelect, trigger: model.kit)
        .onChange(of: isQuiet) { if isQuiet { model.showsInk = false; model.showsAdd = false } }
        .onChange(of: scenePhase) { if scenePhase != .active { model.save() } }
        .onChange(of: request) { _, new in
            switch new {
            case .fit: model.view?.fit(animated: true)
            case .selectAll: model.selectAll()
            case .paper(let paper): model.setPaper(paper)
            case .tone(let tone): model.setTone(tone)
            case nil: return
            }
            request = nil
        }
        .photosPicker(isPresented: $picksPhotos, selection: $photos, maxSelectionCount: 10, matching: .images)
        .onChange(of: photos) {
            guard !photos.isEmpty else { return }
            let picked = photos
            photos = []
            Task {
                for item in picked {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) { model.addPicture(image) }
                }
            }
        }
        .fullScreenCover(isPresented: $takesPhoto) {
            CameraPicker { model.addPicture($0) }.ignoresSafeArea()
        }
        .sheet(isPresented: $picksPage) { JotPagePicker(current: nil) { model.addCard(of: $0) } }
        #if DEBUG
        .onAppear { openForScreenshots() }
        #endif
    }

    @Environment(\.colorScheme) private var device
    private var scheme: ColorScheme {
        switch model.board.tone.style {
        case .dark: .dark
        case .light: .light
        default: device
        }
    }

    private func open(_ id: UUID) {
        guard let context = model.block.modelContext, let page = PageRepository(context: context).page(with: id) else { return }
        model.save()
        appModel.open(page)
    }

    // MARK: - The panels

    private var chrome: some View {
        VStack(spacing: Theme.Space.s) {
            if let notice = model.notice {
                Text(notice)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, Theme.Space.l)
                    .frame(minHeight: 40)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.top, Theme.Space.s)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            Spacer(minLength: 0)
            if model.canEdit, model.isEmpty, !model.showsInk, !model.showsAdd, !isQuiet {
                BoardStartersCard { model.use($0) }
                    .transition(.opacity.combined(with: .offset(y: 14)).jfMotion())
            }
            GlassEffectContainer(spacing: Theme.Space.m) {
                VStack(spacing: Theme.Space.s) {
                    if model.showsInk {
                        BoardInkPanel(model: model)
                            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
                            .glassEffectID("panel", in: glass)
                            .transition(.scale(scale: 0.86, anchor: .bottom).combined(with: .opacity).jfMotion())
                    }
                    if model.showsAdd {
                        BoardAddPanel(model: model, onPhoto: { picksPhotos = true }, onCamera: { if CameraPicker.isAvailable { takesPhoto = true } else { picksPhotos = true } }, onPage: { picksPage = true })
                            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
                            .glassEffectID("add", in: glass)
                            .transition(.scale(scale: 0.86, anchor: .bottomTrailing).combined(with: .opacity).jfMotion())
                    }
                    if isCompact {
                        if !model.showsInk, !model.showsAdd {
                            HStack { if model.canEdit { history }; Spacer(); zoom }
                        }
                        if model.canEdit { BoardDock(model: model, isCompact: true) }
                    } else {
                        ViewThatFits(in: .horizontal) {
                            wide(paints: 7)
                            wide(paints: 0)
                            VStack(spacing: Theme.Space.s) {
                                HStack { if model.canEdit { history }; Spacer(); zoom }
                                if model.canEdit { ViewThatFits(in: .horizontal) { BoardDock(model: model, isCompact: false); BoardDock(model: model, isCompact: false, paints: 3); BoardDock(model: model, isCompact: true) } }
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, isCompact ? Theme.Space.m : Theme.Space.xl)
        .padding(.bottom, isCompact ? 2 : Theme.Space.s)
        // The hand is drawing: everything else steps back, and can't be touched by mistake.
        .opacity(model.editing != nil ? 0 : (model.isDown ? 0.28 : 1))
        .allowsHitTesting(!isQuiet)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// Undo on the left, the dock in the middle, the zoom on the right.
    private func wide(paints: Int) -> some View {
        HStack(alignment: .bottom, spacing: Theme.Space.l) {
            HStack { if model.canEdit { history }; Spacer(minLength: 0) }.frame(minWidth: 92, maxWidth: .infinity)
            if model.canEdit { BoardDock(model: model, isCompact: false, paints: paints).layoutPriority(1) }
            HStack { Spacer(minLength: 0); zoom }.frame(minWidth: 92, maxWidth: .infinity)
        }
    }

    private var history: some View {
        HStack(spacing: 0) {
            pill("Undo", .undo, isOn: model.canUndo) { model.undo() }
            pill("Redo", .redo, isOn: model.canRedo) { model.redo() }
        }
        .padding(.horizontal, 3)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    private func pill(_ title: LocalizedStringKey, _ glyph: Glyph, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            GlyphIcon(glyph, size: 21, weight: GlyphStroke.control)
                .foregroundStyle(Theme.ink.opacity(isOn ? 1 : 0.28))
                .frame(width: 42, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!isOn)
        .accessibilityLabel(Text(title))
    }

    private var zoom: some View {
        Menu {
            Button { model.view?.fit(animated: true) } label: { Label("Show Everything", glyph: .maximize) }
            ForEach([2, 1, 0.5] as [CGFloat], id: \.self) { value in
                Button { model.view?.zoomTo(value) } label: { Text(verbatim: "\(Int(value * 100)) %") }
            }
        } label: {
            Text(verbatim: "\(Int((model.zoom * 100).rounded())) %")
                .font(.system(size: Theme.Size.label, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
                .frame(minWidth: 40)
                .padding(.horizontal, Theme.Space.m)
                .frame(height: 44)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityLabel(Text("Zoom"))
    }

    #if DEBUG
    /// Screenshots: `-boardState ink|add|demo|week|mindMap…` opens that part.
    private func openForScreenshots() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-boardState"), index + 1 < arguments.count else { return }
        Task {
            try? await Task.sleep(for: .seconds(0.8))
            for state in arguments[index + 1].split(separator: ",") {
                switch state {
                case "ink": model.showsInk = true
                case "add": model.showsAdd = true
                case "eraser": model.tool = .eraser; model.showsInk = true
                case "demo": BoardDemo.fill(model)
                case "pick": model.tool = .select; if let note = model.board.items.last(where: { $0.kind == .note }) { model.selection = [note.id] }
                case "write": if let note = model.board.items.last(where: { $0.kind == .note }) { model.tool = .select; model.selection = [note.id]; model.write(in: note.id) }
                case "flights":
                    model.view?.zoomTo(1.6); try? await Task.sleep(for: .seconds(1))
                    model.view?.show(at: CGPoint(x: 395, y: -50)); try? await Task.sleep(for: .seconds(1))
                    model.view?.zoomTo(0.3); try? await Task.sleep(for: .seconds(1))
                    model.view?.show(at: CGPoint(x: 395, y: -50)); try? await Task.sleep(for: .seconds(1))
                    model.view?.zoomTo(0.9)
                case "z40": model.view?.zoomTo(0.41)
                case "z60": model.view?.zoomTo(0.6)
                case "z90": model.view?.zoomTo(0.9)
                case "right": model.view?.show(at: CGPoint(x: 395, y: -50))
                case "all": model.selectAll()
                default:
                    if let starter = BoardStarter(rawValue: String(state)) { model.use(starter) }
                    if let tone = BoardTone(rawValue: String(state)) { model.setTone(tone) }
                    if let paper = PaperStyle(rawValue: String(state)) { model.setPaper(paper) }
                    if let instrument = BoardInstrument(rawValue: String(state)) { model.tool = .instrument(instrument) }
                }
                try? await Task.sleep(for: .seconds(0.7))
            }
        }
    }
    #endif
}

/// Puts a bar over what's picked, or under it when there's no room, always inside the screen.
private struct Beside: ViewModifier {
    let frame: CGRect
    let room: CGSize
    let foot: CGFloat
    @State private var size = CGSize(width: 260, height: 48)

    func body(content: Content) -> some View {
        let half = size.width / 2 + 10
        let x = min(max(frame.midX, half), max(half, room.width - half))
        let above = frame.minY - 52 - size.height / 2, below = frame.maxY + 92 + size.height / 2
        let y = above > size.height / 2 + 4 ? above : min(below, room.height - foot - size.height / 2)
        content
            .fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .position(x: x, y: max(size.height / 2 + 4, y))
    }
}

// MARK: - To start from

private struct BoardStartersCard: View {
    let onPick: (BoardStarter) -> Void

    var body: some View {
        VStack(spacing: Theme.Space.m) {
            Text("Draw, or start from here")
                .font(.system(size: Theme.Size.label, weight: .medium))
                .foregroundStyle(Theme.ink2)
            HStack(alignment: .top, spacing: Theme.Space.xs) {
                ForEach(Array(BoardStarter.allCases.enumerated()), id: \.element) { index, starter in
                    Button { onPick(starter) } label: {
                        VStack(spacing: 6) {
                            BoardMini(board: starter.board { english, _ in english }, isBare: true)
                                .frame(width: 58, height: 46)
                            Text(starter.name)
                                .font(.system(size: Theme.Size.note, weight: .medium))
                                .foregroundStyle(Theme.ink)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .minimumScaleFactor(0.85)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .jfArrival(index, rise: 8)
                }
            }
        }
        .padding(Theme.Space.l)
        .frame(maxWidth: 480)
        .glassEffect(.regular, in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
    }
}

extension BoardStarter {
    var name: LocalizedStringKey {
        switch self {
        case .mindMap: "Mind Map"
        case .brainstorm: "Brainstorm"
        case .week: "My Week"
        case .study: "Study Notes"
        case .flow: "Flowchart"
        }
    }
}

/// A board seen tiny, in the same paint: for templates and for what can be added.
struct BoardMini: View {
    let board: Board
    /// Without words: at this size they'd be crumbs.
    var isBare = false

    var body: some View {
        Canvas { context, size in
            var board = board
            if isBare { for index in board.items.indices { board.items[index].text = "" } }
            guard let rect = board.bounds?.grown(by: 6).cg else { return }
            let scale = min(size.width / rect.width, size.height / rect.height)
            context.withCGContext { cg in
                cg.translateBy(x: size.width / 2, y: size.height / 2)
                cg.scaleBy(x: scale, y: scale)
                cg.translateBy(x: -rect.midX, y: -rect.midY)
                // Lines are thickened so they still read.
                if isBare { cg.setLineWidth(1 / scale) }
                BoardPainter.paint(board, in: cg, sources: BoardSources())
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - The bar over what's picked

private struct BoardSelectionBar: View {
    @Bindable var model: BoardModel
    let onOpen: (UUID) -> Void
    @State private var showsPaints = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let picked = model.picked
        let single = picked.count == 1 ? picked.first : nil
        HStack(spacing: 0) {
            if showsPaints {
                ForEach(BoardPaint.allCases, id: \.self) { paint in
                    Button {
                        model.paint(paint)
                        showsPaints = false
                    } label: {
                        PaintDrop(color: Color(uiColor: paint.coat), edge: Color(uiColor: paint.strong), isOn: picked.allSatisfy { $0.paint == paint }, side: 24)
                            .frame(width: 33, height: 46)
                            .contentShape(.rect)
                    }
                    .accessibilityLabel(Text(paint.name))
                }
            } else {
                if picked.contains(where: { $0.kind != .card }), let paint = picked.first?.paint {
                    Button { showsPaints = true } label: {
                        PaintDrop(color: Color(uiColor: single?.kind == .arrow || single?.kind == .text ? paint.strong : paint.coat), edge: Color(uiColor: paint.strong), isOn: false, side: 24)
                            .frame(width: 44, height: 46)
                            .contentShape(.rect)
                    }
                    .accessibilityLabel(Text("Color"))
                }
                if let single, single.kind != .picture, single.kind != .card {
                    item("Write", .type) { model.write(in: single.id) }
                }
                if let single, single.kind == .arrow {
                    item(single.isDashed ? "Solid Line" : "Dotted Line", symbol: "ellipsis") { model.change { $0[single.id]?.isDashed.toggle() } }
                    item(single.hasHead ? "Without a Point" : "With a Point", .arrowUpRight) { model.change { $0[single.id]?.hasHead.toggle() } }
                }
                if let page = single?.page { item("Open", .externalLink) { onOpen(page) } }
                if picked.filter({ $0.kind != .arrow }).count > 1 { item("Connect", .gitBranch) { model.connectSelection() } }
                if picked.contains(where: { $0.kind == .note && !$0.text.isEmpty }) { item("Make a To-do", .checkCircle) { model.makeTasks() } }
                if single?.kind != .arrow { item("Duplicate", .copy) { model.duplicateSelection() } }
                Menu {
                    if let single, single.kind == .shape {
                        Picker("Shape", selection: Binding(get: { single.shape }, set: { shape in model.change { $0[single.id]?.shape = shape } })) {
                            ForEach(BoardShape.allCases, id: \.self) { Text($0.name).tag($0) }
                        }
                        .pickerStyle(.menu)
                    }
                    Button { model.raise(toFront: true) } label: { Label("Bring to Front", glyph: .arrowUp) }
                    Button { model.raise(toFront: false) } label: { Label("Send to Back", glyph: .arrowDown) }
                    Button { model.copy() } label: { Label("Copy", glyph: .copy) }
                } label: { icon(.moreHorizontal) }
                    .accessibilityLabel(Text("More"))
                item("Delete", .trash) { model.deleteSelection() }
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Theme.Space.xs)
        .glassEffect(.regular.interactive(), in: .capsule)
        .animation(reduceMotion ? nil : Theme.Motion.lively, value: showsPaints)
        .onChange(of: model.selection) { showsPaints = false }
    }

    private func item(_ title: LocalizedStringKey, _ glyph: Glyph, action: @escaping () -> Void) -> some View {
        Button(action: action) { icon(glyph) }.accessibilityLabel(Text(title))
    }

    private func item(_ title: LocalizedStringKey, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: Theme.Size.title, weight: .semibold)).foregroundStyle(Theme.ink).frame(width: 42, height: 46).contentShape(.rect)
        }
        .accessibilityLabel(Text(title))
    }

    private func icon(_ glyph: Glyph) -> some View {
        GlyphIcon(glyph, size: 21, weight: GlyphStroke.control)
            .foregroundStyle(Theme.ink)
            .frame(width: 42, height: 46)
            .contentShape(.rect)
    }
}

extension BoardPaint {
    var name: LocalizedStringKey {
        switch self {
        case .ink: "Ink"
        case .honey: "Honey"
        case .coral: "Coral"
        case .rose: "Rose"
        case .violet: "Violet"
        case .sky: "Sky"
        case .teal: "Teal"
        case .sage: "Sage"
        case .paper: "Paper"
        }
    }
}

extension BoardShape {
    var name: LocalizedStringKey {
        switch self {
        case .rectangle: "Rectangle"
        case .pill: "Pill"
        case .ellipse: "Circle"
        case .diamond: "Diamond"
        case .triangle: "Triangle"
        case .star: "Star"
        }
    }
}

/// A drop of paint, no two alike.
struct PaintDrop: View {
    let color: Color
    var edge: Color?
    var isOn: Bool
    var side: CGFloat = 28
    var variant = 0

    var body: some View {
        InkBlob(variant: variant)
            .fill(color)
            .overlay { InkBlob(variant: variant).stroke((edge ?? .black).opacity(edge == nil ? 0.14 : 0.5), lineWidth: 1) }
            .overlay(alignment: .topLeading) {
                Capsule().fill(.white.opacity(0.4)).frame(width: side * 0.26, height: side * 0.1).rotationEffect(.degrees(-32)).offset(x: side * 0.22, y: side * 0.24)
            }
            .frame(width: side, height: side)
            .padding(3.5)
            .overlay { if isOn { InkBlob(variant: variant).stroke(Theme.ink, lineWidth: 2) } }
    }
}

// MARK: - An example, for reviewing

#if DEBUG
enum BoardDemo {
    static func fill(_ model: BoardModel) {
        var board = Board()
        let title = BoardItem(.text, frame: BoardRect(x: -330, y: -430, width: 460, height: 50), text: "Viaje a Lisboa", paint: .ink, fontSize: 40)
        var a = BoardItem(.note, frame: BoardRect(x: -330, y: -330, width: 168, height: 168), text: "Buscar vuelos antes del viernes", paint: .honey)
        a.angle = -0.04
        let b = BoardItem(.note, frame: BoardRect(x: 20, y: -330, width: 168, height: 168), text: "Tranvía 28", paint: .rose)
        let c = BoardItem(.shape, frame: BoardRect(x: -330, y: -40, width: 190, height: 84), text: "Alojamiento", paint: .sky, shape: .pill, fontSize: 20)
        let d = BoardItem(.shape, frame: BoardRect(x: 10, y: -80, width: 200, height: 160), text: "¿Alfama?", paint: .violet, shape: .diamond, fontSize: 20)
        let e = BoardItem(.section, frame: BoardRect(x: -340, y: 160, width: 560, height: 240), text: "Para comer", paint: .sage)
        let f = BoardItem(.note, frame: BoardRect(x: -310, y: 190, width: 150, height: 150), text: "Pastéis de Belém", paint: .coral)
        var no = BoardItem.arrow(joining: c.id, d.id, paint: .violet)
        no.text = "cerca"
        board.items = [e, title, a, b, c, d, f, .arrow(joining: a.id, b.id), .arrow(joining: a.id, c.id, paint: .coral), no]
        if let context = model.block.modelContext, let page = try? context.fetch(FetchDescriptor<Page>()).first(where: { !$0.isTrashed && !$0.title.isEmpty && $0.uuid != model.block.page?.uuid }) {
            var card = BoardItem(.card, frame: BoardRect(x: -130, y: 226, width: 270, height: 78), paint: .paper)
            card.page = page.uuid
            board.items.append(card)
        }
        model.change { $0.items = board.items }
        var strokes: [PKStroke] = []
        for (index, instrument) in BoardInstrument.allCases.enumerated() {
            var load = instrument.start
            load.size = 2
            strokes.append(wave(instrument, load, at: CGPoint(x: 290, y: -300 + CGFloat(index) * 82), width: 210))
        }
        strokes.append(BoardView.stroke(.ellipse(center: BoardPoint(-20, 110), width: 90, height: 60, angle: 0), .crayon, BoardInk(color: 0xDC5F40, size: 0, strength: 1)))
        strokes.append(BoardView.stroke(.polygon([BoardPoint(300, 300), BoardPoint(420, 300), BoardPoint(420, 380), BoardPoint(300, 380)]), .ink, BoardInk(color: 0x4A7BD4, size: 1, strength: 1)))
        model.setInk(PKDrawing(strokes: strokes))
        model.view?.fit(animated: false)
    }

    static func wave(_ instrument: BoardInstrument, _ load: BoardInk, at start: CGPoint, width: CGFloat) -> PKStroke { BoardInkPanel.sample(instrument, load, start: start, width: width) }
}
#endif
#endif
