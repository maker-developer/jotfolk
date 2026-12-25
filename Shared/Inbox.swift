import Foundation
import UniformTypeIdentifiers

/// Where what's shared from other apps waits for Jotfolk: a folder both the app and its share sheet can
/// open. The sheet leaves things there; the app, which is the one that knows how to make pages, takes
/// them in as soon as it's open. Nothing goes through the network.
nonisolated enum Inbox {
    static let group = "group.com.jotfolk.app"
    static let most = 10

    /// The files the app opens as pages, or reads.
    static let files: [UTType] = [.pdf] + ["docx", "pptx", "xlsx"].compactMap { UTType(filenameExtension: $0) }
        + [.plainText, .commaSeparatedText, .tabSeparatedText, .rtf, .html, UTType(filenameExtension: "md") ?? .plainText]

    /// One thing shared. Its file, when it has one, lies beside the note.
    struct Thing: Codable, Sendable {
        enum Kind: String, Codable, Sendable { case photo, file, link, words }
        var kind: Kind
        /// The link, or the words.
        var text: String?
        var file: String?
    }

    /// What was shared at once, and where it goes.
    struct Parcel: Codable, Sendable {
        var id = UUID()
        var made = Date.now
        /// Whose it is: the account that was open.
        var owner: String
        /// The name of its new page.
        var title: String
        /// The folder for the new page; none is Projects.
        var folder: UUID?
        /// A page that's already there, to add it at its end.
        var page: UUID?
        var things: [Thing]
    }

    /// What the sheet knows of the app: who's in, and the places there are.
    struct Desk: Codable, Equatable, Sendable {
        struct Place: Codable, Equatable, Hashable, Identifiable, Sendable {
            var id: UUID
            var name: String
            /// How many it's inside of.
            var depth = 0
        }
        var owner: String
        var folders: [Place]
        /// The last pages written in.
        var pages: [Place]
    }

    // MARK: The folder

    private static var home: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) }
    private static var parcels: URL? { home?.appendingPathComponent("Inbox", isDirectory: true) }
    private static var deskFile: URL? { home?.appendingPathComponent("Desk.json") }
    private static let note = "Parcel.json"

    static var desk: Desk? {
        get { deskFile.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Desk.self, from: $0) } }
        set {
            guard let deskFile else { return }
            guard let newValue else { try? FileManager.default.removeItem(at: deskFile); return }
            guard newValue != desk else { return }
            try? JSONEncoder().encode(newValue).write(to: deskFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    /// Leaves it all there. The note goes last: without it, a parcel isn't one yet.
    static func leave(_ parcel: Parcel, files: [String: URL]) throws {
        guard let folder = parcels?.appendingPathComponent(parcel.id.uuidString, isDirectory: true) else { throw CocoaError(.fileNoSuchFile) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (name, url) in files { try FileManager.default.copyItem(at: url, to: folder.appendingPathComponent(name)) }
            try JSONEncoder().encode(parcel).write(to: folder.appendingPathComponent(note), options: .atomic)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    /// What's waiting, the oldest first, each with its folder.
    static func waiting(for owner: String) -> [(parcel: Parcel, folder: URL)] {
        guard let parcels, let all = try? FileManager.default.contentsOfDirectory(at: parcels, includingPropertiesForKeys: nil) else { return [] }
        return all.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(note)), let parcel = try? JSONDecoder().decode(Parcel.self, from: data), parcel.owner == owner else { return nil }
            return (parcel, folder)
        }
        .sorted { $0.parcel.made < $1.parcel.made }
    }

    static func remove(_ folder: URL) { try? FileManager.default.removeItem(at: folder) }

    /// Nobody's in: no places to show, and nothing of theirs left behind.
    static func clear() {
        desk = nil
        if let parcels { try? FileManager.default.removeItem(at: parcels) }
    }
}
