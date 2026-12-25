#if os(iOS)
import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The line of glass at the foot of the page: where one is, what Jot is on, and what can be done. It
/// folds to a word while one reads down, moves between the tabs with a swipe, and what the page or Jot
/// needs is asked just above it.
struct BrowserBar: View {
    let browser: JotBrowser
    @Binding var isWriting: Bool
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @State private var library = BrowserLibrary.shared
    @State private var address = ""
    @State private var showsPasswords = false
    @State private var showsSettings = false
    @State private var pull = CGSize.zero
    @FocusState private var isFocused: Bool

    private var assistant: AssistantModel { appModel.assistant }
    /// Whoever is on this page or asks for something on it: Jot, or one of the agents.
    private var partner: Partner { appModel.webPartner }
    private var request: AssistantRequest? { partner.request }
    /// Reading down the page, with nothing to answer: only where one is.
    private var isFolded: Bool { !isWriting && request == nil && browser.offer == nil && browser.line == nil && browser.front?.isReading == true }

    var body: some View {
        VStack(spacing: Theme.Space.s) {
            if case .permission(let permission) = request, permission.action == .webHandOver || ([.webLogin, .webCode].contains(permission.action) && browser.signsOnPage) {
                turn(permission).transition(rise)
            } else if let request {
                RequestPanel(request: request, quizAnswers: partner.isJot ? assistant.quizAnswers : [], onQuizAnswer: assistant.recordQuizAnswer) { reply in
                    partner.reply(reply, context: modelContext)
                }
                .id(request)
                .transition(rise)
            } else if let offer = browser.offer, !isWriting {
                keep(offer).transition(rise)
            }
            if let toast = browser.toast {
                Text(verbatim: toast)
                    .font(.jfSecondary).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
                    .padding(.horizontal, Theme.Space.l).padding(.vertical, 10)
                    .glassEffect(.regular, in: .capsule)
                    .transition(rise)
            }
            if isWriting { BrowserSuggestions(browser: browser, words: address, onGo: go, onAsk: askJot).transition(rise) }
            if isFolded { folded.transition(AnyTransition.opacity.combined(with: .scale(scale: 0.9)).jfMotion()) } else { line.transition(.opacity) }
        }
        .frame(maxWidth: 600)
        .padding(.horizontal, isFolded ? 0 : Theme.Space.l)
        .padding(.bottom, isFolded ? 0 : Theme.Space.s)
        .animation(Theme.Motion.standard, value: request)
        .animation(Theme.Motion.standard, value: browser.offer)
        .animation(Theme.Motion.standard, value: isWriting)
        .animation(Theme.Motion.standard, value: isFolded)
        .animation(Theme.Motion.quick, value: browser.line)
        .animation(Theme.Motion.quick, value: browser.toast)
        .task(id: browser.toast) {
            guard browser.toast != nil, (try? await Task.sleep(for: .seconds(4))) != nil else { return }
            browser.toast = nil
        }
        .sheet(isPresented: $showsPasswords) { NavigationStack { PasswordSettings().sheetClose() }.presentationBackground(Theme.page) }
        .sheet(isPresented: $showsSettings) { NavigationStack { BrowserSettings().sheetClose() }.presentationBackground(Theme.page) }
        .sheet(item: Binding(get: { browser.reading }, set: { browser.reading = $0 })) { article in
            BrowserReader(article: article, onKeep: keepArticle)
        }
    }

    private var rise: AnyTransition { AnyTransition.opacity.combined(with: .offset(y: 16)).jfMotion() }

    // MARK: The line

    private var line: some View {
        HStack(spacing: Theme.Space.s) {
            if !isWriting { round("chevron.down", "Make Small") { browser.show(browser.front == nil && browser.ownTabs.isEmpty ? .closed : .small) } }
            capsule
            if isWriting {
                round("xmark", "Cancel") { stopWriting() }
            } else if browser.line != nil, partner.isWorking {
                round("stop.fill", "Stop") { partner.stop() }
            } else {
                menu
            }
        }
    }

    private var folded: some View {
        Button { browser.front?.unfold() } label: {
            HStack(spacing: 5) {
                if browser.isSecure { Image(systemName: "lock.fill").font(.system(size: Theme.Size.micro)).foregroundStyle(Theme.graphite) }
                Text(verbatim: browser.site).lineLimit(1)
            }
            .font(.footnote.weight(.medium)).foregroundStyle(Theme.ink)
            .padding(.horizontal, 14).frame(height: 30)
            .glassEffect(.regular.interactive(), in: .capsule)
            .padding(.horizontal, 30).padding(.top, 10)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("Shows the bar"))
    }

    private func round(_ symbol: String, _ name: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: Theme.Size.title, weight: .medium))
                .foregroundStyle(Theme.ink)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 48, height: 48)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(Text(name))
    }

    /// Where one is, or what Jot is on; touched, it's for writing where to go. To the sides, the tabs
    /// beside; up, all of them; down, out of the way.
    private var capsule: some View {
        HStack(spacing: 0) {
            if isWriting {
                TextField("Search, address or ask \(Crew.shared.front.name)", text: $address)
                    .textFieldStyle(.plain)
                    .font(.jfBody)
                    .foregroundStyle(Theme.ink)
                    .focused($isFocused)
                    .keyboardType(.webSearch)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit { go(address) }
                    .padding(.horizontal, Theme.Space.l)
                    .onAppear { isFocused = true }
            } else {
                let works = browser.line != nil
                if browser.canGoBack, !works {
                    small("chevron.left", "Back") { browser.goBack() }
                } else if !works { Color.clear.frame(width: 44, height: 1) }
                Button(action: write) {
                    HStack(spacing: Theme.Space.s) {
                        if let line = browser.line, let tab = browser.front {
                            AgentCursor(look(of: tab), mood: .reading, size: 22, hasShadow: false)
                            Text(verbatim: line).lineLimit(1).truncationMode(.tail).contentTransition(.opacity)
                        } else {
                            if browser.isSecure { Image(systemName: "lock.fill").font(.system(size: Theme.Size.note)).foregroundStyle(Theme.graphite).accessibilityLabel(Text("Secure")) }
                            Text(verbatim: browser.site.isEmpty ? String(localized: "Search") : browser.site).lineLimit(1).truncationMode(.head)
                        }
                    }
                    .font(.jfSecondary.weight(.medium))
                    .foregroundStyle(browser.site.isEmpty && !works ? Theme.graphite : Theme.ink)
                    .padding(.horizontal, works ? Theme.Space.m : 0)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .disabled(works)
                if !works { quick }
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
        .offset(x: pull.width * 0.35, y: pull.height * 0.2)
        .simultaneousGesture(DragGesture(minimumDistance: 14).onChanged { pull = $0.translation }.onEnded { end in
            let far = end.predictedEndTranslation
            withAnimation(Theme.Motion.lively) {
                pull = .zero
                guard browser.line == nil else { return }
                if abs(far.width) > abs(far.height) { if abs(far.width) > 70 { browser.step(far.width < 0 ? 1 : -1) } } else if far.height < -50 { openTabs() } else if far.height > 60 { browser.show(.small) }
            }
        }, isEnabled: !isWriting)
        .accessibilityAction(named: Text("Tabs")) { openTabs() }
    }

    private func look(of tab: BrowserTab) -> CursorLook { appModel.stage.actors.first { $0.id == tab.worker ?? browser.hand(on: tab)?.id }?.look ?? .jot }

    private func small(_ symbol: String, _ name: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: Theme.Size.control, weight: .medium)).foregroundStyle(Theme.ink).contentTransition(.symbolEffect(.replace)).frame(width: 44, height: 48).contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(name))
    }

    /// The one they've picked to have at hand.
    @ViewBuilder private var quick: some View {
        switch library.quick {
        case .tabs:
            Button(action: openTabs) {
                Text(verbatim: "\(max(browser.tabs.count, 1))").font(.system(size: Theme.Size.note, weight: .bold, design: .rounded)).foregroundStyle(Theme.ink).contentTransition(.numericText())
                    .frame(minWidth: 21, minHeight: 21).overlay { RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).strokeBorder(Theme.ink, lineWidth: 1.7) }
                    .frame(width: 44, height: 48).contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(Text("Tabs"))
            .accessibilityValue(Text(verbatim: "\(browser.tabs.count)"))
        case .askJot:
            Button(action: ask) { AgentCursor(Crew.shared.front.look, size: 22, hasShadow: false).frame(width: 44, height: 48).contentShape(.rect) }.buttonStyle(.pressable).accessibilityLabel(Text("Ask \(Crew.shared.front.name)"))
        case .reload: small(browser.isLoading ? "xmark" : "arrow.clockwise", "Reload") { browser.isLoading ? browser.webView?.stopLoading() : browser.reload() }
        case .favorite: small(library.isFavorite(browser.url) ? "star.fill" : "star", "Favorite") { library.toggleFavorite(browser.url, title: browser.title) }
        case .share:
            if let url = browser.url { ShareLink(item: url) { Image(systemName: "square.and.arrow.up").font(.system(size: Theme.Size.control, weight: .medium)).foregroundStyle(Theme.ink).frame(width: 44, height: 48).contentShape(.rect) }.buttonStyle(.pressable) } else { Color.clear.frame(width: 44, height: 1) }
        case .read: small("text.page", "Reading View") { read() }
        }
    }

    // MARK: What can be done

    private var menu: some View {
        Menu {
            if let url = browser.url {
                ControlGroup {
                    Button { library.toggleFavorite(url, title: browser.title) } label: { Label("Favorite", systemImage: library.isFavorite(url) ? "star.fill" : "star") }
                    ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
                    Button { browser.find() } label: { Label("Find", systemImage: "magnifyingglass") }
                    Button { browser.reload() } label: { Label("Reload", systemImage: "arrow.clockwise") }
                }
                let logins = Vault.shared.logins(for: url)
                if !logins.isEmpty {
                    Section {
                        ForEach(logins) { login in
                            Button { signIn(login) } label: { Label { Text("Sign in as \(login.username)") } icon: { Image(systemName: "key") } }
                        }
                    }
                }
                Section {
                    Button(action: ask) { Label("Ask \(Crew.shared.front.name) About This", systemImage: "cursorarrow") }
                    Button(action: sumUp) { Label("\(Crew.shared.front.name), Sum It Up", systemImage: "text.append") }
                    Button(action: keepPage) { Label("Save to My Notes", systemImage: "note.text.badge.plus") }
                }
                Section {
                    Button { read() } label: { Label("Reading View", systemImage: "text.page") }
                    Menu {
                        Picker(selection: Binding(get: { browser.textSize }, set: { browser.textSize = $0 })) {
                            ForEach([0.85, 1, 1.15, 1.3, 1.5], id: \.self) { Text(verbatim: "\(Int(($0 * 100).rounded())) %").tag($0) }
                        } label: { EmptyView() }
                    } label: { Label("Text Size", systemImage: "textformat.size") }
                    Button { browser.toggleDesktop() } label: { Label(browser.front?.isDesktop == true ? "Phone Version" : "Computer Version", systemImage: browser.front?.isDesktop == true ? "iphone" : "desktopcomputer") }
                    if browser.isSecure { Button { openURL(url) } label: { Label("Open in Safari", systemImage: "safari") } }
                }
            }
            Section {
                Button { withAnimation(Theme.Motion.standard) { browser.newTab() } } label: { Label("New Tab", systemImage: "plus") }
                Button(action: openTabs) { Label("Tabs", systemImage: "square.on.square") }
                Button { showsPasswords = true } label: { Label("Passwords", systemImage: "key") }
                Button { showsSettings = true } label: { Label("Browser Settings", systemImage: "slider.horizontal.3") }
            }
            Section { Button(role: .destructive) { browser.close() } label: { Label("Close Browser", systemImage: "xmark") } }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: Theme.Size.title, weight: .medium)).foregroundStyle(Theme.ink).frame(width: 48, height: 48).contentShape(.circle)
        }
        .menuIndicator(.hidden)
        .menuOrder(.fixed)
        .glassEffect(.regular.interactive(), in: .circle)
        .tint(Theme.ink)
        .accessibilityLabel(Text("More"))
    }

    private func openTabs() {
        Task {
            await browser.front?.takePicture()
            withAnimation(Theme.Motion.standard) { browser.showsTabs = true }
        }
    }

    private func read() {
        Task {
            guard let article = await browser.article() else { browser.toast = String(localized: "There's nothing to read apart here."); return }
            browser.reading = article
        }
    }

    // MARK: With Jot and the notes

    private func ask() { hand(String(localized: "About \(browser.site), which I have open: ")) }

    /// To the thread, with the page by its field.
    private func hand(_ words: String) {
        browser.show(browser.front == nil ? .closed : .small)
        appModel.composerDraft = words
        appModel.openJot()
        appModel.composerFocusRequest += 1
    }

    private func sumUp() {
        let words = String(localized: "Sum up what I have open on \(browser.site) in a few lines: what matters and what to do with it.")
        guard !assistant.isThinking, request == nil else { return hand(words) }
        browser.show(.small)
        appModel.openJot()
        appModel.ask(words, about: nil, context: modelContext)
    }

    /// Words that aren't an address, for Jot to do.
    private func askJot(_ words: String) {
        stopWriting()
        guard !assistant.isThinking, request == nil else { return hand(words) }
        if browser.front != nil { browser.show(.small) } else { browser.show(.closed) }
        appModel.openJot()
        appModel.ask(words, about: nil, context: modelContext)
    }

    private func keepPage() {
        Task {
            let article = await browser.article()
            keepArticle(article ?? BrowserArticle(title: browser.title, site: browser.site, author: "", image: "", blocks: [], address: browser.url?.absoluteString ?? ""))
        }
    }

    private func keepArticle(_ article: BrowserArticle) {
        browser.reading = nil
        guard let page = BrowserPageMaker.page(of: article, in: modelContext) else { return }
        Sounds.play(.create)
        browser.toast = String(localized: "Saved in your notes: \(page.displayTitle)")
    }

    // MARK: Asked here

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
        func reply(_ reply: AssistantModel.RequestReply) { partner.reply(reply, context: modelContext) }
        return HStack(spacing: Theme.Space.xs) {
            Button { reply(.decline) } label: {
                Image(systemName: "xmark").font(.system(size: Theme.Size.label, weight: .semibold)).foregroundStyle(Theme.graphite).frame(width: 40, height: 44).contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(Text("Leave It"))
            VStack(alignment: .leading, spacing: 0) {
                Text("It's your turn").font(.footnote).foregroundStyle(Theme.graphite)
                Text(verbatim: permission.action == .webHandOver ? permission.target : permission.title).font(.jfSecondary.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(2)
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
        .glassEffect(.regular, in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
    }

    private func answer(_ keeps: Bool) { do { try browser.answerOffer(keeps) } catch { browser.toast = error.localizedDescription } }

    private func signIn(_ login: SavedLogin) {
        Task {
            do { try await browser.signInByHand(login) } catch { browser.toast = String(localized: "It couldn't sign in here. Do it by hand this time.") }
        }
    }

    // MARK: Going

    private func write() {
        address = browser.url?.absoluteString ?? ""
        isWriting = true
        isFocused = true
        // All of it chosen, to write over.
        Task { try? await Task.sleep(for: .milliseconds(120)); UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil) }
    }

    private func stopWriting() {
        isWriting = false
        isFocused = false
    }

    private func go(_ words: String) {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, let url = BrowserAddress.url(words) ?? library.engine.url(for: words) else { return }
        browser.goByHand(to: url)
        stopWriting()
    }
}
#endif
