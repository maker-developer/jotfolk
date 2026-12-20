import SwiftUI
import JotfolkCore
import JotfolkDesign
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Connect AI: private links that let other AI apps (Claude, ChatGPT, any app that speaks MCP)
/// search and read the person's pages and to-dos and, on a link made to edit, add pages and
/// to-dos and check them off (never delete or rewrite). Laid out like Account, under one painted mark
/// (`AccountInk.swift`): what a link can do, a new link for each app, and the links there are.
/// A new link is shown whole only once, with how to add it in that app; later only its name,
/// when it was last used and the first characters of its key are known, so it can be removed.
struct ConnectAISheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var connections: [AIConnection] = []
    @State private var isLoading = true
    @State private var making: AIApp?
    @State private var made: (app: AIApp, link: URL, canEdit: Bool)?
    /// Whether the next link may edit; it only reads unless the person turns this on.
    @State private var canEdit = false
    @State private var copied = false
    @State private var removing: AIConnection?
    @State private var failure: String?

    private var cloud: CloudAccount { CloudAccount.shared }
    private var isFull: Bool { connections.count >= AIConnectionsAPI.limit }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    header
                        .jfArrival(0)

                    if !cloud.isSignedIn && !Self.isDemo {
                        Text("Sign in to connect AI apps to your pages.")
                            .font(.jfBody)
                            .foregroundStyle(Theme.graphite)
                            .jfArrival(1)
                    } else if let made {
                        newLink(made.app, link: made.link, canEdit: made.canEdit)
                            .jfArrival(1)
                    } else {
                        apps
                            .jfArrival(1)
                    }

                    if let failure {
                        Text(failure)
                            .font(.jfSecondary)
                            .foregroundStyle(Theme.overdue)
                            .padding(.leading, Theme.Space.xs)
                            .transition(.opacity)
                    }

                    if !connections.isEmpty {
                        links
                            .jfArrival(2)
                    }
                }
                .padding(Theme.Space.xl)
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
                .animation(Theme.Motion.quick, value: failure)
                .animation(Theme.Motion.quick, value: made?.link)
                .animation(Theme.Motion.quick, value: connections)
            }
            .scrollIndicators(.hidden)
            .background(Theme.page)
            .navigationTitle(Text("Connect AI"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(removing: .title)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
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
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 560)
        #endif
    }

    // MARK: - Parts

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            InkMark(.sky, glyph: .link)
                .padding(.bottom, Theme.Space.xs)
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text("Connect AI")
                    .jfText(.heading1)
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("Let Claude, ChatGPT or another AI app search and read your pages and to-dos and, if you allow it, add to them.")
                    .font(.jfBody)
                    .foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// A row for each app; tapping one makes its link.
    private var apps: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            AccountGroup("New Link") {
                AccountRow(title: Text("Can Edit"), subtitle: Text("Adds, never deletes")) {
                    AccountBadge(.pencil, .sage)
                } trailing: {
                    Toggle(isOn: $canEdit) { Text("Can Edit") }
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(Theme.accent)
                }
                .disabled(making != nil)
                ForEach(AIApp.allCases) { app in
                    Button { make(app) } label: {
                        AccountRow(title: Text(app.title), subtitle: Text(app.subtitle)) {
                            app.badge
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
            }
            if isFull {
                Text("You have \(AIConnectionsAPI.limit) links. Remove one to make another.")
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .padding(.leading, Theme.Space.xs)
            }
        }
    }

    /// The link just made, shown whole this once, and how to add it in the app.
    private func newLink(_ app: AIApp, link: URL, canEdit: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                SectionLabel("Your Link for \(app.title)")
                    .padding(.leading, Theme.Space.xs)
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    Text(verbatim: link.absoluteString)
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundStyle(Theme.ink)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(action: { copy(link) }) {
                        HStack(spacing: Theme.Space.xs) {
                            GlyphIcon(copied ? .check : .copy, size: Theme.Icon.s)
                            Text(copied ? "Copied" : "Copy Link")
                        }
                        .frame(maxWidth: .infinity)
                        .contentTransition(.opacity)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.accent)
                    .controlSize(.large)
                }
                .padding(AccountRowMetrics.horizontal)
                .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
                Text(canEdit
                     ? "Anyone with this link can read your pages and add to them. It's shown only now; if you lose it, make a new one."
                     : "Anyone with this link can read your pages. It's shown only now; if you lose it, make a new one.")
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .padding(.horizontal, Theme.Space.xs)
                    .fixedSize(horizontal: false, vertical: true)
            }

            AccountGroup("In \(app.title)") {
                ForEach(Array(app.steps.enumerated()), id: \.offset) { index, step in
                    ConnectStep(number: index + 1, ink: index.isMultiple(of: 2) ? .sky : .sage, text: step)
                }
            }

            Button("Done") {
                withAnimation(Theme.Motion.quick) { made = nil }
            }
            .font(.jfLabel)
            .buttonStyle(.pressable)
            .foregroundStyle(Theme.graphite)
            .frame(maxWidth: .infinity)
        }
    }

    /// The links there are, newest first, each with when it was last used.
    private var links: some View {
        AccountGroup("Links") {
            ForEach(connections) { connection in
                AccountRow(title: Text(verbatim: connection.name), subtitle: Text(usage(connection))) {
                    (AIApp(linkName: connection.name) ?? .other).badge
                } trailing: {
                    Button {
                        removing = connection
                    } label: {
                        GlyphIcon(.trash, size: Theme.Icon.s + 2)
                            .foregroundStyle(Theme.graphite)
                            .frame(width: 36, height: 36)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(Text("Remove \(connection.name)"))
                    .help(Text("Remove Link"))
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func usage(_ connection: AIConnection) -> String {
        let hint = "··\(connection.hint)"
        let use = connection.lastUsedAt.map { String(localized: "Used \($0.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))") }
            ?? String(localized: "Not used yet")
        return [connection.canWrite ? String(localized: "Can edit") : nil, use, hint]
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
                made = (app, AIConnectionsAPI.link(key: String(repeating: "3f9a", count: 16))!, canEdit)
                return
            }
            do {
                let data = try await SharingClient.send { AIConnectionsAPI.create($0, accessToken: $1, name: app.linkName, canWrite: canEdit) }
                let new = try AIConnectionsAPI.created(from: data)
                withAnimation(Theme.Motion.quick) { made = (app, new.link, canEdit) }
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

    @ViewBuilder var badge: some View {
        switch self {
        case .claude: AccountBadge(.sparkle, .peach)
        case .chatGPT: AccountBadge(.message, .sage)
        case .other: AccountBadge(.link, .sky)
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

/// A step, as a row of Account's: its number on a dab of paint, then what to do.
private struct ConnectStep: View {
    let number: Int
    let ink: AccountInk
    let text: LocalizedStringKey

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            InkDot(ink: ink, number: number)
                .accessibilityHidden(true)
            Text(text)
                .font(.jfBody)
                .foregroundStyle(Theme.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, AccountRowMetrics.row)
        .padding(.vertical, Theme.Space.row)
        .frame(minHeight: 52)
        .accessibilityElement(children: .combine)
    }
}
