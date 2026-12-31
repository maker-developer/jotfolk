import Foundation
import ImageIO
import SwiftData
import JotfolkCore

// Pictures in whatever the assistant makes: pages, documents, slides, boards, rows and web projects.
// It names one there is, by its id, its file or its address, or says what to draw, several at once. The
// app has them all on the device before the call runs (JotPictures); here they're already ids.

/// A picture to be drawn for a call, in the shape that suits the place it's for.
public struct PictureWish: Hashable, Sendable {
    public var prompt: String
    /// `square`, `portrait` or `landscape`.
    public var shape: String

    public init(prompt: String, shape: String) {
        self.prompt = prompt
        self.shape = shape
    }
}

extension AssistantTools {
    public enum PictureSaid: Hashable, Sendable {
        case drawing(PictureWish)
        /// One there is: an id, a file of the account or an address.
        case named(String)
    }

    /// How many are drawn for one call: each takes its time and costs its money.
    nonisolated public static let mostDrawings = 8

    /// The pictures a call speaks of, in order, each once.
    nonisolated public static func pictures(of name: String, _ args: JSONValue, slideShape: (JSONValue) -> String = shape(ofSlide:)) -> [PictureSaid] {
        var all: [PictureSaid] = []
        _ = settingPictures(name, args, slideShape: slideShape) { said in
            if !all.contains(said) { all.append(said) }
            return nil
        }
        return all
    }

    /// The call with each picture it speaks of by its id, as `change` says; without it when there's none.
    nonisolated public static func settingPictures(_ name: String, _ args: JSONValue, slideShape: (JSONValue) -> String = shape(ofSlide:), _ change: (PictureSaid) -> UUID?) -> JSONValue {
        guard case .object(var call) = args else { return args }

        func said(_ picture: PictureLines.Picture, _ shape: String) -> PictureSaid {
            picture.drawing.map { .drawing(PictureWish(prompt: $0, shape: shape)) } ?? .named(picture.source)
        }
        /// `image`, or `draw` in its place.
        func own(_ value: JSONValue, _ shape: String) -> JSONValue {
            guard case .object(var fields) = value else { return value }
            let named = (fields["image"]?.stringValue ?? fields["image"]?.intValue.map(String.init) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let drawn = (fields["draw"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !named.isEmpty || !drawn.isEmpty else { return value }
            fields["draw"] = nil
            let picture = named.isEmpty ? PictureSaid.drawing(PictureWish(prompt: drawn, shape: shape)) : said(PictureLines.Picture(source: named), shape)
            fields["image"] = change(picture).map { .string($0.uuidString) }
            return .object(fields)
        }
        /// The ones written among words.
        func inside(_ value: JSONValue?, _ shape: String) -> JSONValue? {
            guard let text = value?.stringValue, text.contains("![") else { return value }
            return .string(PictureLines.replacing(in: text) { picture in
                change(said(picture, shape)).map { PictureLines.Picture(words: picture.words, source: $0.uuidString) }
            })
        }
        func each(_ key: String, _ change: (JSONValue) -> JSONValue) {
            if let all = call[key]?.arrayValue { call[key] = .array(all.map(change)) }
        }

        switch name {
        case placeImageTool, "write_file":
            return own(args, "landscape")
        case documentTool:
            call["content"] = inside(call["content"], "landscape")
        case deckTool, slidesTool:
            each("slides") { own(withItsPicture($0), slideShape($0)) }
        case boardTool:
            each("items") { own($0, "square") }
        case "create_database", "add_rows":
            each("rows") { own($0, "landscape") }
        case "create_page", "add_blocks", "insert_blocks", "write_page":
            each("blocks") { block in
                guard case .object(var fields) = block, fields["type"]?.stringValue != BlockType.code.rawValue else { return block }
                fields["text"] = inside(fields["text"], "landscape")
                fields["answer"] = inside(fields["answer"], "landscape")
                return own(.object(fields), "landscape")
            }
        default:
            return args
        }
        return .object(call)
    }

    /// A slide's picture written among its words is the slide's own.
    nonisolated private static func withItsPicture(_ slide: JSONValue) -> JSONValue {
        guard case .object(var fields) = slide else { return slide }
        for key in ["text", "left", "right", "caption", "subtitle"] {
            guard let text = fields[key]?.stringValue, let first = PictureLines.pictures(in: text).first else { continue }
            fields[key] = .string(PictureLines.replacing(in: text) { _ in nil }.trimmingCharacters(in: .whitespacesAndNewlines))
            if (fields["image"]?.stringValue ?? "").isEmpty, (fields["draw"]?.stringValue ?? "").isEmpty { fields["image"] = .string(first.source) }
        }
        return .object(fields)
    }

    /// Beside its words, the picture stands; alone, it fills the slide.
    nonisolated public static func shape(ofSlide slide: JSONValue) -> String {
        func has(_ key: String) -> Bool { !(slide[key]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        switch (slide["layout"]?.stringValue ?? "").replacingOccurrences(of: "_", with: "").lowercased() {
        case "pictureright", "pictureleft": return "portrait"
        case "", "content", "title", "section", "closing", "picturefull": return has("text") || has("subtitle") ? "portrait" : "landscape"
        default: return "landscape"
        }
    }

    /// The same for the slides of a presentation there is, which keep their layout unless they're told another.
    public func slideShape(_ args: JSONValue) -> (JSONValue) -> String {
        let reference = args["page"]?.stringValue ?? "", page = reference.isEmpty ? openPage : findPage(reference)
        let slides = page?.slideBlocks.map(\.slide) ?? []
        return { spec in
            guard (spec["layout"]?.stringValue ?? "").isEmpty, let number = spec["slide"]?.intValue, slides.indices.contains(number - 1) else { return Self.shape(ofSlide: spec) }
            let slide = slides[number - 1], hasWords = spec["text"] != nil || slide.items.contains { [.body, .subtitle].contains($0.role) && !$0.isEmpty }
            return [.pictureRight, .pictureLeft].contains(Self.withPicture(slide.layout, hasWords: hasWords)) ? "portrait" : "landscape"
        }
    }

    /// Why a call would come to nothing whatever its pictures are. Drawing costs, so it's looked at first.
    public func failsBeforePictures(_ name: String, _ args: JSONValue) -> Bool {
        let args = settled(name, args)
        guard refusal(name, args) == nil else { return true }
        switch name {
        case "create_page", Self.documentTool, Self.deckTool, Self.boardTool where !growsBoard(name, args):
            let title = (args["title"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, let parent = try? parentPage(args) as Page?? else { return true }
            return (try? refuseTwin(of: title, in: parent)) == nil
        case "create_database": return false
        case "add_rows": return findDatabase(args["database"]?.stringValue) == nil
        case "write_file": return resolveProject(args) == nil
        default:
            let reference = args["page"]?.stringValue ?? ""
            return (reference.isEmpty ? openPage : findPage(reference)) == nil
        }
    }

    // MARK: Once it runs

    /// A picture the app has ready, by its id.
    func picture(_ value: JSONValue?) -> Data? {
        value?.stringValue.flatMap(UUID.init(uuidString:)).flatMap(GeneratedImageStore.data)
    }

    /// A block with pictures among its words, as the blocks it's really made of.
    nonisolated static func apart(_ spec: JSONValue) -> [JSONValue] {
        guard case .object(var fields) = spec, fields["type"]?.stringValue != BlockType.code.rawValue, let text = fields["text"]?.stringValue, text.contains("![") else { return [spec] }
        return PictureLines.pieces(text).map { piece in
            switch piece {
            case .words(let words):
                fields["text"] = .string(words)
                if fields["type"]?.stringValue == BlockType.image.rawValue { fields["type"] = "paragraph" }
                return .object(fields)
            case .picture(let picture):
                return ["type": .string(BlockType.image.rawValue), "image": .string(picture.source), "text": .string(picture.words)]
            }
        }
    }

    /// A document's words and pictures, in order.
    func paperParts(_ text: String) -> [PaperPart] {
        PictureLines.pieces(text).flatMap { piece -> [PaperPart] in
            switch piece {
            case .words(let words): PaperMarkdown.parts(words)
            case .picture(let one): picture(.string(one.source)).map { [Self.paperPicture($0, words: one.words)] } ?? []
            }
        }
    }

    /// Wide ones take the paper's whole width; a tall one would take the whole sheet.
    static func paperPicture(_ data: Data, words: String) -> PaperPart {
        let size = size(of: data), aspect = size.width / max(size.height, 1)
        return .picture(PaperPicture(data: data, mime: data.starts(with: [0x89, 0x50]) ? "image/png" : "image/jpeg", width: size.width, height: size.height,
                                     share: aspect < 0.9 ? 0.55 : aspect < 1.2 ? 0.7 : nil, words: words))
    }

    /// In pixels, the way it's seen.
    static func size(of data: Data) -> (width: Double, height: Double) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let about = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = about[kCGImagePropertyPixelWidth] as? Double, let height = about[kCGImagePropertyPixelHeight] as? Double, width > 0, height > 0 else { return (1024, 1024) }
        return (about[kCGImagePropertyOrientation] as? Int ?? 1) > 4 ? (height, width) : (width, height)
    }

    func placeImage(_ args: JSONValue) -> Outcome {
        guard let data = picture(args["image"]) else {
            return Outcome(response: ["error": "No picture there: give the image_id create_image answered with, the doc id of one in a page or an https address, or say what to draw in draw."])
        }
        if args["as"]?.stringValue == "cover" { return placeCover(data, args) }
        let reference = args["page"]?.stringValue ?? "", after = args["after"]?.stringValue ?? args["after"]?.intValue.map(String.init) ?? ""
        if let page = reference.isEmpty ? openPage : findPage(reference) {
            if page.deckBlock != nil { return placeOnSlide(page, after, args) }
            // A board alone in its page is what the page is.
            let blocks = page.orderedBlocks
            if after.isEmpty, blocks.first?.type == .canvas, blocks.dropFirst().allSatisfy({ $0.plainText.isEmpty && $0.type.hasText }) {
                return makeBoard(["page": .string(page.uuid.uuidString), "items": [["image": args["image"] ?? .null]]])
            }
        }
        return editing(args) { page in
            let previous = after.isEmpty ? page.orderedBlocks.last : try anchor(after, in: page)
            // Under a list or a to-do it stays a picture of the page, not a part of that item.
            _ = put(data, in: page, after: previous, words: args["words"]?.stringValue ?? "", indent: after.isEmpty ? 0 : nil)
            return ["placed": true]
        }
    }

    /// A picture among a page's blocks, as its paper wants it.
    func put(_ data: Data, in page: Page, after previous: Block?, words: String, indent: Int?) -> Block {
        guard page.paperBlock == nil else { return repository.insertPart(Self.paperPicture(data, words: words), in: page, after: previous) }
        let block = repository.insertImage(in: page, after: previous, data: data, filename: "picture.jpg")
        if let indent { block.indent = indent }
        // For whoever can't see it, and to find it by.
        block.plainText = words
        return block
    }

    /// On the slide it says, by its number; on the first that waits for one; or on one of its own.
    private func placeOnSlide(_ page: Page, _ after: String, _ args: JSONValue) -> Outcome {
        let slides = page.slideBlocks
        let said = Int(after.filter(\.isNumber)).flatMap { after.count < 4 && slides.indices.contains($0 - 1) ? $0 - 1 : nil } ?? slides.firstIndex { BlockRefs.match(after, in: [$0.uuid]) != nil }
        let waiting = slides.firstIndex { $0.slide.items.contains { $0.role == .picture && $0.isEmpty } }
        var spec: [String: JSONValue] = ["image": args["image"] ?? .null]
        if let index = said ?? waiting { spec["slide"] = .number(Double(index + 1)) } else { spec["layout"] = .string(SlideLayout.pictureFull.rawValue) }
        return editSlides(["page": .string(page.uuid.uuidString), "slides": [.object(spec)]])
    }

    private func placeCover(_ data: Data, _ args: JSONValue) -> Outcome {
        trying {
            let reference = args["page"]?.stringValue ?? ""
            guard let page = reference.isEmpty ? openPage : findPage(reference) else { throw ToolFailure("No page matches that id or title.") }
            var before = ChangeMemory.PageBefore(id: page.uuid, gotCover: true)
            // The one it had is kept on the device, to have it back.
            if let old = repository.cover(of: page) {
                if let preset = PageRepository.coverPreset(of: old) { before.oldCover = preset } else {
                    let id = UUID()
                    try GeneratedImageStore.save(old.data, id: id)
                    before.oldCover = id.uuidString
                }
            }
            repository.setCover(page, imageData: data)
            var memory = ChangeMemory(action: .look)
            memory.pages = [before]
            return Outcome(response: ["page_id": .string(page.uuid.uuidString), "title": .string(page.title), "cover": true], change: AssistantChange(
                kind: .arrangedPages, pageID: page.uuid, pageTitle: page.title, memory: memory
            ))
        }
    }

    /// Takes a cover back: the one before it, or none.
    func takeBackCover(_ page: Page, _ before: ChangeMemory.PageBefore) {
        guard let old = before.oldCover else { return repository.removeCover(page) }
        guard let id = UUID(uuidString: old) else { return repository.setCover(page, preset: old) }
        // Not on this device any more: the new one is better than none.
        if let data = GeneratedImageStore.data(id) { repository.setCover(page, imageData: data) }
    }
}
