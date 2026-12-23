import Foundation
import CoreGraphics
import ImageIO
import PDFKit
import Vision
import JotfolkCore

/// Takes the text out of PDFs and photos on the device, for Jot to read. A PDF gives its own
/// text; pages without any (scans) and photos go through text recognition, which also reads
/// clear handwriting. Only the text goes to the model; a photo sent in a thread isn't read here, it's
/// looked at (`ChatFiles`).
nonisolated enum DocumentReader {
    /// Pages with fewer characters than this are treated as scans and recognized.
    private static let scanThreshold = 25

    /// Reports how far it got: pages done, of how many.
    typealias Progress = @MainActor @Sendable (_ done: Int, _ total: Int) -> Void

    static func read(_ data: Data, id: UUID = UUID(), name: String, kind: JotDocument.Kind, progress: Progress? = nil) async -> JotDocument {
        await Task.detached(priority: .userInitiated) {
            switch kind {
            case .pdf: await readPDF(data, id: id, name: name, progress: progress)
            case .photo: await readPhoto(data, id: id, name: name)
            case .file: JotDocument(id: id, name: name, kind: .file, pages: OfficeFiles.parts(data, name: name).map(clean))
            // Audio is transcribed with AI (AITranscription), never read from bytes here.
            case .audio: JotDocument(id: id, name: name, kind: .audio, pages: [])
            }
        }.value
    }

    /// Whether a file is a PDF, from its first bytes.
    static func isPDF(_ data: Data) -> Bool {
        data.prefix(5) == Data("%PDF-".utf8)
    }

    private static func readPDF(_ data: Data, id: UUID, name: String, progress: Progress?) async -> JotDocument {
        guard let document = PDFDocument(data: data) else {
            return JotDocument(id: id, name: name, kind: .pdf, pages: [])
        }
        let total = min(document.pageCount, JotDocument.maxPages)
        let rendered = CGDataProvider(data: data as CFData).flatMap { CGPDFDocument($0) }
        var pages: [String] = []
        var recognized = 0
        for index in 0..<total {
            if Task.isCancelled { break }
            var text = document.page(at: index)?.string ?? ""
            if text.trimmingCharacters(in: .whitespacesAndNewlines).count < scanThreshold,
               let page = rendered?.page(at: index + 1), let image = render(page) {
                let seen = await recognize(image)
                if seen.count > text.count {
                    text = seen
                    recognized += 1
                }
            }
            pages.append(clean(text))
            if let progress, index % 4 == 3 || index == total - 1 {
                await progress(index + 1, total)
            }
        }
        return JotDocument(id: id, name: name, kind: .pdf, pages: pages, recognizedPages: recognized)
    }

    private static func readPhoto(_ data: Data, id: UUID, name: String) async -> JotDocument {
        guard let image = image(from: data) else {
            return JotDocument(id: id, name: name, kind: .photo, pages: [])
        }
        let text = await recognize(image)
        return JotDocument(id: id, name: name, kind: .photo, pages: [clean(text)], recognizedPages: 1)
    }

    /// A photo the right way up, at most 3000 points on its long side.
    private static func image(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 3000,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// A PDF page as a picture, about 2200 pixels on its long side: sharp enough to read.
    private static func render(_ page: CGPDFPage) -> CGImage? {
        let box = page.getBoxRect(.cropBox)
        guard box.width > 0, box.height > 0 else { return nil }
        let scale = 2200 / max(box.width, box.height)
        let width = Int(box.width * scale), height = Int(box.height * scale)
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -box.minX, y: -box.minY)
        context.drawPDFPage(page)
        return context.makeImage()
    }

    /// The words in a picture, line by line.
    private static func recognize(_ image: CGImage) async -> String {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = [Locale.Language(identifier: "es-ES"), Locale.Language(identifier: "en-US")]
        guard let observations = try? await request.perform(on: image) else { return "" }
        return observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    /// Joins words split at the end of a line and drops runs of blank lines.
    private static func clean(_ text: String) -> String {
        text
            .replacingOccurrences(of: "-\n", with: "")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Documents already read, so a PDF in a page is recognized once: kept in memory and in the
/// app's caches, by the file's id.
@MainActor
final class DocumentShelf {
    static let shared = DocumentShelf()
    private var read: [UUID: JotDocument] = [:]

    private var folder: URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let folder = caches.appendingPathComponent("JotDocuments", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    func document(_ id: UUID) -> JotDocument? {
        if let document = read[id] { return document }
        guard let url = folder?.appendingPathComponent("\(id.uuidString).json"),
              let data = try? Data(contentsOf: url),
              let document = try? JSONDecoder().decode(JotDocument.self, from: data) else { return nil }
        read[id] = document
        return document
    }

    func keep(_ document: JotDocument) {
        read[document.id] = document
        guard let url = folder?.appendingPathComponent("\(document.id.uuidString).json"),
              let data = try? JSONEncoder().encode(document) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
