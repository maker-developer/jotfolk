import Foundation

/// What a folder's front is printed with.
public enum FolderPattern: String, Codable, CaseIterable, Sendable { case dots, stripes, waves, checks, photo }

/// The mark a page wears, as it's kept in the page's icon: a sign (a Glyphfolk icon's name or an
/// emoji), the paint it was given, what its folder is printed with and whether it's a folder.
/// Written `folder/leaf#roseDots`: every part may be missing, so an icon from before (`leaf`,
/// `folder`) reads the same as always. After the `#` come only letters, each word after the paint
/// starting with a capital: a version that doesn't know one keeps it, and an older app reads a
/// paint it doesn't have and falls back to the page's own.
public struct PageMark: Equatable, Sendable {
    public var sign: String?
    /// The paint's name, when the person chose one.
    public var paint: String?
    public var isFolder: Bool
    public var pattern: FolderPattern?
    /// Words after the paint this version doesn't know, kept as they came.
    public var extras: [String] = []

    public init(sign: String? = nil, paint: String? = nil, isFolder: Bool = false, pattern: FolderPattern? = nil) {
        self.sign = sign
        self.paint = paint
        self.isFolder = isFolder
        self.pattern = pattern
    }

    public init(_ icon: String?) {
        var text = icon ?? ""
        paint = nil
        pattern = nil
        // "#" alone, or the emoji #️⃣, is a sign and not a paint.
        if let hash = text.lastIndex(of: "#"), text.index(after: hash) < text.endIndex {
            let name = text[text.index(after: hash)...]
            if name.allSatisfy({ $0.isASCII && $0.isLetter }) {
                var words: [String] = [""]
                for letter in name {
                    if letter.isUppercase { words.append(String(letter)) } else { words[words.count - 1].append(letter) }
                }
                paint = words[0].isEmpty ? nil : words[0]
                for word in words.dropFirst() {
                    if pattern == nil, let known = FolderPattern(rawValue: word.lowercased()) { pattern = known } else { extras.append(word) }
                }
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
        let print = (pattern.map { [$0.rawValue.prefix(1).uppercased() + $0.rawValue.dropFirst()] } ?? []) + extras
        if paint != nil || !print.isEmpty { text += "#" + (paint ?? "") + print.joined() }
        return text.isEmpty ? nil : text
    }
}
