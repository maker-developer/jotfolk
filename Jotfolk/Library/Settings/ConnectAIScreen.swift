import SwiftUI
import JotfolkCore
import JotfolkDesign
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Account › Privacy and the Web › Connect AI: private links that let other AI apps (Claude,
/// ChatGPT, any app that speaks MCP) search and read the person's pages and to-dos and, on a link
/// made to edit, add pages and to-dos and check them off (never delete or rewrite).
/// A new link is shown whole only once, on a screen of its own with how to add it in that app; later
/// only its name, when it was last used and the first characters of its key are known, so it can be
/// removed.
struct ConnectAIScreen: View {
    @State private var connections: [AIConnection] = []
    @State private var isLoading = true
    @State private var making: AIApp?
    @State private var made: MadeLink?
    /// Whether the next link may edit; it only reads unless the person turns this on.
    @State private var canEdit = false
    @State private var removing: AIConnection?
    @State private var failure: String?

    private var cloud: CloudAccount { CloudAccount.shared }
    private var isFull: Bool { connections.count >= AIConnectionsAPI.limit }

    var body: some View {
        SettingsPage("Connect AI") {
            if !cloud.isSignedIn && !Self.isDemo {
                Text("Sign in to connect AI apps to your pages.")
                    .font(.jfBody)
                    .foregroundStyle(Theme.graphite)
            } else {
                apps
            }
            if let failure {
                Text(verbatim: failure)
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.overdue)
                    .transition(.opacity)
            }
            if !connections.isEmpty {
                links.transition(.opacity)
            }
        }
        .animation(Theme.Motion.quick, value: failure)
        .animation(Theme.Motion.standard, value: connections)
        .navigationDestination(item: $made) { NewAILink(made: $0) }
        .confirmationDialog(
            Text("Remove the link for \(removing?.name ?? "")?"),
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible
        ) {
            Button("Remove Link", role: .destructive) {
                if let removing { remove(removing) }
            }
        } message: {
            Text("The app won't be able to read your pages anymore.")
        }
        .task { await load() }
    }

    // MARK: - Parts

    /// A row for each app; tapping one makes its link.
    private var apps: some View {
        AccountGroup(footer: isFull ? Text("You have \(AIConnectionsAPI.limit) links. Remove one to make another.") : nil) {
            ForEach(AIApp.allCases) { app in
                Button { make(app) } label: {
                    AccountRow(title: Text(app.title), subtitle: Text(app.subtitle)) {
                        AccountIcon(app.glyph)
                    } trailing: {
                        if making == app {
                            ProgressView().controlSize(.small)
                        } else {
                            AccountRowEnd(detail: nil, opens: true)
                        }
                    }
                }
                .buttonStyle(.pressableRow)
                .disabled(making != nil || isFull || isLoading)
            }
            SettingsToggle(Text("Let It Add"), subtitle: Text("New pages and tasks. It never deletes."), isOn: $canEdit)
                .disabled(making != nil)
        }
    }

    /// The links there are, newest first, each with when it was last used.
    private var links: some View {
        AccountGroup("Links") {
            ForEach(connections) { connection in
                SettingsRow(Text(verbatim: connection.name), subtitle: Text(verbatim: usage(connection))) {
                    Button {
                        removing = connection
                    } label: {
                        GlyphIcon(.trash, size: Theme.Icon.m)
                            .foregroundStyle(Theme.graphite)
                            .frame(width: Theme.Control.touch, height: Theme.Control.touch)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(Text("Remove \(connection.name)"))
                }
            }
        }
    }

    private func usage(_ connection: AIConnection) -> String {
        let hint = "··\(connection.hint)"
        let use = connection.lastUsedAt.map { String(localized: "Used \($0.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))") }
            ?? String(localized: "Not used yet")
        return [connection.canWrite ? String(localized: "Can add") : nil, use, hint]
            .compactMap(\.self)
            .joined(separator: " · ")
    }

    // MARK: - Work

    private func load() async {
        defer { isLoading = false }
        if Self.isDemo {
            connections = Self.demoConnections
            return
        }
        guard cloud.isSignedIn else { return }
        do {
            let data = try await SharingClient.send { AIConnectionsAPI.list($0, accessToken: $1) }
            connections = try AIConnectionsAPI.connections(from: data)
        } catch {
            failure = SharingClient.message(error)
        }
    }

    private func make(_ app: AIApp) {
        guard making == nil else { return }
        making = app
        failure = nil
        Task {
            defer { making = nil }
            if Self.isDemo {
                made = MadeLink(app: app, link: AIConnectionsAPI.link(key: String(repeating: "3f9a", count: 16))!, canEdit: canEdit)
                return
            }
            do {
                let data = try await SharingClient.send { AIConnectionsAPI.create($0, accessToken: $1, name: app.linkName, canWrite: canEdit) }
                let new = try AIConnectionsAPI.created(from: data)
                made = MadeLink(app: app, link: new.link, canEdit: canEdit)
                // The next link reads only again, unless the person turns editing on for it too.
                canEdit = false
                await load()
            } catch {
                failure = SharingClient.message(error)
            }
        }
    }

    private func remove(_ connection: AIConnection) {
        failure = nil
        let before = connections
        withAnimation(Theme.Motion.quick) { connections.removeAll { $0.id == connection.id } }
        guard !Self.isDemo else { return }
        Task {
            do {
                _ = try await SharingClient.send { AIConnectionsAPI.revoke($0, accessToken: $1, id: connection.id) }
            } catch {
                connections = before
                failure = SharingClient.message(error)
            }
        }
    }

    // MARK: - Sample

    /// `-aiDemo`: the sheet with two links and no account, for screenshots.
    static var isDemo: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-aiDemo")
        #else
        false
        #endif
    }

    private static var demoConnections: [AIConnection] {
        [
            AIConnection(id: UUID(), name: "Claude", hint: "3f9a",
                         createdAt: .now.addingTimeInterval(-86_400 * 6), lastUsedAt: .now.addingTimeInterval(-60 * 40), canWrite: true),
            AIConnection(id: UUID(), name: "ChatGPT", hint: "b21e",
                         createdAt: .now.addingTimeInterval(-86_400 * 2)),
        ]
    }
}

// MARK: - The link just made

private struct MadeLink: Hashable {
    let app: AIApp
    let link: URL
    let canEdit: Bool
}

/// The link just made, shown whole this once, and how to add it in the app.
private struct NewAILink: View {
    let made: MadeLink
    @State private var copied = false

    var body: some View {
        SettingsPage("Your Link for \(made.app.title)") {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                Text(verbatim: made.link.absoluteString)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(Theme.ink)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(AccountRowMetrics.horizontal)
                    .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
                Button { copy(made.link) } label: {
                    HStack(spacing: Theme.Space.s) {
                        GlyphIcon(copied ? .check : .copy, size: Theme.Icon.m)
                        Text(copied ? "Copied" : "Copy Link")
                    }
                    .frame(maxWidth: .infinity)
                    .contentTransition(.opacity)
                }
                .buttonStyle(.glassProminent)
                .tint(Theme.accent)
                .controlSize(.large)
                .jfFeedback(.jfSuccess, trigger: copied) { _, now in now }
                Text(made.canEdit
                     ? "Anyone with this link can read your pages and add to them. It's shown only now; if you lose it, make a new one."
                     : "Anyone with this link can read your pages. It's shown only now; if you lose it, make a new one.")
                    .font(.footnote)
                    .foregroundStyle(Theme.graphite)
                    .fixedSize(horizontal: false, vertical: true)
            }

            AccountGroup("In \(made.app.title)") {
                ForEach(Array(made.app.steps.enumerated()), id: \.offset) { index, step in
                    StepRow(number: index + 1, text: Text(step))
                }
            }
        }
    }

    private func copy(_ link: URL) {
        #if os(iOS)
        UIPasteboard.general.url = link
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link.absoluteString, forType: .string)
        #endif
        withAnimation(Theme.Motion.quick) { copied = true }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation(Theme.Motion.quick) { copied = false }
        }
    }
}

// MARK: - The apps

private extension AIApp {
    init?(linkName: String) {
        guard let app = Self.allCases.first(where: { $0.linkName == linkName }) else { return nil }
        self = app
    }

    var title: String {
        switch self {
        case .claude: "Claude"
        case .chatGPT: "ChatGPT"
        case .other: String(localized: "Another App")
        }
    }

    var subtitle: LocalizedStringKey {
        switch self {
        case .claude: "As a custom connector"
        case .chatGPT: "As a connector, in developer mode"
        case .other: "Any app that takes an MCP server"
        }
    }

    var glyph: Glyph {
        switch self {
        case .claude: .sparkle
        case .chatGPT: .message
        case .other: .link
        }
    }

    /// How to add the link in the app, a step a row.
    var steps: [LocalizedStringKey] {
        switch self {
        case .claude:
            [
                "Open **Settings → Connectors** in Claude.",
                "Choose **Add custom connector** and give it a name, like Jotfolk.",
                "Paste the link as its URL and choose **Add**.",
            ]
        case .chatGPT:
            [
                "Open **Settings → Apps & Connectors → Advanced** in ChatGPT and turn on **Developer mode**.",
                "Back in **Apps & Connectors**, choose **Create**.",
                "Paste the link as its URL, choose **No authentication** and create it.",
            ]
        case .other:
            [
                "Add a remote MCP server in the app.",
                "Paste the link as its URL. It uses Streamable HTTP and needs no sign-in.",
            ]
        }
    }
}

/// A step in a list of what to do: its number, then the words.
struct StepRow: View {
    let number: Int
    let text: Text

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
            Text(number, format: .number)
                .font(.jfBody.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.graphite)
                .frame(width: 20, alignment: .leading)
                .accessibilityHidden(true)
            text
                .font(.jfBody)
                .foregroundStyle(Theme.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Theme.Space.row)
        .accessibilityElement(children: .combine)
    }
}
