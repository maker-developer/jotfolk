import Foundation
import Observation
import UniformTypeIdentifiers
import WebKit
#if os(iOS)
import UIKit
#else
import AppKit
#endif
import JotfolkCore
import JotfolkData

// A code project's web pages, run in the browser engine on the device: the files are served
// straight from the project at jotfolk-project://<project>/<path>, so links between them work
// as on a real site, and what the page says in its console comes back with file and line.
// The live preview and the assistant's check_web both run pages this way. Nothing leaves the
// device.

/// One thing the page said: a console message, an error with where it happened, or a file it
/// asked for that the project doesn't have.
struct WebConsoleEntry: Identifiable, Equatable {
    enum Level: String {
        case log, info, warn, error, missing
    }

    let id = UUID()
    var level: Level
    var text: String
    /// The project file it came from, when the engine knows.
    var file: String?
    var line: Int?
    var column: Int?
    /// The same message again, counted instead of repeated.
    var count = 1

    /// "script.js:12", or nil.
    var place: String? {
        guard let file, !file.isEmpty else { return nil }
        guard let line, line > 0 else { return file }
        return "\(file):\(line)"
    }

    var isProblem: Bool { level == .error || level == .missing }
}

/// Serves a project's files to a web view. Paths that aren't there answer 404 and are reported.
@MainActor
final class ProjectWebServer: NSObject, WKURLSchemeHandler {
    static let scheme = "jotfolk-project"

    var files: [String: Data]
    var onMissing: (String) -> Void = { _ in }

    init(files: [String: Data]) {
        self.files = files
    }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url else {
            task.didFailWithError(URLError(.badURL))
            return
        }
        var path = url.path
        while path.hasPrefix("/") { path.removeFirst() }
        if path.isEmpty { path = "index.html" }
        let data = files[path] ?? files[path + "/index.html"] ?? Self.folded(path, in: files)
        guard let data else {
            let name = (path as NSString).lastPathComponent.lowercased()
            if name != "favicon.ico", !name.hasPrefix("apple-touch-icon") { onMissing(path) }
            let response = HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/plain"])!
            task.didReceive(response)
            task.didReceive(Data())
            task.didFinish()
            return
        }
        let headers = [
            "Content-Type": Self.mimeType(for: path),
            "Content-Length": String(data.count),
            "Cache-Control": "no-store",
            "Access-Control-Allow-Origin": "*",
        ]
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)!
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}

    /// The address of a project's file.
    static func url(root: UUID, path: String) -> URL {
        let encoded = path.split(separator: "/").map { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }.joined(separator: "/")
        return URL(string: "\(scheme)://\(root.uuidString.lowercased())/\(encoded)")!
    }

    /// A file's path in the project from an address the engine reports.
    static func path(from source: String) -> String? {
        guard let url = URL(string: source), url.scheme == scheme else { return source.isEmpty ? nil : source }
        var path = url.path
        while path.hasPrefix("/") { path.removeFirst() }
        return path.isEmpty ? nil : path
    }

    private static func folded(_ path: String, in files: [String: Data]) -> Data? {
        files.first { $0.key.compare(path, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }?.value
    }

    static func mimeType(for path: String) -> String {
        let ext = (path as NSString).pathExtension.lowercased()
        switch ext {
        case "html", "htm": return "text/html; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "js", "mjs", "cjs": return "text/javascript; charset=utf-8"
        case "json", "map": return "application/json; charset=utf-8"
        case "svg": return "image/svg+xml"
        case "txt", "md", "csv": return "text/plain; charset=utf-8"
        case "wasm": return "application/wasm"
        default:
            return UTType(filenameExtension: ext)?.preferredMIMEType ?? "application/octet-stream"
        }
    }
}

/// A web view running a project's page, and what its console said.
@MainActor
@Observable
final class WebRuntime: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    private(set) var entries: [WebConsoleEntry] = []
    private(set) var title = ""
    private(set) var isLoading = false
    /// Bumps each time the page loads again.
    private(set) var loads = 0

    @ObservationIgnored let webView: WKWebView
    @ObservationIgnored private let server: ProjectWebServer
    @ObservationIgnored private let root: UUID
    @ObservationIgnored private(set) var path: String
    @ObservationIgnored private var finished: CheckedContinuation<Void, Never>?

    init(root: UUID, path: String, files: [String: Data]) {
        self.root = root
        self.path = path
        server = ProjectWebServer(files: files)
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(server, forURLScheme: ProjectWebServer.scheme)
        configuration.websiteDataStore = .nonPersistent()
        let controller = WKUserContentController()
        controller.addUserScript(WKUserScript(source: Self.consoleScript, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        configuration.userContentController = controller
        #if os(iOS)
        configuration.allowsInlineMediaPlayback = true
        #endif
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: configuration)
        super.init()
        controller.add(WeakMessageHandler(self), name: "jotfolk")
        webView.navigationDelegate = self
        #if DEBUG
        webView.isInspectable = true
        #endif
        server.onMissing = { [weak self] path in
            self?.add(WebConsoleEntry(level: .missing, text: path))
        }
    }

    /// Loads the page again, with the files as they are now when given.
    func load(files: [String: Data]? = nil, path: String? = nil) {
        if let files { server.files = files }
        if let path { self.path = path }
        entries = []
        isLoading = true
        webView.load(URLRequest(url: ProjectWebServer.url(root: root, path: self.path)))
    }

    func clear() {
        entries = []
    }

    /// Waits until the page has loaded, or `timeout` passes.
    func waitUntilLoaded(timeout: Duration = .seconds(8)) async {
        guard isLoading else { return }
        await withCheckedContinuation { continuation in
            finished = continuation
            Task { [weak self] in
                try? await Task.sleep(for: timeout)
                self?.finishWaiting()
            }
        }
    }

    private func finishWaiting() {
        finished?.resume()
        finished = nil
    }

    var problems: [WebConsoleEntry] { entries.filter(\.isProblem) }

    // MARK: - Console

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        let body = message.body as? [String: Any] ?? [:]
        let level = WebConsoleEntry.Level(rawValue: body["level"] as? String ?? "log") ?? .log
        // The server reports missing files already, by their project path.
        guard level != .missing else { return }
        let text = (body["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let source = body["source"] as? String ?? ""
        let line = (body["line"] as? NSNumber)?.intValue
        let column = (body["column"] as? NSNumber)?.intValue
        add(WebConsoleEntry(level: level, text: String(text.prefix(2000)), file: ProjectWebServer.path(from: source), line: line, column: column))
    }

    private func add(_ entry: WebConsoleEntry) {
        if let last = entries.indices.last, entries[last].level == entry.level, entries[last].text == entry.text, entries[last].place == entry.place {
            entries[last].count += 1
            return
        }
        if entry.level == .missing, entries.contains(where: { $0.level == .missing && $0.text == entry.text }) { return }
        entries.append(entry)
        if entries.count > 500 { entries.removeFirst(entries.count - 500) }
    }

    // MARK: - Navigation

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        title = webView.title ?? ""
        loads += 1
        finishWaiting()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        failed(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        failed(error)
    }

    private func failed(_ error: any Error) {
        isLoading = false
        if (error as NSError).code != NSURLErrorCancelled {
            add(WebConsoleEntry(level: .error, text: error.localizedDescription))
        }
        finishWaiting()
    }

    /// Links to the web leave the preview for the browser; the project's own pages stay.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url else { return .cancel }
        if url.scheme == ProjectWebServer.scheme || url.scheme == "about" || url.scheme == "data" || url.scheme == "blob" {
            return .allow
        }
        if navigationAction.navigationType == .linkActivated, url.scheme == "http" || url.scheme == "https" {
            #if os(iOS)
            await UIApplication.shared.open(url)
            #else
            NSWorkspace.shared.open(url)
            #endif
            return .cancel
        }
        return navigationAction.targetFrame?.isMainFrame == false ? .allow : .cancel
    }

    /// Sends console messages, uncaught errors and promise rejections to the app.
    private static let consoleScript = """
    (function () {
      if (window.__jotfolkConsole) { return; }
      window.__jotfolkConsole = true;
      var post = function (level, text, extra) {
        try {
          var message = { level: level, text: text };
          if (extra) { for (var key in extra) { message[key] = extra[key]; } }
          window.webkit.messageHandlers.jotfolk.postMessage(message);
        } catch (e) {}
      };
      var describe = function (value) {
        if (typeof value === 'string') { return value; }
        if (value instanceof Error) { return value.name + ': ' + value.message; }
        if (value === undefined) { return 'undefined'; }
        if (typeof value === 'function') { return 'ƒ ' + (value.name || 'anonymous') + '()'; }
        if (typeof Element !== 'undefined' && value instanceof Element) {
          return '<' + value.tagName.toLowerCase() + (value.id ? '#' + value.id : '') + '>';
        }
        try { return JSON.stringify(value); } catch (e) { return String(value); }
      };
      var where = function () {
        var stack = (new Error()).stack || '';
        var lines = stack.split('\\n');
        for (var i = 2; i < lines.length; i++) {
          var match = lines[i].match(/(jotfolk-project:\\/\\/[^\\s)]+):(\\d+):(\\d+)/);
          if (match) { return { source: match[1], line: Number(match[2]), column: Number(match[3]) }; }
        }
        return {};
      };
      ['log', 'info', 'warn', 'error', 'debug'].forEach(function (level) {
        var original = console[level];
        console[level] = function () {
          var parts = Array.prototype.slice.call(arguments).map(describe);
          post(level === 'debug' ? 'log' : level, parts.join(' '), where());
          if (original) { original.apply(console, arguments); }
        };
      });
      window.addEventListener('error', function (event) {
        var target = event.target;
        if (target && target !== window && (target.src || target.href)) { return; }
        var text = event.message || 'Error';
        if (event.error && event.error.stack && text.indexOf(':') < 0) { text = describe(event.error); }
        post('error', text, { source: event.filename || '', line: event.lineno || 0, column: event.colno || 0 });
      }, true);
      window.addEventListener('unhandledrejection', function (event) {
        post('error', 'Unhandled promise rejection: ' + describe(event.reason), where());
      });
    })();
    """
}

/// Keeps the script message handler from holding the runtime alive.
private final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: (any WKScriptMessageHandler)?

    init(_ target: any WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}

/// check_web: runs a project's page for a moment, off screen, and answers what happened.
@MainActor
enum WebCheck {
    static func run(root: Page, path: String, repository: PageRepository) async -> JSONValue {
        await run(root: root.uuid, path: path, files: repository.projectWebFiles(root))
    }

    static func run(root: UUID, path: String, files: [String: Data]) async -> JSONValue {
        var files = files
        var entry = path
        // A script on its own runs inside an empty page.
        if path.lowercased().hasSuffix(".js") {
            entry = "__jotfolk_check__.html"
            let source = path.split(separator: "/").map { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }.joined(separator: "/")
            files[entry] = Data("<!doctype html><html><head><meta charset=\"utf-8\"></head><body><script src=\"/\(source)\"></script></body></html>".utf8)
        }
        let runtime = WebRuntime(root: root, path: entry, files: files)
        runtime.load()
        await runtime.waitUntilLoaded()
        let loaded = !runtime.isLoading
        // Let the scripts run their first moments: timers, first frames, fetches of its files.
        try? await Task.sleep(for: .seconds(1.2))
        var title = runtime.title
        var elements = 0
        var visible = ""
        if let json = try? await runtime.webView.evaluateJavaScript(
            "JSON.stringify({ title: document.title, elements: document.getElementsByTagName('*').length, text: document.body ? document.body.innerText.replace(/\\s+/g, ' ').trim().slice(0, 400) : '' })"
        ) as? String, let data = json.data(using: .utf8),
           let info = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            title = info["title"] as? String ?? title
            elements = info["elements"] as? Int ?? 0
            visible = info["text"] as? String ?? ""
        }
        let entries = runtime.entries
        func describe(_ entry: WebConsoleEntry) -> JSONValue {
            var object: [String: JSONValue] = ["message": .string(entry.text)]
            if let file = entry.file, file != "__jotfolk_check__.html" { object["file"] = .string(file) }
            if let line = entry.line, line > 0 { object["line"] = .number(Double(line)) }
            if let column = entry.column, column > 0 { object["column"] = .number(Double(column)) }
            if entry.count > 1 { object["times"] = .number(Double(entry.count)) }
            return .object(object)
        }
        let errors = entries.filter { $0.level == .error }
        let warnings = entries.filter { $0.level == .warn }
        let missing = entries.filter { $0.level == .missing }.map(\.text)
        let logs = entries.filter { $0.level == .log || $0.level == .info }.suffix(20)
        let problems = errors.count + missing.count
        var response: [String: JSONValue] = [
            "path": .string(path),
            "loaded": .bool(loaded),
            "title": .string(title),
            "elements": .number(Double(elements)),
            "visible_text": .string(visible),
            "errors": .array(errors.prefix(30).map(describe)),
            "verdict": .string(problems == 0
                ? (loaded ? "No errors: the page loads and its scripts ran without errors." : "It didn't finish loading in 8 seconds; no errors were reported.")
                : "\(problems) problem\(problems == 1 ? "" : "s"): fix each at its file and line, then call check_web again."),
        ]
        if !warnings.isEmpty { response["warnings"] = .array(warnings.prefix(15).map(describe)) }
        if !missing.isEmpty { response["missing_files"] = .array(missing.map { .string($0) }) }
        if !logs.isEmpty { response["console"] = .array(logs.map { .string($0.text) }) }
        if elements <= 4, visible.isEmpty, problems == 0, !path.lowercased().hasSuffix(".js") {
            response["note"] = "The page shows nothing: check that the HTML has content or that the script adds it."
        }
        return .object(response)
    }
}
