import Foundation

/// A web page read the way a reader app reads it: its title and site, and its main text as
/// headings, paragraphs, lists, quotes, code and tables, without menus, scripts, banners or ads.
public struct WebArticle: Equatable, Sendable {
    public enum Element: Equatable, Sendable {
        case heading(level: Int, text: String)
        case paragraph(String)
        case bullet(String)
        case numbered(String)
        case quote(String)
        case code(String)
        case table([[String]])

        var characterCount: Int {
            switch self {
            case .heading(_, let text), .paragraph(let text), .bullet(let text), .numbered(let text), .quote(let text), .code(let text):
                text.count
            case .table(let rows):
                rows.reduce(0) { $0 + $1.reduce(0) { $0 + $1.count } }
            }
        }
    }

    /// Where the page ended up, after redirects.
    public var url: URL
    public var title: String
    /// The site's own name ("El País"), or nil when the page gave none.
    public var site: String?
    /// The page's description of itself, from its metadata.
    public var summary: String?
    public var byline: String?
    public var published: String?
    public var language: String?
    public var elements: [Element]

    public init(url: URL, title: String, site: String? = nil, summary: String? = nil, byline: String? = nil,
                published: String? = nil, language: String? = nil, elements: [Element]) {
        self.url = url
        self.title = title
        self.site = site
        self.summary = summary
        self.byline = byline
        self.published = published
        self.language = language
        self.elements = elements
    }

    /// The host without `www.`.
    public var host: String {
        let host = url.host() ?? url.absoluteString
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// The site's name, or its host.
    public var siteName: String { site ?? host }

    public var characterCount: Int { elements.reduce(0) { $0 + $1.characterCount } }

    /// Little text came through: the page is built by scripts, behind a login, or mostly media.
    public var isThin: Bool { characterCount < 280 }

    // MARK: - As text

    /// The whole text as Markdown, for reading.
    public func markdown() -> String {
        chunks().joined()
    }

    /// The text in parts of about `size` characters, cut between elements, for reading a long
    /// page a part at a time.
    public func parts(size: Int = 12_000) -> [String] {
        var parts: [String] = []
        var current = ""
        for chunk in chunks() {
            if !current.isEmpty, current.count + chunk.count > size {
                parts.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
                current = ""
            }
            if chunk.count > size {
                // One element longer than a part (a long code listing): cut it by characters.
                var rest = Substring(chunk)
                while rest.count > size {
                    parts.append(String(rest.prefix(size)))
                    rest = rest.dropFirst(size)
                }
                current = String(rest)
            } else {
                current += chunk
            }
        }
        let last = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !last.isEmpty || parts.isEmpty { parts.append(last) }
        return parts
    }

    /// What it says about a question, in its own order: a long page in little. Its beginning comes too,
    /// which is where a page says what it's about. Nothing, when it isn't about that at all.
    public func passages(about question: String, limit: Int = 1_600) -> String {
        func words(_ text: String) -> [String] { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.map(String.init) }
        let wanted = Set(words(question).filter { $0.count > 3 || Int($0) != nil })
        let chunks = chunks().map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(900)) }
        let scores = chunks.map { chunk -> Int in
            let said = Set(words(chunk))
            // A plural or another ending is the same word.
            let hits = wanted.filter { one in said.contains { $0 == one || (one.count > 4 && $0.hasPrefix(one.prefix(one.count - 1))) } }.count
            return hits * 10 + (hits > 0 && chunk.contains(where: \.isNumber) ? 3 : 0)
        }
        guard let best = scores.max(), best > 0 else { return "" }
        func isHeading(_ index: Int) -> Bool { chunks[index].hasPrefix("##") }
        /// Two loose words tell nothing by themselves; a price does.
        func tells(_ index: Int) -> Bool { !isHeading(index) && (chunks[index].count > 30 || chunks[index].contains(where: \.isNumber)) }
        let first = chunks.indices.first(where: tells)
        var picked: Set<Int> = [], room = limit
        for index in ([first].compactMap { $0 } + chunks.indices.sorted { (scores[$0], $1) > (scores[$1], $0) }) where !picked.contains(index) && tells(index) && (scores[index] > 0 || index == first) {
            // It goes with what it's under.
            let title = index > 0 && isHeading(index - 1) ? index - 1 : index
            let size = (title...index).reduce(0) { $0 + chunks[$1].count + 1 }
            guard size <= room else { continue }
            picked.formUnion(title...index)
            room -= size
        }
        return picked.sorted().map { chunks[$0] }.joined(separator: "\n")
    }

    /// Each element as Markdown, with the space that follows it.
    private func chunks() -> [String] {
        var chunks: [String] = []
        var number = 0
        for (index, element) in elements.enumerated() {
            let next = index + 1 < elements.count ? elements[index + 1] : nil
            let continuesList: Bool = switch (element, next) {
            case (.bullet, .bullet?), (.numbered, .numbered?): true
            default: false
            }
            let end = continuesList ? "\n" : "\n\n"
            switch element {
            case .heading(let level, let text):
                chunks.append((level <= 2 ? "## " : "### ") + text + "\n\n")
            case .paragraph(let text):
                chunks.append(text + "\n\n")
            case .bullet(let text):
                chunks.append("- " + text + end)
            case .numbered(let text):
                number += 1
                chunks.append("\(number). " + text + end)
            case .quote(let text):
                chunks.append("> " + text + "\n\n")
            case .code(let text):
                chunks.append("```\n" + text + "\n```\n\n")
            case .table(let rows):
                chunks.append(Self.markdownTable(rows) + "\n\n")
            }
            if !continuesList { number = 0 }
        }
        return chunks
    }

    /// Rows as a Markdown table, the first row the header, every row as wide as the widest.
    static func markdownTable(_ rows: [[String]]) -> String {
        let width = rows.map(\.count).max() ?? 0
        func line(_ cells: [String]) -> String {
            let padded = cells + Array(repeating: "", count: max(0, width - cells.count))
            return "| " + padded.map { $0.replacingOccurrences(of: "|", with: "/") }.joined(separator: " | ") + " |"
        }
        guard let header = rows.first else { return "" }
        var lines = [line(header), "|" + Array(repeating: "---", count: width).joined(separator: "|") + "|"]
        lines += rows.dropFirst().map(line)
        return lines.joined(separator: "\n")
    }

    // MARK: - As blocks

    /// The elements as the assistant's block specs, up to `limit` of them, faithfully: the
    /// page's own words, never retyped.
    public func blockSpecs(limit: Int = 190) -> (specs: [JSONValue], truncated: Bool) {
        var specs: [JSONValue] = []
        for element in elements {
            guard specs.count < limit else { return (specs, true) }
            switch element {
            case .heading(let level, let text):
                specs.append(["type": .string(level <= 2 ? "heading2" : "heading3"), "text": .string(text)])
            case .paragraph(let text):
                specs.append(["type": "paragraph", "text": .string(text)])
            case .bullet(let text):
                specs.append(["type": "bulleted", "text": .string(text)])
            case .numbered(let text):
                specs.append(["type": "numbered", "text": .string(text)])
            case .quote(let text):
                specs.append(["type": "quote", "text": .string(text)])
            case .code(let text):
                specs.append(["type": "code", "text": .string(text)])
            case .table(let rows):
                specs.append(["type": "table", "text": .string(Self.markdownTable(rows))])
            }
        }
        return (specs, false)
    }
}

/// Reads web pages into `WebArticle`s, without a browser: only the page's own HTML.
public enum WebReader {
    // MARK: - Decoding

    /// The page's text, in the encoding the server or the page declares, else UTF-8, else
    /// Windows Latin-1 (which never fails).
    public static func decode(_ data: Data, contentType: String?) -> String {
        let declared = contentType.flatMap(charset(inContentType:)) ?? declaredCharset(in: data)
        if let declared, let encoding = encoding(named: declared), let text = String(data: data, encoding: encoding) {
            return text
        }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) ?? String(decoding: data, as: UTF8.self)
    }

    static func charset(inContentType contentType: String) -> String? {
        guard let range = contentType.range(of: "charset=", options: .caseInsensitive) else { return nil }
        let value = contentType[range.upperBound...].prefix { $0 != ";" && $0 != " " }
        let trimmed = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        return trimmed.isEmpty ? nil : trimmed
    }

    /// The charset a page names in its first bytes: `<meta charset>` or its http-equiv form.
    static func declaredCharset(in data: Data) -> String? {
        let head = String(decoding: data.prefix(4096), as: UTF8.self)
        guard let match = firstMatch(#"<meta[^>]+charset\s*=\s*["']?([A-Za-z0-9_\-:.]+)"#, in: head) else { return nil }
        return match
    }

    static func encoding(named name: String) -> String.Encoding? {
        let cfEncoding = CFStringConvertIANACharSetNameToEncoding(name as CFString)
        guard cfEncoding != kCFStringEncodingInvalidId else { return nil }
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEncoding))
    }

    // MARK: - Reading

    /// The page's article: metadata from its head, text from its main region.
    public static func article(html source: String, url: URL) -> WebArticle {
        // Enough for any article; a page larger than this is mostly scripts and data.
        let html = source.count > 3_000_000 ? String(source.prefix(3_000_000)) : source
        let meta = metadata(in: html)
        let cleaned = removingNoise(from: html)
        let body = region(named: "body", in: cleaned) ?? cleaned
        let main = mainRegion(in: body)
        var elements = Self.elements(in: main ?? body)
        // Many paragraphs and almost no text: something that looked like noise held the article.
        if elements.reduce(0, { $0 + $1.characterCount }) < 400, paragraphCount(main ?? body) >= 5 {
            elements = Self.elements(in: main ?? body, skipsNoise: false)
        }
        // A main region that holds almost nothing (a teaser): the whole body says more.
        if main != nil, elements.reduce(0, { $0 + $1.characterCount }) < 400 {
            let whole = Self.elements(in: body)
            if whole.reduce(0, { $0 + $1.characterCount }) > 2 * max(1, elements.reduce(0, { $0 + $1.characterCount })) {
                elements = whole
            }
        }
        let title = pageTitle(meta: meta, url: url)
        elements = tidy(elements, title: title, site: meta.site)
        return WebArticle(
            url: url,
            title: title,
            site: meta.site,
            summary: meta.description,
            byline: meta.author,
            published: meta.published,
            language: meta.language,
            elements: elements
        )
    }

    /// A text or Markdown file as an article: paragraphs where blank lines are, headings
    /// where `#` lines are.
    public static func article(text: String, url: URL) -> WebArticle {
        var elements: [WebArticle.Element] = []
        var paragraph: [String] = []
        func flush() {
            let joined = paragraph.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            if !joined.isEmpty { elements.append(.paragraph(joined)) }
            paragraph = []
        }
        for rawLine in text.prefix(400_000).components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { flush(); continue }
            if line.hasPrefix("#") {
                flush()
                let level = line.prefix { $0 == "#" }.count
                let words = line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
                if !words.isEmpty { elements.append(.heading(level: level, text: words)) }
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                flush()
                elements.append(.bullet(String(line.dropFirst(2))))
            } else {
                paragraph.append(line)
            }
        }
        flush()
        let name = url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
        var title = name.isEmpty ? (url.host() ?? url.absoluteString) : name
        if case .heading(_, let first) = elements.first {
            title = first
            elements.removeFirst()
        }
        return WebArticle(url: url, title: title, elements: elements)
    }

    // MARK: - Metadata

    struct Metadata {
        var title: String?
        var ogTitle: String?
        var site: String?
        var description: String?
        var author: String?
        var published: String?
        var language: String?
    }

    static func metadata(in html: String) -> Metadata {
        var meta = Metadata()
        let headEnd = html.range(of: "</head>", options: .caseInsensitive)?.lowerBound ?? html.index(html.startIndex, offsetBy: min(html.count, 200_000))
        let head = String(html[..<headEnd])
        if let title = firstMatch(#"<title[^>]*>([\s\S]*?)</title>"#, in: head) {
            meta.title = clean(title)
        }
        meta.language = firstMatch(#"<html[^>]*\blang\s*=\s*["']?([A-Za-z\-]+)"#, in: html)
        for tag in matches(#"<meta\s[^>]*>"#, in: head) {
            let attributes = Self.attributes(of: tag)
            guard let content = attributes["content"].map(clean), !content.isEmpty else { continue }
            let key = (attributes["property"] ?? attributes["name"] ?? attributes["itemprop"] ?? "").lowercased()
            switch key {
            case "og:title", "twitter:title": if meta.ogTitle == nil { meta.ogTitle = content }
            case "og:site_name", "application-name": if meta.site == nil { meta.site = content }
            case "description", "og:description", "twitter:description": if meta.description == nil { meta.description = content }
            case "author", "article:author", "byl":
                if meta.author == nil, !content.hasPrefix("http") { meta.author = content }
            case "article:published_time", "datepublished", "date", "pubdate":
                if meta.published == nil { meta.published = content }
            default: break
            }
        }
        return meta
    }

    /// The page's own title: its social title, else its `<title>` without the site's name
    /// after a separator.
    static func pageTitle(meta: Metadata, url: URL) -> String {
        let host = url.host() ?? url.absoluteString
        if let og = meta.ogTitle, !og.isEmpty { return withoutSiteName(og, site: meta.site, host: host) }
        if let title = meta.title, !title.isEmpty { return withoutSiteName(title, site: meta.site, host: host) }
        return host
    }

    /// "Diabetes | OMS", "RCP - Wikipedia, la enciclopedia libre": the title without the site's
    /// name after its last separator, when that part names the site.
    static func withoutSiteName(_ title: String, site: String?, host: String) -> String {
        let separators = [" | ", " – ", " — ", " - ", " · ", " :: ", " « "]
        guard let cut = separators.compactMap({ title.range(of: $0, options: .backwards) }).max(by: { $0.lowerBound < $1.lowerBound }) else { return title }
        let head = String(title[..<cut.lowerBound]).trimmingCharacters(in: .whitespaces)
        let tail = fold(String(title[cut.upperBound...])).replacingOccurrences(of: " ", with: "")
        guard head.count >= 3, !tail.isEmpty else { return title }
        let generic: Set<String> = ["www", "com", "org", "net", "gov", "edu", "info", "html"]
        let labels = host.lowercased().split(separator: ".").map(String.init).filter { $0.count >= 3 && !generic.contains($0) }
        let names = labels + [site.map(fold)?.replacingOccurrences(of: " ", with: "")].compactMap { $0 }
        return names.contains(where: { !$0.isEmpty && (tail.contains($0) || $0.contains(tail)) }) ? head : title
    }

    /// A tag's attributes by lowercased name.
    static func attributes(of tag: String) -> [String: String] {
        var result: [String: String] = [:]
        let pattern = #"([A-Za-z_:][A-Za-z0-9_:.\-]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return result }
        let string = tag as NSString
        for match in regex.matches(in: tag, range: NSRange(location: 0, length: string.length)) {
            let name = string.substring(with: match.range(at: 1)).lowercased()
            for group in 2...4 where match.range(at: group).location != NSNotFound {
                result[name] = string.substring(with: match.range(at: group))
                break
            }
        }
        // Bare attributes that matter: hidden.
        if tag.range(of: #"\shidden(\s|>|/|$)"#, options: [.regularExpression, .caseInsensitive]) != nil { result["hidden"] = "" }
        return result
    }

    // MARK: - Regions

    /// The page without comments, scripts, styles, embedded media and the site's navigation.
    static func removingNoise(from html: String) -> String {
        var text = html
        let noisy = "script|style|noscript|svg|template|iframe|canvas|select|button|object|embed|math|video|audio|picture|nav|footer|aside"
        let attributes = #"(?:[^>"']|"[^"]*"|'[^']*')*"#
        let patterns = [
            #"<!--[\s\S]*?-->"#,
            // Self-closed first (`<button … />`): otherwise one would run to the next closing tag
            // of its kind and take the whole page with it.
            "<(\(noisy))\\b\(attributes)/\\s*>",
            "<(script|style|noscript|svg|template|iframe|canvas|select|button|object|embed|math|video|audio|picture)\\b\(attributes)>[\\s\\S]*?</\\1\\s*>",
            "<(nav|footer|aside)\\b\(attributes)>[\\s\\S]*?</\\1\\s*>",
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            text = regex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: " ")
        }
        return text
    }

    /// The inside of the first `<name>` element, nested ones counted.
    static func region(named name: String, in html: String) -> String? {
        regions(named: name, in: html).first
    }

    /// The inside of every top-level `<name>` element.
    static func regions(named name: String, in html: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: "<(/?)\(name)\\b[^>]*>", options: [.caseInsensitive]) else { return [] }
        let string = html as NSString
        var found: [String] = []
        var depth = 0
        var start = 0
        for match in regex.matches(in: html, range: NSRange(location: 0, length: string.length)) {
            let isClosing = match.range(at: 1).length > 0
            if !isClosing {
                if depth == 0 { start = match.range.location + match.range.length }
                depth += 1
            } else if depth > 0 {
                depth -= 1
                if depth == 0 {
                    found.append(string.substring(with: NSRange(location: start, length: match.range.location - start)))
                }
            }
        }
        // An element left open runs to the end.
        if depth > 0 { found.append(string.substring(from: start)) }
        return found
    }

    /// The article, else the main region, else whatever says role="main".
    static func mainRegion(in html: String) -> String? {
        let articles = regions(named: "article", in: html)
        if !articles.isEmpty {
            // On a page of many articles, the one with the most paragraphs.
            return articles.max { paragraphCount($0) < paragraphCount($1) }
        }
        if let main = region(named: "main", in: html) { return main }
        let string = html as NSString
        if let regex = try? NSRegularExpression(pattern: #"<([a-zA-Z]+)\b[^>]*\brole\s*=\s*["']main["'][^>]*>"#, options: [.caseInsensitive]),
           let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: string.length)) {
            let tag = string.substring(with: match.range(at: 1))
            let rest = string.substring(from: match.range.location)
            return region(named: tag, in: rest)
        }
        return nil
    }

    static func paragraphCount(_ html: String) -> Int {
        (try? NSRegularExpression(pattern: "<p\\b", options: [.caseInsensitive]))?
            .numberOfMatches(in: html, range: NSRange(location: 0, length: (html as NSString).length)) ?? 0
    }

    // MARK: - Elements

    /// Words in a class or id that mark what isn't the article: banners, sharing, comments, ads.
    static let noiseWords: Set<String> = [
        "cookie", "cookies", "consent", "gdpr", "newsletter", "subscribe", "subscription", "share", "sharing",
        "social", "related", "recommended", "recommendations", "comment", "comments", "advert", "advertisement",
        "ad", "ads", "promo", "sponsor", "sponsored", "banner", "popup", "modal", "breadcrumb", "breadcrumbs",
        "sidebar", "skip", "sr", "visually", "screen", "menu", "navbar", "nav", "toolbar", "signup", "paywall",
        "outbrain", "taboola", "editsection", "navbox", "noprint", "catlinks", "printfooter", "toc", "ambox",
        "references", "reflist", "metadata", "mw", "jump",
    ]

    /// Tags whose whole content goes when they are marked as noise.
    static let skippableTags: Set<String> = ["div", "section", "ul", "ol", "aside", "table", "sup", "span", "figure", "header", "form", "dialog", "details"]

    static let noiseRoles: Set<String> = ["navigation", "banner", "contentinfo", "complementary", "dialog", "alertdialog", "search", "menu", "menubar", "toolbar"]

    static func isNoise(_ attributes: [String: String], tag: String = "div") -> Bool {
        if attributes["hidden"] != nil || attributes["aria-hidden"]?.lowercased() == "true" { return true }
        if let role = attributes["role"]?.lowercased(), noiseRoles.contains(role) { return true }
        let names = ((attributes["class"] ?? "") + " " + (attributes["id"] ?? "")).lowercased()
        let words = names.split { !$0.isLetter && !$0.isNumber }
        // "mw" alone is Wikipedia's prefix for everything: noise only with another word.
        let marked = words.filter { noiseWords.contains(String($0)) && $0 != "mw" }
        // A footnote marker ("[3]") is noise; a reference page is not.
        if tag == "sup", words.contains("reference") { return true }
        return !marked.isEmpty
    }

    static let blockTags: Set<String> = [
        "p", "div", "section", "article", "header", "figure", "figcaption", "dl", "dt", "dd", "address", "center",
        "details", "summary", "main", "form", "fieldset", "legend", "caption",
    ]

    /// The region's text as elements, in order.
    static func elements(in html: String, skipsNoise: Bool = true) -> [WebArticle.Element] {
        guard let regex = try? NSRegularExpression(pattern: #"<(/?)([a-zA-Z][a-zA-Z0-9\-]*)((?:[^>"']|"[^"]*"|'[^']*')*)>"#) else { return [] }
        let string = html as NSString
        var elements: [WebArticle.Element] = []

        var buffer = ""
        var heading: Int?
        var lists: [Bool] = []          // true: ordered
        var itemDepth = 0
        var quoteDepth = 0
        var pre: String?
        var table: [[String]]?
        var tableDepth = 0
        var row: [String]?
        var cell: String?
        var skipTag: String?
        var skipCount = 0

        func make(_ text: String) -> WebArticle.Element {
            if let heading { return .heading(level: heading, text: text) }
            if itemDepth > 0 { return lists.last == true ? .numbered(text) : .bullet(text) }
            if quoteDepth > 0 { return .quote(text) }
            return .paragraph(text)
        }
        func flush() {
            let text = tidyText(buffer)
            buffer = ""
            guard !text.isEmpty else { return }
            elements.append(make(text))
        }
        func appendText(_ text: String) {
            if pre != nil { pre! += text } else if cell != nil { cell! += text } else { buffer += text }
        }
        func finishRow() {
            if let finished = row, finished.contains(where: { !$0.isEmpty }) { table?.append(finished) }
            row = nil
        }
        func finishCell() {
            if let text = cell { row?.append(tidyText(text).replacingOccurrences(of: "\n", with: " ")) }
            cell = nil
        }

        var location = 0
        for match in regex.matches(in: html, range: NSRange(location: 0, length: string.length)) {
            // The text before the tag.
            if match.range.location > location, skipTag == nil {
                appendText(decodeEntities(string.substring(with: NSRange(location: location, length: match.range.location - location))))
            }
            location = match.range.location + match.range.length
            let isClosing = match.range(at: 1).length > 0
            let name = string.substring(with: match.range(at: 2)).lowercased()
            let rawAttributes = string.substring(with: match.range(at: 3))

            // Inside something marked as noise: only count its own tag to find where it ends.
            if let skipping = skipTag {
                if name == skipping, !rawAttributes.hasSuffix("/") {
                    skipCount += isClosing ? -1 : 1
                    if skipCount <= 0 { skipTag = nil }
                }
                continue
            }
            if !isClosing, skippableTags.contains(name), !rawAttributes.hasSuffix("/"),
               skipsNoise, rawAttributes.count > 3, isNoise(attributes(of: "<x " + rawAttributes + ">"), tag: name) {
                skipTag = name
                skipCount = 1
                continue
            }
            // Inside a listing, everything is text, its line breaks kept.
            if pre != nil {
                if name == "pre", isClosing {
                    let code = pre!.trimmingCharacters(in: .newlines)
                    if !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { elements.append(.code(code)) }
                    pre = nil
                } else if name == "br" {
                    pre! += "\n"
                }
                continue
            }
            // Inside a table: rows and cells; anything else only spaces the words.
            if table != nil {
                switch (name, isClosing) {
                case ("table", false):
                    tableDepth += 1
                case ("table", true):
                    tableDepth -= 1
                    if tableDepth == 0 {
                        finishCell()
                        finishRow()
                        let rows = table ?? []
                        table = nil
                        let width = rows.map(\.count).max() ?? 0
                        let longest = rows.flatMap { $0 }.map(\.count).max() ?? 0
                        if rows.count >= 2, width >= 2, width <= 12, longest <= 400 {
                            elements.append(.table(rows))
                        } else {
                            // A layout table, or a single row: its words as paragraphs.
                            for cells in rows {
                                let text = cells.filter { !$0.isEmpty }.joined(separator: " · ")
                                if !text.isEmpty { elements.append(.paragraph(text)) }
                            }
                        }
                    }
                case ("tr", false) where tableDepth == 1:
                    finishCell()
                    finishRow()
                    row = []
                case ("tr", true) where tableDepth == 1:
                    finishCell()
                    finishRow()
                case ("td", false) where tableDepth == 1, ("th", false) where tableDepth == 1:
                    finishCell()
                    if row == nil { row = [] }
                    cell = ""
                case ("td", true) where tableDepth == 1, ("th", true) where tableDepth == 1:
                    finishCell()
                default:
                    if cell != nil, blockTags.contains(name) || name == "br" || name == "li" { cell! += " " }
                }
                continue
            }
            switch name {
            case "h1", "h2", "h3", "h4", "h5", "h6":
                flush()
                heading = isClosing ? nil : Int(name.dropFirst()) ?? 2
            case "ul", "ol":
                flush()
                if isClosing { if !lists.isEmpty { lists.removeLast() } } else { lists.append(name == "ol") }
            case "li":
                flush()
                itemDepth = max(0, itemDepth + (isClosing ? -1 : 1))
            case "blockquote":
                flush()
                quoteDepth = max(0, quoteDepth + (isClosing ? -1 : 1))
            case "pre":
                if !isClosing {
                    flush()
                    pre = ""
                }
            case "table":
                if !isClosing {
                    flush()
                    table = []
                    tableDepth = 1
                }
            case "br":
                buffer += "\n"
            case "hr":
                flush()
            case _ where blockTags.contains(name):
                flush()
            case "img":
                break
            default:
                // Inline tags: words on either side stay apart where the page put a space.
                break
            }
        }
        if location < string.length, skipTag == nil, pre == nil {
            buffer += decodeEntities(string.substring(from: location))
        }
        flush()
        return elements
    }

    /// Whitespace as a reader sees it: runs become one space, line breaks the page asked for stay.
    static func tidyText(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n").map { line in
            line.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// Words that are only the page's furniture, in English and Spanish.
    static let furniture: Set<String> = [
        "advertisement", "publicidad", "anuncio", "share", "compartir", "read more", "leer mas", "leer más",
        "skip to content", "saltar al contenido", "ir al contenido", "menu", "menú", "cookies", "close", "cerrar",
        "subscribe", "suscríbete", "suscribete", "sign in", "iniciar sesión", "log in", "back to top", "volver arriba",
    ]

    /// Without the title repeated as a heading, the site's name alone, furniture or repeats.
    static func tidy(_ elements: [WebArticle.Element], title: String, site: String?) -> [WebArticle.Element] {
        let foldedTitle = fold(title)
        let foldedSite = site.map(fold)
        var result: [WebArticle.Element] = []
        var droppedTitle = false
        var total = 0
        for element in elements {
            let text: String? = switch element {
            case .heading(_, let text), .paragraph(let text), .bullet(let text), .numbered(let text), .quote(let text): text
            default: nil
            }
            if let text {
                let folded = fold(text)
                if !droppedTitle, case .heading = element, folded == foldedTitle || (foldedTitle.hasPrefix(folded) && folded.count > 12) {
                    droppedTitle = true
                    continue
                }
                if folded.count < 2 || furniture.contains(folded) || folded == foldedSite { continue }
            }
            if element == result.last { continue }
            total += element.characterCount
            // A whole book of a page is cut where a reader would stop.
            if total > 150_000 { break }
            result.append(element)
        }
        // Headings left with nothing after them at the end.
        while let last = result.last, case .heading = last { result.removeLast() }
        return result
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    }

    /// Text from the head: entities decoded, tags dropped, whitespace tidied.
    static func clean(_ text: String) -> String {
        let withoutTags = text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        return tidyText(decodeEntities(withoutTags)).replacingOccurrences(of: "\n", with: " ")
    }

    // MARK: - Entities

    static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "ensp": " ", "emsp": " ", "thinsp": " ",
        "ndash": "–", "mdash": "—", "hellip": "…", "lsquo": "‘", "rsquo": "’", "sbquo": "‚", "ldquo": "“", "rdquo": "”",
        "bdquo": "„", "laquo": "«", "raquo": "»", "bull": "•", "middot": "·", "copy": "©", "reg": "®", "trade": "™",
        "deg": "°", "plusmn": "±", "times": "×", "divide": "÷", "euro": "€", "pound": "£", "yen": "¥", "cent": "¢",
        "sect": "§", "para": "¶", "iexcl": "¡", "iquest": "¿", "shy": "", "zwnj": "", "zwj": "", "lrm": "", "rlm": "",
        "aacute": "á", "eacute": "é", "iacute": "í", "oacute": "ó", "uacute": "ú", "Aacute": "Á", "Eacute": "É",
        "Iacute": "Í", "Oacute": "Ó", "Uacute": "Ú", "ntilde": "ñ", "Ntilde": "Ñ", "uuml": "ü", "Uuml": "Ü",
        "auml": "ä", "ouml": "ö", "Auml": "Ä", "Ouml": "Ö", "euml": "ë", "iuml": "ï", "agrave": "à", "egrave": "è",
        "igrave": "ì", "ograve": "ò", "ugrave": "ù", "Agrave": "À", "Egrave": "È", "acirc": "â", "ecirc": "ê",
        "icirc": "î", "ocirc": "ô", "ucirc": "û", "ccedil": "ç", "Ccedil": "Ç", "atilde": "ã", "otilde": "õ",
        "aring": "å", "szlig": "ß", "oslash": "ø", "aelig": "æ", "frac12": "½", "frac14": "¼", "frac34": "¾",
        "sup1": "¹", "sup2": "²", "sup3": "³", "micro": "µ", "ordf": "ª", "ordm": "º", "alpha": "α", "beta": "β",
        "gamma": "γ", "delta": "δ", "pi": "π", "sigma": "σ", "omega": "ω", "mu": "μ", "lambda": "λ", "theta": "θ",
        "Delta": "Δ", "Sigma": "Σ", "Omega": "Ω", "rarr": "→", "larr": "←", "uarr": "↑", "darr": "↓", "harr": "↔",
        "rArr": "⇒", "le": "≤", "ge": "≥", "ne": "≠", "asymp": "≈", "infin": "∞", "minus": "−", "prime": "′",
    ]

    /// The text with `&amp;`, `&#233;` and `&#xE9;` turned into their characters.
    public static func decodeEntities(_ text: String) -> String {
        guard text.contains("&"),
              let regex = try? NSRegularExpression(pattern: "&(#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[A-Za-z][A-Za-z0-9]{1,31});") else { return text }
        let string = NSMutableString(string: text)
        for match in regex.matches(in: text, range: NSRange(location: 0, length: string.length)).reversed() {
            let entity = string.substring(with: match.range(at: 1))
            var replacement: String?
            if entity.hasPrefix("#x") || entity.hasPrefix("#X") {
                replacement = UInt32(entity.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init).map { String(Character($0)) }
            } else if entity.hasPrefix("#") {
                replacement = UInt32(entity.dropFirst()).flatMap(Unicode.Scalar.init).map { String(Character($0)) }
            } else {
                replacement = named[entity]
            }
            if let replacement { string.replaceCharacters(in: match.range, with: replacement) }
        }
        return string as String
    }

    // MARK: - Helpers

    static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let string = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: string.length)),
              match.numberOfRanges > 1, match.range(at: 1).location != NSNotFound else { return nil }
        return string.substring(with: match.range(at: 1))
    }

    static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let string = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: string.length)).map { string.substring(with: $0.range) }
    }
}
