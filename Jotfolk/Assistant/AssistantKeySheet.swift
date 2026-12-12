import SwiftUI
import JotfolkDesign

/// Where the Gemini key and model are set. The key goes to the Keychain on this device only.
struct AssistantKeySheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    @State private var key = ""
    @State private var model = ""
    @State private var didFail = false

    private var assistant: AssistantModel { appModel.assistant }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField(assistant.hasKey ? LocalizedStringKey("Paste a new key to replace it") : LocalizedStringKey("Paste your Gemini API key"), text: $key)
                        .textContentType(.password)
                        .autocorrectionDisabled()
                    if didFail {
                        Text("The key couldn't be saved in the Keychain.")
                            .foregroundStyle(Theme.graphite)
                    }
                } header: {
                    Text("Gemini Key")
                } footer: {
                    Text("For testing, the key stays in this device's Keychain. It never goes into the app's files, its code or the repository. For real users, Jot will talk to a Jotfolk server instead, and nobody will need a key.")
                }

                Section {
                    TextField(GeminiClient.defaultModel, text: $model)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                } header: {
                    Text("Model")
                } footer: {
                    Text("Leave it empty to use \(GeminiClient.defaultModel).")
                }

                if assistant.hasKey {
                    Section {
                        Button("Remove Key", role: .destructive) {
                            _ = assistant.saveKey("")
                            dismiss()
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(Text(verbatim: "Jot"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(!assistant.hasKey && key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 380)
        #endif
        .onAppear {
            let current = assistant.model
            model = current == GeminiClient.defaultModel ? "" : current
        }
    }

    private func save() {
        assistant.model = model
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, !assistant.saveKey(trimmed) {
            didFail = true
            return
        }
        dismiss()
    }
}
