#if os(iOS)
import ImageIO
import JotfolkCore
import JotfolkData
import JotfolkDesign
import PencilKit
import SwiftUI
import UIKit

// What a document is while it's laid out: a list of lines, each of them a paragraph or something
// that isn't words. The screen makes them from the page's blocks and the PDF from a `PaperDocument`;
// from there on both go the same way (`PaperGalley`), which is why they come out alike.

/// A picture on the page: its photo is kept apart (`PaperPictures`), by its key.
struct PaperPhoto: Codable, Hashable {
    var key: String
    /// In pixels, to keep its shape.
    var width: Double
    var height: Double
    /// What it shows, for whoever can't see it.
    var words = ""
}

/// What a line holds when it isn't words.
enum PaperObject: Hashable {
    case table(TableContent)
    case picture(PaperPhoto)
    case rule
    case contents
    /// In LaTeX.
    case formula(String)
    /// A spreadsheet, as the tables its sheets show, each with its name when there are several.
    case sheets([PaperStill])
}

struct PaperStill: Codable, Hashable {
    var name: String?
    var table: TableContent
}

/// One paragraph of a document, or one thing in it.
struct PaperLine: Identifiable, Hashable {
    /// The block it's kept in, at first; one deleted and brought back gets a new block and keeps this.
    var id = UUID()
    var type: BlockType = .paragraph
    var text = ""
    var rich = RichText.empty
    var indent = 0
    var isChecked = false
    var look = ParagraphLook()
    var object: PaperObject?
    /// Words that name something else (a page, a file): they're read and touched, not written in.
    var isFixed = false

    var role: PaperRole { look.role ?? PaperRole(type) }
    var isList: Bool { object == nil && !isFixed && [.bulleted, .numbered, .todo, .toggle].contains(type) }
    /// Words the person can write in.
    var isWords: Bool { object == nil && !isFixed }
    var isHeading: Bool { isWords && look.role == nil && [.heading1, .heading2, .heading3].contains(type) }
    var isEmpty: Bool { object == nil && text.isEmpty }
    /// On a soft panel of its own, shared with those like it beside it.
    var hasPanel: Bool { isWords && look.role == nil && (type == .code || type == .callout) }

    static func words(_ type: BlockType = .paragraph, _ text: String = "", rich: RichText = .empty, role: PaperRole? = nil) -> PaperLine {
        PaperLine(type: type, text: text, rich: rich, look: ParagraphLook(role: role))
    }

    static func thing(_ object: PaperObject, look: ParagraphLook = ParagraphLook()) -> PaperLine {
        let type: BlockType = switch object {
        case .table: .table
        case .picture: .image
        case .rule: .divider
        case .contents: .tableOfContents
        case .formula: .equation
        case .sheets: .sheet
        }
        return PaperLine(type: type, look: look, object: object)
    }
}

extension PaperLine {
    /// How it's written in the laid-out text: one paragraph, so its own breaks are soft ones, and a
    /// thing is a single sign. The length stays the same, unit by unit, so marks need no translation.
    static let sign = "\u{FFFC}"
    var shown: String { object == nil ? Self.shown(text) : Self.sign }

    static func shown(_ text: String) -> String {
        guard text.utf8.contains(where: { $0 == 10 || $0 == 13 || $0 == 0xE2 || $0 == 0xC2 || $0 == 0xEF }) else { return text }
        return String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            switch scalar.value {
            case 0x0A, 0x0D, 0x85, 0x2029: "\u{2028}"
            case 0xFFFC: "\u{FFFD}"
            default: scalar
            }
        }))
    }

    static func written(_ shown: String) -> String { shown.replacingOccurrences(of: "\u{2028}", with: "\n") }
}

// MARK: - From and to a document

extension PaperLine {
    /// The lines of a document on its own; its pictures go to `pictures`.
    @MainActor
    static func lines(of document: PaperDocument, _ pictures: PaperPictures) -> [PaperLine] {
        document.parts.map { part in
            switch part {
            case .paragraph(let paragraph):
                return PaperLine(type: paragraph.type.hasText ? paragraph.type : .paragraph, text: paragraph.text, rich: paragraph.rich,
                                 indent: max(0, min(paragraph.indent, BlockEditing.maxIndent)), isChecked: paragraph.isChecked, look: paragraph.look)
            case .table(let table): return .thing(.table(table))
            case .picture(let picture):
                let photo = PaperPhoto(key: pictures.keep(picture.data), width: picture.width, height: picture.height, words: picture.words)
                return .thing(.picture(photo), look: ParagraphLook(align: picture.align == .center ? nil : picture.align, width: picture.share))
            case .rule: return .thing(.rule)
            case .contents: return .thing(.contents)
            case .equation(let formula, _): return .thing(.formula(formula))
            }
        }
    }

    /// The line a block is, or nil for the ones that aren't seen on paper (the paper itself, columns).
    @MainActor
    init?(_ block: Block, id: UUID? = nil, pictures: PaperPictures, named title: (UUID) -> String?) {
        let id = id ?? block.uuid
        func note(_ text: String) -> PaperLine { PaperLine(id: id, type: block.type, text: text, look: block.paragraphLook, isFixed: true) }
        switch block.type {
        case .paper, .deck, .columns, .columnBreak: return nil
        case .table: self = PaperLine(id: id, type: .table, look: block.paragraphLook, object: .table(block.table))
        case .divider: self = PaperLine(id: id, type: .divider, look: block.paragraphLook, object: .rule)
        case .tableOfContents: self = PaperLine(id: id, type: .tableOfContents, look: block.paragraphLook, object: .contents)
        case .equation: self = PaperLine(id: id, type: .equation, look: block.paragraphLook, object: .formula(block.plainText))
        case .image, .canvas:
            self = PaperLine(id: id, type: block.type, look: block.paragraphLook, object: .picture(pictures.photo(of: block)))
        case .sheet:
            let book = block.workbook
            let stills = book.sheets.indices.compactMap { index -> PaperStill? in
                let rows = book.shownValues(sheet: index)
                guard !rows.isEmpty else { return nil }
                let table = TableContent(rows: Array(rows.prefix(TableContent.maxRows).map { Array($0.prefix(TableContent.maxColumns)) }))
                return PaperStill(name: book.sheets.count > 1 ? book.sheets[index].name : nil, table: table)
            }
            self = PaperLine(id: id, type: .sheet, look: block.paragraphLook, object: .sheets(stills))
        case .pageLink: self = note(block.linkedPageID.flatMap(title).map { "→ " + $0 } ?? "→")
        case .bookmark: self = note([block.bookmark?.title, block.bookmark?.url].compactMap { $0 }.joined(separator: " · "))
        case .pdf, .file, .audio: self = note(block.asset?.filename ?? "")
        case .databaseEmbed: self = note(block.linkedPageID.flatMap(title) ?? "")
        case .slide: self = note(block.slide.plainText)
        case .meeting: self = note(String(localized: "Meeting") + " · " + Meeting.clock(block.meeting.seconds))
        default:
            self = PaperLine(id: id, type: block.type, text: block.plainText, rich: block.rich, indent: max(0, min(block.indent, BlockEditing.maxIndent)),
                             isChecked: block.isChecked, look: block.paragraphLook)
        }
    }
}

// MARK: - Pictures

/// The photos of a document, by key: what they weigh is read once, and they're only as big in memory
/// as they're shown.
@MainActor
final class PaperPictures {
    private var data: [String: Data] = [:]
    private var sizes: [String: CGSize] = [:]
    private let images = NSCache<NSString, UIImage>()
    /// Those still to be decoded: they're shown when they're ready.
    private var decoding: Set<String> = []
    var onReady: (String) -> Void = { _ in }

    /// Keeps a photo's bytes and answers its key.
    func keep(_ bytes: Data) -> String {
        let key = data.first { $0.value == bytes }?.key ?? UUID().uuidString
        data[key] = bytes
        return key
    }

    func bytes(_ key: String) -> Data? { data[key] }

    /// What a block shows: a photo as it's stored, or a drawing as a picture of it.
    func photo(of block: Block) -> PaperPhoto {
        if block.type == .canvas {
            guard let canvas = block.canvas else { return PaperPhoto(key: "", width: 16, height: 9) }
            let key = "ink-\(block.uuid)-\(canvas.updatedAt.timeIntervalSince1970)-\(block.updatedAt.timeIntervalSince1970)"
            if sizes[key] == nil {
                data[key] = Self.drawing(of: block)
                sizes[key] = data[key].flatMap(Self.pixels).map { CGSize(width: $0.width / 2, height: $0.height / 2) }
            }
            let size = sizes[key] ?? CGSize(width: 480, height: 200)
            return PaperPhoto(key: key, width: size.width, height: size.height, words: block.plainText)
        }
        guard let asset = block.asset else { return PaperPhoto(key: "", width: 16, height: 9, words: block.plainText) }
        let key = asset.uuid.uuidString
        if sizes[key] == nil {
            data[key] = asset.data
            sizes[key] = Self.pixels(asset.data)
        }
        let size = sizes[key] ?? CGSize(width: 16, height: 9)
        return PaperPhoto(key: key, width: size.width, height: size.height, words: block.plainText)
    }

    /// Ready to draw at a width in pixels. On screen a big one is decoded aside and nil until then.
    func image(_ key: String, pixels wanted: CGFloat, waits: Bool) -> UIImage? {
        let step = max(256, (wanted / 512).rounded(.up) * 512), name = "\(key)@\(Int(step))"
        if let image = images.object(forKey: name as NSString) { return image }
        guard let bytes = data[key], !bytes.isEmpty else { return nil }
        if waits {
            let image = Self.decode(bytes, longest: step)
            if let image { images.setObject(image, forKey: name as NSString) }
            return image
        }
        guard decoding.insert(name).inserted else { return nil }
        Task { [weak self] in
            let image = await Task.detached(priority: .userInitiated) { Self.decode(bytes, longest: step) }.value
            guard let self else { return }
            // One that can't be read isn't tried at every step.
            guard let image else { return }
            decoding.remove(name)
            images.setObject(image, forKey: name as NSString)
            onReady(key)
        }
        return nil
    }

    /// A photo's size in pixels, standing up as it's seen.
    nonisolated static func pixels(_ data: Data) -> CGSize? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = facts[kCGImagePropertyPixelWidth] as? Double, let height = facts[kCGImagePropertyPixelHeight] as? Double, width > 0, height > 0 else { return nil }
        // A photo taken upright is kept lying down, with a note to turn it.
        let isTurned = ((facts[kCGImagePropertyOrientation] as? Int) ?? 1) > 4
        return isTurned ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }

    nonisolated private static func decode(_ data: Data, longest: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: longest]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map(UIImage.init(cgImage:))
    }

    private static func drawing(of block: Block) -> Data? {
        if !block.board.items.isEmpty { return BoardPicture.image(of: block, dark: false, longest: 2400)?.pngData() }
        guard let stored = block.canvas?.drawing, let drawing = try? PKDrawing(data: stored), !drawing.strokes.isEmpty else { return nil }
        var image: UIImage?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent { image = drawing.image(from: drawing.bounds.insetBy(dx: -16, dy: -16), scale: 2) }
        return image?.pngData()
    }
}
#endif
