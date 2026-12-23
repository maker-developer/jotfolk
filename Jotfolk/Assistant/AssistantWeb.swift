import Foundation
import ImageIO
import UniformTypeIdentifiers
import JotfolkCore
import JotfolkData

/// The assistant's reach past the notes: searching the web and making pictures. Pictures are drawn
/// by Jotfolk's server, with the platform's key (supabase/functions/_shared/pictures.ts). The search
/// still goes to OpenAI with the owner's own key, in this device's Keychain: without it, it isn't
/// offered. (Once Jotfolk has plans, these two are Pro.)
nonisolated enum AssistantWeb {
    static var isAvailable: Bool { KeychainStore.openAIKey() != nil }

    /// Whether the server draws, as it last said (`AgentModelStore.load`).
    static var draws: Bool {
        get { UserDefaults.standard.bool(forKey: "jotfolk.assistant.draws") }
        set { UserDefaults.standard.set(newValue, forKey: "jotfolk.assistant.draws") }
    }

    static let responsesURL = URL(string: "https://api.openai.com/v1/responses")!
    /// The model that last worked, so the next call goes straight to it.
    static let searchModelKey = "jotfolk.assistant.searchModel.v1"

    // MARK: - Searching

    struct Search {
        var response: JSONValue
        var sources: [WebSource] = []
    }

    /// Searches with OpenAI's web search, trying the models the key has, cheapest first, until
    /// one takes the tool. The answer comes back in a few lines, with the pages it cites.
    static func search(_ query: String) async -> Search {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return Search(response: ["error": "The search needs a question."]) }
        guard let key = KeychainStore.openAIKey() else {
            return Search(response: ["error": "Web search needs the owner's OpenAI key: tell the person to add it in the model menu."])
        }
        var lastError = "No model of this OpenAI key could search the web."
        for model in searchCandidates().prefix(3) {
            for tool in ["web_search", "web_search_preview"] {
                let body: JSONValue = [
                    "model": .string(model),
                    "tools": [["type": .string(tool)]],
                    "instructions": "You research the web for a notes app's assistant. Always search the web before answering. Answer in at most ten short lines, in the language of the question, with the facts, figures, names and dates you found, each with its date when it matters. Say plainly when sources disagree or when nothing current was found. Don't add a list of links: the citations carry them.",
                    "input": .string(query),
                    "max_output_tokens": 2500,
                ]
                switch await post(body, to: responsesURL, key: key, timeout: 90) {
                case .success(let json):
                    UserDefaults.standard.set(model, forKey: searchModelKey)
                    return parseSearch(json, model: model)
                case .failure(let failure):
                    lastError = failure.message
                    if failure.isAuthOrQuota { return Search(response: ["error": .string(failure.message)]) }
                    // The older name of the tool, on the same model, only when the tool was the problem.
                    if tool == "web_search", failure.message.lowercased().contains("web_search") { continue }
                }
                // Done with this model: on to the next one.
                break
            }
        }
        return Search(response: ["error": .string("OpenAI: " + lastError)])
    }

    /// The models to search with: the one that worked last, then the key's chat models, the
    /// "mini" ones first (cheaper, quick), leaving out the ones that can't take the tool.
    static func searchCandidates() -> [String] {
        let models = (UserDefaults.standard.string(forKey: OpenAICatalog.modelsKey) ?? "")
            .split(separator: "\n").map(String.init)
        let usable = models.filter { id in
            let lower = id.lowercased()
            return !["nano", "-pro", "chatgpt-", "preview", "o1", "3.5"].contains { lower.contains($0) }
        }
        var list: [String] = []
        if let saved = UserDefaults.standard.string(forKey: searchModelKey) { list.append(saved) }
        list += usable.filter { $0.lowercased().contains("mini") }
        list += usable.filter { !$0.lowercased().contains("mini") }
        if list.isEmpty { list = ["gpt-4.1-mini", "gpt-4o-mini"] }
        var seen = Set<String>()
        return list.filter { seen.insert($0).inserted }
    }

    static func parseSearch(_ json: JSONValue, model: String) -> Search {
        var text = ""
        var sources: [WebSource] = []
        var seen = Set<String>()
        for item in json["output"]?.arrayValue ?? [] where item["type"]?.stringValue == "message" {
            for part in item["content"]?.arrayValue ?? [] where part["type"]?.stringValue == "output_text" {
                text += part["text"]?.stringValue ?? ""
                for note in part["annotations"]?.arrayValue ?? [] where note["type"]?.stringValue == "url_citation" {
                    guard let raw = note["url"]?.stringValue, let url = cleaned(raw) else { continue }
                    let identity = (url.host() ?? "") + url.path()
                    guard seen.insert(identity).inserted else { continue }
                    let title = note["title"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
                    sources.append(WebSource(title: (title?.isEmpty == false ? title! : url.host() ?? raw), url: url))
                }
            }
        }
        sources = Array(sources.prefix(8))
        guard !text.isEmpty else {
            return Search(response: ["error": "The web search came back empty. Try another wording."])
        }
        let listed: [JSONValue] = sources.map { ["title": .string($0.title), "url": .string($0.url.absoluteString)] }
        return Search(response: [
            "answer": .string(text),
            "sources": .array(listed),
            "note": "The links show under your answer: name the sites you use, don't paste the links.",
            "searched_with": .string(model),
        ], sources: sources)
    }

    /// The link without the tracking OpenAI adds to it.
    static func cleaned(_ raw: String) -> URL? {
        guard var parts = URLComponents(string: raw), let scheme = parts.scheme, ["http", "https"].contains(scheme) else { return nil }
        parts.queryItems = parts.queryItems?.filter { !$0.name.hasPrefix("utm_") }
        if parts.queryItems?.isEmpty == true { parts.queryItems = nil }
        return parts.url
    }

    // MARK: - Pictures

    struct Picture {
        var response: JSONValue
        var image: GeneratedImage?
    }

    enum Shape: String {
        case square, portrait, landscape

        /// Width over height, for the card that waits in the picture's place.
        var aspect: Double {
            switch self {
            case .square: return 1
            case .portrait: return 2.0 / 3.0
            case .landscape: return 3.0 / 2.0
            }
        }
    }

    /// Has the server make a picture, keeps it on the device and says how to refer to it. `id` is the
    /// picture's id, given ahead so its waiting card can show.
    static func createImage(prompt: String, shape: Shape, id: UUID = UUID()) async -> Picture {
        let prompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return Picture(response: ["error": "The picture needs a description."]) }
        let json: JSONValue?, status: Int
        do {
            let request = AgentModels.draw(prompt, shape: shape.rawValue, .jotfolk, accessToken: try await CloudAccount.shared.accessToken())
            let (data, response) = try await URLSession.shared.data(for: request)
            json = try? JSONValue(data: data)
            status = (response as? HTTPURLResponse)?.statusCode ?? 0
        } catch is CancellationError {
            return Picture(response: ["error": "The person stopped this."])
        } catch {
            return Picture(response: ["error": "There's no connection to make the picture. Say so in a line."])
        }
        guard status == 200, let raw = json?["image"]?.stringValue.flatMap({ Data(base64Encoded: $0) }), let made = jpeg(raw) else {
            return Picture(response: ["error": .string(json?["error"]?["status"]?.stringValue == "PICTURE_REFUSED"
                ? "The service won't draw that: say so in a line, and offer another way of asking for it." : "The picture couldn't be made this time. Say so in a line; don't try more than once more.")])
        }
        let image = GeneratedImage(id: id, prompt: prompt, model: json?["model"]?.stringValue ?? "")
        do {
            try GeneratedImageStore.save(made, id: image.id)
        } catch {
            return Picture(response: ["error": "The picture was made but couldn't be kept on the device."])
        }
        return Picture(response: [
            "image_id": .string(image.id.uuidString),
            "shown": "The picture shows in the chat under your answer. To put it in a page or make it a cover, call place_image with this image_id. Describe it in a line; don't repeat the prompt.",
        ], image: image)
    }

    /// The picture as a JPEG at high quality: a third of the PNG's size, for the device and for
    /// pages it's added to.
    static func jpeg(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return jpeg(image)
    }

    static func jpeg(_ image: CGImage) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    // MARK: - Network

    struct Failure: Error {
        var status: Int
        var message: String
        var isAuthOrQuota: Bool {
            status == 401 || status == 403 || status == 429 || message.lowercased().contains("quota") || message.lowercased().contains("billing")
        }
    }

    private static func post(_ body: JSONValue, to url: URL, key: String, timeout: TimeInterval) async -> Result<JSONValue, Failure> {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do {
            request.httpBody = try body.data()
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = try? JSONValue(data: data)
            guard (200..<300).contains(status), let json else {
                let message = AssistantFailure.message(in: json) ?? "HTTP \(status)"
                return .failure(Failure(status: status, message: status == 401 ? "The OpenAI key was refused (\(message))." : message))
            }
            return .success(json)
        } catch {
            return .failure(Failure(status: 0, message: error.localizedDescription))
        }
    }
}
