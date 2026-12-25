#if os(iOS)
import UIKit

/// The system's text engine, made ready before anything is drawn.
///
/// It sets itself up the first time it's used, holding a lock of its own, and in doing so it tells
/// SwiftUI, which has another. If that first time is a slide drawn away from the main thread while
/// the main one draws words, each waits for the other: the app never opens, and the system closes it.
/// Used once here, alone and on the main thread, there's nothing left to wait for.
@MainActor
enum TextEngine {
    static func prepare() {
        let words = NSAttributedString(string: "Aa 1", attributes: [.font: UIFont.systemFont(ofSize: UIFont.labelFontSize), .paragraphStyle: NSParagraphStyle.default])
        let room = CGSize(width: 200, height: 200)
        let storage = NSTextStorage(attributedString: words), lines = NSLayoutManager(), container = NSTextContainer(size: room)
        lines.addTextContainer(container)
        storage.addLayoutManager(lines)
        lines.ensureLayout(for: container)
        _ = words.boundingRect(with: room, options: [.usesLineFragmentOrigin], context: nil)
    }
}
#endif
