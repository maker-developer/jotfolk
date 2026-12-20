import Foundation
import JotfolkCore

/// Which model answers: Jotfolk's own (through its server, the default) or one of OpenAI's,
/// with the owner's own key, to try it. The key stays in this device's Keychain; the choice
/// and the list of models in its settings.
nonisolated enum AssistantModelChoice {
    /// The OpenAI model picked, or empty for Jotfolk's.
    static let choiceKey = "jotfolk.assistant.modelChoice.v1"
    static let modelsKey = "jotfolk.assistant.openAIModels.v1"

    /// The reasoning setting each model takes with tools, learned from what OpenAI turned down.
    /// (The older list, "reasoning off" for every model that complained, is left behind: some
    /// models refuse off.)
    nonisolated(unsafe) static var reasoningEffort: [String: String] {
        get { (UserDefaults.standard.dictionary(forKey: "jotfolk.assistant.openAIReasoningEffort.v2") as? [String: String]) ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "jotfolk.assistant.openAIReasoningEffort.v2") }
    }

    /// The setting to try after OpenAI turned down `sent` with `message`: the lightest one it
    /// lists as supported, or off when it only complained about reasoning; nil when there is
    /// nothing else to try.
    static func effort(after message: String, sent: String?) -> String? {
        guard message.contains("reasoning_effort") else { return nil }
        let lightestFirst = ["none", "minimal", "low", "medium", "high", "xhigh"]
        if let range = message.range(of: "upported values are") {
            let listed = message[range.upperBound...]
            return lightestFirst.first { listed.contains("'\($0)'") && $0 != sent }
        }
        // "…or set reasoning_effort to 'none'": off; or off when it only complained.
        if message.contains("to 'none'") || sent == nil { return "none" }
        return nil
    }

    /// While agents are tried as the powerful way to work, the chat answers with Jotfolk's own
    /// model (Cloudflare's, through Jotfolk's server) and offers no other. The OpenAI models,
    /// the key and everything that uses it (web search, pictures, transcription) stay as they
    /// are; turn this off to offer them in the chat again.
    static let basicOnly = true

    static let openAIChat = URL(string: "https://api.openai.com/v1/chat/completions")!
    static let openAIModels = URL(string: "https://api.openai.com/v1/models")!

    /// The OpenAI model in use and the key: the model picked, or the first in the list when
    /// none is (Jotfolk's own model isn't offered in the chat).
    static var openAIConnection: (key: String, model: String)? {
        guard !basicOnly, let key = KeychainStore.openAIKey(), let model = currentModel else { return nil }
        return (key, model)
    }

    /// The OpenAI model the chat uses: the one picked if it's still listed, else the first.
    static var currentModel: String? {
        let listed = pickable
        let picked = UserDefaults.standard.string(forKey: choiceKey) ?? ""
        if !picked.isEmpty, listed.isEmpty || listed.contains(picked) { return picked }
        return listed.first
    }

    /// The OpenAI models the chat offers, from the stored list.
    static var pickable: [String] {
        withTools(chatModels((UserDefaults.standard.string(forKey: modelsKey) ?? "").split(separator: "\n").map(String.init)))
    }

    /// Models found unable to use Jot's tools in chat completions (they refuse every reasoning
    /// setting with them): no longer offered.
    nonisolated(unsafe) static var toolless: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "jotfolk.assistant.openAIToolless.v1") ?? []) }
        set { UserDefaults.standard.set(Array(newValue).sorted(), forKey: "jotfolk.assistant.openAIToolless.v1") }
    }

    static func withTools(_ models: [String]) -> [String] {
        let left = toolless
        return models.filter { !left.contains($0) }
    }

    /// A model can't use Jot's tools: it leaves the menu, and the chat moves to the next one.
    static func dropToolless(_ model: String) {
        toolless.insert(model)
        if UserDefaults.standard.string(forKey: choiceKey) == model {
            UserDefaults.standard.set(pickable.first ?? "", forKey: choiceKey)
        }
    }

    /// OpenAI models are set up, but the key isn't on this device: the chat says so instead of
    /// quietly answering with another model.
    static var isMissingKey: Bool {
        !basicOnly && currentModel != nil && KeychainStore.openAIKey() == nil
    }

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
        var request = URLRequest(url: openAIModels, timeoutInterval: 30)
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

    /// Saves a fresh catalog: the list in the picker, the transcriber, and a model still picked
    /// only if it is still in the list.
    static func store(_ catalog: Catalog) {
        let defaults = UserDefaults.standard
        defaults.set(catalog.chat.joined(separator: "\n"), forKey: modelsKey)
        defaults.set(catalog.transcription, forKey: transcriptionKey)
        defaults.set(Date.now.timeIntervalSince1970, forKey: refreshedKey)
        let picked = defaults.string(forKey: choiceKey) ?? ""
        if !picked.isEmpty, !catalog.chat.contains(picked) {
            defaults.set(catalog.chat.first ?? "", forKey: choiceKey)
        }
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

    /// Ids already stored, filtered the same way (without dates): an older list stays clean
    /// until it is next refreshed.
    static func chatModels(_ ids: [String]) -> [String] {
        sorted(ids.filter(isChatModel))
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

    /// How a model reads in the app, the way OpenAI writes it: "gpt-6-luna" is "GPT-6 Luna",
    /// "gpt-5.1-mini" is "GPT-5.1 mini"; o-series names stay as they are.
    static func displayName(_ id: String) -> String {
        let parts = id.split(separator: "-").map(String.init)
        guard parts.count >= 2, parts[0].lowercased() == "gpt" else { return id }
        let rest = parts.dropFirst(2).map { word -> String in
            let lower = word.lowercased()
            if ["mini", "nano", "turbo"].contains(lower) { return lower }
            return lower.prefix(1).uppercased() + lower.dropFirst()
        }
        return (["GPT-" + parts[1]] + rest).joined(separator: " ")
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

import SwiftUI
import JotfolkDesign

/// Where the owner pastes their OpenAI key. Saving checks it by loading the models it can
/// use; removing it goes back to Jotfolk's model.
struct OpenAIKeySheet: View {
    @Binding var models: String
    @Binding var choice: String
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var isChecking = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Paste your OpenAI API key", text: $key)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()
                } footer: {
                    Text("It stays in this device's Keychain. Answers from OpenAI's models use your OpenAI account, not Jotfolk's.")
                }
                if let error {
                    Section { Text(verbatim: error).foregroundStyle(Theme.overdue) }
                }
                if !models.isEmpty {
                    Section {
                        Button("Remove Key", role: .destructive) {
                            KeychainStore.setOpenAIKey(nil)
                            UserDefaults.standard.removeObject(forKey: AssistantModelChoice.refreshedKey)
                            models = ""
                            choice = ""
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle("OpenAI Key")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isChecking {
                        ProgressView()
                    } else {
                        Button("Save", action: save)
                            .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func save() {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        isChecking = true
        error = nil
        Task {
            do {
                let catalog = try await AssistantModelChoice.fetchCatalog(key: trimmed)
                let found = catalog.chat
                guard !found.isEmpty else { throw AssistantFailure.server(String(localized: "This key has no chat models.")) }
                KeychainStore.setOpenAIKey(trimmed)
                AssistantModelChoice.store(catalog)
                models = found.joined(separator: "\n")
                if !found.contains(choice) { choice = found[0] }
                dismiss()
            } catch {
                self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            isChecking = false
        }
    }
}

/// The mark of the model that answers: OpenAI's own for its models, the bulb for Jotfolk's.
struct ModelMark: View {
    let isOpenAI: Bool
    var size: CGFloat = 15

    var body: some View {
        Group {
            if isOpenAI {
                Image("OpenAIMark")
                    .resizable()
                    .scaledToFit()
            } else {
                ChatSymbol("lightbulb", size: (size) * 1.25, weight: .regular)
            }
        }
        .frame(width: size + 1, height: size + 1)
        .contentTransition(.opacity)
        .accessibilityHidden(true)
    }
}
