import Foundation
import ImageIO
import UniformTypeIdentifiers
import JotfolkCore
import JotfolkData

/// The assistant's reach past the notes: searching the web and making pictures. Both go to
/// OpenAI with the owner's own key, which stays in this device's Keychain, whichever model is
/// answering the chat. Without a key the tools aren't offered at all. (Once Jotfolk has plans,
/// these two are Pro.)
nonisolated enum AssistantWeb {
    static var isAvailable: Bool { KeychainStore.openAIKey() != nil }

    static let responsesURL = URL(string: "https://api.openai.com/v1/responses")!
    static let imagesURL = URL(string: "https://api.openai.com/v1/images/generations")!
    /// The models that last worked, so the next call goes straight to them.
    static let searchModelKey = "jotfolk.assistant.searchModel.v1"
    static let imageModelKey = "jotfolk.assistant.imageModel.v1"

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
        let models = (UserDefaults.standard.string(forKey: AssistantModelChoice.modelsKey) ?? "")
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

        func size(for model: String) -> String {
            let isDallE = model.lowercased().hasPrefix("dall-e")
            switch self {
            case .square: return "1024x1024"
            case .portrait: return isDallE ? "1024x1792" : "1024x1536"
            case .landscape: return isDallE ? "1792x1024" : "1536x1024"
            }
        }

        /// Width over height, for the card that waits in the picture's place.
        var aspect: Double {
            switch self {
            case .square: return 1
            case .portrait: return 2.0 / 3.0
            case .landscape: return 3.0 / 2.0
            }
        }
    }

    /// Makes a picture with the best image model the key has, keeps it on the device and says
    /// how to refer to it. `id` is the picture's id, given ahead so its waiting card can show.
    static func createImage(prompt: String, shape: Shape, id: UUID = UUID()) async -> Picture {
        let prompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return Picture(response: ["error": "The picture needs a description."]) }
        guard let key = KeychainStore.openAIKey() else {
            return Picture(response: ["error": "Pictures need the owner's OpenAI key: tell the person to add it in the model menu."])
        }
        var lastError = "No image model of this OpenAI key could make the picture."
        for model in await imageCandidates(key: key).prefix(3) {
            var body: [String: JSONValue] = [
                "model": .string(model),
                "prompt": .string(prompt),
                "size": .string(shape.size(for: model)),
                "n": 1,
            ]
            if model.lowercased().hasPrefix("dall-e") {
                body["response_format"] = "b64_json"
            } else {
                body["quality"] = "medium"
            }
            switch await post(.object(body), to: imagesURL, key: key, timeout: 240) {
            case .success(let json):
                guard let first = json["data"]?.arrayValue?.first,
                      let raw = await pictureData(first) else {
                    lastError = "OpenAI answered without a picture."
                    continue
                }
                let image = GeneratedImage(id: id, prompt: prompt, model: model)
                do {
                    try GeneratedImageStore.save(jpeg(raw) ?? raw, id: image.id)
                } catch {
                    return Picture(response: ["error": "The picture was made but couldn't be kept on the device."])
                }
                UserDefaults.standard.set(model, forKey: imageModelKey)
                return Picture(response: [
                    "image_id": .string(image.id.uuidString),
                    "shown": "The picture shows in the chat under your answer, with buttons to add it to a page, use it as a cover or share it. Describe it in a line; don't repeat the prompt.",
                    "model": .string(model),
                ], image: image)
            case .failure(let failure):
                lastError = failure.message
                if failure.isAuthOrQuota { return Picture(response: ["error": .string("OpenAI: " + failure.message)]) }
                // A refused prompt is the prompt, not the model: say so instead of trying the next.
                if failure.message.lowercased().contains("safety") || failure.message.lowercased().contains("policy") {
                    return Picture(response: ["error": .string("OpenAI refused this picture: " + failure.message)])
                }
            }
        }
        return Picture(response: ["error": .string("OpenAI: " + lastError)])
    }

    /// The image models to try: the one that worked last, then the key's newest "gpt-image"
    /// models (the full ones before the minis), then DALL·E 3.
    static func imageCandidates(key: String) async -> [String] {
        var list: [String] = []
        if let saved = UserDefaults.standard.string(forKey: imageModelKey) { list.append(saved) }
        var request = URLRequest(url: AssistantModelChoice.openAIModels, timeoutInterval: 20)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        if let fetched = try? await URLSession.shared.data(for: request), let json = try? JSONValue(data: fetched.0) {
            let ids = (json["data"]?.arrayValue ?? []).compactMap { $0["id"]?.stringValue }
            let images = ids.filter { $0.lowercased().hasPrefix("gpt-image") }
                .sorted { $0.localizedStandardCompare($1) == .orderedDescending }
            list += images.filter { !$0.lowercased().contains("mini") }
            list += images.filter { $0.lowercased().contains("mini") }
            if ids.contains("dall-e-3") { list.append("dall-e-3") }
        }
        if list.isEmpty { list = ["gpt-image-1"] }
        var seen = Set<String>()
        return list.filter { seen.insert($0).inserted }
    }

    private static func pictureData(_ item: JSONValue) async -> Data? {
        if let base64 = item["b64_json"]?.stringValue { return Data(base64Encoded: base64) }
        if let link = item["url"]?.stringValue, let url = URL(string: link) {
            return try? await URLSession.shared.data(from: url).0
        }
        return nil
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
