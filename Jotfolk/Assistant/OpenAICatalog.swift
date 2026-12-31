import Foundation
import JotfolkCore

/// What an OpenAI key kept on this device can use: Jot's search on the web, its pictures and the
/// transcriptions go straight to OpenAI with it. The chat itself never does: it answers through
/// Jotfolk's server, with the model picked in Settings.
nonisolated enum OpenAICatalog {
    static let modelsKey = "jotfolk.assistant.openAIModels.v1"
    static let listAddress = URL(string: "https://api.openai.com/v1/models")!

    /// When the list of models was last brought up to date, and the transcription model found.
    static let refreshedKey = "jotfolk.assistant.openAIModelsRefreshed.v2"
    static let transcriptionKey = "jotfolk.assistant.openAITranscribe.v1"

    /// One model from OpenAI's list: its id and when OpenAI made it.
    struct Listed: Sendable {
        let id: String
        let created: Double
    }

    /// What the key can use: the chat models worth picking today, and the best transcriber.
    struct Catalog: Sendable {
        let chat: [String]
        let transcription: String?
    }

    static func fetchCatalog(key: String) async throws -> Catalog {
        var request = URLRequest(url: listAddress, timeoutInterval: 30)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = try? JSONValue(data: data)
        guard (200..<300).contains(status) else {
            throw AssistantFailure.server("OpenAI: " + (AssistantFailure.message(in: json) ?? "HTTP \(status)"))
        }
        let listed = (json?["data"]?.arrayValue ?? []).compactMap { item -> Listed? in
            guard let id = item["id"]?.stringValue else { return nil }
            return Listed(id: id, created: Double(item["created"]?.intValue ?? 0))
        }
        return Catalog(chat: currentChatModels(listed), transcription: bestTranscriber(listed))
    }

    /// Keeps a fresh catalog: the models and the transcriber.
    static func store(_ catalog: Catalog) {
        let defaults = UserDefaults.standard
        defaults.set(catalog.chat.joined(separator: "\n"), forKey: modelsKey)
        defaults.set(catalog.transcription, forKey: transcriptionKey)
        defaults.set(Date.now.timeIntervalSince1970, forKey: refreshedKey)
    }

    /// Brings the list up to date once a day, quietly, while there is a key.
    static func refreshIfStale() async {
        guard let key = KeychainStore.openAIKey() else { return }
        let last = UserDefaults.standard.double(forKey: refreshedKey)
        guard Date.now.timeIntervalSince1970 - last > 20 * 3600 else { return }
        if let catalog = try? await fetchCatalog(key: key), !catalog.chat.isEmpty { store(catalog) }
    }

    /// The chat models worth picking today: OpenAI's current families that take tools in chat,
    /// without dated snapshots, previews, special-purpose models or ones over a year older than
    /// the newest. Newest generation first, then full models before mini and nano.
    static func currentChatModels(_ listed: [Listed]) -> [String] {
        let candidates = listed.filter { isChatModel($0.id) }
        guard let newest = candidates.map(\.created).max(), newest > 0 else { return sorted(candidates.map(\.id)) }
        let year = 365.0 * 24 * 3600
        var kept = candidates.filter { $0.created == 0 || newest - $0.created <= year }
        // Never fewer than a handful: the most recent ones, when the window leaves too few.
        if kept.count < min(4, candidates.count) {
            kept = Array(candidates.sorted { $0.created > $1.created }.prefix(4))
        }
        return sorted(kept.map(\.id))
    }

    /// GPT and o-series models that answer chats with tools.
    static func isChatModel(_ id: String) -> Bool {
        let lower = id.lowercased()
        let family = lower.hasPrefix("gpt-") || (lower.first == "o" && lower.dropFirst().first?.isNumber == true)
        guard family, !lower.contains(":") else { return false }
        // Special purposes, and ones only OpenAI's other API takes.
        let special = ["audio", "realtime", "live", "tts", "transcribe", "image", "search", "embedding", "instruct",
                       "moderation", "dall-e", "whisper", "codex", "computer", "deep-research", "preview",
                       "chat-latest", "oss", "-pro"]
        guard !special.contains(where: { lower.contains($0) }) else { return false }
        // Retired generations.
        if lower.hasPrefix("gpt-3") || lower == "gpt-4" || lower.hasPrefix("gpt-4-") { return false }
        // Dated snapshots: the plain name already points at the newest.
        if lower.range(of: #"-\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil { return false }
        if lower.range(of: #"-\d{4}$"#, options: .regularExpression) != nil { return false }
        return true
    }

    /// Newest generation first; within one, the full model, then named variants, mini, nano.
    static func sorted(_ ids: [String]) -> [String] {
        func rank(_ id: String) -> (series: Int, version: Double, tier: Int) {
            let parts = id.lowercased().split(separator: "-").map(String.init)
            let isGPT = parts.first == "gpt"
            let versionText = isGPT ? (parts.count > 1 ? parts[1] : "") : String(parts.first?.dropFirst() ?? "")
            let version = Double(versionText.prefix { $0.isNumber || $0 == "." }) ?? 0
            let rest = parts.dropFirst(isGPT ? 2 : 1)
            let tier = rest.contains("nano") ? 3 : rest.contains("mini") ? 2 : rest.isEmpty ? 0 : 1
            return (isGPT ? 0 : 1, version, tier)
        }
        return ids.sorted { a, b in
            let ra = rank(a), rb = rank(b)
            if ra.series != rb.series { return ra.series < rb.series }
            if ra.version != rb.version { return ra.version > rb.version }
            if ra.tier != rb.tier { return ra.tier < rb.tier }
            return a.localizedStandardCompare(b) == .orderedAscending
        }
    }

    /// The transcriber to use: the newest full transcription model, else its mini, else Whisper.
    static func bestTranscriber(_ listed: [Listed]) -> String? {
        let transcribers = listed.filter { model in
            let lower = model.id.lowercased()
            return lower.contains("transcribe") && !lower.contains("diarize") && !lower.contains("realtime")
                && lower.range(of: #"-\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) == nil
        }
        let ordered = transcribers.sorted { a, b in
            let aMini = a.id.contains("mini"), bMini = b.id.contains("mini")
            if aMini != bMini { return !aMini }
            return a.created > b.created
        }
        if let best = ordered.first { return best.id }
        return listed.contains { $0.id == "whisper-1" } ? "whisper-1" : nil
    }
}
