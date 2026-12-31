import ImageIO
import UIKit
import UniformTypeIdentifiers

/// One thing another app hands over, copied where it can wait until it's kept.
nonisolated struct Arrival: Identifiable, Sendable {
    let id = UUID()
    var kind: Inbox.Thing.Kind
    var text: String?
    var file: URL?
    var name: String?

    static func canTake(_ provider: NSItemProvider) -> Bool {
        ([.image, .url, .text] + Inbox.files).contains { provider.hasItemConformingToTypeIdentifier($0.identifier) }
    }

    static func load(_ provider: NSItemProvider) async -> Arrival? {
        let name = provider.suggestedName
        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            if let file = await copy(provider, .image, name: name) { return Arrival(kind: .photo, file: file, name: name) }
            // Some hand over the picture itself, as the one just captured.
            guard let data = await picture(provider), let file = keep(data, name: name ?? "Photo", ending: "png") else { return nil }
            return Arrival(kind: .photo, file: file, name: name)
        }
        let isLink = provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) && !provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        if !isLink, let type = Inbox.files.first(where: { type in provider.registeredTypeIdentifiers.contains { UTType($0)?.conforms(to: type) == true } }),
           // Words picked in another app aren't a file; a text of Files is, and has a name.
           !type.conforms(to: .text) || name.map({ !($0 as NSString).pathExtension.isEmpty }) == true || provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            guard let file = await copy(provider, type, name: name) else { return nil }
            return Arrival(kind: .file, file: file, name: file.deletingPathExtension().lastPathComponent)
        }
        if isLink, let url = await object(provider, NSURL.self) as? URL, !url.isFileURL {
            return Arrival(kind: .link, text: url.absoluteString, name: url.host()?.replacingOccurrences(of: "www.", with: ""))
        }
        guard let words = (await object(provider, NSString.self) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty else { return nil }
        if let url = URL(string: words), ["http", "https"].contains(url.scheme?.lowercased()), url.host() != nil {
            return Arrival(kind: .link, text: words, name: url.host()?.replacingOccurrences(of: "www.", with: ""))
        }
        return Arrival(kind: .words, text: words, name: String(words.prefix { !$0.isNewline }.prefix(60)))
    }

    // MARK: Reading it

    private static func object(_ provider: NSItemProvider, _ type: any NSItemProviderReading.Type) async -> Any? {
        guard provider.canLoadObject(ofClass: type) else { return nil }
        nonisolated(unsafe) var found: Any?
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            _ = provider.loadObject(ofClass: type) { object, _ in found = object; done.resume() }
        }
        return found
    }

    private static func picture(_ provider: NSItemProvider) async -> Data? {
        await withCheckedContinuation { done in
            provider.loadItem(forTypeIdentifier: UTType.image.identifier, options: nil) { item, _ in
                done.resume(returning: (item as? UIImage)?.pngData() ?? item as? Data ?? (item as? URL).flatMap { try? Data(contentsOf: $0) })
            }
        }
    }

    /// The system takes its copy back as soon as it's been handed over.
    private static func copy(_ provider: NSItemProvider, _ type: UTType, name: String?) async -> URL? {
        await withCheckedContinuation { done in
            provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in
                guard let url, let place = place(name ?? url.lastPathComponent, ending: url.pathExtension.isEmpty ? type.preferredFilenameExtension ?? "" : url.pathExtension) else { return done.resume(returning: nil) }
                done.resume(returning: (try? FileManager.default.copyItem(at: url, to: place)) == nil ? nil : place)
            }
        }
    }

    private static func keep(_ data: Data, name: String, ending: String) -> URL? {
        guard let place = place(name, ending: ending) else { return nil }
        return (try? data.write(to: place)) == nil ? nil : place
    }

    private static func place(_ name: String, ending: String) -> URL? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Arrival-\(UUID().uuidString)", isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else { return nil }
        var file = name.replacingOccurrences(of: "/", with: "-")
        if !ending.isEmpty, (file as NSString).pathExtension.lowercased() != ending.lowercased() { file += ".\(ending)" }
        return folder.appendingPathComponent(file)
    }

    /// Small, read without opening the whole picture: the sheet has little memory.
    func thumbnail(_ side: CGFloat) -> UIImage? {
        guard kind == .photo, let file, let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        let how: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, how as CFDictionary).map { UIImage(cgImage: $0) }
    }
}
