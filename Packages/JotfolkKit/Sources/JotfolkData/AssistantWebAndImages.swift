import Foundation
import JotfolkCore

/// A web page the assistant drew on, listed under its answer.
public struct WebSource: Codable, Hashable, Sendable, Identifiable {
    public var title: String
    public var url: URL

    public var id: URL { url }

    public init(title: String, url: URL) {
        self.title = title
        self.url = url
    }

    /// The site, for the row: its host without "www.".
    public var site: String {
        let host = url.host() ?? url.absoluteString
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// A picture the assistant made, kept as a file on this device (see `GeneratedImageStore`).
public struct GeneratedImage: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    /// What it was asked to show.
    public var prompt: String
    /// The model that made it.
    public var model: String

    public init(id: UUID = UUID(), prompt: String, model: String) {
        self.id = id
        self.prompt = prompt
        self.model = model
    }
}

/// Where the pictures the assistant makes live: one JPEG each, by id, in Application Support.
/// They stay on the device that made them; one added to a page travels with the page.
public enum GeneratedImageStore {
    public static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appending(path: "Generated Images", directoryHint: .isDirectory)
    }

    public static func fileURL(_ id: UUID) -> URL {
        folder.appending(path: id.uuidString + ".jpg")
    }

    public static func save(_ data: Data, id: UUID) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: fileURL(id), options: .atomic)
    }

    public static func data(_ id: UUID) -> Data? {
        try? Data(contentsOf: fileURL(id))
    }
}

extension AssistantTools {
    /// Searches the web. The app answers it, not `run`: it goes out to the network.
    public static let searchWebTool = "search_web"
    /// Makes a picture. The app answers it, not `run`.
    public static let createImageTool = "create_image"

    /// The two tools that reach past the notes, offered only when the device can answer them.
    nonisolated public static let webAndImageDeclarations: [JSONValue] = [
        [
            "name": "search_web",
            "description": "Searches the web now and answers with what current pages say, with their links. Use it for anything recent, changing or outside the person's notes: news, prices, schedules, versions, facts to check, sources to cite. Ask one precise question per call, in the person's language; make a second call only for a different question. Cite the sites you use by name in your answer; the links show under it.",
            "parameters": [
                "type": "object",
                "properties": [
                    "query": ["type": "string", "description": "What to find out, as a precise question or search."],
                ],
                "required": ["query"],
            ],
        ],
        [
            "name": "create_image",
            "description": "Makes a picture from a description and shows it in the chat, where the person can add it to a page, use it as a page's cover or share it. Use it when the person asks for an image, an illustration, a cover, an icon idea or a diagram-like drawing. Describe it fully in English: subject, style, colors, composition, and any text it must show, word for word. One picture per call; it takes up to a minute.",
            "parameters": [
                "type": "object",
                "properties": [
                    "prompt": ["type": "string", "description": "The full description of the picture."],
                    "shape": ["type": "string", "enum": ["square", "portrait", "landscape"], "description": "square by default; landscape suits a page cover."],
                ],
                "required": ["prompt"],
            ],
        ],
    ]
}
