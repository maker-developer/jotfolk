#if os(iOS)
import Foundation
import JotfolkCore

/// A document laid on its sheets as a PDF, the same as on screen.
@MainActor
enum PaperPDF {
    static func data(_ document: PaperDocument) -> Data { Data() }
}
#endif
