#if os(iOS)
import Foundation
import Observation
import UIKit
import WebKit
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The browser inside Jotfolk, for the person, for Jot and for its helpers: pages side by side, on the
/// open web only, with the cookies of each Jotfolk account apart. It lives over the whole app, whole or
/// as a small window, and goes on while the person does something else in the app.
@MainActor
@Observable
final class JotBrowser: NSObject {
    static let shared = JotBrowser()

    enum Size { case closed, small, whole }

    private(set) var size = Size.closed
    private(set) var tabs: [BrowserTab] = []
    /// The one in front; none, where one starts from.
    private(set) var front: BrowserTab?
    /// The person signed in by hand: whether to keep it.
    private(set) var offer: Offer?
    /// The page's own question (alert, confirm), waiting.
    var dialog: Dialog?
    /// Something that has been downloaded, to see it and take it where they want.
    var file: URL?
    /// Said for a moment over the page.
    var toast: String?
    /// What's being read without the rest of its page.
    var reading: BrowserArticle?
    /// All the tabs are being seen.
    var showsTabs = false
    /// The window of the app it's open in: on an iPad with several, a page can only be in one.
    weak var window: AppModel?
    /// Where the small window goes while Jot's thread is in front: a place by its field, and not
    /// over the words.
    var dock: CGRect?
    /// Jot's hands on the web.
    @ObservationIgnored private(set) lazy var jot = BrowserHand(id: AgentStage.jot, isApart: false, browser: self)
    private(set) var helpers: [BrowserHand] = []
    /// The hands of the person's agents that have been on the web since it was opened. They go with
    /// the person's accounts, as Jot does, and each asks for its own.
    private(set) var agents: [BrowserHand] = []

    struct Offer: Equatable {
        let site: String
        let username: String
        fileprivate let password: String
        static func == (a: Offer, b: Offer) -> Bool { a.site == b.site && a.username == b.username }
    }

    struct Dialog: Identifiable {
        let id = UUID()
        let site: String
        let words: String
        let canRefuse: Bool
        let answer: (Bool) -> Void
    }

    /// What the person has written in the app's own card for a page: it goes from here to it, once.
    struct Typed {
        let site: String
        var user = ""
        let secret: String
        var keeps = false
    }

    @ObservationIgnored var typed: Typed?
    /// They'd rather sign in on the page than in the app's card.
    var signsOnPage = false
    @ObservationIgnored private var store: WKWebsiteDataStore?
    @ObservationIgnored private var defaults: UserDefaults?
    /// Made small by Jot itself, to be seen working in the notes.
    @ObservationIgnored private var isAside = false
    /// Logins a site didn't take: a new password for them is offered to be kept.
    @ObservationIgnored private var doubtful: Set<UUID> = []
    /// What's been written in password fields while it's been open: taken out of whatever a page says.
    @ObservationIgnored private var secrets: Set<String> = []
    /// Who the person said they were on the first step of a sign in, until its password comes.
    @ObservationIgnored private var half: (site: String, user: String)?
    @ObservationIgnored private var shield: WKContentRuleList?
    @ObservationIgnored private var saving: [ObjectIdentifier: URL] = [:]

    static let world = WKContentWorld.world(name: "jot")
    private static let sitesKey = "account.browserSites"
    static let mostTabs = 14

    // The page in front.
    var webView: WKWebView? { front?.view }
    var url: URL? { front?.url }
    var title: String { front?.title ?? "" }
    var site: String { front?.site ?? "" }
    var isLoading: Bool { front?.isLoading ?? false }
    var progress: Double { front?.progress ?? 0 }
    var canGoBack: Bool { front.map { $0.canGoBack || $0.opener != nil } ?? false }
    var isSecure: Bool { url?.scheme == "https" }
    /// What's being done on the page in front, by Jot or by the helper whose it is.
    var line: String? { front.flatMap { hand(on: $0)?.line } }

    /// The person's own and Jot's; the helpers' go apart.
    var ownTabs: [BrowserTab] { tabs.filter { $0.worker == nil } }

    /// Whose hands are on a tab: whoever is on it now, before whoever was last.
    func hand(on tab: BrowserTab) -> BrowserHand? {
        let on = ([jot] + agents + helpers).filter { $0.tab === tab }
        return on.first { $0.isActing } ?? on.first { $0.line != nil } ?? on.first
    }
    func hand(of id: UUID) -> BrowserHand { id == AgentStage.jot ? jot : (helpers + agents).first { $0.id == id } ?? jot }
    /// An agent's, made the first time it needs them.
    func hand(forAgent id: UUID) -> BrowserHand {
        if let hand = agents.first(where: { $0.id == id }) { return hand }
        let hand = BrowserHand(id: id, isApart: false, browser: self)
        agents.append(hand)
        return hand
    }
    private func isActed(_ tab: BrowserTab?) -> Bool { tab.flatMap(hand(on:))?.isActing ?? false }

    // MARK: Whose it is

    func use(userID: String?, defaults: UserDefaults?, folder: URL?) {
        close()
        for helper in helpers { dismiss(helper.id) }
        self.defaults = defaults
        Vault.shared.use(userID: userID)
        BrowserLibrary.shared.use(folder: folder, defaults: defaults)
        store = userID.flatMap(UUID.init(uuidString:)).map { WKWebsiteDataStore(forIdentifier: $0) }
        #if DEBUG
        if AccountSpaces.shared.isScreenshotSpace || ProcessInfo.processInfo.arguments.contains("-screenshots") { store = .nonPersistent() }
        #endif
        if userID != nil { Task { shield = await BrowserShield.rules() } }
    }

    /// What the browser kept of an account that's deleted.
    static func erase(userID: String) {
        Vault.erase(userID: userID)
        guard let id = UUID(uuidString: userID) else { return }
        Task { try? await WKWebsiteDataStore.remove(forIdentifier: id) }
    }

    /// Signs out of every site: what they left on the device goes.
    func forgetSites() async {
        close()
        await store?.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }

    /// Sites Jot uses without asking first, kept until the person takes them off.
    var trusted: [String] {
        get {
            access(keyPath: \.trusted)
            return defaults?.stringArray(forKey: Self.sitesKey) ?? []
        }
        set { withMutation(keyPath: \.trusted) { defaults?.set(newValue.sorted(), forKey: Self.sitesKey) } }
    }

    // MARK: On screen

    func show(_ size: Size) {
        isAside = false
        guard self.size != size else { return }
        if size == .closed { close() } else { self.size = size }
        if size == .small { Task { await front?.takePicture() } }
    }

    /// Leaves the notes to be seen while Jot works in them; it comes back when it goes on here.
    func stepAside() {
        guard size == .whole else { return }
        size = .small
        isAside = true
    }

    /// Jot goes on with the page: it's in front again if it was Jot who took it away.
    func comeBack() {
        if isAside, size == .small { size = .whole }
        isAside = false
    }

    /// The person's own: opens it on an address, or where it was.
    func open(_ address: URL? = nil, inNewTab: Bool = false) {
        size = .whole
        isAside = false
        showsTabs = false
        guard let address else { return }
        if inNewTab || front == nil || front?.worker != nil { newTab() }
        goByHand(to: address)
    }

    /// Closes it all but what the helpers are on.
    func close() {
        dialog?.answer(false)
        for tab in ownTabs { tab.stop() }
        tabs.removeAll { $0.worker == nil }
        front = nil
        size = .closed
        offer = nil
        dialog = nil
        typed = nil
        reading = nil
        showsTabs = false
        half = nil
        isAside = false
        secrets = []
        jot.reset()
        for agent in agents { agent.reset() }
    }

    // MARK: Tabs

    /// An empty place to go from.
    func newTab() {
        Task { [front] in await front?.takePicture() }
        front = nil
        showsTabs = false
    }

    func select(_ tab: BrowserTab) {
        showsTabs = false
        guard front !== tab else { return }
        Task { [front] in await front?.takePicture() }
        front = tab
        tab.immersion.settle()
    }

    /// The one beside, with a swipe on the bar.
    func step(_ by: Int) {
        let all = front?.worker == nil ? ownTabs : tabs
        guard let front, let at = all.firstIndex(where: { $0 === front }), all.indices.contains(at + by) else { return }
        select(all[at + by])
    }

    func close(_ tab: BrowserTab) {
        let at = ownTabs.firstIndex { $0 === tab } ?? 0
        tab.stop()
        tabs.removeAll { $0 === tab }
        for hand in [jot] + agents where hand.tab === tab { hand.take(nil) }
        guard front === tab else { return }
        let left = ownTabs
        front = tab.opener.flatMap { opener in left.first { $0 === opener } } ?? (left.isEmpty ? nil : left[min(at, left.count - 1)])
        front?.immersion.settle()
    }

    /// A new page for Jot or a helper to work in, behind whatever the person is on.
    func makeTab(for worker: UUID?) -> BrowserTab? {
        guard worker != nil || makeRoom() else { return nil }
        let tab = BrowserTab(view: make(worker: worker), worker: worker)
        tabs.append(tab)
        return tab
    }

    /// With as many as there can be, the oldest that nobody is on goes. The person's helpers don't count.
    private func makeRoom() -> Bool {
        guard ownTabs.count >= Self.mostTabs else { return true }
        guard let old = ownTabs.first(where: { $0 !== front && hand(on: $0) == nil && !$0.isPersons }) ?? ownTabs.first(where: { $0 !== front && hand(on: $0) == nil }) else { return false }
        close(old)
        return true
    }

    /// Jot's page comes to the front, unless the person is on one of theirs.
    func bring(_ tab: BrowserTab) {
        if size == .closed { size = .whole }
        if size == .whole, front?.isPersons == true, front !== tab { return }
        select(tab)
    }

    /// The page whoever asks is on, before the person.
    func showHand(of id: UUID = AgentStage.jot) {
        size = .whole
        isAside = false
        if let tab = hand(of: id).tab { select(tab) }
    }

    /// Someone has ended, or waits: its page doesn't stay over the thread, where it has said so.
    func leave(_ hand: BrowserHand, isOver: Bool) {
        hand.letGo()
        if isOver, size == .whole, offer == nil, !showsTabs, let front, front === hand.tab, !front.isPersons { show(.small) }
    }

    // MARK: Helpers

    func join(_ id: UUID) -> BrowserHand {
        let hand = BrowserHand(id: id, isApart: true, browser: self)
        helpers.append(hand)
        return hand
    }

    /// It has finished: its hands go, and its page with them.
    func dismiss(_ id: UUID) {
        let wasSeen = front?.worker == id
        helpers.removeAll { $0.id == id }
        for tab in tabs where tab.worker == id { close(tab) }
        if wasSeen, front == nil { size = .closed }
    }

    // MARK: Going

    func goBack() {
        guard let front else { return }
        if front.view.canGoBack { front.view.goBack() } else if front.opener != nil { close(front) }
    }

    func goForward() { front?.view.goForward() }
    func reload() { front?.reload() }

    /// The person writes where to go.
    func goByHand(to address: URL) {
        if front == nil || front?.worker != nil {
            // Never over a helper's page.
            guard let new = makeTab(for: nil) else { return }
            front = new
        }
        front?.isPersons = true
        front?.go(to: address)
    }

    /// The page as a computer would get it, or back.
    func toggleDesktop() {
        guard let front else { return }
        front.isDesktop.toggle()
        front.reload()
    }

    var textSize: Double {
        get { BrowserLibrary.shared.textSize(for: site) }
        set {
            BrowserLibrary.shared.setTextSize(newValue, for: site)
            front?.view.pageZoom = newValue
        }
    }

    func find() {
        guard let view = front?.view else { return }
        view.isFindInteractionEnabled = true
        view.findInteraction?.presentFindNavigator(showingReplace: false)
    }

    /// What there is to read on the page, without the rest.
    func article() async -> BrowserArticle? {
        guard let front, let said = try? await front.view.callAsyncJavaScript("return JSON.stringify(jot.article())", contentWorld: Self.world) as? String,
              var article = try? JSONDecoder().decode(BrowserArticle.self, from: Data(said.utf8)) else { return nil }
        article.address = front.url?.absoluteString ?? ""
        return article.blocks.isEmpty ? nil : article
    }

    // MARK: Keeping a password

    func answerOffer(_ keeps: Bool) throws {
        defer { offer = nil }
        guard keeps, let offer else { return }
        try Vault.shared.keep(username: offer.username, password: offer.password, site: offer.site)
    }

    /// Writes a saved login where the person is, at their own touch.
    func signInByHand(_ login: SavedLogin) async throws {
        let hand = BrowserHand(id: UUID(), isApart: false, browser: self)
        hand.take(front)
        _ = try await enter(login, with: hand)
    }

    /// Writes a login of the vault's once the person has shown it's them.
    func enter(_ login: SavedLogin, with hand: BrowserHand) async throws -> BrowserHand.Entered {
        guard login.opens(hand.url) else { throw BrowserHand.Trouble(words: "That login is for another site.") }
        let password: String
        do { password = try await Vault.shared.open(login, because: String(localized: "Sign in to \(hand.site)")) } catch { throw BrowserHand.Trouble(words: (error as? LocalizedError)?.errorDescription ?? "It wasn't opened.") }
        let outcome = try await hand.enter(user: login.username, password: password, fits: login.opens)
        if outcome == .stillOutside { doubtful.insert(login.id) } else { doubtful.remove(login.id) }
        return outcome
    }

    /// Writes what the person has just put in the app's card, for this site and no other.
    func enterTyped(with hand: BrowserHand) async throws -> BrowserHand.Entered {
        defer { typed = nil }
        guard let typed, !typed.secret.isEmpty, typed.site == hand.site else { throw BrowserHand.Trouble(words: "The page went to another site, so nothing was written there.") }
        let outcome = try await hand.enter(user: typed.user, password: typed.secret, fits: { BrowserAddress.site($0) == typed.site })
        // Kept only once it has worked.
        if typed.keeps, outcome == .inside { do { try Vault.shared.keep(username: typed.user, password: typed.secret, site: typed.site) } catch { toast = error.localizedDescription } }
        return outcome
    }

    func keepSecret(_ secret: String) { secrets.insert(secret) }

    // MARK: What a page says back

    /// Without any password written while it's been open, wherever a page puts it.
    func clean(_ text: String) -> String {
        var text = BrowserRules.plain(text)
        for secret in secrets where secret.count > 3 {
            for form in [secret, secret.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? secret] { text = text.replacingOccurrences(of: form, with: "•••") }
        }
        return text
    }

    func clean(_ element: BrowserElement) -> BrowserElement {
        var element = element
        element.name = clean(element.name)
        element.link = clean(element.link)
        element.value = element.isSecret ? "" : clean(element.value)
        element.options = element.options.map(clean)
        return element
    }

    // MARK: - Windows

    private func make(_ given: WKWebViewConfiguration? = nil, worker: UUID? = nil) -> WKWebView {
        let configuration = given ?? WKWebViewConfiguration()
        if given == nil {
            // A helper goes as nobody: no accounts, and nothing left behind.
            configuration.websiteDataStore = worker == nil ? store ?? .nonPersistent() : .nonPersistent()
            configuration.applicationNameForUserAgent = "Version/26.0 Mobile/15E148 Safari/604.1 Jotfolk/0.9"
            configuration.allowsInlineMediaPlayback = true
            configuration.mediaTypesRequiringUserActionForPlayback = .all
            configuration.dataDetectorTypes = []
            configuration.preferences.isFraudulentWebsiteWarningEnabled = true
            configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
            #if DEBUG
            configuration.setURLSchemeHandler(SampleSites(), forURLScheme: BrowserAddress.sampleScheme)
            #endif
        }
        // A window a page opens shares its settings but not its ears: each has its own.
        let ears = WKUserContentController()
        ears.addUserScript(WKUserScript(source: BrowserScript.source, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: Self.world))
        ears.add(DoorListener { [weak self] in self?.heard($0, from: $1) }, contentWorld: Self.world, name: "jotDoor")
        if let shield, BrowserLibrary.shared.blocksTrackers { ears.add(shield) }
        configuration.userContentController = ears
        let view = WKWebView(frame: UIScreen.main.bounds, configuration: configuration)
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = true
        view.allowsLinkPreview = worker == nil
        view.isFindInteractionEnabled = true
        if worker == nil {
            let pull = UIRefreshControl(frame: .zero, primaryAction: UIAction { [weak view] action in
                view?.reload()
                (action.sender as? UIRefreshControl)?.endRefreshing()
            })
            view.scrollView.refreshControl = pull
        }
        return view
    }

    private func tab(of view: WKWebView) -> BrowserTab? { tabs.first { $0.view === view } }

    private func heard(_ body: Any, from message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let front, message.webView === front.view, front.worker == nil, !isActed(front), let said = body as? [String: Any],
              let secret = said["secret"] as? String, var user = said["user"] as? String,
              // The site is the one the engine says, not the one the message does.
              case let site = SavedLogin.clean(message.frameInfo.securityOrigin.host), !site.isEmpty, message.frameInfo.securityOrigin.protocol == "https" || message.frameInfo.securityOrigin.protocol == BrowserAddress.sampleScheme
        else { return }
        guard !secret.isEmpty else {
            half = (site, user)
            return
        }
        if user.isEmpty, let half, half.site == site { user = half.user }
        half = nil
        // Said back by a page, it isn't told to Jot either.
        secrets.insert(secret)
        // One already kept isn't asked each time, unless the site turned it down.
        guard !Vault.shared.logins.contains(where: { $0.username == user && $0.sites.contains(site) && !doubtful.contains($0.id) }) else { return }
        offer = Offer(site: site, username: user, password: secret)
    }
}

/// What the app's script tells of a sign in done by hand.
private final class DoorListener: NSObject, WKScriptMessageHandler {
    let heard: @MainActor (Any, WKScriptMessage) -> Void
    init(heard: @escaping @MainActor (Any, WKScriptMessage) -> Void) { self.heard = heard }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) { heard(message.body, message) }
}

// MARK: - Where it may go

extension JotBrowser: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, preferences: WKWebpagePreferences) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        preferences.preferredContentMode = tab(of: webView)?.isDesktop == true ? .desktop : .recommended
        return (await policy(webView, action), preferences)
    }

    private func policy(_ webView: WKWebView, _ action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url, let tab = tab(of: webView) else { return .cancel }
        let isMain = action.targetFrame?.isMainFrame ?? true, isTheirs = !isActed(tab) && tab.worker == nil
        switch url.scheme?.lowercased() {
        case "https": break
        case BrowserAddress.sampleScheme:
            #if DEBUG
            if isMain, isTheirs, [.linkActivated, .formSubmitted, .backForward].contains(action.navigationType) { tab.isPersons = true }
            return .allow
            #else
            return .cancel
            #endif
        case "blob" where action.shouldPerformDownload && isTheirs, "data" where action.shouldPerformDownload && isTheirs: return .download
        case "about", "blob", "data": return isMain && url.absoluteString != "about:blank" ? .cancel : .allow
        case "http":
            // Never without its lock: the same place is tried with it.
            if isMain, let safe = BrowserAddress.url(url.absoluteString) { tab.go(to: safe) }
            return .cancel
        default:
            // An address of another app opens it only at the person's own touch.
            if action.navigationType == .linkActivated, isTheirs, ["tel", "mailto", "maps", "itms-apps", "facetime", "sms"].contains(url.scheme ?? "") { await UIApplication.shared.open(url) }
            return .cancel
        }
        guard BrowserAddress.isPublic(url) else {
            if isMain { tab.problem = String(localized: "Only pages of the open web can be opened here.") }
            return .cancel
        }
        if isMain, isTheirs, [.linkActivated, .formSubmitted, .backForward].contains(action.navigationType) { tab.isPersons = true }
        if action.shouldPerformDownload { return isTheirs ? .download : .cancel }
        return .allow
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let isFile = !response.canShowMIMEType || (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased().hasPrefix("attachment") == true
        guard isFile else { return .allow }
        guard response.isForMainFrame, let tab = tab(of: webView) else { return .cancel }
        if tab.worker == nil, !isActed(tab) { return .download }
        hand(on: tab)?.hear("That's a file to download: only the person can.")
        return .cancel
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        guard let tab = tab(of: webView) else { return }
        tab.problem = nil
        hand(on: tab)?.forgetPage(of: tab)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let tab = tab(of: webView) else { return }
        tab.immersion.settle()
        guard tab.worker == nil else { return }
        let library = BrowserLibrary.shared, size = library.textSize(for: tab.site)
        if webView.pageZoom != size { webView.pageZoom = size }
        library.visited(tab.url, title: tab.title)
        Task { await library.findIcon(of: tab) }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(webView, error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(webView, error) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }

    private func failed(_ view: WKWebView, _ error: Error) {
        let code = (error as NSError).code
        // Left for another page, or handed to the policy above: not a failure.
        guard let tab = tab(of: view), code != NSURLErrorCancelled, code != 102 else { return }
        tab.fail(error.localizedDescription, at: (error as NSError).userInfo[NSURLErrorFailingURLErrorKey] as? URL)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let opener = tab(of: webView), opener.worker != nil ? tabs.filter({ $0.worker == opener.worker }).count < 4 : makeRoom() else { return nil }
        let new = BrowserTab(view: make(configuration, worker: opener.worker), worker: opener.worker, opener: opener)
        new.isPersons = opener.isPersons
        tabs.insert(new, at: (tabs.firstIndex { $0 === opener } ?? tabs.count - 1) + 1)
        hand(on: opener)?.take(new)
        if front === opener { select(new) }
        return new.view
    }

    func webViewDidClose(_ webView: WKWebView) {
        guard let tab = tab(of: webView), let opener = tab.opener else { return }
        hand(on: tab)?.take(opener)
        close(tab)
    }

    // The page's own questions are said as the page's, with its name, and only the person answers them.
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async { _ = await ask(message, webView, frame, canRefuse: false) }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool { await ask(message, webView, frame, canRefuse: true) }
    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo) async -> String? { nil }

    private func ask(_ words: String, _ view: WKWebView, _ frame: WKFrameInfo, canRefuse: Bool) async -> Bool {
        guard let tab = tab(of: view) else { return false }
        // Someone is on it. What the page only tells goes to them; "are you sure?" about the very thing
        // the person has let them do is answered; the rest is the person's.
        if let hand = hand(on: tab), hand.isActing, frame.isMainFrame {
            if !canRefuse {
                hand.hear(String(words.prefix(300)))
                return true
            }
            if let doing = hand.doing, SavedLogin.clean(frame.securityOrigin.host) == hand.site, BrowserRules.settles(words, doing) { return true }
        }
        guard size != .closed, tab.worker == nil else { return false }
        if canRefuse { size = .whole; select(tab) } else if front !== tab { return true }
        dialog?.answer(false)
        return await withCheckedContinuation { done in
            var isDone = false
            dialog = Dialog(site: SavedLogin.clean(frame.securityOrigin.host), words: String(words.prefix(400)), canRefuse: canRefuse) { [weak self] yes in
                guard !isDone else { return }
                isDone = true
                self?.dialog = nil
                done.resume(returning: yes)
            }
        }
    }

    /// A link held: what can be done with it.
    func webView(_ webView: WKWebView, contextMenuConfigurationForElement info: WKContextMenuElementInfo, completionHandler: @escaping (UIContextMenuConfiguration?) -> Void) {
        guard let url = info.linkURL, url.scheme == "https", tab(of: webView)?.worker == nil else { return completionHandler(nil) }
        completionHandler(UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            UIMenu(title: BrowserAddress.site(url), children: [
                UIAction(title: String(localized: "Open in a New Tab"), image: UIImage(systemName: "plus.square.on.square")) { _ in self?.open(url, inNewTab: true) },
                UIAction(title: String(localized: "Copy Link"), image: UIImage(systemName: "link")) { _ in UIPasteboard.general.url = url },
                UIAction(title: String(localized: "Add to Favorites"), image: UIImage(systemName: "star")) { _ in BrowserLibrary.shared.addFavorite(url, title: "") },
            ])
        })
    }

    // No camera, microphone nor movement for a page.
    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin, initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision { .deny }
    func webView(_ webView: WKWebView, requestDeviceOrientationAndMotionPermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, decisionHandler: @escaping (WKPermissionDecision) -> Void) { decisionHandler(.deny) }
}

// MARK: - Downloads

/// Only the person's: what they touch comes to a folder of the app's that's emptied by itself, and is
/// shown for them to keep where they want.
extension JotBrowser: WKDownloadDelegate {
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Downloads/" + UUID().uuidString, isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else { return nil }
        // The site picks the name: only a name, never a way out of the folder.
        let name = (suggestedFilename as NSString).lastPathComponent
        let place = folder.appendingPathComponent(name.isEmpty || name.hasPrefix(".") ? "archivo" : name)
        saving[ObjectIdentifier(download)] = place
        toast = String(localized: "Downloading \(place.lastPathComponent)…")
        return place
    }

    func downloadDidFinish(_ download: WKDownload) {
        toast = nil
        file = saving.removeValue(forKey: ObjectIdentifier(download))
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        saving[ObjectIdentifier(download)] = nil
        toast = String(localized: "It couldn't be downloaded.")
    }
}
#endif
