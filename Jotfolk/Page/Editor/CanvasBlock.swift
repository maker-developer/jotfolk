import SwiftUI
import PencilKit
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// A handwriting canvas in the page.
///
/// On iPad the Apple Pencil writes straight on it while a finger scrolls the page. On iPhone
/// (or with no Pencil) a tap opens it full screen, where a finger draws. On the Mac it shows
/// what was drawn.
struct CanvasBlockView: View {
    let block: Block
    let editor: PageEditor

    @State private var width: CGFloat = 0
    /// The height while the handle is being dragged, before it is saved.
    @State private var draggedHeight: Double?
    @State private var isFullScreen = false
    @State private var isDrawing = false
    @Namespace private var zoom

    var body: some View {
        if let canvas = block.canvas {
            content(canvas)
        }
    }

    private func content(_ canvas: PageCanvas) -> some View {
        let scale = max(width, 1) / CGFloat(CanvasMetrics.width)
        let height = draggedHeight ?? canvas.height
        return VStack(spacing: 0) {
            surface(canvas, scale: scale, height: height)
                .frame(height: CGFloat(height) * scale)
                .frame(maxWidth: .infinity)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .clipShape(.rect(cornerRadius: Theme.Radius.control))
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.Radius.control)
                        .strokeBorder(isDrawing ? Theme.accent.opacity(0.5) : Theme.line, lineWidth: isDrawing ? 1 : 0.5)
                }
                .cardZoomSource(zoom, radius: Theme.Radius.control)
                .overlay(alignment: .topTrailing) { menu(canvas) }
            resizeHandle(canvas, scale: scale)
        }
        .padding(.vertical, Theme.Space.xs)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Canvas"))
        .onAppear { openIfJustInserted() }
        #if os(iOS)
        .opensWhole($isFullScreen, from: zoom, canPullDown: false) { BoardCover(block: block, editor: editor) }
        #endif
    }

    @ViewBuilder
    private func surface(_ canvas: PageCanvas, scale: CGFloat, height: Double) -> some View {
        #if os(iOS)
        if goesBeyond(canvas) {
            // More than ink on this strip of paper: all of it, seen from afar.
            BoardThumbnail(block: block)
                .contentShape(.rect)
                .onTapGesture { isFullScreen = true }
                .accessibilityAddTraits(.isButton)
        } else {
        PencilCanvas(
            canvas: canvas,
            policy: .pencilOnly,
            scale: scale,
            height: height,
            isDrawing: $isDrawing,
            opensOnTap: Self.opensOnTap,
            onSave: { data, bottom in
                editor.saveDrawing(data, contentBottom: bottom, in: canvas)
            }
        )
        // The tap is taken outside the canvas: inside, PencilKit answers it too, with its own menu.
        .contentShape(.rect)
        .gesture(TapGesture().onEnded { isFullScreen = true }, isEnabled: Self.opensOnTap)
        .accessibilityAddTraits(Self.opensOnTap ? .isButton : [])
        }
        #else
        ZStack(alignment: .topLeading) {
            CanvasPaper(paper: canvas.paper, scale: scale)
            CanvasPicture(canvas: canvas, scale: scale)
        }
        #endif
    }

    #if os(iOS)
    /// Whether it holds notes, shapes or photos, or ink drawn past its edges.
    private func goesBeyond(_ canvas: PageCanvas) -> Bool {
        if !block.board.items.isEmpty { return true }
        guard !canvas.drawing.isEmpty, !isDrawing, let drawing = try? PKDrawing(data: canvas.drawing), !drawing.strokes.isEmpty else { return false }
        return !CGRect(x: -40, y: -40, width: CanvasMetrics.width + 80, height: canvas.height + 80).contains(drawing.bounds)
    }
    #endif

    // MARK: - Controls

    private func menu(_ canvas: PageCanvas) -> some View {
        Menu {
            #if os(iOS)
            Button { isFullScreen = true } label: { Label("Draw Full Screen", glyph: .pencil) }
            #endif
            Menu {
                PaperMenuItems(paper: canvas.paper) { editor.setPaper($0, of: canvas) }
            } label: {
                Label("Paper", glyph: .grid)
            }
            Button {
                editor.setHeight(canvas.height + CanvasMetrics.growStep, of: canvas)
            } label: {
                Label("Make Taller", glyph: .arrowDown)
            }
            Divider()
            Button(role: .destructive) { editor.delete(block) } label: { Label("Delete", glyph: .trash) }
        } label: {
            // A small drop of glass over the paper, like the controls of the bars.
            ChatSymbol("ellipsis", size: 17.5, weight: .semibold)
                .foregroundStyle(Theme.ink2)
                .frame(width: Theme.Control.compact, height: Theme.Control.compact)
                .glassEffect(.regular.interactive(), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.pressable)
        .padding(Theme.Space.s)
        .accessibilityLabel(Text("Canvas Options"))
    }

    /// A small bar under the canvas: drag it to change the height.
    private func resizeHandle(_ canvas: PageCanvas, scale: CGFloat) -> some View {
        Capsule()
            .fill(Theme.line)
            .frame(width: 36, height: 4)
            .frame(maxWidth: .infinity)
            .frame(height: 18)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { value in
                        draggedHeight = CanvasMetrics.clamped(canvas.height + Double(value.translation.height / scale))
                    }
                    .onEnded { _ in
                        if let draggedHeight { editor.setHeight(draggedHeight, of: canvas) }
                        draggedHeight = nil
                    }
            )
            #if os(macOS)
            .onHover { inside in
                if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
            }
            #endif
            .accessibilityElement()
            .accessibilityLabel(Text("Canvas Height"))
            .accessibilityAdjustableAction { direction in
                let step = direction == .increment ? CanvasMetrics.growStep : -CanvasMetrics.growStep
                editor.setHeight(canvas.height + step, of: canvas)
            }
    }

    private func openIfJustInserted() {
        guard editor.canvasToOpen == block.uuid else { return }
        editor.canvasToOpen = nil
        #if os(iOS)
        if Self.opensOnTap { isFullScreen = true }
        #endif
    }

    /// Without an Apple Pencil (iPhone), a finger can't write in the page, so a tap opens the
    /// canvas full screen instead.
    private static var opensOnTap: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .phone
        #else
        false
        #endif
    }
}

/// Blank, lined, grid and dotted paper, with a check on the current one.
struct PaperMenuItems: View {
    let paper: PaperStyle
    let choose: (PaperStyle) -> Void

    var body: some View {
        ForEach(PaperStyle.allCases, id: \.self) { style in
            Button {
                choose(style)
            } label: {
                if style == paper {
                    Label { Text(Self.title(style)) } icon: { Glyph.check.image }
                } else {
                    Text(Self.title(style))
                }
            }
        }
    }

    static func title(_ paper: PaperStyle) -> LocalizedStringKey {
        switch paper {
        case .blank: "Blank"
        case .lined: "Lined"
        case .grid: "Grid"
        case .dots: "Dots"
        }
    }
}

// MARK: - Paper

/// Where the lines, squares or dots of a paper go, in view points.
enum PaperPattern {
    static func lines(_ paper: PaperStyle, in size: CGSize, scale: CGFloat) -> Path {
        let spacing = CGFloat(CanvasMetrics.paperSpacing) * scale
        var path = Path()
        guard spacing > 2 else { return path }
        switch paper {
        case .blank, .dots:
            break
        case .lined:
            var y = spacing * 2
            while y < size.height {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                y += spacing
            }
        case .grid:
            var y = spacing
            while y < size.height {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                y += spacing
            }
            var x = spacing
            while x < size.width {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                x += spacing
            }
        }
        return path
    }

    static func dots(_ paper: PaperStyle, in size: CGSize, scale: CGFloat) -> Path {
        let spacing = CGFloat(CanvasMetrics.paperSpacing) * scale
        var path = Path()
        guard paper == .dots, spacing > 2 else { return path }
        let radius = max(0.9, 1.2 * scale)
        var y = spacing
        while y < size.height {
            var x = spacing
            while x < size.width {
                path.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
                x += spacing
            }
            y += spacing
        }
        return path
    }
}

/// The paper behind a canvas.
struct CanvasPaper: View {
    let paper: PaperStyle
    let scale: CGFloat

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Theme.paper))
            context.stroke(PaperPattern.lines(paper, in: size, scale: scale), with: .color(Theme.line), lineWidth: 1)
            context.fill(PaperPattern.dots(paper, in: size, scale: scale), with: .color(Theme.graphite.opacity(0.35)))
        }
    }
}

#if os(macOS)
/// What was drawn, as a picture: the Mac shows canvases but doesn't draw on them.
private struct CanvasPicture: View {
    let canvas: PageCanvas
    let scale: CGFloat
    @State private var image: NSImage?
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: CGFloat(CanvasMetrics.width) * scale, height: CGFloat(canvas.height) * scale)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: "\(canvas.updatedAt.timeIntervalSince1970)-\(canvas.height)-\(scale)-\(colorScheme)") {
            let data = canvas.drawing
            let rect = CGRect(x: 0, y: 0, width: CanvasMetrics.width, height: canvas.height)
            let pixels = max(1, scale) * displayScale
            guard let drawing = try? PKDrawing(data: data) else {
                image = nil
                return
            }
            // PencilKit turns dark ink light in Dark Mode, as it does on iPad.
            let appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
            var picture: NSImage?
            appearance?.performAsCurrentDrawingAppearance {
                picture = drawing.image(from: rect, scale: pixels)
            }
            image = picture ?? drawing.image(from: rect, scale: pixels)
        }
    }
}
#endif

#if os(iOS)
// MARK: - Full screen

/// A page's canvas opened whole, on the board with all its instruments.
private struct BoardCover: View {
    let block: Block
    let editor: PageEditor
    @Environment(\.dismiss) private var dismiss
    @State private var request: BoardRequest?

    var body: some View {
        NavigationStack {
            BoardScreen(block: block, editor: editor, request: $request)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) { dismiss() }
                            .accessibilityLabel(Text("Done"))
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button { request = .fit } label: { Label("Show Everything", glyph: .maximize) }
                            Section {
                                PaperMenuItems(paper: block.canvas?.paper ?? .dots) { request = .paper($0) }
                            }
                            Section {
                                ForEach(BoardTone.allCases, id: \.self) { tone in
                                    Button { request = .tone(tone) } label: {
                                        if block.board.tone == tone { Label { Text(tone.name) } icon: { Glyph.check.image } } else { Text(tone.name) }
                                    }
                                }
                            }
                        } label: {
                            ChatSymbol("squareshape.split.3x3", size: GlyphStroke.controlSize)
                        }
                        .accessibilityLabel(Text("Paper"))
                    }
                }
        }
    }
}

// MARK: - PencilKit

/// A PencilKit canvas on its paper, shown at `scale` so a canvas is the same drawing at any
/// width. Saves shortly after each change.
private struct PencilCanvas: UIViewRepresentable {
    let canvas: PageCanvas
    let policy: PKCanvasViewDrawingPolicy
    let scale: CGFloat
    /// Height in canvas points.
    let height: Double
    var scrolls = false
    var showsToolsAtStart = false
    @Binding var isDrawing: Bool
    /// Touches go past it to the page, which opens it full screen.
    var opensOnTap = false
    let onSave: (Data, Double) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> PKCanvasView {
        let view = PKCanvasView()
        let coordinator = context.coordinator
        view.backgroundColor = .clear
        view.isOpaque = false
        view.drawingPolicy = policy
        view.isScrollEnabled = scrolls
        view.alwaysBounceVertical = scrolls
        view.showsHorizontalScrollIndicator = false
        view.showsVerticalScrollIndicator = scrolls
        view.contentInsetAdjustmentBehavior = .never
        view.tool = PKInkingTool(.pen, color: .label, width: 3)
        view.delegate = coordinator
        view.accessibilityLabel = String(localized: "Canvas")

        coordinator.paper.paper = canvas.paper
        view.insertSubview(coordinator.paper, at: 0)

        coordinator.load(canvas, into: view)
        coordinator.toolPicker.addObserver(view)
        coordinator.toolPicker.addObserver(coordinator)
        coordinator.toolPicker.setVisible(true, forFirstResponder: view)

        view.isUserInteractionEnabled = !opensOnTap
        if showsToolsAtStart {
            // Once the full-screen cover is on screen, bring up the tools.
            Task { @MainActor [weak view] in
                try? await Task.sleep(for: .milliseconds(350))
                view?.becomeFirstResponder()
            }
        }
        return view
    }

    func updateUIView(_ view: PKCanvasView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        view.drawingPolicy = policy

        // A drawing saved somewhere else (the other copy of this canvas, or undo).
        if canvas.updatedAt != coordinator.loadedStamp, !coordinator.hasPendingSave {
            coordinator.load(canvas, into: view)
        }

        if scale > 0, abs(view.zoomScale - scale) > 0.0001 || view.minimumZoomScale != scale {
            view.minimumZoomScale = scale
            view.maximumZoomScale = scale
            view.zoomScale = scale
        }
        let size = CGSize(width: CGFloat(CanvasMetrics.width) * scale, height: CGFloat(height) * scale)
        if view.contentSize != size {
            view.contentSize = size
        }
        coordinator.paper.update(paper: canvas.paper, scale: scale, size: size)
    }

    static func dismantleUIView(_ view: PKCanvasView, coordinator: Coordinator) {
        coordinator.saveNow(from: view)
        coordinator.toolPicker.setVisible(false, forFirstResponder: view)
        coordinator.toolPicker.removeObserver(view)
        coordinator.toolPicker.removeObserver(coordinator)
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate, PKToolPickerObserver {
        var parent: PencilCanvas
        let toolPicker = PKToolPicker()
        let paper = PaperView()
        /// The canvas stamp of the drawing on screen.
        var loadedStamp: Date?
        private var saveTask: Task<Void, Never>?
        /// The drawing as last loaded, so loading it doesn't count as a change to save.
        private var loadedDrawing: PKDrawing?
        var hasPendingSave: Bool { saveTask != nil }

        init(_ parent: PencilCanvas) {
            self.parent = parent
        }

        func load(_ canvas: PageCanvas, into view: PKCanvasView) {
            let drawing = (try? PKDrawing(data: canvas.drawing)) ?? PKDrawing()
            loadedDrawing = drawing
            loadedStamp = canvas.updatedAt
            view.drawing = drawing
        }

        // MARK: Saving

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            guard canvasView.drawing != loadedDrawing else { return }
            saveTask?.cancel()
            saveTask = Task { @MainActor [weak self, weak canvasView] in
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled, let self, let canvasView else { return }
                self.saveNow(from: canvasView)
            }
        }

        func saveNow(from view: PKCanvasView) {
            guard saveTask != nil else { return }
            saveTask?.cancel()
            saveTask = nil
            let drawing = view.drawing
            let bottom = drawing.strokes.isEmpty ? 0 : Double(drawing.bounds.maxY)
            loadedDrawing = drawing
            parent.onSave(drawing.dataRepresentation(), bottom)
            loadedStamp = parent.canvas.updatedAt
        }

        // MARK: Tools

        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
            // Writing on the canvas brings up the tools (and hides the keyboard).
            if !canvasView.isFirstResponder {
                canvasView.becomeFirstResponder()
            }
        }

        func toolPickerVisibilityDidChange(_ toolPicker: PKToolPicker) {
            parent.isDrawing = toolPicker.isVisible
        }
    }
}

/// The paper drawn inside the canvas's scroll view, so it moves with the drawing.
private final class PaperView: UIView {
    var paper: PaperStyle = .dots
    private var scale: CGFloat = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = true
        isUserInteractionEnabled = false
        contentMode = .redraw
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: PaperView, _: UITraitCollection) in
            view.setNeedsDisplay()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func update(paper: PaperStyle, scale: CGFloat, size: CGSize) {
        let frame = CGRect(origin: .zero, size: size)
        guard paper != self.paper || scale != self.scale || self.frame != frame else { return }
        self.paper = paper
        self.scale = scale
        self.frame = frame
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        func color(_ color: Color) -> UIColor { UIColor(color).resolvedColor(with: traitCollection) }
        context.setFillColor(color(Theme.paper).cgColor)
        context.fill(rect)

        let lines = PaperPattern.lines(paper, in: bounds.size, scale: scale)
        if !lines.isEmpty {
            context.addPath(lines.cgPath)
            context.setStrokeColor(color(Theme.line).cgColor)
            context.setLineWidth(1)
            context.strokePath()
        }
        let dots = PaperPattern.dots(paper, in: bounds.size, scale: scale)
        if !dots.isEmpty {
            context.addPath(dots.cgPath)
            context.setFillColor(color(Theme.graphite).withAlphaComponent(0.35).cgColor)
            context.fillPath()
        }
    }
}
#endif
