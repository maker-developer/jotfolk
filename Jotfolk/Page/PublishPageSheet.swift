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
    private var link: URL? { Self.isDemo ? URL(string: "https://jotfolk.com/p/4f2a91c0be") : store?.link(of: page.uuid) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    if !CloudAccount.shared.isSignedIn, !Self.isDemo {
                        Text("Sign in to publish pages.")
                            .font(.jfBody)
                            .foregroundStyle(Theme.graphite)
                    } else {
                        SettingsToggle(
                            Text(verbatim: page.displayTitle),
                            subtitle: link == nil ? Text("Anyone with the link will read it, without an account. Its subpages and comments stay private.")
                                : Text("On the web. Your changes show a few seconds after you make them."),
                            isOn: Binding(get: { link != nil }, set: { on in Task { await set(on) } })
                        )
                        .disabled(isWorking)
                        if let link {
                            address(link).transition(.opacity)
                        }
                        if let failure {
                            Text(verbatim: failure)
                                .font(.jfSecondary)
                                .foregroundStyle(Theme.overdue)
                                .fixedSize(horizontal: false, vertical: true)
                                .transition(.opacity)
                        }
                    }
                }
                .frame(maxWidth: 560, alignment: .leading)
                .padding(.horizontal, Theme.Space.l)
                .padding(.top, Theme.Space.m)
                .padding(.bottom, Theme.Space.xl)
                .frame(maxWidth: .infinity)
                .animation(Theme.Motion.standard, value: link)
                .animation(Theme.Motion.quick, value: failure)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Theme.page)
            .navigationTitle(Text("Publish"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .sheetClose()
            .task { await store?.refresh(force: true) }
        }
        .presentationDetents([.medium, .large])
    }

    /// Where it is: touch it to copy it; send it or open it from its buttons.
    private func address(_ link: URL) -> some View {
        HStack(spacing: Theme.Space.xs) {
            Button(action: copy) {
                HStack(spacing: Theme.Space.s) {
                    GlyphIcon(copied ? .check : .copy, size: Theme.Icon.m)
                        .foregroundStyle(copied ? Theme.accent : Theme.graphite)
                    Text(verbatim: copied ? String(localized: "Copied") : link.absoluteString.replacingOccurrences(of: "https://", with: ""))
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .contentTransition(.opacity)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 52)
                .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(Text("Copy Link"))
            ShareLink(item: link) { addressIcon(.upload) }
                .buttonStyle(.pressable)
                .accessibilityLabel(Text("Send Link"))
            Button { openURL(link) } label: { addressIcon(.externalLink) }
                .buttonStyle(.pressable)
                .accessibilityLabel(Text("Open"))
        }
        .padding(.leading, Theme.Space.l)
        .padding(.trailing, Theme.Space.s)
        .background(Theme.paper, in: .capsule)
        .jfFeedback(.jfSuccess, trigger: copied) { _, now in now }
    }

    private func addressIcon(_ glyph: Glyph) -> some View {
        GlyphIcon(glyph, size: Theme.Icon.m)
            .foregroundStyle(Theme.ink2)
            .frame(width: Theme.Control.touch, height: Theme.Control.touch)
            .contentShape(.rect)
    }

    /// `-shareDemo`: published, with no account and no server, for screenshots.
    private static var isDemo: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-shareDemo")
        #else
        false
        #endif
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
