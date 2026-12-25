import SwiftUI
import PDFKit
import JotfolkCore
import JotfolkData
import JotfolkDesign
#if os(iOS)
import PencilKit
#endif

/// A PDF in a page: its first page, name and length. Tap to read it full screen and write on it.
struct PDFBlockView: View {
    let block: Block
    let editor: PageEditor
    @State private var thumbnail: Image?
    @State private var isOpen = false
    @Namespace private var zoom

    var body: some View {
        Button {
            isOpen = true
        } label: {
            HStack(spacing: Theme.Space.m) {
                Group {
                    if let thumbnail {
                        thumbnail.resizable().scaledToFill()
                    } else {
                        Theme.paper.overlay { ControlSymbol(.fileText, size: Theme.Icon.l).foregroundStyle(Theme.graphite) }
                    }
                }
                // The first page itself, like a sheet laid on the page: no card around it.
                .frame(width: 50, height: 64)
                .clipShape(.rect(cornerRadius: Theme.Radius.small, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).strokeBorder(Theme.line, lineWidth: 0.75))
                .cardZoomSource(zoom, radius: Theme.Radius.small)
                .jfShadow(.resting)
                VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                    Text(block.asset?.filename ?? "PDF")
                        .font(.jfBody.weight(.medium))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: Theme.Space.xs) {
                        Text("\(block.asset?.pageCount ?? 0) pages")
                        if let asset = block.asset, !(asset.annotations ?? []).isEmpty {
                            Text(verbatim: "·")
                            ControlSymbol(.penNib, size: Theme.Icon.xs)
                            Text("With notes")
                        }
                    }
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
                }
                Spacer(minLength: 0)
                ChatSymbol("chevron.right", size: 15, weight: .semibold)
                    .foregroundStyle(Theme.graphite.opacity(0.6))
            }
            .padding(.vertical, Theme.Space.xs)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .padding(.vertical, Theme.Space.xs)
        .contextMenu {
            Button(role: .destructive) { editor.delete(block) } label: { Label("Delete", glyph: .trash) }
        }
        .task(id: block.asset?.uuid) {
            thumbnail = await PDFThumbnail.make(block.asset?.data)
        }
        #if os(iOS)
        .opensWhole($isOpen, from: zoom, canPullDown: false) {
            if let asset = block.asset { PDFScreen(asset: asset, editor: editor) }
        }
        #else
        .sheet(isPresented: $isOpen) {
            if let asset = block.asset { PDFScreen(asset: asset, editor: editor).frame(minWidth: 640, minHeight: 760) }
        }
        #endif
    }
}

enum PDFThumbnail {
    static func make(_ data: Data?) async -> Image? {
        guard let data else { return nil }
        #if os(iOS)
        let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            PDFDocument(data: data)?.page(at: 0)?.thumbnail(of: CGSize(width: 160, height: 210), for: .mediaBox)
        }.value
        return image.map(Image.init(uiImage:))
        #else
        let image = await Task.detached(priority: .userInitiated) { () -> NSImage? in
            PDFDocument(data: data)?.page(at: 0)?.thumbnail(of: CGSize(width: 160, height: 210), for: .mediaBox)
        }.value
        return image.map(Image.init(nsImage:))
        #endif
    }

    static func pageCount(_ data: Data) -> Int {
        PDFDocument(data: data)?.pageCount ?? 0
    }
}

/// The PDF full screen. On iPhone and iPad, Write turns on handwriting over the pages (Apple
/// Pencil or finger) with the system tools; turn it off to scroll, zoom and select text again.
struct PDFScreen: View {
    let asset: Asset
    let editor: PageEditor
    @Environment(\.dismiss) private var dismiss
    @State private var isWriting = false

    var body: some View {
        NavigationStack {
            PDFKitView(asset: asset, editor: editor, isWriting: isWriting)
                .ignoresSafeArea(edges: .bottom)
                .background(Theme.paper)
                .navigationTitle(Text(asset.filename))
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) { dismiss() }
                            .accessibilityLabel(Text("Done"))
                    }
                    #if os(iOS)
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            isWriting.toggle()
                        } label: {
                            Label(isWriting ? "Done Writing" : "Write", glyph: .penNib)
                        }
                        .tint(isWriting ? Theme.accent : Theme.ink)
                    }
                    #endif
                }
        }
    }
}

#if os(iOS)
/// PDFKit with a PencilKit canvas over each page. Drawings are saved per page shortly after
/// each change, and when a page scrolls away.
private struct PDFKitView: UIViewRepresentable {
    let asset: Asset
    let editor: PageEditor
    let isWriting: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(asset: asset, editor: editor)
    }

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = UIColor(Theme.paper)
        view.pageShadowsEnabled = true
        view.pageOverlayViewProvider = context.coordinator
        view.document = PDFDocument(data: asset.data)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        context.coordinator.setWriting(isWriting, in: view)
    }

    static func dismantleUIView(_ view: PDFView, coordinator: Coordinator) {
        coordinator.saveAll()
        coordinator.toolPicker.setVisible(false, forFirstResponder: coordinator.anyCanvas ?? UIView())
    }

    @MainActor
    final class Coordinator: NSObject, PDFPageOverlayViewProvider, PKCanvasViewDelegate {
        let asset: Asset
        let editor: PageEditor
        let toolPicker = PKToolPicker()
        private var canvases: [Int: PKCanvasView] = [:]
        private var saveTasks: [Int: Task<Void, Never>] = [:]
        private var isWriting = false

        init(asset: Asset, editor: PageEditor) {
            self.asset = asset
            self.editor = editor
        }

        var anyCanvas: PKCanvasView? { canvases.values.first }

        func pdfView(_ view: PDFView, overlayViewFor page: PDFPage) -> UIView? {
            guard let index = view.document?.index(for: page) else { return nil }
            let canvas = canvases[index] ?? makeCanvas(for: index)
            canvases[index] = canvas
            return canvas
        }

        func pdfView(_ pdfView: PDFView, willEndDisplayingOverlayView overlayView: UIView, for page: PDFPage) {
            guard let index = pdfView.document?.index(for: page), let canvas = overlayView as? PKCanvasView else { return }
            save(canvas, page: index)
        }

        private func makeCanvas(for index: Int) -> PKCanvasView {
            let canvas = PKCanvasView()
            canvas.backgroundColor = .clear
            canvas.isOpaque = false
            canvas.isScrollEnabled = false
            canvas.drawingPolicy = .anyInput
            canvas.isUserInteractionEnabled = isWriting
            canvas.tool = PKInkingTool(.pen, color: .systemBlue, width: 2)
            if let stored = editor.pdfAnnotation(of: asset, page: index), let drawing = try? PKDrawing(data: stored) {
                canvas.drawing = drawing
            }
            canvas.delegate = self
            canvas.tag = index
            toolPicker.addObserver(canvas)
            return canvas
        }

        func setWriting(_ writing: Bool, in view: PDFView) {
            guard writing != isWriting else { return }
            isWriting = writing
            view.isInMarkupMode = writing
            for canvas in canvases.values { canvas.isUserInteractionEnabled = writing }
            let current = view.currentPage.flatMap { view.document?.index(for: $0) }
            let canvas = current.flatMap { canvases[$0] } ?? anyCanvas
            guard let canvas else { return }
            toolPicker.setVisible(writing, forFirstResponder: canvas)
            if writing {
                canvas.becomeFirstResponder()
            } else {
                canvas.resignFirstResponder()
                saveAll()
            }
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            let index = canvasView.tag
            saveTasks[index]?.cancel()
            saveTasks[index] = Task { @MainActor [weak self, weak canvasView] in
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self, let canvasView else { return }
                self.save(canvasView, page: index)
            }
        }

        func save(_ canvas: PKCanvasView, page index: Int) {
            saveTasks[index]?.cancel()
            saveTasks[index] = nil
            let drawing = canvas.drawing
            editor.savePDFAnnotation(of: asset, page: index, drawing: drawing.dataRepresentation(), isEmpty: drawing.strokes.isEmpty)
        }

        func saveAll() {
            for (index, canvas) in canvases where saveTasks[index] != nil {
                save(canvas, page: index)
            }
        }
    }
}
#else
/// PDFKit for reading on the Mac.
private struct PDFKitView: NSViewRepresentable {
    let asset: Asset
    let editor: PageEditor
    let isWriting: Bool

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.document = PDFDocument(data: asset.data)
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {}
}
#endif
