import Foundation
import JotfolkCore

/// Which model answers: Jotfolk's own (through its server, the default) or one of OpenAI's,
/// with the owner's own key, to try it. The key stays in this device's Keychain; the choice
/// and the list of models in its settings.
nonisolated enum AssistantModelChoice {
    /// The OpenAI model picked, or empty for Jotfolk's.
    static let choiceKey = "jotfolk.assistant.modelChoice.v1"
    static let modelsKey = "jotfolk.assistant.openAIModels.v1"

    /// Models that took tools only with their reasoning off, learned from their answers.
    nonisolated(unsafe) static var reasoningOff: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "jotfolk.assistant.openAIReasoningOff") ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: "jotfolk.assistant.openAIReasoningOff") }
    }

    static let openAIChat = URL(string: "https://api.openai.com/v1/chat/completions")!
    static let openAIModels = URL(string: "https://api.openai.com/v1/models")!

    /// The OpenAI model in use, if one is picked and the key is there.
    static var openAIConnection: (key: String, model: String)? {
        let model = UserDefaults.standard.string(forKey: choiceKey) ?? ""
        guard !model.isEmpty, let key = KeychainStore.openAIKey() else { return nil }
        return (key, model)
    }

    /// The models the key can use that answer chats, newest names first.
    static func fetchModels(key: String) async throws -> [String] {
        var request = URLRequest(url: openAIModels, timeoutInterval: 30)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = try? JSONValue(data: data)
        guard (200..<300).contains(status) else {
            throw AssistantFailure.server("OpenAI: " + (AssistantFailure.message(in: json) ?? "HTTP \(status)"))
        }
        let ids = (json?["data"]?.arrayValue ?? []).compactMap { $0["id"]?.stringValue }
        return chatModels(ids)
    }

    /// Only the ids that take chat messages: GPT and o-series, without audio, image, speech,
    /// search, embedding and other special models.
    static func chatModels(_ ids: [String]) -> [String] {
        let skipped = ["audio", "realtime", "tts", "transcribe", "image", "search", "embedding", "instruct", "moderation", "dall-e", "whisper", "codex", "computer"]
        return ids.filter { id in
            let lower = id.lowercased()
            let family = lower.hasPrefix("gpt-") || lower.hasPrefix("chatgpt-") || (lower.first == "o" && lower.dropFirst().first?.isNumber == true)
            return family && !skipped.contains { lower.contains($0) }
        }
        .sorted { $0.localizedStandardCompare($1) == .orderedDescending }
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
                let found = try await AssistantModelChoice.fetchModels(key: trimmed)
                guard !found.isEmpty else { throw AssistantFailure.server(String(localized: "This key has no chat models.")) }
                KeychainStore.setOpenAIKey(trimmed)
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
