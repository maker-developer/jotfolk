import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

// What Word's, Excel's and PowerPoint's files share: a ZIP of XML parts joined by relationships.

/// An XML file as a tree, names without their prefixes ("w:p" is "p").
final class XMLNodes: NSObject, XMLParserDelegate {
    final class Node {
        let name: String
        let attributes: [String: String]
        var children: [Node] = []
        var text = ""

        init(_ name: String, _ attributes: [String: String]) {
            self.name = name
            self.attributes = attributes
        }

        /// An attribute as written, prefix and all ("r:id", "w:val").
        subscript(key: String) -> String? { attributes[key] }
        func child(_ name: String) -> Node? { children.first { $0.name == name } }

        /// Down a way of names: `node.child("rPr", "solidFill")`.
        func child(_ first: String, _ next: String, _ more: String...) -> Node? {
            ([next] + more).reduce(child(first)) { $0?.child($1) }
        }

        func all(_ name: String) -> [Node] {
            children.flatMap { ($0.name == name ? [$0] : []) + $0.all(name) }
        }

        /// The words of a string, its runs joined, without the readings over them.
        var spoken: String {
            children.map { $0.name == "t" ? $0.text : $0.name == "r" ? $0.spoken : "" }.joined()
        }
    }

    let root = Node("", [:])
    private var open: [Node] = []

    init?(_ data: Data) {
        super.init()
        open = [root]
        let parser = XMLParser(data: data)
        parser.delegate = self
        guard parser.parse() || count > Self.most, let top = root.children.first else { return nil }
        root.children = top.children
        rootAttributes = top.attributes
    }

    /// The attributes of the file's outermost element.
    private(set) var rootAttributes: [String: String] = [:]

    /// Made to do harm, a file can go in and in until the stack gives out, or be millions of
    /// things in a few bytes. No real one comes near this: what's further in is left out, and
    /// past the most there may be, what's been read is all there is.
    private static let deepest = 256, most = 3_000_000
    private var count = 0, buried = 0

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        count += 1
        if count > Self.most { return parser.abortParsing() }
        if buried > 0 || open.count >= Self.deepest { buried += 1; return }
        let node = Node(name.split(separator: ":").last.map(String.init) ?? name, attributes)
        open.last?.children.append(node)
        open.append(node)
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { if buried == 0 { open.last?.text += string } }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) { if buried > 0 { buried -= 1 } else { open.removeLast() } }
}

/// Reads an Office file's parts by their path, following relationships.
struct OfficeFile {
    let zip: ZipReader
    let inflate: ZipReader.Inflate

    init?(_ data: Data, inflate: @escaping ZipReader.Inflate) {
        guard let zip = try? ZipReader(data: data) else { return nil }
        self.zip = zip
        self.inflate = inflate
    }

    func data(_ path: String) -> Data? {
        guard let entry = zip.files.first(where: { $0.path.lowercased() == path.lowercased() }) else { return nil }
        return try? zip.contents(of: entry, inflate: inflate)
    }

    func xml(_ path: String) -> XMLNodes? { data(path).flatMap { XMLNodes($0) } }

    struct Relation { var id: String; var type: String; var target: String; var isExternal: Bool }

    /// What a part points at, its targets as whole paths ("ppt/media/image1.png"). `type` is the
    /// last word of the relationship's ("image", "slideLayout").
    func relations(of path: String) -> [Relation] {
        let parts = path.split(separator: "/").map(String.init), folder = Array(parts.dropLast())
        let file = (folder + ["_rels", (parts.last ?? "") + ".rels"]).joined(separator: "/")
        return (xml(file)?.root.all("Relationship") ?? []).compactMap { node in
            guard let id = node["Id"], let target = node["Target"] else { return nil }
            let isExternal = node["TargetMode"] == "External"
            return Relation(id: id, type: node["Type"]?.split(separator: "/").last.map(String.init) ?? "", target: isExternal ? target : Self.whole(target, from: folder), isExternal: isExternal)
        }
    }

    private static func whole(_ target: String, from folder: [String]) -> String {
        var way = target.hasPrefix("/") ? [] : folder
        for part in target.split(separator: "/").map(String.init) where part != "." {
            if part == ".." { _ = way.popLast() } else { way.append(part) }
        }
        return way.joined(separator: "/")
    }
}

enum OfficeXML {
    static let head = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
    static let office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    static let package = "http://schemas.openxmlformats.org/package/2006"
    static let drawing = "http://schemas.openxmlformats.org/drawingml/2006/main"

    /// Text and attributes with nothing XML can't hold.
    static func escaped(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { ($0.value >= 32 && $0.value != 0xFFFE && $0.value != 0xFFFF) || $0 == "\n" || $0 == "\t" }))
            .replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func hex(_ color: UInt32) -> String { String(format: "%06X", color & 0xFFFFFF) }

    /// The file's extension for a kind of picture.
    static func pictureExtension(_ mime: String) -> String {
        switch mime.lowercased() {
        case "image/png": "png"
        case "image/gif": "gif"
        case "image/webp": "webp"
        case "image/bmp": "bmp"
        case "image/tiff": "tiff"
        case "image/svg+xml": "svg"
        default: "jpeg"
        }
    }

    static func mime(extension ext: String) -> String? {
        switch ext.lowercased() {
        case "png": "image/png"
        case "jpg", "jpeg", "jpe": "image/jpeg"
        case "gif": "image/gif"
        case "webp": "image/webp"
        case "bmp": "image/bmp"
        case "tif", "tiff": "image/tiff"
        default: nil
        }
    }
}
