import JotfolkCore
import WebKit

/// Where a note's JavaScript runs: a worker behind a blank page, apart from the app, with no
/// network and nothing kept between runs. Whatever a note says, the data it reads can't leave
/// the device. A worker that doesn't finish is stopped.
@MainActor
final class CodeSandbox: NSObject, WKNavigationDelegate {
    static let shared = CodeSandbox()

    private var webView: WKWebView?
    private var ready: [CheckedContinuation<Void, Never>] = []
    private var isReady = false

    private struct Answer: Decodable {
        var outputs: [CodeOutput]
        var inputs: [CodeInput]
    }

    func run(_ job: CodeJob, seconds: Double = 8) async -> CodeResult {
        guard let text = try? String(decoding: JSONEncoder().encode(job), as: UTF8.self) else { return broken("") }
        let view = await page()
        // The page has its own clock; this one is for a page that no longer answers.
        let watch = Task { [weak self] in
            try await Task.sleep(for: .seconds(seconds + 4))
            self?.close()
        }
        defer { watch.cancel() }
        do {
            let answer = try await view.callAsyncJavaScript("return await runJob(job, wait)", arguments: ["job": text, "wait": seconds * 1000], contentWorld: .page) as? String ?? ""
            if answer == "timeout" { return broken(CodeSQL.tooLong(job)) }
            if answer.hasPrefix("error:") { return broken(String(answer.dropFirst(6))) }
            let result = try JSONDecoder().decode(Answer.self, from: Data(answer.utf8))
            return CodeResult(outputs: result.outputs, inputs: result.inputs)
        } catch {
            close()
            return broken(String(localized: "This code couldn't be run. Try again."))
        }
    }

    private func broken(_ text: String) -> CodeResult { CodeResult(outputs: [CodeOutput(kind: .error, text: text)]) }

    private func page() async -> WKWebView {
        if let webView, isReady { return webView }
        if webView == nil { await open() }
        if !isReady { await withCheckedContinuation { ready.append($0) } }
        return webView ?? WKWebView()
    }

    private func open() async {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        // The page's own rules already forbid the network; WebKit refuses it as well.
        let rules = #"[{"trigger":{"url-filter":"^http"},"action":{"type":"block"}},{"trigger":{"url-filter":"^ws"},"action":{"type":"block"}}]"#
        if let list = try? await WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "code", encodedContentRuleList: rules) {
            configuration.userContentController.add(list)
        }
        guard webView == nil else { return }
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = self
        webView = view
        view.loadHTMLString(CodePrelude.page, baseURL: nil)
    }

    private func close() {
        webView?.navigationDelegate = nil
        webView = nil
        isReady = false
        settle()
    }

    private func settle() {
        let waiting = ready
        ready = []
        waiting.forEach { $0.resume() }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isReady = true
        settle()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { close() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { close() }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { close() }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        action.request.url?.scheme == "about" ? .allow : .cancel
    }
}
