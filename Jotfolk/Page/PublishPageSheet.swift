import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Puts a page on the web, for anyone with its link to read, or takes it off. While it's on,
/// its copy follows the page's changes.
struct PublishPageSheet: View {
    let page: Page
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL

    @State private var isWorking = false
    @State private var failure: String?
    @State private var copied = false

    private var store: PublishStore? { AccountSpaces.shared.current?.sync.published }
    private var link: URL? { store?.link(of: page.uuid) }

    var body: some View {
        NavigationStack {
            List {
                Section { InkSheetHeader(ink: .sage, glyph: .globe, title: page.displayTitle) }
                if !CloudAccount.shared.isSignedIn {
                    Section { Text("Sign in to publish pages.").foregroundStyle(Theme.graphite) }
                } else {
                    Section {
                        Toggle(isOn: Binding(get: { link != nil }, set: { on in Task { await set(on) } })) {
                            Label("Publish to Web", glyph: .globe)
                        }
                        .tint(Theme.accent)
                        .disabled(isWorking)
                    } footer: {
                        if let failure {
                            Text(failure).foregroundStyle(Theme.overdue)
                        } else if link != nil {
                            Text("Anyone with the link can read it. Your changes show a few seconds after you make them.")
                        } else {
                            Text("Anyone with the link can read it, without an account. Subpages and comments stay private.")
                        }
                    }
                    if let link {
                        Section("Link") {
                            Text(link.absoluteString)
                                .font(.jfSecondary)
                                .foregroundStyle(Theme.graphite)
                                .textSelection(.enabled)
                                .lineLimit(2)
                            Button(action: copy) {
                                Label(copied ? "Copied" : "Copy Link", glyph: copied ? .check : .copy)
                            }
                            ShareLink(item: link) {
                                Label("Send Link", glyph: .upload)
                            }
                            Button { openURL(link) } label: {
                                Label("Open", glyph: .externalLink)
                            }
                        }
                    }
                }
            }
            .jfGroupedBackground()
            .navigationTitle(Text("Publish"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await store?.refresh(force: true) }
        }
        .presentationDetents([.medium, .large])
    }

    private func set(_ on: Bool) async {
        guard let store, !isWorking else { return }
        isWorking = true
        failure = nil
        defer { isWorking = false }
        do {
            if on {
                try await store.publish(page, repository: PageRepository(context: modelContext))
            } else {
                try await store.unpublish(page.uuid)
            }
        } catch let error as PublishStore.Failure {
            failure = error.localizedDescription
        } catch {
            failure = SharingClient.message(error)
        }
    }

    private func copy() {
        guard let link else { return }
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

/// In a page's line under the title, while it's on the web.
struct PublishedMark: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                GlyphIcon(.globe, size: Theme.Icon.s)
                Text("On the web")
            }
        }
        .buttonStyle(.pressable)
    }
}
