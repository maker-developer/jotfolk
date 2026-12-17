import SwiftUI
import JotfolkCore
import JotfolkDesign

/// Deleting the account, for good: what goes, and a word to type so it can't happen by a slip.
/// The server deletes first; only then is the account's data erased from this device.
/// Laid out like Account, on white with paper rows, under one quiet painted mark
/// (`AccountInk.swift`).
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
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    // One quiet mark: the bin, colored in rose, landing without a splash.
                    VStack(alignment: .leading, spacing: Theme.Space.m) {
                        InkMark(.rose, glyph: .trash, splashes: false)
                            .padding(.bottom, Theme.Space.xs)
                        VStack(alignment: .leading, spacing: Theme.Space.s) {
                            Text("Delete Account")
                                .jfText(.heading1)
                                .foregroundStyle(Theme.ink)
                                .accessibilityAddTraits(.isHeader)
                            Text("This deletes your account and everything in it: your pages, your conversations with the assistant and your templates. It can't be undone.")
                                .font(.jfBody)
                                .foregroundStyle(Theme.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .jfArrival(0)

                    if let email = CloudAccount.shared.email {
                        AccountGroup {
                            AccountRow(title: Text(verbatim: email)) {
                                AccountBadge(.user, .mist)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(Text("Account"))
                        .accessibilityValue(Text(verbatim: email))
                        .jfArrival(1)
                    }

                    VStack(alignment: .leading, spacing: Theme.Space.s) {
                        Text("Type \(word) to confirm")
                            .font(.jfLabel)
                            .foregroundStyle(Theme.graphite)
                            .padding(.leading, Theme.Space.xs)
                        TextField(text: $typed) { Text(verbatim: word) }
                            .textFieldStyle(.plain)
                            .font(.jfBody)
                            .foregroundStyle(Theme.ink)
                            .focused($isFocused)
                            .autocorrectionDisabled()
                            #if os(iOS)
                            .textInputAutocapitalization(.characters)
                            #endif
                            .onSubmit(delete)
                            .padding(.horizontal, AccountRowMetrics.horizontal)
                            .frame(minHeight: 52)
                            .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
                            // The edge warms to the color of the button once the word is right.
                            .overlay {
                                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                                    .strokeBorder(Theme.overdue.opacity(isConfirmed ? 0.5 : 0), lineWidth: 1)
                            }
                            .animation(Theme.Motion.quick, value: isConfirmed)
                        if let error {
                            Text(error)
                                .font(.jfSecondary)
                                .foregroundStyle(Theme.overdue)
                                .padding(.leading, Theme.Space.xs)
                                .transition(.opacity)
                        }
                    }
                    .jfArrival(2)

                    Button(role: .destructive, action: delete) {
                        // Words, not a spinner, while the server works.
                        Text(isWorking ? "Deleting…" : "Delete Account")
                            .frame(maxWidth: .infinity)
                            .contentTransition(.opacity)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.overdue)
                    .controlSize(.large)
                    .disabled(!isConfirmed || isWorking)
                    .padding(.top, Theme.Space.s)
                    .jfArrival(3)
                }
                .padding(Theme.Space.xl)
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
                .animation(Theme.Motion.quick, value: error)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.page)
            .navigationTitle(Text("Delete Account"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            // The heading on the page says it; the bar keeps only Cancel.
            .toolbar(removing: .title)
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
        .frame(minWidth: 440, minHeight: 480)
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
