import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The person's account and settings: who they are at the top, with their picture when Google or
/// GitHub gave one, their name to edit in place and how their pages are syncing; what they've been
/// writing; the settings, each its own screen (`Settings/`); and, at the foot, signing out and,
/// quieter, deleting the account.
/// The rows sit straight on the white page, each with an outline symbol (`AccountParts.swift`), and
/// say more only when there is something to know: the model picked, what others can see.
/// On iPhone it's a place of the bar; on iPad and Mac, a sheet from the foot of the sidebar.
struct AccountView: View {
    var isTab = false

    @Environment(\.dismiss) private var dismiss
    @AppStorage("account.name") private var name = ""
    @State private var isConfirmingSignOut = false
    @State private var showsDeleteAccount = false
    #if DEBUG
    @State private var debugScreen: DebugSettingsScreen?
    #endif
    /// The name as last sent to the account.
    @State private var sentName: String?

    private var cloud: CloudAccount { CloudAccount.shared }
    private var sync: AccountSync? { AccountSpaces.shared.current?.sync }

    /// The model Jot and the agents think with, once it's known.
    private var model: String? {
        AgentModelStore.shared.models.flatMap { models in models.offered.first { $0.model == models.picked }?.name }
    }

    /// How many things of theirs anyone with a link can see.
    private var open: Int {
        (sync?.published.slugs.count ?? 0) + (sync?.forms.links.values.filter(\.isOpen).count ?? 0)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xxl) {
                    AccountHeader(name: $name, email: cloud.email ?? "", provider: cloud.session?.provider, given: cloud.session?.displayName, sync: sync)
                        .jfArrival(0)

                    AccountActivitySection()
                        .jfArrival(1)

                    AccountGroup("Settings") {
                        row("General", .settings) { GeneralSettings() }
                        row("Tasks and Reminders", .listTodo) { TaskSettings() }
                        row("Sounds and Vibration", .volume) { SoundSettings() }
                        row("Agents", .users, detail: model) { AgentSettings() }
                        #if os(iOS)
                        row("Browser", .globe) { BrowserSettings() }
                        row("Passwords", .key) { PasswordSettings() }
                        #endif
                        row("Privacy and the Web", .lock, detail: open > 0 ? String(localized: "\(open) public") : nil) { PrivacySettings() }
                        row("Your Data", .folder) { DataSettings() }
                        row("About Jotfolk", .info) { AboutJotfolk() }
                    }
                    .jfArrival(2)

                    VStack(spacing: 0) {
                        Button { isConfirmingSignOut = true } label: {
                            AccountRow(title: Text("Sign Out")) { AccountIcon(.logOut) }
                        }
                        .buttonStyle(.pressableRow)

                        // Deleting is quiet text, away from everything else, so it isn't hit by a slip.
                        Button { showsDeleteAccount = true } label: {
                            Text("Delete Account")
                                .font(.jfSecondary)
                                .foregroundStyle(Theme.graphite)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: Theme.Control.touch)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.pressable)
                        .padding(.top, Theme.Space.xl)
                    }
                    .jfArrival(3)
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, Theme.Space.l)
                .padding(.top, Theme.Space.s)
                .padding(.bottom, Theme.Space.xl)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.page)
            .navigationTitle("Account")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if isTab {
                    // Large and at the left, on the bar's own line, as Projects and the calendar's month.
                    #if os(iOS)
                    ToolbarItem(placement: .topBarLeading) {
                        Text("Account").font(.title.weight(.bold)).foregroundStyle(Theme.ink).fixedSize().accessibilityAddTraits(.isHeader)
                    }
                    .sharedBackgroundVisibility(.hidden)
                    #endif
                } else {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) { dismiss() }
                            .accessibilityLabel(Text("Close"))
                    }
                }
            }
            .toolbar(removing: isTab ? .title : nil)
            #if DEBUG
            // Screenshots: `-settings <name>` opens a settings screen; `ai` with `-aiDemo` for sample links.
            .navigationDestination(item: $debugScreen) { screen in screen.view }
            .onAppear { debugScreen = DebugSettingsScreen.fromArguments }
            #endif
            .sheet(isPresented: $showsDeleteAccount) { DeleteAccountSheet() }
            .confirmationDialog("Sign out of Jotfolk?", isPresented: $isConfirmingSignOut, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) {
                    guard !isTab else { return cloud.signOut() }
                    // The sheet goes first; then the app gives way to the sign-in screen, alone.
                    dismiss()
                    Task {
                        try? await Task.sleep(for: .milliseconds(450))
                        cloud.signOut()
                    }
                }
            } message: {
                Text("Your pages stay in your account.")
            }
            .task(id: name) {
                // A second after the last letter typed, the name goes to the account.
                guard sentName != nil else {
                    sentName = name
                    return
                }
                guard name != sentName, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
                sendName()
            }
            // Closing before that second is over sends it too.
            .onDisappear(perform: sendName)
            .task { await AgentModelStore.shared.load() }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 600)
        #endif
    }

    private func row(_ title: LocalizedStringKey, _ glyph: Glyph, detail: String? = nil, @ViewBuilder to screen: @escaping () -> some View) -> some View {
        NavigationLink { screen() } label: {
            AccountRow(title: Text(title), detail: detail, opens: true) { AccountIcon(glyph) }
        }
        .buttonStyle(.pressableRow)
    }

    private func sendName() {
        guard let sentName, name != sentName, let space = AccountSpaces.shared.current else { return }
        self.sentName = name
        Task { await space.sendName(cloud) }
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }
}

#if DEBUG
/// `-settings general|tasks|sounds|privacy|data|about`: opens that settings screen on top of
/// Account, for screenshots (with `-tab account`).
enum DebugSettingsScreen: String, Hashable, Identifiable {
    case agents, known, general, tasks, sounds, privacy, data, about, ai, passwords, browser
    var id: String { rawValue }

    static var fromArguments: DebugSettingsScreen? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-settings"), index + 1 < arguments.count else { return nil }
        return DebugSettingsScreen(rawValue: arguments[index + 1])
    }

    @MainActor @ViewBuilder var view: some View {
        switch self {
        case .general: GeneralSettings()
        case .tasks: TaskSettings()
        case .sounds: SoundSettings()
        case .privacy: PrivacySettings()
        case .data: DataSettings()
        case .about: AboutJotfolk()
        case .agents: AgentSettings()
        case .known: KnownSettings()
        case .ai: ConnectAIScreen()
        case .passwords: PasswordSettings()
        case .browser: BrowserSettings()
        }
    }
}
#endif
