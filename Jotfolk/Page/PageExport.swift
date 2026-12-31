import SwiftUI
import ImageIO
import PencilKit
import UniformTypeIdentifiers
import WebKit
import JotfolkCore
import JotfolkData
import JotfolkDesign
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Makes a PDF or a Markdown file of a page, in a temporary folder, ready to share or save.
enum PageExport {
    enum Format {
        case pdf, markdown, docx, pptx

        var fileExtension: String {
            switch self {
            case .pdf: "pdf"
            case .markdown: "md"
            case .docx: "docx"
            case .pptx: "pptx"
            }
        }
        var contentType: UTType { UTType(filenameExtension: fileExtension) ?? .data }
    }

    /// Writes the file and returns where it is.
    @MainActor
    static func file(for page: Page, format: Format, repository: PageRepository) async throws -> URL {
        let exporter = exporter(for: page, repository: repository)
        let data: Data
        switch format {
        case .pdf:
            #if os(iOS)
            // A document and a presentation are the same on paper as on screen.
            if page.paperBlock != nil { data = PaperPDF.data(paper(of: page, repository: repository)) } else if page.deckBlock != nil {
                data = SlidePicture.pdf(repository.presentation(of: page, ink: SlidePicture.ink(of:)))
            } else { data = await pdf(fromHTML: exporter.html) }
            #else
            data = await pdf(fromHTML: exporter.html)
            #endif
        case .markdown: data = Data(exporter.markdown.utf8)
        case .docx: data = paper(of: page, repository: repository).docx()
        case .pptx:
            #if os(iOS)
            data = repository.presentation(of: page, ink: SlidePicture.ink(of:)).pptx()
            #else
            data = repository.presentation(of: page, ink: { _ in nil }).pptx()
            #endif
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Export-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = exporter.filename.isEmpty ? String(localized: "Untitled") : exporter.filename
        let url = folder.appendingPathComponent(name).appendingPathExtension(format.fileExtension)
        try data.write(to: url, options: .atomic)
        return url
    }

    /// The page as a document on paper, its photos, drawings and formulas as pictures.
    @MainActor
    static func paper(of page: Page, repository: PageRepository) -> PaperDocument {
        repository.paperDocument(of: page) { block in
            guard let drawn = picture(for: block), let size = pixels(drawn.data) else { return nil }
            // A formula is drawn three times its size; a drawing, twice.
            let scale = block.type == .equation ? 3.0 : block.type == .canvas ? 2.0 : 1.0
            return PaperPicture(data: drawn.data, mime: drawn.mime, width: size.width / scale, height: size.height / scale)
        }
    }

    private static func pixels(_ data: Data) -> CGSize? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = facts[kCGImagePropertyPixelWidth] as? Double, let height = facts[kCGImagePropertyPixelHeight] as? Double, width > 0, height > 0 else { return nil }
        // A photo taken upright is kept lying down, with a note to turn it.
        let isTurned = ((facts[kCGImagePropertyOrientation] as? Int) ?? 1) > 4
        return isTurned ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }

    @MainActor
    static func exporter(for page: Page, repository: PageRepository) -> PageExporter {
        PageExporter(
            page: page,
            labels: .init(
                handwriting: String(localized: "Handwriting"),
                photo: String(localized: "Photo"),
                pdf: String(localized: "PDF"),
                database: String(localized: "Database")
            ),
            image: picture(for:),
            linkedTitle: { repository.page(with: $0)?.displayTitle },
            databaseTable: { id in
                guard let target = repository.page(with: id), target.trashedAt == nil, let database = target.database else { return nil }
                return (target.displayTitle, repository.tableContent(of: database, titleColumn: String(localized: "Name")))
            },
            cover: cover(of: page, repository: repository)
        )
    }

    /// The page's cover for the web and the PDF: its photo, or its colors as a CSS gradient.
    private static func cover(of page: Page, repository: PageRepository) -> PageExporter.Cover? {
        guard let asset = repository.cover(of: page) else { return nil }
        if let name = PageRepository.coverPreset(of: asset) {
            return CoverPreset(rawValue: name).map { .colors(css: $0.css) }
        }
        guard !asset.data.isEmpty else { return nil }
        return .photo(data: asset.data, mime: PageExporter.mime(of: asset.data))
    }

    /// A photo as it is stored, or a canvas's handwriting drawn on white.
    private static func picture(for block: Block) -> (data: Data, mime: String)? {
        switch block.type {
        case .image:
            guard let data = block.asset?.data, !data.isEmpty else { return nil }
            return (data, PageExporter.mime(of: data))
        case .canvas:
            #if os(iOS)
            // With notes, shapes or photos on it, the whole board.
            if !block.board.items.isEmpty { return BoardPicture.image(of: block, dark: false, longest: 2400)?.pngData().map { ($0, "image/png") } }
            #endif
            guard let stored = block.canvas?.drawing, let drawing = try? PKDrawing(data: stored),
                  !drawing.strokes.isEmpty else { return nil }
            let bounds = drawing.bounds.insetBy(dx: -16, dy: -16)
            #if os(iOS)
            var image = UIImage()
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                image = drawing.image(from: bounds, scale: 2)
            }
            return image.pngData().map { ($0, "image/png") }
            #else
            let image = drawing.image(from: bounds, scale: 2)
            guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else { return nil }
            return (png, "image/png")
            #endif
        case .slide:
            #if os(iOS)
            guard let page = block.page else { return nil }
            let slide = Presentation.Page(block.slide, pictures: block.canvas?.pictures ?? [:], ink: SlidePicture.ink(of: block))
            return SlidePicture.image(of: slide, setup: page.deckBlock?.deckSetup ?? DeckSetup(), width: 960, scale: 1.5).jpegData(compressionQuality: 0.85).map { ($0, "image/jpeg") }
            #else
            return nil
            #endif
        case .equation:
            guard !block.plainText.isEmpty else { return nil }
            let renderer = ImageRenderer(content: MathView(block.plainText, size: 18, color: .black).padding(4).environment(\.colorScheme, .light))
            renderer.scale = 3
            #if os(iOS)
            return renderer.uiImage?.pngData().map { ($0, "image/png") }
            #else
            guard let image = renderer.nsImage, let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else { return nil }
            return (png, "image/png")
            #endif
        default:
            return nil
        }
    }

    /// A4 pages with comfortable margins.
    private static let paper = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
    private static let margins = CGSize(width: 54, height: 60)

    #if os(iOS)
    /// WebKit lays the page out (pictures included), and the print renderer cuts it into pages.
    @MainActor
    static func pdf(fromHTML html: String) async -> Data {
        let webView = WKWebView(frame: CGRect(origin: .zero, size: paper.size))
        let waiter = LoadWaiter()
        webView.navigationDelegate = waiter
        webView.loadHTMLString(html, baseURL: nil)
        await waiter.wait()
        let formatter = webView.viewPrintFormatter()
        let renderer = UIPrintPageRenderer()
        renderer.addPrintFormatter(formatter, startingAtPageAt: 0)
        renderer.setValue(NSValue(cgRect: paper), forKey: "paperRect")
        renderer.setValue(NSValue(cgRect: paper.insetBy(dx: margins.width, dy: margins.height)), forKey: "printableRect")
        let data = NSMutableData()
        UIGraphicsBeginPDFContextToData(data, paper, nil)
        renderer.prepare(forDrawingPages: NSRange(location: 0, length: renderer.numberOfPages))
        for index in 0..<renderer.numberOfPages {
            UIGraphicsBeginPDFPage()
            renderer.drawPage(at: index, in: UIGraphicsGetPDFContextBounds())
        }
        UIGraphicsEndPDFContext()
        return data as Data
    }
    #else
    @MainActor
    static func pdf(fromHTML html: String) async -> Data {
        guard let text = try? NSAttributedString(
            data: Data(html.utf8),
            options: [.documentType: NSAttributedString.DocumentType.html, .characterEncoding: String.Encoding.utf8.rawValue],
            documentAttributes: nil
        ) else { return Data() }
        let width = paper.width - margins.width * 2
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: paper.height))
        view.textStorage?.setAttributedString(text)
        view.sizeToFit()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).pdf")
        let info = NSPrintInfo()
        info.paperSize = paper.size
        info.topMargin = margins.height
        info.bottomMargin = margins.height
        info.leftMargin = margins.width
        info.rightMargin = margins.width
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
        let operation = NSPrintOperation(view: view, printInfo: info)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        operation.run()
        defer { try? FileManager.default.removeItem(at: url) }
        return (try? Data(contentsOf: url)) ?? Data()
    }
    #endif
}

/// Waits for a web view to finish loading (or failing).
@MainActor
private final class LoadWaiter: NSObject, WKNavigationDelegate {
    private var continuation: CheckedContinuation<Void, Never>?
    private var isDone = false

    func wait() async {
        if isDone { return }
        await withCheckedContinuation { continuation = $0 }
    }

    private func finish() {
        isDone = true
        continuation?.resume()
        continuation = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish() }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { finish() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { finish() }
}

/// A file made for sharing, as a sheet item.
struct ExportedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

#if os(iOS)
/// The system share sheet for a file: AirDrop, Messages, Mail, Files…
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
#endif

/// A file to save with the Mac's save panel.
struct ExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf, .plainText, .zip, .commaSeparatedText, excel] }
    static let excel = UTType("org.openxmlformats.spreadsheetml.sheet") ?? .data

    /// What the save panel saves the file as: a PDF, a ZIP, or text.
    static func contentType(for url: URL?) -> UTType {
        switch url?.pathExtension.lowercased() {
        case "pdf": .pdf
        case "zip": .zip
        case "csv": .commaSeparatedText
        case "xlsx": excel
        default: .plainText
        }
    }
    let url: URL

    init(url: URL) {
        self.url = url
    }

    init(configuration: ReadConfiguration) throws {
        throw CocoaError(.featureUnsupported)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try FileWrapper(url: url)
    }
}
