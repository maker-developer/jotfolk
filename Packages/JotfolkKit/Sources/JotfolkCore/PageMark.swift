import Foundation

/// The mark a page wears, as it's kept in the page's icon: a sign (a Glyphfolk icon's name or an
/// emoji), the paint it was given and whether it's a folder. Written `folder/leaf#rose`: every
/// part may be missing, so an icon from before (`leaf`, `folder`) reads the same as always.
public struct PageMark: Equatable, Sendable {
    public var sign: String?
    /// The paint's name, when the person chose one.
    public var paint: String?
    public var isFolder: Bool

    public init(sign: String? = nil, paint: String? = nil, isFolder: Bool = false) {
        self.sign = sign
        self.paint = paint
        self.isFolder = isFolder
    }

    public init(_ icon: String?) {
        var text = icon ?? ""
        paint = nil
        // "#" alone, or the emoji #️⃣, is a sign and not a paint.
        if let hash = text.lastIndex(of: "#"), text.index(after: hash) < text.endIndex {
            let name = text[text.index(after: hash)...]
            if name.allSatisfy({ $0.isASCII && $0.isLetter }) {
                paint = String(name)
                text = String(text[..<hash])
            }
        }
        if text == "folder" {
            isFolder = true
            text = ""
        } else if text.hasPrefix("folder/") {
            isFolder = true
            text = String(text.dropFirst("folder/".count))
        } else {
            isFolder = false
        }
        sign = text.isEmpty ? nil : text
    }

    /// As it's kept, or `nil` when nothing was chosen.
    public var icon: String? {
        var text = isFolder ? (sign.map { "folder/\($0)" } ?? "folder") : (sign ?? "")
        if let paint { text += "#\(paint)" }
        return text.isEmpty ? nil : text
    }
}
