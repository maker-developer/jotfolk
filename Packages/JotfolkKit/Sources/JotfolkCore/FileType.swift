import Foundation

/// What a file holds, which decides how a page named after it is shown and exported.
public enum FileKind: String, Sendable, Hashable {
    /// Source code or a config file: one code block, with line numbers.
    case code
    /// Markdown: ordinary blocks, written back as Markdown.
    case markdown
    /// Plain text (a licence, notes, a log): one code block in plain text.
    case text
    /// A picture: an image block.
    case image
}

/// A file recognised by its name: a page called `ContentView.swift`, `index.html` or
/// `README.md` is a file of that kind.
///
/// `init(fileName:)` only knows real extensions and well-known names, so an ordinary title
/// with a dot ("Versión 2.0", "Dr. López") is never mistaken for a file. Inside a project,
/// `init(projectFileName:)` also takes any short extension (`.lock`, `.env`), because there
/// every page is a file or a folder.
public struct FileType: Sendable, Hashable {
    /// The file's name, as written.
    public let name: String
    /// Its extension in lower case, without the dot; empty for names like `Makefile`.
    public let fileExtension: String
    public let kind: FileKind
    /// How its text is colored; `nil` for Markdown and images.
    public let language: CodeLanguage?
    /// The format's name, for people: "Swift", "Swift Package", "Markdown", "PNG".
    public let label: String
    /// The language it counts as in a project's language bar: `Package.swift` is Swift, a
    /// `Makefile` is Shell, `requirements.txt` is Text.
    public let family: String
    /// The SF Symbol drawn for it, in outline.
    public let symbol: String
    /// Its color in a project's language bar: a soft, watercolor version of the color the
    /// format is known by (Swift orange, Python blue…), as 0xRRGGBB.
    public let tint: UInt32

    /// The name without its extension: "ContentView" for "ContentView.swift".
    public var baseName: String {
        fileExtension.isEmpty ? name : String(name.dropLast(fileExtension.count + 1))
    }

    /// A known file name or extension; `nil` for any other title.
    public init?(fileName: String) {
        let name = fileName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let found = Self.recognise(name) else { return nil }
        self = found
    }

    /// Inside a project: a known file, or any name with a short extension or a leading dot,
    /// read as plain text.
    public init?(projectFileName: String) {
        let name = projectFileName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let found = Self.recognise(name) {
            self = found
            return
        }
        guard !name.contains(" ") || name.hasPrefix(".") else { return nil }
        let ext = Self.extensionOf(name)
        let isDotFile = name.hasPrefix(".") && name.count > 1 && !name.dropFirst().contains(".")
        guard isDotFile || (!ext.isEmpty && ext.count <= 12 && ext.contains(where: \.isLetter)) else { return nil }
        self.init(name: name, ext: isDotFile ? "" : ext, format: Self.plainText)
    }

    private init(name: String, ext: String, format: Format) {
        self.name = name
        self.fileExtension = ext
        self.kind = format.kind
        self.language = format.language
        self.label = format.label
        self.family = format.family ?? format.label
        self.symbol = format.symbol
        self.tint = format.tint
    }

    private static func recognise(_ name: String) -> FileType? {
        guard !name.isEmpty, name.count <= 120, !name.contains("/") else { return nil }
        if let format = specialNames[name] ?? specialNames[name.lowercased()] {
            return FileType(name: name, ext: extensionOf(name), format: format)
        }
        let ext = extensionOf(name)
        // A name, then the extension: ".swift" alone or "notas .md" is not a file.
        guard !ext.isEmpty, let format = extensions[ext] else { return nil }
        let base = name.dropLast(ext.count + 1)
        guard !base.isEmpty, base.last != " " else { return nil }
        // "Capítulo 3.c" is a chapter, "main.c" a file: one-letter extensions need a code-like name.
        if ext.count == 1, base.contains(" ") { return nil }
        return FileType(name: name, ext: ext, format: format)
    }

    /// The extension, in lower case, after the last dot; empty without one or with spaces in it.
    static func extensionOf(_ name: String) -> String {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return "" }
        let ext = name[name.index(after: dot)...]
        guard !ext.isEmpty, ext.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" || $0 == "+" }) else { return "" }
        return ext.lowercased()
    }

    // MARK: - Formats

    struct Format: Sendable {
        var kind: FileKind
        var language: CodeLanguage?
        var label: String
        var symbol: String
        var tint: UInt32
        var family: String? = nil
    }

    private static func code(_ language: CodeLanguage, _ label: String, _ symbol: String = "curlybraces", _ tint: UInt32, family: String? = nil) -> Format {
        Format(kind: .code, language: language, label: label, symbol: symbol, tint: tint, family: family)
    }

    static let plainText = Format(kind: .text, language: .plain, label: "Text", symbol: "doc.plaintext", tint: 0xB8B2A6)
    private static let markdown = Format(kind: .markdown, language: nil, label: "Markdown", symbol: "doc.richtext", tint: 0x7C8EA6)
    private static func image(_ label: String) -> Format {
        Format(kind: .image, language: nil, label: label, symbol: "photo", tint: 0xD8A7B8)
    }

    // Soft versions of each format's familiar color.
    private static let swift = code(.swift, "Swift", "swift", 0xE8865C)
    private static let python = code(.python, "Python", "curlybraces", 0x6E93BF)
    private static let javascript = code(.javascript, "JavaScript", "curlybraces", 0xE3C65A)
    private static let typescript = code(.typescript, "TypeScript", "curlybraces", 0x5B8FC9)
    private static let html = code(.html, "HTML", "chevron.left.forwardslash.chevron.right", 0xE0795F)
    private static let xml = code(.html, "XML", "chevron.left.forwardslash.chevron.right", 0xC9A06E)
    private static let css = code(.css, "CSS", "paintbrush", 0x8C79B8)
    private static let json = code(.json, "JSON", "curlybraces.square", 0xA3A08A)
    private static let yaml = code(.yaml, "YAML", "list.bullet.indent", 0xC2A0A6)
    private static let toml = code(.yaml, "TOML", "list.bullet.indent", 0xB59C8C)
    private static let shell = code(.shell, "Shell", "terminal", 0x89B07A)
    private static let sql = code(.sql, "SQL", "cylinder", 0xD9A35A)
    private static let ruby = code(.ruby, "Ruby", "curlybraces", 0xC9666B)
    private static let go = code(.go, "Go", "curlybraces", 0x6BB8C9)
    private static let rust = code(.rust, "Rust", "gearshape", 0xC99A7A)
    private static let java = code(.java, "Java", "cup.and.saucer", 0xB58A5A)
    private static let kotlin = code(.kotlin, "Kotlin", "curlybraces", 0xA07ACC)
    private static let c = code(.c, "C", "curlybraces", 0x8F96A3)
    private static let cpp = code(.cpp, "C++", "curlybraces", 0xB86E8F)
    private static let objc = code(.c, "Objective-C", "curlybraces", 0x7F9FC4)
    private static let csharp = code(.csharp, "C#", "number", 0x7AAE6E)
    private static let php = code(.php, "PHP", "curlybraces", 0x8890C0)
    private static let dart = code(.java, "Dart", "curlybraces", 0x5FAFC4)
    private static let config = code(.plain, "Config", "slider.horizontal.3", 0xA8A496)
    private static let csv = Format(kind: .text, language: .plain, label: "CSV", symbol: "tablecells", tint: 0x9DB58A)

    private static let extensions: [String: Format] = {
        var map: [String: Format] = [
            "swift": swift,
            "py": python, "pyw": python, "pyi": python,
            "js": javascript, "mjs": javascript, "cjs": javascript, "jsx": javascript,
            "ts": typescript, "tsx": typescript, "mts": typescript,
            "html": html, "htm": html, "vue": html, "svelte": html,
            "xml": xml, "plist": xml, "svg": xml, "storyboard": xml, "xib": xml, "entitlements": xml, "xcprivacy": xml,
            "css": css, "scss": css, "sass": css, "less": css,
            "json": json, "jsonc": json, "geojson": json, "ipynb": json, "xcstrings": json, "resolved": json,
            "yaml": yaml, "yml": yaml,
            "toml": toml,
            "sh": shell, "bash": shell, "zsh": shell, "fish": shell, "command": shell, "ps1": shell, "bat": shell, "env": shell,
            "sql": sql,
            "rb": ruby, "rake": ruby, "gemspec": ruby, "erb": ruby,
            "go": go,
            "rs": rust,
            "java": java, "groovy": java, "gradle": java, "scala": java,
            "kt": kotlin, "kts": kotlin,
            "c": c, "h": c,
            "cpp": cpp, "cc": cpp, "cxx": cpp, "hpp": cpp, "hh": cpp,
            "m": objc, "mm": objc,
            "cs": csharp,
            "php": php,
            "dart": dart,
            "ini": config, "cfg": config, "conf": config, "xcconfig": config, "properties": config, "editorconfig": config,
            "csv": csv, "tsv": csv,
            "md": markdown, "markdown": markdown, "mdx": markdown,
            "txt": plainText, "text": plainText, "log": plainText, "rst": plainText, "tex": plainText, "strings": plainText,
        ]
        for ext in ["png", "jpg", "jpeg", "gif", "heic", "heif", "webp", "bmp", "tif", "tiff", "ico"] {
            map[ext] = image(ext == "jpg" ? "JPEG" : ext.uppercased())
        }
        // Languages that color well enough with a cousin's rules.
        map["lua"] = code(.ruby, "Lua", "curlybraces", 0x7C86C4)
        map["r"] = code(.python, "R", "chart.xyaxis.line", 0x6F9FD0)
        map["ex"] = code(.ruby, "Elixir", "curlybraces", 0x9A7AB8)
        map["exs"] = map["ex"]
        map["pl"] = code(.shell, "Perl", "curlybraces", 0x8AA0B8)
        map["graphql"] = code(.plain, "GraphQL", "point.3.connected.trianglepath.dotted", 0xD07AA8)
        map["gql"] = map["graphql"]
        map["proto"] = code(.plain, "Protocol Buffers", "curlybraces", 0x9FA3B0)
        map["tf"] = code(.plain, "Terraform", "curlybraces", 0x8D7FC0)
        return map
    }()

    /// Files known by their whole name, extension or not.
    private static let specialNames: [String: Format] = [
        "Package.swift": code(.swift, "Swift Package", "shippingbox", 0xE8865C, family: "Swift"),
        "Makefile": code(.shell, "Makefile", "hammer", 0x89B07A, family: "Shell"),
        "makefile": code(.shell, "Makefile", "hammer", 0x89B07A, family: "Shell"),
        "Dockerfile": code(.shell, "Dockerfile", "shippingbox", 0x89B07A, family: "Shell"),
        "Procfile": code(.shell, "Procfile", "terminal", 0x89B07A, family: "Shell"),
        "Gemfile": code(.ruby, "Gemfile", "shippingbox", 0xC9666B, family: "Ruby"),
        "Podfile": code(.ruby, "Podfile", "shippingbox", 0xC9666B, family: "Ruby"),
        "Brewfile": code(.ruby, "Brewfile", "shippingbox", 0xC9666B, family: "Ruby"),
        "Package.resolved": code(.json, "Package.resolved", "lock", 0xA3A08A, family: "JSON"),
        "package.json": code(.json, "npm", "shippingbox", 0xA3A08A, family: "JSON"),
        "requirements.txt": Format(kind: .text, language: .plain, label: "pip", symbol: "shippingbox", tint: 0xB8B2A6, family: "Text"),
        ".gitignore": Format(kind: .text, language: .plain, label: "Git", symbol: "eye.slash", tint: 0xB8B2A6, family: "Text"),
        ".gitattributes": Format(kind: .text, language: .plain, label: "Git", symbol: "slider.horizontal.3", tint: 0xB8B2A6, family: "Text"),
        ".env": code(.shell, "Environment", "key", 0x89B07A, family: "Shell"),
        "LICENSE": Format(kind: .text, language: .plain, label: "License", symbol: "checkmark.seal", tint: 0xB8B2A6, family: "Text"),
        "LICENCE": Format(kind: .text, language: .plain, label: "License", symbol: "checkmark.seal", tint: 0xB8B2A6, family: "Text"),
        "README": Format(kind: .markdown, language: nil, label: "Markdown", symbol: "doc.richtext", tint: 0x7C8EA6),
    ]
}

// MARK: - Paths

/// Paths inside a project: "Sources/ContentView.swift", with "/" between folders.
public enum ProjectPath {
    /// The path's parts, without empty ones, "." or a leading "/"; `nil` when it climbs out
    /// with "..".
    public static func components(_ path: String) -> [String]? {
        let parts = path
            .replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0 != "." }
        guard !parts.contains("..") else { return nil }
        return parts
    }

    /// A name that is safe as a file or folder name on every system.
    public static func safeName(_ name: String, fallback: String = "Untitled") -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        let cleaned = name.unicodeScalars.map { forbidden.contains($0) ? "-" : String($0) }.joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return cleaned.isEmpty ? fallback : String(cleaned.prefix(120))
    }
}
