import Foundation

/// The text of a PDF or a photo, as Jot reads it: page by page, so a long document is read in
/// parts without losing any. The text is taken on the device (the PDF's own text, or text
/// recognition for scans, photos and handwriting). A photo sent in a thread has no text here: the
/// AI looks at the photo itself, which is in the account's private files (`file`).
public struct JotDocument: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        case pdf, photo
        /// A recording or audio file, transcribed: its pages are parts of the transcript.
        case audio
        /// Any other file with words, named with its extension: Word, PowerPoint (a page per slide), Excel (one per sheet), text.
        case file
    }

    /// For a PDF or photo in a page, its asset's id; for one attached in the chat, its own.
    public var id: UUID
    public var name: String
    public var kind: Kind
    /// Each page's text, in order. A photo is one page.
    public var pages: [String]
    /// How many pages were read with text recognition (scans, photos, handwriting).
    public var recognizedPages: Int
    /// For audio, how long it lasts.
    public var seconds: Double?
    /// The file itself in the account's files: its SHA-256.
    public var file: String?
    /// A photo's width over its height.
    public var aspect: Double?

    public init(id: UUID = UUID(), name: String, kind: Kind, pages: [String], recognizedPages: Int = 0, seconds: Double? = nil, file: String? = nil, aspect: Double? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.pages = pages
        self.recognizedPages = recognizedPages
        self.seconds = seconds
        self.file = file
        self.aspect = aspect
    }

    /// A photo sent in a thread, which the AI sees as it is.
    public var isSeen: Bool { kind == .photo && file != nil }

    /// A transcript as a document, in parts the size of a dense page, cut between sentences.
    public static func transcript(_ text: String, name: String, seconds: Double, id: UUID = UUID()) -> JotDocument {
        var parts: [String] = []
        var current = ""
        // Sentences keep their own spaces and line breaks, so the parts join back as written.
        var sentences: [String] = []
        var sentence = ""
        for character in text {
            sentence.append(character)
            if ".?!…\n".contains(character) { sentences.append(sentence); sentence = "" }
        }
        if !sentence.isEmpty { sentences.append(sentence) }
        for sentence in sentences {
            if current.count + sentence.count > 3_000, !current.isEmpty {
                parts.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
                current = ""
            }
            current += sentence
        }
        let rest = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rest.isEmpty { parts.append(rest) }
        return JotDocument(id: id, name: name, kind: .audio, pages: parts, seconds: seconds)
    }

    public static let tool = "read_document"
    /// Characters one call returns at most: about five dense pages.
    public static let readLimit = 14_000
    /// The most pages read from one PDF.
    public static let maxPages = 300

    /// A short name for the model, like a block's: the id's first hex digits.
    public var ref: String { Self.ref(for: id) }

    public static func ref(for id: UUID) -> String {
        String(id.uuidString.lowercased().replacingOccurrences(of: "-", with: "").prefix(6))
    }

    public var isEmpty: Bool {
        pages.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    public var characterCount: Int { pages.reduce(0) { $0 + $1.count } }

    /// What each of a file's pages is.
    private var partName: String {
        let name = name.lowercased()
        return name.hasSuffix(".pptx") ? "slide" : name.hasSuffix(".xlsx") ? "sheet" : "part"
    }

    /// One line about it, for the model's context.
    public var line: String {
        let what = switch kind {
        case .pdf: "PDF, \(pages.count) page\(pages.count == 1 ? "" : "s")"
        case .photo: "photo"
        case .file: "file, \(pages.count) \(partName)\(pages.count == 1 ? "" : "s")"
        case .audio: "audio transcript, \(Int(((seconds ?? 0) / 60).rounded(.up))) min, \(pages.count) part\(pages.count == 1 ? "" : "s")"
        }
        return "«\(name)» (\(what), doc \(ref))"
    }

    /// What a `read_document` call gets: pages `from` to `to` (1-based), cut at the limit with
    /// where to go on; or, with `find`, the pages that mention it and a bit around each mention.
    public func read(from: Int? = nil, to: Int? = nil, find: String? = nil, limit: Int = readLimit) -> JSONValue {
        guard !isEmpty else {
            return ["error": .string("No text could be read from «\(name)»: it may be blank, or a picture without words. Say so in one line.")]
        }
        if let find, !find.trimmingCharacters(in: .whitespaces).isEmpty {
            return search(find)
        }
        let first = max(1, min(from ?? 1, pages.count))
        let last = max(first, min(to ?? pages.count, pages.count))
        var text = ""
        var next: Int?
        for number in first...last {
            let page = pages[number - 1].trimmingCharacters(in: .whitespacesAndNewlines)
            let piece = (kind == .pdf ? "--- Page \(number) ---\n" : [.audio, .file].contains(kind) && pages.count > 1 ? "--- \(partName.capitalized) \(number) ---\n" : "") + (page.isEmpty ? "[no text on this page]" : page) + "\n\n"
            if !text.isEmpty, text.count + piece.count > limit {
                next = number
                break
            }
            text += piece.count > limit ? String(piece.prefix(limit)) + "…\n" : piece
        }
        var object: [String: JSONValue] = [
            "document": .string(name),
            "pages": .number(Double(pages.count)),
            "text": .string(text.trimmingCharacters(in: .whitespacesAndNewlines)),
        ]
        if let next {
            object["next_from"] = .number(Double(next))
            object["note"] = .string("Pages \(first)–\(next - 1) of \(pages.count). Call again with from: \(next) to read on.")
        } else if last < pages.count {
            object["note"] = .string("Pages \(first)–\(last) of \(pages.count).")
        }
        return .object(object)
    }

    /// The pages that mention all the words, with the text around the first mention.
    private func search(_ query: String) -> JSONValue {
        let words = Self.fold(query).split(whereSeparator: { $0.isWhitespace }).map(String.init).filter { $0.count > 1 }
        guard !words.isEmpty else { return ["error": "Say what to look for."] }
        var found: [JSONValue] = []
        for (index, page) in pages.enumerated() {
            let folded = Self.fold(page)
            guard words.allSatisfy({ folded.contains($0) }), let range = folded.range(of: words[0]) else { continue }
            let at = folded.distance(from: folded.startIndex, to: range.lowerBound)
            let start = page.index(page.startIndex, offsetBy: max(0, at - 250), limitedBy: page.endIndex) ?? page.startIndex
            let end = page.index(start, offsetBy: 600, limitedBy: page.endIndex) ?? page.endIndex
            found.append(["page": .number(Double(index + 1)), "excerpt": .string(String(page[start..<end]))])
            if found.count == 12 { break }
        }
        guard !found.isEmpty else {
            return ["found": 0, "note": .string("«\(query)» isn't in «\(name)». Try other words, or read it by pages.")]
        }
        return ["found": .number(Double(found.count)), "matches": .array(found), "note": "Read the pages you need whole with from and to."]
    }

    /// Lowercased without accents, so "celula" finds "célula". Same length as the original
    /// for Latin text, so positions line up.
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// The document a reference names among these: by its short id, else by its name.
    public static func match(_ reference: String, in documents: [JotDocument]) -> JotDocument? {
        let trimmed = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return documents.count == 1 ? documents[0] : nil }
        let folded = fold(trimmed)
        if let byName = documents.first(where: { fold($0.name) == folded }) { return byName }
        if let id = BlockRefs.match(trimmed, in: documents.map(\.id)) {
            return documents.first { $0.id == id }
        }
        let partial = documents.filter { fold($0.name).contains(folded) }
        return partial.count == 1 ? partial[0] : nil
    }

    public static let declaration: JSONValue = [
        "name": .string(tool),
        "description": "Reads the text of a PDF, a Word, PowerPoint or Excel file, a photo or an audio transcript: one attached in this chat, or one in a page (shown as [PDF: … doc id] or [image … doc id]). Long documents come in parts: read on with from. To find where a topic is in a long PDF, use find first, then read those pages whole. Read everything a task needs before writing from it.",
        "parameters": [
            "type": "object",
            "properties": [
                "document": ["type": "string", "description": "The doc id, or the file's name. Omit when there is only one."],
                "from": ["type": "integer", "description": "First page to read (1-based). Default 1."],
                "to": ["type": "integer", "description": "Last page to read. Default: as far as fits."],
                "find": ["type": "string", "description": "Words to look for: returns the pages that mention them, with excerpts."],
            ],
        ],
    ]
}
