#if os(iOS)
import JotfolkCore
import JotfolkData
import UIKit
import UniformTypeIdentifiers

/// Documents that come from a file, and the ones that go to paper.
@MainActor
enum PaperFiles {
    static let types: [UTType] = [UTType("org.openxmlformats.wordprocessingml.document"), .rtf, .rtfd, .html, UTType("net.daringfireball.markdown"), .plainText].compactMap { $0 }

    /// A file as a document; nil when it can't be read. All but Word's take the paper and the look there are.
    static func read(_ url: URL, paper: PaperSetup, pictures: PaperPictures) -> PaperDocument? {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        let name = url.deletingPathExtension().lastPathComponent, kind = url.pathExtension.lowercased()
        func document(_ lines: [PaperLine]) -> PaperDocument? {
            lines.isEmpty ? nil : PaperDocument(title: name, setup: paper, parts: PaperClip.parts(lines, pictures))
        }
        if kind == "rtfd" {
            guard let words = try? NSAttributedString(url: url, options: [.documentType: NSAttributedString.DocumentType.rtfd], documentAttributes: nil) else { return nil }
            return document(PaperClip.lines(of: words, pictures))
        }
        guard let data = try? Data(contentsOf: url) else { return nil }
        switch kind {
        case "docx", "docm", "dotx":
            guard let read = try? PaperDocument(docx: data, inflate: ZipExportFiles.inflate), !read.parts.isEmpty else { return nil }
            return read
        case "rtf":
            guard let words = try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil) else { return nil }
            return document(PaperClip.lines(of: words, pictures))
        case "html", "htm":
            guard let text = text(data) else { return nil }
            return document(PaperHTML.lines(text) { PaperClip.photo($0, pictures) })
        default:
            guard let text = text(data) else { return nil }
            return document(PaperClip.lines(ofPlain: text))
        }
    }

    private static func text(_ data: Data) -> String? {
        // Something that isn't text would come out as nonsense.
        guard !data.prefix(2000).contains(0) || data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) else { return nil }
        return String(data: data, encoding: .utf8) ?? (data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) ? String(data: data, encoding: .utf16) : nil) ?? String(data: data, encoding: .windowsCP1252)
    }

    static func print(_ model: PaperModel) {
        model.view?.resignFirstResponder()
        model.save()
        guard let context = model.page.modelContext else { return }
        let info = UIPrintInfo.printInfo()
        info.outputType = .general
        info.jobName = model.page.displayTitle
        info.orientation = model.setup.isLandscape ? .landscape : .portrait
        let controller = UIPrintInteractionController.shared
        controller.printInfo = info
        controller.printingItem = PaperPDF.data(PageExport.paper(of: model.page, repository: PageRepository(context: context)))
        if UIDevice.current.userInterfaceIdiom == .pad, let view = model.view {
            controller.present(from: CGRect(x: view.bounds.midX, y: view.contentOffset.y + view.adjustedContentInset.top, width: 1, height: 1), in: view, animated: true)
        } else {
            controller.present(animated: true)
        }
    }

    /// The system's sheet for a file that's kept in the document.
    static func share(_ url: URL) {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }),
              var top = scene.keyWindow?.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = top.view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
        top.present(sheet, animated: true)
    }
}
#endif
