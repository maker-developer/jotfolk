import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The photos and files sent to Jot and the agents, themselves: to be seen in the thread and opened from
/// it. Each is kept on the device and, by its SHA-256, in the account's own private files, where the AI
/// that has to look at a photo is given it from and the person's other devices find it.
@MainActor
final class ChatFiles {
    static let shared = ChatFiles()

    /// How large a photo is kept, on its long side: enough to read a page by and to see it whole.
    nonisolated private static let side = 1_600
    private var uploads: [String: Task<Void, any Error>] = [:]
    private var sent: Set<String> = []
    private var pictures: [String: CGImage] = [:]

    // MARK: Keeping

    /// A photo as it's kept and sent, the right way up, and its shape. Nil when it isn't a picture.
    nonisolated static func photo(_ data: Data) async -> (data: Data, aspect: Double)? {
        await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side,
            ] as CFDictionary), image.height > 0 else { return nil }
            let out = NSMutableData()
            guard let writer = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(writer, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
            guard CGImageDestinationFinalize(writer) else { return nil }
            return (out as Data, Double(image.width) / Double(image.height))
        }.value
    }

    /// Keeps a file on the device and starts taking it to the account. Answers what it's called there.
    func keep(_ data: Data, id: UUID, kind: JotDocument.Kind, name: String = "") -> String {
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        if kind == .photo { try? GeneratedImageStore.save(data, id: id) } else {
            try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try? data.write(to: Self.place(id, kind, name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
        upload(data, hash, kind == .photo ? Self.pictureType(data) : UTType(filenameExtension: Self.ending(kind, name))?.preferredMIMEType ?? "application/octet-stream")
        return hash
    }

    /// A picture cut out of its background is a PNG; the rest are JPEG.
    nonisolated private static func pictureType(_ data: Data) -> String { data.prefix(2) == Data([0x89, 0x50]) ? "image/png" : "image/jpeg" }

    private static var folder: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Chat Files", isDirectory: true) }
    /// Photos are with the pictures Jot makes, so either can be put in a page.
    private static func place(_ id: UUID, _ kind: JotDocument.Kind, _ name: String) -> URL { kind == .photo ? GeneratedImageStore.fileURL(id) : folder.appendingPathComponent(id.uuidString + "." + ending(kind, name)) }
    /// A PDF goes by its name alone; any other file brings its extension in it.
    private static func ending(_ kind: JotDocument.Kind, _ name: String) -> String {
        let own = (name as NSString).pathExtension.lowercased()
        return kind == .photo ? "jpg" : kind == .file && !own.isEmpty ? own : "pdf"
    }

    private func upload(_ data: Data, _ hash: String, _ type: String) {
        #if DEBUG
        if AgentsStore.isSample || PretendAgents.isOn { return }
        #endif
        guard !sent.contains(hash), uploads[hash] == nil else { return }
        uploads[hash] = Task {
            defer { uploads[hash] = nil }
            let account = CloudAccount.shared, token = try await account.accessToken()
            guard let user = account.session?.userID else { throw SyncFailure.offline }
            let (answer, response) = try await URLSession.shared.data(for: SyncAPI.upload(account.config, accessToken: token, userID: user, hash: hash, data: data, type: type))
            guard SyncAPI.uploadSucceeded(status: (response as? HTTPURLResponse)?.statusCode ?? 0, data: answer) else { throw SyncFailure.offline }
            sent.insert(hash)
        }
    }

    /// Waits for photos to be where the AI is given them from; one that didn't get there is tried again.
    func ready(_ photos: [(id: UUID, hash: String)]) async throws {
        for photo in photos where !sent.contains(photo.hash) {
            if let going = uploads[photo.hash], (try? await going.value) != nil { continue }
            // One from another device is there already; one from this one can be sent again.
            guard let data = GeneratedImageStore.data(photo.id) else { continue }
            upload(data, photo.hash, Self.pictureType(data))
            try await uploads[photo.hash]?.value
        }
    }

    // MARK: Seeing

    /// Where a file is on this device, brought from the account when it isn't.
    func file(_ file: AssistantModel.Attachment) async -> URL? {
        let place = Self.place(file.id, file.kind, file.name)
        if FileManager.default.fileExists(atPath: place.path) { return place }
        guard let hash = file.file, let user = CloudAccount.shared.session?.userID,
              let data = try? await SharingClient.send({ SyncAPI.download($0, accessToken: $1, userID: user, hash: hash) }) else { return nil }
        try? FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard (try? data.write(to: place, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil else { return nil }
        return place
    }

    /// The same with its own name, to open it and to share it.
    func opened(_ file: AssistantModel.Attachment) async -> URL? {
        guard let place = await self.file(file) else { return nil }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Seen/" + file.id.uuidString, isDirectory: true)
        let name = file.name.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
        let copy = folder.appendingPathComponent(name.isEmpty ? "Jotfolk" : file.kind == .file ? (name as NSString).deletingPathExtension : name).appendingPathExtension(Self.ending(file.kind, name))
        if FileManager.default.fileExists(atPath: copy.path) { return copy }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do { try FileManager.default.copyItem(at: place, to: copy) } catch { return place }
        return copy
    }

    /// A small picture of it: the photo, or a PDF's first page.
    func picture(_ file: AssistantModel.Attachment, side: Int) async -> CGImage? {
        let key = "\(file.id)-\(side)"
        if let known = pictures[key] { return known }
        guard file.kind != .audio, let place = await self.file(file), let made = await Self.thumbnail(place, side) else { return nil }
        if pictures.count > 80 { pictures.removeAll() }
        pictures[key] = made
        return made
    }

    nonisolated static func thumbnail(_ place: URL, _ side: Int) async -> CGImage? {
        if !["pdf", "jpg", "jpeg", "png"].contains(place.pathExtension.lowercased()) {
            // Word, PowerPoint and the rest as the system draws them.
            let request = QLThumbnailGenerator.Request(fileAt: place, size: CGSize(width: side / 2, height: side / 2), scale: 2, representationTypes: .thumbnail)
            return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).cgImage
        }
        return await Task.detached(priority: .userInitiated) {
            if place.pathExtension == "pdf" { return firstPage(place, side) }
            guard let source = CGImageSourceCreateWithURL(place as CFURL, nil) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side,
            ] as CFDictionary)
        }.value
    }

    nonisolated private static func firstPage(_ place: URL, _ side: Int) -> CGImage? {
        guard let page = CGPDFDocument(place as CFURL)?.page(at: 1) else { return nil }
        // As it's read: a page can be kept lying on its side.
        let box = page.getBoxRect(.cropBox), isTurned = page.rotationAngle % 180 != 0
        let size = isTurned ? CGSize(width: box.height, height: box.width) : box.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = CGFloat(side) / max(size.width, size.height), width = max(Int(size.width * scale), 1), height = max(Int(size.height * scale), 1)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        context.concatenate(page.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: size), rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(page)
        return context.makeImage()
    }
}

// MARK: - In the thread

/// What was sent with a message: the photos themselves and the files with their first page. Touched,
/// each opens over the thread, and from one the others are a swipe away.
struct SentAttachments: View {
    let attachments: [AssistantModel.Attachment]
    @State private var open: URL?
    @State private var all: [URL] = []

    private var photos: [AssistantModel.Attachment] { attachments.filter { $0.kind == .photo && $0.file != nil } }
    private var files: [AssistantModel.Attachment] { attachments.filter { $0.kind != .photo || $0.file == nil } }

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if photos.count == 1 { SentPhoto(file: photos[0], isAlone: true) { show(photos[0]) } } else if !photos.isEmpty { grid }
            ForEach(files) { file in SentFile(file: file) { show(file) } }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .quickLookPreview($open, in: all)
    }

    private var grid: some View {
        let across = photos.count > 4 ? 3 : 2, side: CGFloat = across == 3 ? 92 : 128
        return VStack(alignment: .trailing, spacing: 4) {
            ForEach(Array(stride(from: 0, to: photos.count, by: across)), id: \.self) { start in
                HStack(spacing: 4) {
                    ForEach(photos[start..<min(start + across, photos.count)]) { photo in
                        SentPhoto(file: photo, isAlone: false) { show(photo) }.frame(width: side, height: side).clipShape(.rect(cornerRadius: Theme.Radius.card, style: .continuous))
                    }
                }
            }
        }
    }

    private func show(_ file: AssistantModel.Attachment) {
        Task {
            var urls: [URL] = [], wanted: URL?
            for one in photos + files where one.kind != .audio {
                guard let url = await ChatFiles.shared.opened(one) else { continue }
                urls.append(url)
                if one.id == file.id { wanted = url }
            }
            all = urls
            open = wanted
        }
    }
}

private struct SentPhoto: View {
    let file: AssistantModel.Attachment
    let isAlone: Bool
    let action: () -> Void
    @State private var picture: CGImage?

    /// As it is, within what a message takes.
    private var size: CGSize {
        let aspect = min(max(file.aspect ?? 1, 0.5), 2.2), width = min(250, 300 * aspect)
        return CGSize(width: width, height: width / aspect)
    }

    var body: some View {
        Button(action: action) {
            // The picture fills it without making it any bigger: beside others, each takes its own touches.
            Theme.ink.opacity(0.05).overlay {
                if let picture { Image(decorative: picture, scale: 1).resizable().scaledToFill().allowsHitTesting(false).transition(.opacity) }
            }
            .frame(width: isAlone ? size.width : nil, height: isAlone ? size.height : nil)
            .clipShape(.rect(cornerRadius: isAlone ? 20 : 14, style: .continuous))
            .contentShape(.rect(cornerRadius: isAlone ? 20 : 14))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text("Photo"))
        .accessibilityHint(Text("Opens it"))
        .task(id: file.id) {
            let made = await ChatFiles.shared.picture(file, side: isAlone ? 900 : 420)
            withAnimation(Theme.Motion.quick) { picture = made }
        }
    }
}

private struct SentFile: View {
    let file: AssistantModel.Attachment
    let action: () -> Void
    @State private var picture: CGImage?

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.m) {
                if let picture {
                    Image(decorative: picture, scale: 1).resizable().scaledToFill()
                        .frame(width: 46, height: 60)
                        .clipShape(.rect(cornerRadius: Theme.Radius.small, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).strokeBorder(Theme.ink.opacity(0.1), lineWidth: 0.75) }
                        .transition(.opacity)
                } else {
                    GlyphIcon([.pdf, .file].contains(file.kind) ? .fileText : file.kind == .audio ? .mic : .image, size: 22).foregroundStyle(Theme.graphite).frame(width: 46, height: [.pdf, .file].contains(file.kind) ? 60 : 40)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: file.name).font(.jfSecondary.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.leading)
                    Text(verbatim: AttachmentLabels.sent(file)).font(.jfLabel).foregroundStyle(Theme.graphite)
                }
            }
            .padding(9)
            .padding(.trailing, 8)
            .frame(maxWidth: 270, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .background(ChatInk.personBubble.opacity(0.55), in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
            .contentShape(.rect(cornerRadius: Theme.Radius.card))
        }
        .buttonStyle(.pressable)
        .disabled(file.kind == .audio || (picture == nil && file.file == nil))
        .accessibilityElement(children: .combine)
        .task(id: file.id) {
            guard [.pdf, .file].contains(file.kind) else { return }
            let made = await ChatFiles.shared.picture(file, side: 240)
            withAnimation(Theme.Motion.quick) { picture = made }
        }
    }
}

extension AssistantModel.Attachment {
    init(_ document: JotDocument) {
        self.init(id: document.id, name: document.name, kind: document.kind, pages: document.pages.count, seconds: document.seconds, file: document.file, aspect: document.aspect)
    }

    init(_ file: AgentFile) {
        self.init(id: file.id, name: file.name, kind: file.kind, pages: file.pages, seconds: file.seconds, file: file.file, aspect: file.aspect)
    }
}
