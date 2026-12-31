import JotfolkCore
import WebKit
import os

/// Where a note's Python runs: CPython itself, built for the web (Pyodide), carried in the app and
/// run in a worker behind a blank page. It reaches only its own files, never the network, so the
/// data it reads can't leave the device and it works offline. It stays warm between runs, each with
/// names of its own, and is let go after a while without use or when memory runs short.
@MainActor
final class PythonSandbox: NSObject, WKNavigationDelegate {
    static let shared = PythonSandbox()
    static let log = Logger(subsystem: "com.jotfolk.app", category: "python")

    private var webView: WKWebView?
    private var ready: [CheckedContinuation<Void, Never>] = []
    private var isReady = false
    private var rest: Task<Void, Never>?
    private var isWatching = false
    private var last: Task<CodeResult, Never>?

    private struct Answer: Decodable {
        var outputs: [CodeOutput]
        var inputs: [CodeInput]
    }

    /// One at a time, in the order they were asked for.
    func run(_ job: CodeJob, seconds: Double = 15) async -> CodeResult {
        let before = last
        let mine = Task { () -> CodeResult in
            _ = await before?.value
            return await runNow(job, seconds: seconds)
        }
        last = mine
        return await mine.value
    }

    private func runNow(_ job: CodeJob, seconds: Double) async -> CodeResult {
        guard let text = try? String(decoding: JSONEncoder().encode(job), as: UTF8.self) else { return broken("") }
        rest?.cancel()
        rest = nil
        defer { restLater() }
        let began = ContinuousClock.now
        let view = await page()
        let start = 30.0
        let watch = Task { [weak self] in
            try await Task.sleep(for: .seconds(seconds + start + 4))
            self?.close()
        }
        defer { watch.cancel() }
        do {
            let answer = try await view.callAsyncJavaScript("return await runJob(job, wait, ready)", arguments: ["job": text, "wait": seconds * 1000, "ready": start * 1000], contentWorld: .page) as? String ?? ""
            Self.log.notice("run \((ContinuousClock.now - began).description, privacy: .public)")
            #if DEBUG
            print("PYTHON \(ContinuousClock.now - began) \(answer.prefix(3000))")
            #endif
            if answer == "timeout" { return broken(CodeSQL.tooLong(job)) }
            if answer.hasPrefix("error:") {
                Self.log.error("\(answer, privacy: .public)")
                close()
                return broken(String(localized: "This code couldn't be run. Try again."))
            }
            let result = try JSONDecoder().decode(Answer.self, from: Data(answer.utf8))
            return CodeResult(outputs: result.outputs, inputs: result.inputs)
        } catch {
            Self.log.error("\(String(describing: error), privacy: .public)")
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
        configuration.setURLSchemeHandler(PythonFiles(), forURLScheme: PythonFiles.scheme)
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = self
        webView = view
        if let url = URL(string: "\(PythonFiles.scheme)://app/index.html") { view.load(URLRequest(url: url)) }
        #if os(iOS)
        guard !isWatching else { return }
        isWatching = true
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { if PythonSandbox.shared.rest != nil { PythonSandbox.shared.close() } }
        }
        #endif
    }

    private func restLater() {
        rest?.cancel()
        rest = Task { [weak self] in
            try? await Task.sleep(for: .seconds(180))
            if !Task.isCancelled { self?.close() }
        }
    }

    private func close() {
        rest = nil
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
        action.request.url?.scheme == PythonFiles.scheme ? .allow : .cancel
    }
}

/// Serves Python's own files, and nothing else.
private final class PythonFiles: NSObject, WKURLSchemeHandler {
    static let scheme = "jotpython"
    private static let folder = Bundle.main.url(forResource: "Python", withExtension: "bundle")
    private static let kinds = ["html": "text/html", "mjs": "text/javascript", "wasm": "application/wasm", "json": "application/json", "py": "text/plain; charset=utf-8"]

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url, let folder = Self.folder,
              let data = try? Data(contentsOf: folder.appending(path: url.lastPathComponent), options: .mappedIfSafe),
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [
                "Content-Type": Self.kinds[url.pathExtension] ?? "application/octet-stream",
                "Content-Length": String(data.count),
                "Access-Control-Allow-Origin": "*",
                "Content-Security-Policy": "default-src 'none'; script-src \(Self.scheme): 'unsafe-inline' 'unsafe-eval' 'wasm-unsafe-eval'; worker-src \(Self.scheme):; connect-src \(Self.scheme):",
              ]) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}
