#if os(iOS)
import SwiftUI
import SwiftData
import WebKit
import JotfolkCore
import JotfolkDesign

/// The browser over the app: the page from edge to edge with one line of glass at its foot, or a
/// small window in a corner, live, that the person moves and touches to make whole. While Jot is on
/// the page the line says what it's doing, and what it needs is asked right above, in the app's own
/// card and never the page's.
struct BrowserLayer: View {
    @State private var browser = JotBrowser.shared
    /// Where the small window was left: which side, and how far down.
    @State private var isLeft = false
    @State private var down: CGFloat = 0
    @State private var drag = CGSize.zero
    /// The person is writing where to go.
    @State private var isWriting = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(AppModel.self) private var appModel

    /// How wide the small window is: a phone's page is tall and an iPad's is wide.
    private static func small(_ width: CGFloat) -> CGFloat { width > 700 ? 210 : 104 }

    var body: some View {
        GeometryReader { proxy in
            if browser.size != .closed {
                let isSmall = browser.size == .small
                let full = CGSize(width: proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing,
                                  height: proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom)
                // By the field of Jot's thread when it's in front; else floating, where it was left.
                let dock = isSmall && appModel.stage.showsThread(of: AgentStage.jot) ? browser.dock : nil
                let width = dock?.width ?? Self.small(full.width), scale = isSmall ? width / full.width : 1
                let window = CGSize(width: width, height: dock?.height ?? full.height * scale)
                let foot = full.height - window.height - proxy.safeAreaInsets.bottom - 74
                let place = dock?.origin ?? CGPoint(x: (isLeft ? 14 : full.width - window.width - 14) + drag.width, y: min(max(foot + down, proxy.safeAreaInsets.top + 8), foot) + drag.height)
                ZStack(alignment: .topLeading) {
                    BrowserPageView(browser: browser)
                        .frame(width: full.width, height: full.height)
                        .scaleEffect(scale, anchor: .topLeading)
                        .frame(width: isSmall ? window.width : full.width, height: isSmall ? window.height : full.height, alignment: .topLeading)
                        .clipShape(.rect(cornerRadius: dock != nil ? BrowserDock.corner : isSmall ? 20 : 0, style: .continuous))
                        .allowsHitTesting(!isSmall)
                        .overlay { if isSmall, dock == nil { smallCover } }
                        .shadow(color: .black.opacity(isSmall && dock == nil ? 0.18 : 0), radius: 18, y: 8)
                        .offset(x: isSmall ? place.x : 0, y: isSmall ? place.y : 0)
                        .gesture(DragGesture(minimumDistance: 6).onChanged { drag = $0.translation }.onEnded { end in
                            let landed = place.x - drag.width + end.predictedEndTranslation.width + window.width / 2
                            withAnimation(reduceMotion ? nil : Theme.Motion.lively) {
                                isLeft = landed < full.width / 2
                                down = min(max(down + end.predictedEndTranslation.height, -full.height), 0)
                                drag = .zero
                            }
                        }, isEnabled: isSmall && dock == nil)
                        .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.12), value: dock == nil)
                }
                .frame(width: full.width, height: full.height, alignment: .topLeading)
                .offset(x: -proxy.safeAreaInsets.leading, y: -proxy.safeAreaInsets.top)
                .accessibilityAddTraits(isSmall ? [] : .isModal)
                .transition(AnyTransition.move(edge: .bottom).combined(with: .opacity).jfMotion())
                if !isSmall {
                    BrowserBar(browser: browser, isWriting: $isWriting)
                        // In the page's own light: the app's can be the other one.
                        .environment(\.colorScheme, browser.url == nil ? colorScheme : browser.immersion.isDark ? .dark : .light)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        // The keyboard is the page's unless it's for the address: nothing goes up with
                        // it to cover what's being filled in.
                        .ignoresSafeArea(.keyboard, edges: isWriting ? [] : .bottom)
                        .transition(.opacity)
                }
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.48, bounce: 0.14), value: browser.size)
        .alert(Text(verbatim: browser.dialog?.site ?? ""), isPresented: Binding(get: { browser.dialog != nil }, set: { if !$0 { browser.dialog?.answer(false) } }), presenting: browser.dialog) { dialog in
            Button("OK") { dialog.answer(true) }
            if dialog.canRefuse { Button("Cancel", role: .cancel) { dialog.answer(false) } }
        } message: { Text(verbatim: $0.words) }
        #if DEBUG
        .onAppear(perform: openForScreenshots)
        #endif
    }

    /// Over the small window: a touch makes it whole, and its X closes it.
    private var smallCover: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder(browser.line == nil ? Theme.line : Theme.accent, lineWidth: browser.line == nil ? 0.75 : 2)
            .contentShape(.rect(cornerRadius: 20))
            .onTapGesture { browser.show(.whole) }
            .accessibilityElement()
            .accessibilityLabel(Text("Browser"))
            .accessibilityValue(Text(verbatim: browser.line ?? browser.site))
            .accessibilityAddTraits(.isButton)
            .overlay(alignment: .topTrailing) {
                Button { browser.close() } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.ink).frame(width: 24, height: 24)
                        .glassEffect(.regular, in: .circle)
                        .padding(5)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Close"))
            }
    }

    #if DEBUG
    /// Screenshots: `-browser <address>` opens it; `-browserSmall` in its small window.
    private func openForScreenshots() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-browser") else { return }
        browser.open(index + 1 < arguments.count ? BrowserAddress.url(arguments[index + 1]) : nil)
        if arguments.contains("-browserSmall") { Task { try? await Task.sleep(for: .seconds(2)); browser.show(.small) } }
    }
    #endif
}

/// The browser made small, by the field of Jot's thread: the page, live, in a little pane of its own,
/// where it is and what Jot is on. It takes a line of the thread and covers none of it.
struct BrowserDock: View {
    let browser: JotBrowser
    static let corner: CGFloat = 11
    @State private var frame: CGRect?

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            Button { browser.show(.whole) } label: {
                HStack(spacing: Theme.Space.m) {
                    // The page itself comes here, from the layer over everything.
                    RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
                        .fill(Theme.page)
                        .frame(width: 42, height: 46)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0; browser.dock = $0 }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: browser.site.isEmpty ? String(localized: "Browser") : browser.site).font(.jfSecondary.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(1)
                        Text(verbatim: browser.line ?? browser.title).font(.footnote).foregroundStyle(Theme.graphite).lineLimit(1).contentTransition(.opacity)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .accessibilityElement(children: .combine)
            .accessibilityHint(Text("Opens the page"))
            Button { browser.close() } label: {
                Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.graphite).frame(width: 40, height: 44).contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(Text("Close Browser"))
        }
        .padding(.leading, 9)
        .padding(.trailing, 6)
        .padding(.vertical, 8)
        .animation(Theme.Motion.quick, value: browser.line)
        .glassEffect(.regular, in: .rect(cornerRadius: 22, style: .continuous))
        // Another tab in front: it floats there, and comes back here with the thread.
        .onAppear { if let frame { browser.dock = frame } }
        .onDisappear { browser.dock = nil }
    }
}

/// The page itself, or what's in its place.
private struct BrowserPageView: View {
    let browser: JotBrowser

    var body: some View {
        ZStack {
            Theme.page
            if let view = browser.webView, browser.url != nil || browser.isLoading {
                ImmersiveWeb(webView: view, immersion: browser.immersion).id(ObjectIdentifier(view))
            }
            if let problem = browser.problem {
                VStack(spacing: Theme.Space.m) {
                    Text("It couldn't be opened").font(.jfHeading3).foregroundStyle(Theme.ink)
                    Text(verbatim: problem).font(.jfSecondary).foregroundStyle(Theme.graphite).multilineTextAlignment(.center)
                    Button("Try Again") { browser.reload() }.buttonStyle(.glass).tint(Theme.ink)
                }
                .padding(Theme.Space.xl)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.page)
            }
        }
    }
}

// MARK: - The bar

private struct BrowserBar: View {
    let browser: JotBrowser
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @Binding var isWriting: Bool
    @State private var address = ""
    @State private var failure: String?
    @State private var showsPasswords = false
    @FocusState private var isFocused: Bool
    @Namespace private var glass

    private var assistant: AssistantModel { appModel.assistant }

    var body: some View {
        VStack(spacing: Theme.Space.s) {
            if case .permission(let permission) = assistant.openRequest, permission.action == .webHandOver {
                turn(permission).transition(AnyTransition.opacity.combined(with: .offset(y: 16)).jfMotion())
            } else if let request = assistant.openRequest {
                RequestPanel(request: request, quizAnswers: assistant.quizAnswers, onQuizAnswer: assistant.recordQuizAnswer) { reply in
                    assistant.respond(reply, openPageID: appModel.visiblePageID, context: modelContext)
                }
                .id(request)
                .transition(AnyTransition.opacity.combined(with: .offset(y: 16)).jfMotion())
            } else if let offer = browser.offer {
                keep(offer).transition(AnyTransition.opacity.combined(with: .offset(y: 16)).jfMotion())
            }
            if let failure {
                Text(verbatim: failure)
                    .font(.jfSecondary).foregroundStyle(Theme.overdue).multilineTextAlignment(.center)
                    .padding(.horizontal, Theme.Space.l).padding(.vertical, Theme.Space.s)
                    .glassEffect(.regular, in: .capsule)
                    .transition(.opacity)
            }
            HStack(spacing: Theme.Space.s) {
                if !isWriting {
                    round("chevron.down", "Make Small") { browser.show(.small) }
                }
                capsule
                if isWriting {
                    round("xmark", "Cancel") { stopWriting() }
                } else if assistant.isThinking, browser.line != nil {
                    round("stop.fill", "Stop") { assistant.stop() }
                } else {
                    menu
                }
            }
        }
        .frame(maxWidth: 600)
        .padding(.horizontal, Theme.Space.l)
        .padding(.bottom, Theme.Space.s)
        .animation(Theme.Motion.standard, value: assistant.openRequest)
        .animation(Theme.Motion.standard, value: browser.offer)
        .animation(Theme.Motion.standard, value: isWriting)
        .animation(Theme.Motion.quick, value: browser.line)
        .animation(Theme.Motion.quick, value: failure)
        .onAppear { if browser.url == nil, browser.line == nil { write() } }
        .task(id: failure) {
            guard failure != nil, (try? await Task.sleep(for: .seconds(5))) != nil else { return }
            failure = nil
        }
        .sheet(isPresented: $showsPasswords) {
            NavigationStack { PasswordSettings().sheetClose() }.presentationBackground(Theme.page)
        }
    }

    private func round(_ symbol: String, _ name: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Theme.ink)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 48, height: 48)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(Text(name))
    }

    /// Where one is, or what Jot is on; touched, it's for writing where to go.
    private var capsule: some View {
        HStack(spacing: Theme.Space.s) {
            if isWriting {
                TextField("Search or address", text: $address)
                    .textFieldStyle(.plain)
                    .font(.jfBody)
                    .foregroundStyle(Theme.ink)
                    .focused($isFocused)
                    .keyboardType(.webSearch)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit(go)
                    .padding(.horizontal, Theme.Space.l)
            } else {
                if browser.canGoBack, browser.line == nil {
                    Button { browser.goBack() } label: {
                        Image(systemName: "chevron.left").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.ink).frame(width: 44, height: 48).contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(Text("Back"))
                }
                Button(action: write) {
                    HStack(spacing: Theme.Space.s) {
                        if let line = browser.line {
                            AgentCursor(.jot, mood: .reading, size: 22, hasShadow: false)
                            Text(verbatim: line).lineLimit(1).truncationMode(.tail).contentTransition(.opacity)
                        } else {
                            if browser.isSecure { Image(systemName: "lock.fill").font(.system(size: 11)).foregroundStyle(Theme.graphite).accessibilityLabel(Text("Secure")) }
                            Text(verbatim: browser.site.isEmpty ? String(localized: "Search or address") : browser.site).lineLimit(1).truncationMode(.head)
                        }
                    }
                    .font(.jfSecondary.weight(.medium))
                    .foregroundStyle(browser.site.isEmpty && browser.line == nil ? Theme.graphite : Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .disabled(browser.line != nil)
                .padding(.trailing, browser.canGoBack && browser.line == nil ? 44 : 0)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 48)
        .overlay(alignment: .bottomLeading) {
            // How far the page has come, along the foot of the line.
            if browser.isLoading {
                GeometryReader { proxy in
                    Capsule().fill(Theme.accent).frame(width: proxy.size.width * browser.progress, height: 2).frame(maxHeight: .infinity, alignment: .bottom)
                }
                .padding(.horizontal, 20)
                .animation(Theme.Motion.standard, value: browser.progress)
                .transition(.opacity)
                .accessibilityHidden(true)
            }
        }
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    private var menu: some View {
        Menu {
            let logins = Vault.shared.logins(for: browser.url)
            if !logins.isEmpty {
                Section {
                    ForEach(logins) { login in
                        Button { signIn(login) } label: { Label { Text("Sign in as \(login.username)") } icon: { Image(systemName: "key") } }
                    }
                }
            }
            Section {
                Button(action: ask) { Label("Ask Jot About This", systemImage: "cursorarrow") }
                Button { browser.reload() } label: { Label("Reload", systemImage: "arrow.clockwise") }
                if let url = browser.url, browser.isSecure {
                    ShareLink(item: url) { Label("Share…", systemImage: "square.and.arrow.up") }
                    Button { openURL(url) } label: { Label("Open in Safari", systemImage: "safari") }
                }
            }
            Section {
                Button { showsPasswords = true } label: { Label("Passwords", systemImage: "key") }
                Button(role: .destructive) { browser.close() } label: { Label("Close Browser", systemImage: "xmark") }
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.ink).frame(width: 48, height: 48).contentShape(.circle)
        }
        .menuIndicator(.hidden)
        .glassEffect(.regular.interactive(), in: .circle)
        .tint(Theme.ink)
        .accessibilityLabel(Text("More"))
    }

    /// Signed in by hand: whether to keep it for the next time.
    private func keep(_ offer: JotBrowser.Offer) -> some View {
        RequestCard(title: Text("Keep this password?"), subtitle: Text(verbatim: offer.username.isEmpty ? offer.site : "\(offer.username) · \(offer.site)"), hasContent: false) {
            EmptyView()
        } actions: {
            HStack(spacing: Theme.Space.m) {
                RequestButton("Not Now", kind: .quiet) { answer(false) }
                RequestButton("Save", kind: .primary) { answer(true) }
            }
        }
    }

    /// What the person has to do on the page, in one line that leaves the page to be used.
    private func turn(_ permission: AssistantPermissionRequest) -> some View {
        func reply(_ reply: AssistantModel.RequestReply) { assistant.respond(reply, openPageID: appModel.visiblePageID, context: modelContext) }
        return HStack(spacing: Theme.Space.xs) {
            Button { reply(.decline) } label: {
                Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.graphite).frame(width: 40, height: 44).contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(Text("Leave It"))
            VStack(alignment: .leading, spacing: 0) {
                Text("It's your turn").font(.footnote).foregroundStyle(Theme.graphite)
                Text(verbatim: permission.target).font(.jfSecondary.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button { reply(.allow(always: false)) } label: {
                Text("Done").font(.jfSecondary.weight(.semibold)).foregroundStyle(Theme.onAccent).padding(.horizontal, Theme.Space.l).frame(minHeight: 40).background(Theme.accent, in: .capsule).contentShape(.capsule)
            }
            .buttonStyle(.pressable)
        }
        .padding(.leading, Theme.Space.xs)
        .padding(.trailing, 10)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .rect(cornerRadius: 28, style: .continuous))
    }

    private func answer(_ keeps: Bool) {
        do { try browser.answerOffer(keeps) } catch { failure = error.localizedDescription }
    }

    // MARK: Going

    private func write() {
        address = browser.url?.absoluteString ?? ""
        isWriting = true
        isFocused = true
    }

    private func stopWriting() {
        isWriting = false
        isFocused = false
        if browser.url == nil { browser.close() }
    }

    private func go() {
        let words = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        if let url = BrowserAddress.url(words) {
            browser.goByHand(to: url)
        } else {
            var search = URLComponents(string: "https://duckduckgo.com/")!
            search.queryItems = [URLQueryItem(name: "q", value: words)]
            if let url = search.url { browser.goByHand(to: url) }
        }
        isWriting = false
        isFocused = false
    }

    private func signIn(_ login: SavedLogin) {
        Task {
            do { try await browser.signInByHand(login) } catch { failure = (error as? JotBrowser.Trouble)?.said ?? error.localizedDescription }
        }
    }

    private func ask() {
        browser.show(.small)
        appModel.composerDraft = String(localized: "About \(browser.site), which I have open: ")
        appModel.openJot()
        appModel.composerFocusRequest += 1
    }
}

extension JotBrowser.Trouble {
    /// For the person, in their language; the model's words are for the model.
    var said: String { String(localized: "It couldn't sign in here. Do it by hand this time.") }
}
#endif
