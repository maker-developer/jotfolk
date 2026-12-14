import SwiftUI
import JotfolkCore
import JotfolkDesign

/// Deleting the account, for good: what goes, and a word to type so it can't happen by a slip.
/// The server deletes first; only then is the account's data erased from this device.
struct DeleteAccountSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @State private var isWorking = false
    @State private var error: String?
    @FocusState private var isFocused: Bool

    /// The word to type, in the person's language.
    private var word: String { String(localized: "DELETE") }
    private var isConfirmed: Bool {
        typed.trimmingCharacters(in: .whitespaces).compare(word, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        Text("This deletes your account and everything in it: your pages, Jot's conversations and your templates. It can't be undone.")
                            .foregroundStyle(Theme.ink)
                        if let email = CloudAccount.shared.email {
                            LabeledContent("Account") {
                                Text(verbatim: email).foregroundStyle(Theme.graphite)
                            }
                        }
                    }
                    Section {
                        TextField(text: $typed) { Text(verbatim: word) }
                            .focused($isFocused)
                            .autocorrectionDisabled()
                            #if os(iOS)
                            .textInputAutocapitalization(.characters)
                            #endif
                            .onSubmit(delete)
                    } header: {
                        Text("Type \(word) to confirm")
                    } footer: {
                        if let error {
                            Text(error).foregroundStyle(Theme.overdue)
                        }
                    }
                    Section {
                        Button(role: .destructive, action: delete) {
                            HStack {
                                Text("Delete Account")
                                Spacer()
                                if isWorking { ProgressView() }
                            }
                        }
                        .disabled(!isConfirmed || isWorking)
                    }
                }
                .listRowBackground(Theme.paper)
            }
            .jfGroupedBackground()
            .formStyle(.grouped)
            .navigationTitle(Text("Delete Account"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isWorking)
                }
            }
            .interactiveDismissDisabled(isWorking)
            .onAppear { isFocused = true }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 380)
        #endif
    }

    private func delete() {
        guard isConfirmed, !isWorking else { return }
        isWorking = true
        error = nil
        Task {
            do {
                try await AccountSpaces.shared.deleteAccount(CloudAccount.shared)
                // The app is back on the sign-in screen; this sheet goes with the account.
            } catch let urlError as URLError where urlError.code == .notConnectedToInternet {
                error = String(localized: "You're offline. Connect to the internet and try again.")
            } catch {
                self.error = error.localizedDescription
            }
            isWorking = false
        }
    }
}
