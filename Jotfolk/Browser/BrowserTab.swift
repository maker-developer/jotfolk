#if os(iOS)
import Foundation
import Observation
import UIKit
import WebKit
import JotfolkCore

/// One page of the browser: the person's, Jot's or a helper's. Each keeps its own place, its own way
/// of sitting on the glass and a picture of how it was left.
@MainActor
@Observable
final class BrowserTab: Identifiable {
    nonisolated let id = UUID()
    @ObservationIgnored let view: WKWebView
    /// The one whose page opened this one: closing it goes back there.
    @ObservationIgnored weak var opener: BrowserTab?
    /// A helper's, which browses without anyone's accounts; `nil` for the person's and Jot's.
    let worker: UUID?

    private(set) var url: URL?
    private(set) var title = ""
    private(set) var isLoading = false
    private(set) var progress = 0.0
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    /// What went wrong opening the last address, to say it on the page's place.
    var problem: String?
    /// How it was when it was last left, for the tabs.
    var picture: UIImage?
    /// The person came to this page themselves, so Jot looks at it only if it's asked to.
    @ObservationIgnored var isPersons = false
    /// Asked for as a computer would.
    var isDesktop = false
    /// The person is reading down the page: the bar makes room.
    private(set) var isReading = false
    @ObservationIgnored let immersion: WebImmersion = {
        let immersion = WebImmersion()
        immersion.foot = 60
        return immersion
    }()

    @ObservationIgnored private var watching: [NSKeyValueObservation] = []
    @ObservationIgnored private var turned: CGFloat = 0

    init(view: WKWebView, worker: UUID? = nil, opener: BrowserTab? = nil) {
        self.view = view
        self.worker = worker
        self.opener = opener
        let changed: @Sendable (WKWebView, Any) -> Void = { [weak self] _, _ in MainActor.assumeIsolated { self?.sync() } }
        watching = [
            view.observe(\.url) { changed($0, $1) }, view.observe(\.title) { changed($0, $1) }, view.observe(\.isLoading) { changed($0, $1) },
            view.observe(\.estimatedProgress) { changed($0, $1) }, view.observe(\.canGoBack) { changed($0, $1) }, view.observe(\.canGoForward) { changed($0, $1) },
            view.scrollView.observe(\.contentOffset) { [weak self] _, _ in MainActor.assumeIsolated { self?.scrolled() } },
        ]
    }

    var site: String { BrowserAddress.site(url) }

    private func sync() {
        // With an address that failed on screen, it's that one, and not the page there was before.
        if problem == nil, let now = view.url, now != url { url = now; isReading = false }
        if title != view.title ?? "" { title = view.title ?? "" }
        if isLoading != view.isLoading { isLoading = view.isLoading }
        progress = view.estimatedProgress
        if canGoBack != view.canGoBack { canGoBack = view.canGoBack }
        if canGoForward != view.canGoForward { canGoForward = view.canGoForward }
    }

    /// Down, the bar folds; up, or at either end, it's back. Only for the person's own finger.
    private func scrolled() {
        let scroll = view.scrollView, y = scroll.contentOffset.y
        guard scroll.isTracking || scroll.isDecelerating else { turned = y; return }
        let end = scroll.contentSize.height + scroll.contentInset.bottom - scroll.bounds.height
        if y <= 40 || y >= end - 8 { if isReading { isReading = false }; turned = y; return }
        if isReading ? y > turned : y < turned { turned = y }
        if !isReading, y - turned > 36 { isReading = true; turned = y } else if isReading, turned - y > 26 { isReading = false; turned = y }
    }

    func unfold() { isReading = false }

    func go(to address: URL) {
        problem = nil
        url = address
        view.load(URLRequest(url: address, timeoutInterval: 30))
    }

    func reload() {
        let failed = problem != nil
        problem = nil
        if failed || view.url == nil, let url { go(to: url) } else { view.reload() }
    }

    func fail(_ words: String, at address: URL?) {
        problem = words
        if let address, address.scheme == "https" || address.scheme == BrowserAddress.sampleScheme { url = address }
        immersion.settle()
    }

    func takePicture() async {
        guard view.window != nil, url != nil, view.bounds.width > 0 else { return }
        let how = WKSnapshotConfiguration()
        how.snapshotWidth = 220
        if let image = try? await view.takeSnapshot(configuration: how) { picture = image }
    }

    /// Gone for good.
    func stop() {
        view.stopLoading()
        view.configuration.userContentController.removeAllScriptMessageHandlers()
        watching = []
    }
}
#endif
