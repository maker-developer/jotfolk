#if os(iOS)
import Foundation
import Observation
import UIKit
import WebKit
import JotfolkCore

/// Someone's hands on the web: Jot's, or a helper's. Each has its own page, what it has read and what
/// the person has said yes to, so several can be at work at once without stepping on each other.
@MainActor
@Observable
final class BrowserHand: Identifiable {
    nonisolated let id: UUID
    /// A helper's: it goes without anyone's accounts, so there's nothing of the person's it can touch
    /// or tell. What would need asking, it doesn't do.
    let isApart: Bool
    @ObservationIgnored private unowned let browser: JotBrowser

    /// The tab it works in.
    private(set) var tab: BrowserTab?
    /// What it's on there, for as long as its answer lasts.
    private(set) var line: String?
    /// It's on the page right now: what happens there is its doing and not the person's.
    @ObservationIgnored private(set) var isActing = false
    /// The page as it last read it.
    @ObservationIgnored private(set) var page: BrowserPage?
    /// Pictures and links it has seen in this request, by their numbers, to show them in the thread.
    @ObservationIgnored private(set) var pictures: [Int: String] = [:]
    @ObservationIgnored private(set) var links: [Int: String] = [:]
    @ObservationIgnored private var nextRef = 0
    @ObservationIgnored private var nextPicture = 0

    /// Sites where it may press and write, for as long as the browser is open.
    @ObservationIgnored private var allowedNow: Set<String> = []
    /// Sites it was let use before it read others: it's asked again before writing there, since what
    /// it read could go out with it.
    @ObservationIgnored private var doubted: Set<String> = []
    /// Sites it has read since the browser was opened.
    @ObservationIgnored private(set) var seen: Set<String> = []
    /// What one yes was given for, for the whole of a request: "amazon.com|delete".
    @ObservationIgnored private var settled: Set<String> = []
    @ObservationIgnored private var grants: [Grant] = []
    /// The kind of thing being done now, and the last one done: "are you sure?" after it is answered.
    @ObservationIgnored private(set) var doing: String?
    @ObservationIgnored private(set) var last: (site: String, kind: String)?
    /// What the page said in alerts while it was on it.
    @ObservationIgnored private var notices: [String] = []

    /// A yes of the person's, for one act on one thing of one site. What they do themselves on the page
    /// can take it anywhere: that's for `anywhere`.
    struct Grant: Equatable {
        var act: String
        var site: String
        var name: String

        static let anywhere = "*"
    }

    struct Trouble: Error { let words: String }

    init(id: UUID, isApart: Bool, browser: JotBrowser) {
        self.id = id
        self.isApart = isApart
        self.browser = browser
    }

    var url: URL? { tab?.view.url }
    /// The page it's on, as it was last read.
    var place: (url: URL, title: String)? { url.flatMap { url in page.map { (url, $0.title) } } }
    var site: String { BrowserAddress.site(tab?.view.url) }

    // MARK: What it may do

    /// Whether it has to ask before it even looks at the page.
    func isPrivate(asked: String) -> Bool { tab?.isPersons == true && !isAllowed(site) && !BrowserRules.names(site, in: asked) }

    func isAllowed(_ site: String) -> Bool { !site.isEmpty && (isApart || allowedNow.contains(site) || browser.trusted.contains(site)) }

    func allow(_ site: String, always: Bool) {
        guard !site.isEmpty else { return }
        allowedNow.insert(site)
        doubted.remove(site)
        if always, !isApart, !browser.trusted.contains(site) { browser.trusted.append(site) }
    }

    /// Whether it has read other sites since it was let write on this one.
    func isDoubted(_ site: String) -> Bool { doubted.contains(site) && !browser.trusted.contains(site) }

    /// One yes for all of a kind on a site, until the request is over.
    func settle(_ kind: String, on site: String) { settled.insert(site + "|" + kind) }
    func isSettled(_ kind: String, on site: String) -> Bool { settled.contains(site + "|" + kind) }

    func grant(_ grant: Grant) { grants = [grant] }
    func has(_ grant: Grant) -> Bool { grants.contains(grant) }

    /// Whether the person said yes to exactly this. It's good once.
    func spend(_ grant: Grant) -> Bool {
        defer { grants = [] }
        return grants.contains(grant)
    }

    /// The person asks for something else: what was said yes to for the last one is over.
    func newRequest(on front: BrowserTab?) {
        settled = []
        grants = []
        last = nil
        notices = []
        pictures = [:]
        links = [:]
        if let front, front.worker == nil { take(front) }
    }

    func take(_ tab: BrowserTab?) {
        guard self.tab !== tab else { return }
        self.tab = tab
        page = nil
    }

    func reset() {
        line = nil
        isActing = false
        doing = nil
        last = nil
        tab = nil
        page = nil
        allowedNow = []
        doubted = []
        settled = []
        seen = []
        notices = []
        grants = []
    }

    // MARK: At it

    /// It starts on something; what it says stays until its answer is over.
    func begin(_ line: String) {
        isActing = true
        self.line = line
    }

    func endAct() {
        isActing = false
        doing = nil
    }

    /// Its answer is over, or waits for the person: the page is theirs.
    func letGo() {
        endAct()
        line = nil
    }

    /// The person did their part on this page for it to go on with it.
    func handBack() { tab?.isPersons = false }

    func start(_ kind: String?) { doing = kind }
    func did(_ kind: String?, on site: String) { last = kind.map { (site, $0) } }
    func hear(_ notice: String) { notices.append(browser.clean(notice)) }
    func takeNotices() -> [String] {
        defer { notices = [] }
        return notices
    }

    /// The page it had read is another now.
    func forgetPage(of tab: BrowserTab) { if self.tab === tab { page = nil } }

    // MARK: On the page

    private func call(_ script: String, _ arguments: [String: Any] = [:]) async throws -> Any? {
        guard let tab else { throw Trouble(words: "The browser is closed. Open an address first.") }
        let view = tab.view
        #if DEBUG
        // A wait that doesn't even hear it's been stopped.
        if ProcessInfo.processInfo.arguments.contains("-deafPage") { await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in } }
        #endif
        do {
            // A page can take its time, never all of it: asleep or stuck, it wouldn't answer at all.
            return try await Patience.wait(15) {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-stuckPage") { await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in } }
                #endif
                return try await view.callAsyncJavaScript(script, arguments: arguments, contentWorld: JotBrowser.world)
            }
        } catch is CancellationError { throw Trouble(words: "The person stopped this.") } catch { throw Trouble(words: "The page didn't answer. Read it again.") }
    }

    /// Waits for the page to load and go quiet, for as long as is worth it.
    func rest() async {
        try? await Task.sleep(for: .milliseconds(250))
        for _ in 0..<80 where tab?.isLoading == true && (tab?.progress ?? 1) < 0.95 && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)) }
        _ = try? await call("return await jot.rest(400, 2500)")
    }

    /// Opens an address and waits for it: in its own tab, never over one of the person's.
    func arrive(at address: URL, inNewTab: Bool = false) async throws {
        var target = tab.flatMap { tab in browser.tabs.contains { $0 === tab } ? tab : nil }
        if target == nil || target?.isPersons == true || inNewTab {
            guard let new = browser.makeTab(for: isApart ? id : nil) else { throw Trouble(words: "There are too many pages open. Close one first (close_tab).") }
            target = new
        }
        take(target)
        if !isApart, let target { browser.bring(target) }
        target?.go(to: address)
        await rest()
    }

    /// Reads what's on screen now.
    func read() async throws -> BrowserPage {
        if let problem = tab?.problem { throw Trouble(words: "The page couldn't be opened: \(problem)") }
        guard let said = try await call("return JSON.stringify(jot.read(start, startPicture))", ["start": nextRef, "startPicture": nextPicture]) as? String,
              let seen = try? JSONDecoder().decode(Seen.self, from: Data(said.utf8)) else { throw Trouble(words: "The page couldn't be read.") }
        nextRef = seen.next
        nextPicture = seen.nextPicture
        guard BrowserAddress.site(URL(string: seen.url)) == site else { throw Trouble(words: "The page didn't finish loading. Read it again in a moment.") }
        var page = BrowserPage(url: browser.clean(seen.url), title: browser.clean(seen.title), items: seen.items.compactMap { item in
            if let element = item.element { return .element(browser.clean(element)) }
            if let heading = item.heading { return .heading(browser.clean(heading)) }
            return item.text.map { .text(browser.clean($0)) }
        }, isCovered: seen.isCovered)
        page.pictures = Dictionary(seen.pictures.map { ($0.n, $0.url) }, uniquingKeysWith: { a, _ in a })
        pictures.merge(page.pictures) { _, new in new }
        for element in page.elements where !element.link.isEmpty { links[element.ref] = element.link }
        self.page = page
        // What it has read elsewhere could end up written here: a site it was let use before going to
        // another is asked about again.
        let site = site
        if !BrowserAddress.isSearch(site), self.seen.insert(site).inserted { doubted.formUnion(allowedNow.subtracting([site])) }
        return page
    }

    private struct Seen: Decodable {
        struct Item: Decodable { var text: String?; var heading: String?; var element: BrowserElement? }
        struct Picture: Decodable { var n: Int; var url: String }
        var url: String
        var title: String
        var items: [Item]
        var isCovered: Bool
        var next: Int
        var pictures: [Picture]
        var nextPicture: Int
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
        if let view = tab?.view, view.window != nil {
            let zoom = view.scrollView.zoomScale * view.pageZoom
            frame = view.scrollView.convert(CGRect(x: look.x * zoom, y: look.y * zoom, width: look.width * zoom, height: look.height * zoom), to: nil)
        }
        return (browser.clean(look.element), look.disabled, frame)
    }

    func press(_ ref: Int) async throws { guard try await call("return jot.press(ref)", ["ref": ref]) as? Bool == true else { throw Trouble(words: "[\(ref)] couldn't be pressed. Read the page again.") } }

    func write(_ ref: Int, _ text: String, sends: Bool) async throws {
        guard try await call("return jot.write(ref, text, sends)", ["ref": ref, "text": text, "sends": sends]) as? Bool == true else { throw Trouble(words: "[\(ref)] couldn't be written in.") }
    }

    func choose(_ ref: Int, _ option: String) async throws {
        guard try await call("return jot.choose(ref, option)", ["ref": ref, "option": option]) as? Bool == true else { throw Trouble(words: "“\(option)” isn't one of its options.") }
    }

    func scroll(down: Bool) async throws -> Bool { try await call("return jot.scroll(far)", ["far": down ? 1 : -1]) as? Bool ?? false }

    /// Writes a code the person has given the app for this very site.
    func fill(_ ref: Int, code: String, site: String) async throws {
        browser.keepSecret(code)
        guard self.site == site, try await call("return jot.fill(site, ref, text)", ["site": site, "ref": ref, "text": code]) as? Bool == true else { throw Trouble(words: "The code's field isn't there any more, so nothing was written.") }
    }

    /// What the dialog over the page says at this very moment.
    func over() async -> String { browser.clean((try? await call("return jot.over()")) as? String ?? "") }

    /// The way in, as it is now: the button that the login would be sent with.
    private func door() async -> (button: String, asksPassword: Bool)? {
        struct Door: Decodable { var button: String; var password: Int }
        guard let said = try? await call("return JSON.stringify(jot.door())") as? String, let door = try? JSONDecoder().decode(Door.self, from: Data(said.utf8)) else { return nil }
        return (door.button, door.password > 0)
    }

    // MARK: Signing in

    enum Entered { case inside, stillOutside }

    /// Writes a login on the page, in one or two steps. The password goes from the Keychain, or from
    /// the person's fingers, to the page: it isn't in what's answered, nor in anything that's read.
    /// - Parameter fits: whether it's for the site at that address.
    func enter(user: String, password: String, fits: (URL?) -> Bool) async throws -> Entered {
        let site = site
        browser.keepSecret(password)
        for _ in 0..<3 {
            // Looked at again each time: the page can have gone elsewhere meanwhile.
            guard fits(url), self.site == site else { throw Trouble(words: "The page went to another site, so nothing was written there.") }
            // A page that asks for the password again to delete, pay or change something looks like the way in.
            if let door = await door(), !BrowserRules.letsIn(door.button, page: url) {
                throw Trouble(words: "This page asks for the password to confirm something (“\(door.button)”), not to sign in, so nothing was written. If it's what the person wants, use hand_over.")
            }
            let answer = try await call("return jot.enter(site, user, secret)", ["site": site, "user": user, "secret": password]) as? String
            switch answer {
            case "entered":
                await rest()
                try? await Task.sleep(for: .milliseconds(900))
                await rest()
                return await door()?.asksPassword == true && self.site == site ? .stillOutside : .inside
            case "user":
                // Its password comes on the next step.
                for _ in 0..<24 {
                    try? await Task.sleep(for: .milliseconds(350))
                    if await door()?.asksPassword == true { break }
                }
                await rest()
            case "new": throw Trouble(words: "This form makes a new password: the person has to do it.")
            case "elsewhere": throw Trouble(words: "This form sends what's written to another site, so nothing was written. The person has to sign in by hand.")
            default: throw Trouble(words: "There's no sign-in form on this page. Go to the site's sign-in page first.")
            }
        }
        return .stillOutside
    }
}
#endif
