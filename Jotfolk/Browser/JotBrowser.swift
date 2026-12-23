#if os(iOS)
import Foundation
import Observation
import UIKit
import WebKit
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The browser inside Jotfolk, for the person and for Jot: one page at a time, on the open web only,
/// with the cookies of each Jotfolk account apart. It lives over the whole app, whole or as a small
/// window, and goes on while the person does something else in the app.
@MainActor
@Observable
final class JotBrowser: NSObject {
    static let shared = JotBrowser()

    enum Size { case closed, small, whole }

    private(set) var size = Size.closed
    /// The page, and the windows it opened, the one in front last.
    private(set) var windows: [WKWebView] = []
    private(set) var url: URL?
    private(set) var title = ""
    private(set) var isLoading = false
    private(set) var progress = 0.0
    private(set) var canGoBack = false
    /// What went wrong opening the last address, to say it on the page's place.
    private(set) var problem: String?
    /// What Jot is on there, for as long as its answer lasts.
    private(set) var line: String?
    /// Its hands are on the page right now: what happens on it is Jot's doing and not the person's.
    @ObservationIgnored private(set) var isActing = false
    /// The person came to this page themselves, so Jot looks at it only if it's asked to.
    @ObservationIgnored private(set) var isPersons = false
    /// The person signed in by hand: whether to keep it.
    private(set) var offer: Offer?
    /// The page's own question (alert, confirm), waiting.
    var dialog: Dialog?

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

    @ObservationIgnored private var store: WKWebsiteDataStore?
    @ObservationIgnored private var defaults: UserDefaults?
    @ObservationIgnored private var watching: [NSKeyValueObservation] = []
    /// The page as Jot last read it.
    @ObservationIgnored private(set) var page: BrowserPage?
    @ObservationIgnored private var nextRef = 0
    /// Sites where Jot may press and write, for as long as the browser is open.
    @ObservationIgnored private var allowedNow: Set<String> = []
    /// Sites it has read since the browser was opened.
    @ObservationIgnored private(set) var seen: Set<String> = []
    /// Sites it was let use before it read others: it's asked again before writing there, since what
    /// it read could go out with it.
    @ObservationIgnored private var doubted: Set<String> = []
    /// What one yes was given for, for the whole of a request: "amazon.com|delete".
    @ObservationIgnored private var settled: Set<String> = []
    /// The kind of thing being done now, and the last one done: "are you sure?" after it is answered.
    @ObservationIgnored private var doing: String?
    @ObservationIgnored private(set) var last: (site: String, kind: String)?
    /// What the page said in alerts while Jot was on it.
    @ObservationIgnored private var notices: [String] = []
    /// Where the small window goes while Jot's thread is in front: a place by its field, and not
    /// over the words.
    var dock: CGRect?
    /// Made small by Jot itself, to be seen working in the notes.
    @ObservationIgnored private var isAside = false
    /// Logins a site didn't take: a new password for them is offered to be kept.
    @ObservationIgnored private var doubtful: Set<UUID> = []
    @ObservationIgnored private var grants: [Grant] = []
    /// What the vault wrote while it's been open: taken out of whatever a page says back.
    @ObservationIgnored private var secrets: Set<String> = []
    /// Who the person said they were on the first step of a sign in, until its password comes.
    @ObservationIgnored private var half: (site: String, user: String)?
    /// Immersion of the page in front.
    let immersion: WebImmersion = {
        let immersion = WebImmersion()
        immersion.foot = 60
        return immersion
    }()

    /// A yes of the person's, for one act on one thing of one site.
    struct Grant: Equatable {
        var act: String
        var site: String
        var name: String
    }

    static let world = WKContentWorld.world(name: "jot")
    private static let sitesKey = "account.browserSites"

    var webView: WKWebView? { windows.last }
    var site: String { BrowserAddress.site(url) }
    var isSecure: Bool { url?.scheme == "https" }

    // MARK: Whose it is

    func use(userID: String?, defaults: UserDefaults?) {
        close()
        self.defaults = defaults
        Vault.shared.use(userID: userID)
        store = userID.flatMap(UUID.init(uuidString:)).map { WKWebsiteDataStore(forIdentifier: $0) }
        #if DEBUG
        if AccountSpaces.shared.isScreenshotSpace || ProcessInfo.processInfo.arguments.contains("-screenshots") { store = .nonPersistent() }
        #endif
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

    /// Whether Jot has to ask before it even looks at the page in front.
    func isPrivate(asked: String) -> Bool { isPersons && !isAllowed(site) && !BrowserRules.names(site, in: asked) }

    func isAllowed(_ site: String) -> Bool { !site.isEmpty && (allowedNow.contains(site) || trusted.contains(site)) }

    func allow(_ site: String, always: Bool) {
        guard !site.isEmpty else { return }
        allowedNow.insert(site)
        doubted.remove(site)
        if always, !trusted.contains(site) { trusted.append(site) }
    }

    /// Whether it has read other sites since it was let write on this one.
    func isDoubted(_ site: String) -> Bool { doubted.contains(site) && !trusted.contains(site) }

    /// One yes for all of a kind on a site, until the request is over.
    func settle(_ kind: String, on site: String) { settled.insert(site + "|" + kind) }
    func isSettled(_ kind: String, on site: String) -> Bool { settled.contains(site + "|" + kind) }

    /// The person asks for something else: what was said yes to for the last one is over.
    func newRequest() {
        settled = []
        grants = []
        last = nil
        notices = []
    }

    /// What it's about to do there, for what the page asks back.
    func start(_ kind: String?) { doing = kind }
    func did(_ kind: String?, on site: String) { last = kind.map { (site, $0) } }
    func takeNotices() -> [String] {
        defer { notices = [] }
        return notices
    }

    func grant(_ grant: Grant) { grants = [grant] }

    /// Whether the person said yes to exactly this. It's good once.
    func spend(_ grant: Grant) -> Bool {
        defer { grants = [] }
        return grants.contains(grant)
    }

    // MARK: On screen

    func show(_ size: Size) {
        isAside = false
        guard self.size != size else { return }
        if size == .closed { close() } else { self.size = size }
    }

    /// Leaves the notes to be seen while Jot works in them; it comes back when it goes on here.
    func stepAside() {
        guard size == .whole else { return }
        size = .small
        isAside = true
    }

    /// The person's own: opens it on an address, or where it was.
    func open(_ address: URL? = nil) {
        if windows.isEmpty { add(make()) }
        size = .whole
        isAside = false
        isPersons = true
        if let address { go(to: address) }
    }

    func close() {
        for window in windows {
            window.stopLoading()
            window.configuration.userContentController.removeAllScriptMessageHandlers()
        }
        dialog?.answer(false)
        watching = []
        windows = []
        size = .closed
        url = nil
        title = ""
        isLoading = false
        problem = nil
        line = nil
        isActing = false
        isPersons = false
        half = nil
        offer = nil
        dialog = nil
        page = nil
        allowedNow = []
        doubted = []
        settled = []
        doing = nil
        last = nil
        notices = []
        seen = []
        isAside = false
        grants = []
        secrets = []
    }

    func go(to address: URL) {
        problem = nil
        webView?.load(URLRequest(url: address, timeoutInterval: 30))
    }

    func goBack() {
        if webView?.canGoBack == true { webView?.goBack() } else if windows.count > 1 { drop() }
    }

    func reload() {
        problem = nil
        if webView?.url == nil, let url { go(to: url) } else { webView?.reload() }
    }

    /// The person writes where to go.
    func goByHand(to address: URL) {
        isPersons = true
        go(to: address)
    }

    /// Jot starts on something; what it says stays until its answer is over.
    func begin(_ line: String) {
        isActing = true
        self.line = line
        if isAside, size == .small { size = .whole }
        isAside = false
    }

    func endAct() {
        isActing = false
        doing = nil
    }

    /// Jot's answer is over, or waits for the person: the page is theirs.
    func letGo() {
        isActing = false
        doing = nil
        line = nil
    }

    /// The person did their part on this page for Jot to go on with it.
    func handBack() { isPersons = false }

    // MARK: Keeping a password

    func answerOffer(_ keeps: Bool) throws {
        defer { offer = nil }
        guard keeps, let offer else { return }
        try Vault.shared.keep(username: offer.username, password: offer.password, site: offer.site)
    }

    /// Writes a saved login where the person is, at their own touch.
    func signInByHand(_ login: SavedLogin) async throws {
        _ = try await enter(login)
    }

    // MARK: - Windows

    private func make(_ given: WKWebViewConfiguration? = nil) -> WKWebView {
        let configuration = given ?? WKWebViewConfiguration()
        if given == nil {
            configuration.websiteDataStore = store ?? .nonPersistent()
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
        configuration.userContentController = ears
        let view = WKWebView(frame: UIScreen.main.bounds, configuration: configuration)
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = true
        view.allowsLinkPreview = false
        return view
    }

    private func add(_ view: WKWebView) {
        windows.append(view)
        watch(view)
    }

    private func drop() {
        guard windows.count > 1 else { return }
        let gone = windows.removeLast()
        gone.stopLoading()
        gone.configuration.userContentController.removeAllScriptMessageHandlers()
        page = nil
        if let view = webView { watch(view) }
    }

    private func watch(_ view: WKWebView) {
        func sync() {
            guard webView === view else { return }
            if view.url != nil || url == nil { url = view.url ?? url }
            title = view.title ?? ""
            isLoading = view.isLoading
            progress = view.estimatedProgress
            canGoBack = view.canGoBack || windows.count > 1
        }
        let changed: @Sendable (WKWebView, Any) -> Void = { _, _ in MainActor.assumeIsolated { sync() } }
        watching = [
            view.observe(\.url) { changed($0, $1) }, view.observe(\.title) { changed($0, $1) }, view.observe(\.isLoading) { changed($0, $1) },
            view.observe(\.estimatedProgress) { changed($0, $1) }, view.observe(\.canGoBack) { changed($0, $1) },
        ]
        sync()
    }

    private func heard(_ body: Any, from message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, message.webView === webView, !isActing, let said = body as? [String: Any],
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
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        let isMain = action.targetFrame?.isMainFrame ?? true
        switch url.scheme?.lowercased() {
        case "https": break
        case BrowserAddress.sampleScheme:
            #if DEBUG
            return .allow
            #else
            return .cancel
            #endif
        case "about", "blob", "data": return isMain && url.absoluteString != "about:blank" ? .cancel : .allow
        case "http":
            // Never without its lock: the same place is tried with it.
            if isMain, let safe = BrowserAddress.url(url.absoluteString) { go(to: safe) }
            return .cancel
        default:
            // An address of another app opens it only at the person's own touch.
            if action.navigationType == .linkActivated, !isActing, ["tel", "mailto", "maps", "itms-apps", "facetime", "sms"].contains(url.scheme ?? "") { await UIApplication.shared.open(url) }
            return .cancel
        }
        guard BrowserAddress.isPublic(url) else {
            if isMain { problem = String(localized: "Only pages of the open web can be opened here.") }
            return .cancel
        }
        if isMain, !isActing, [.linkActivated, .formSubmitted, .backForward].contains(action.navigationType) { isPersons = true }
        return action.shouldPerformDownload ? .cancel : .allow
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        guard response.canShowMIMEType, (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased().hasPrefix("attachment") != true else {
            if response.isForMainFrame { problem = String(localized: "That's a file to download, and downloads aren't here yet.") }
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { if webView === self.webView { problem = nil; page = nil } }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { if webView === self.webView { immersion.settle() } }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(webView, error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(webView, error) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }

    private func failed(_ view: WKWebView, _ error: Error) {
        let code = (error as NSError).code
        // Left for another page, or handed to the policy above: not a failure.
        guard view === webView, code != NSURLErrorCancelled, code != 102 else { return }
        problem = error.localizedDescription
        immersion.settle()
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard windows.count < 4 else { return nil }
        let new = make(configuration)
        add(new)
        return new
    }

    func webViewDidClose(_ webView: WKWebView) { if windows.count > 1, windows.last === webView { drop() } }

    // The page's own questions are said as the page's, with its name, and only the person answers them.
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async { _ = await ask(message, frame, canRefuse: false) }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool { await ask(message, frame, canRefuse: true) }
    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo) async -> String? { nil }

    private func ask(_ words: String, _ frame: WKFrameInfo, canRefuse: Bool) async -> Bool {
        guard size != .closed else { return false }
        // Jot is on it. What the page only tells goes to Jot; "are you sure?" about the very thing the
        // person has let it do is answered; the rest is the person's.
        if isActing, frame.isMainFrame {
            if !canRefuse {
                notices.append(clean(String(words.prefix(300))))
                return true
            }
            if let doing, SavedLogin.clean(frame.securityOrigin.host) == site, BrowserRules.settles(words, doing) { return true }
        }
        if size == .small, canRefuse { size = .whole }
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

    // No camera, microphone nor movement for a page.
    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin, initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision { .deny }
    func webView(_ webView: WKWebView, requestDeviceOrientationAndMotionPermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, decisionHandler: @escaping (WKPermissionDecision) -> Void) { decisionHandler(.deny) }
}

// MARK: - Jot's hands on it

extension JotBrowser {
    struct Trouble: Error { let words: String }

    private func call(_ script: String, _ arguments: [String: Any] = [:]) async throws -> Any? {
        guard let webView else { throw Trouble(words: "The browser is closed. Open an address first.") }
        do { return try await webView.callAsyncJavaScript(script, arguments: arguments, contentWorld: Self.world) } catch { throw Trouble(words: "The page didn't answer. Read it again.") }
    }

    /// Waits for the page to load and go quiet, for as long as is worth it.
    func rest() async {
        try? await Task.sleep(for: .milliseconds(250))
        for _ in 0..<80 where isLoading && progress < 0.95 && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)) }
        _ = try? await call("return await jot.rest(400, 2500)")
    }

    /// Reads what's on screen now.
    func read() async throws -> BrowserPage {
        if let problem { throw Trouble(words: "The page couldn't be opened: \(problem)") }
        guard let said = try await call("return JSON.stringify(jot.read(start))", ["start": nextRef]) as? String,
              let seen = try? JSONDecoder().decode(Seen.self, from: Data(said.utf8)) else { throw Trouble(words: "The page couldn't be read.") }
        nextRef = seen.next
        guard BrowserAddress.site(URL(string: seen.url)) == site else { throw Trouble(words: "The page didn't finish loading. Read it again in a moment.") }
        let page = BrowserPage(url: clean(seen.url), title: clean(seen.title), items: seen.items.compactMap { item in
            if let element = item.element { return .element(clean(element)) }
            if let heading = item.heading { return .heading(clean(heading)) }
            return item.text.map { .text(clean($0)) }
        }, isCovered: seen.isCovered)
        self.page = page
        // What it has read elsewhere could end up written here: a site it was let use before going to
        // another is asked about again.
        let site = site
        if !BrowserAddress.isSearch(site), self.seen.insert(site).inserted { doubted.formUnion(allowedNow.subtracting([site])) }
        return page
    }

    private struct Seen: Decodable {
        struct Item: Decodable { var text: String?; var heading: String?; var element: BrowserElement? }
        var url: String
        var title: String
        var items: [Item]
        var isCovered: Bool
        var next: Int
    }

    /// Something on the page as it is this very moment, and where it is on the screen.
    func look(at ref: Int) async throws -> (element: BrowserElement, isOff: Bool, frame: CGRect) {
        struct Look: Decodable { var site: String; var element: BrowserElement; var disabled: Bool; var x, y, width, height: Double }
        guard let said = try await call("const l = jot.look(ref); return l ? JSON.stringify(l) : null", ["ref": ref]) as? String,
              let look = try? JSONDecoder().decode(Look.self, from: Data(said.utf8)) else { throw Trouble(words: "[\(ref)] isn't on the page any more. Read it again and use the numbers it gives.") }
        // The engine already gives the address of a page that's on its way: what's in front must be
        // the one that's asked about.
        guard look.site == site else { throw Trouble(words: "The page is still changing. Read it again.") }
        // Once it has scrolled to it.
        try? await Task.sleep(for: .milliseconds(60))
        var frame = CGRect.zero
        if let scroll = webView?.scrollView {
            let zoom = scroll.zoomScale
            frame = scroll.convert(CGRect(x: look.x * zoom, y: look.y * zoom, width: look.width * zoom, height: look.height * zoom), to: nil)
        }
        return (clean(look.element), look.disabled, frame)
    }

    func press(_ ref: Int) async throws { guard try await call("return jot.press(ref)", ["ref": ref]) as? Bool == true else { throw Trouble(words: "[\(ref)] couldn't be pressed. Read the page again.") } }

    func write(_ ref: Int, _ text: String, sends: Bool) async throws {
        guard try await call("return jot.write(ref, text, sends)", ["ref": ref, "text": text, "sends": sends]) as? Bool == true else { throw Trouble(words: "[\(ref)] couldn't be written in.") }
    }

    func choose(_ ref: Int, _ option: String) async throws {
        guard try await call("return jot.choose(ref, option)", ["ref": ref, "option": option]) as? Bool == true else { throw Trouble(words: "“\(option)” isn't one of its options.") }
    }

    func scroll(down: Bool) async throws -> Bool { try await call("return jot.scroll(far)", ["far": down ? 1 : -1]) as? Bool ?? false }

    /// Opens an address for Jot and waits for it.
    func arrive(at address: URL) async throws {
        if windows.isEmpty { add(make()) }
        if size == .closed { size = .whole }
        isPersons = false
        go(to: address)
        await rest()
    }

    // MARK: Signing in

    enum Entered { case inside, stillOutside }

    /// Writes a login of the vault's on the page in front, in one or two steps, once the person has
    /// shown it's them. What's written goes from the Keychain to the page: it isn't in what's
    /// answered, nor in anything Jot reads.
    func enter(_ login: SavedLogin) async throws -> Entered {
        guard login.opens(webView?.url) else { throw Trouble(words: "That login is for another site.") }
        let site = BrowserAddress.site(webView?.url)
        let password: String
        do { password = try await Vault.shared.open(login, because: String(localized: "Sign in to \(site)")) } catch { throw Trouble(words: (error as? LocalizedError)?.errorDescription ?? "It wasn't opened.") }
        secrets.insert(password)
        for _ in 0..<3 {
            // Looked at again each time: the page can have gone elsewhere meanwhile.
            guard login.opens(webView?.url), BrowserAddress.site(webView?.url) == site else { throw Trouble(words: "The page went to another site, so nothing was written there.") }
            let answer = try await call("return jot.enter(site, user, secret)", ["site": site, "user": login.username, "secret": password]) as? String
            switch answer {
            case "entered":
                await rest()
                try? await Task.sleep(for: .milliseconds(900))
                await rest()
                let door = try? await call("return JSON.stringify(jot.door())") as? String
                let isOutside = door?.contains(#""password":0"#) == false && BrowserAddress.site(webView?.url) == site
                if isOutside { doubtful.insert(login.id) } else { doubtful.remove(login.id) }
                return isOutside ? .stillOutside : .inside
            case "user":
                // Its password comes on the next step.
                for _ in 0..<24 {
                    try? await Task.sleep(for: .milliseconds(350))
                    if let door = try? await call("return JSON.stringify(jot.door())") as? String, door.contains(#""password":1"#) { break }
                }
                await rest()
            case "new": throw Trouble(words: "This form makes a new password: the person has to do it.")
            case "elsewhere": throw Trouble(words: "This form sends what's written to another site, so nothing was written. The person has to sign in by hand.")
            default: throw Trouble(words: "There's no sign-in form on this page. Go to the site's sign-in page first.")
            }
        }
        return .stillOutside
    }

    // MARK: What a page says back

    /// Without any password the vault wrote, wherever a page puts it.
    private func clean(_ text: String) -> String {
        var text = BrowserRules.plain(text)
        for secret in secrets where secret.count > 3 {
            for form in [secret, secret.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? secret] { text = text.replacingOccurrences(of: form, with: "•••") }
        }
        return text
    }

    private func clean(_ element: BrowserElement) -> BrowserElement {
        var element = element
        element.name = clean(element.name)
        element.link = clean(element.link)
        element.value = element.isSecret ? "" : clean(element.value)
        element.options = element.options.map(clean)
        return element
    }
}
#endif
