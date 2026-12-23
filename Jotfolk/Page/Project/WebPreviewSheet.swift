import SwiftUI
import SwiftData
import WebKit
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// A code project's web page, running, from edge to edge: the way out and reloading it float on it
/// in glass, with what its console says beside them, in red when the page has errors. "Ask to Fix"
/// hands those to the assistant. Edits to the project reload the page by themselves.
struct WebPreviewSheet: View {
    let root: Page
    /// The page to open first; index.html when nil.
    var path: String?
    /// Beside the code it's made of, with no bar of its own.
    var isBeside = false

    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var runtime: WebRuntime?
    @State private var entry = ""
    @State private var pages: [String] = []
    @State private var isConsoleOpen = false
    @State private var signature = 0
    #if os(iOS)
    @State private var immersion = WebImmersion()
    /// From beside the code to all of the screen.
    @State private var isWhole = false
    #endif

    private var repository: PageRepository { PageRepository(context: modelContext) }

    var body: some View {
        Group {
            if isBeside { beside } else {
                #if os(iOS)
                NavigationStack {
                    whole
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { toolbar }
                        // Nothing of the bar but its buttons.
                        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
                        .toolbarColorScheme(immersion.isDark ? .dark : .light, for: .navigationBar)
                }
                // A finger that drags in the page is the page's.
                .interactiveDismissDisabled()
                #else
                beside
                #endif
            }
        }
        .task { start() }
        .task(id: root.uuid) { await watch() }
        #if os(macOS)
        .frame(minWidth: 820, minHeight: 620)
        #endif
    }

    #if os(iOS)
    /// All of the screen is the page's.
    private var whole: some View {
        ZStack(alignment: .bottom) {
            Color.clear
            if let runtime, isConsoleOpen {
                panel(runtime)
                    // In the page's own light.
                    .environment(\.colorScheme, immersion.isDark ? .dark : .light)
                    .padding(.horizontal, Theme.Space.m)
                    .padding(.bottom, Theme.Space.s)
            }
        }
        .background {
            if let runtime {
                ImmersiveWeb(webView: runtime.webView, immersion: immersion)
                    .opacity(immersion.isSettled ? 1 : 0)
                    .ignoresSafeArea()
                    .onChange(of: runtime.loads, initial: true) { if runtime.loads > 0 { immersion.settle() } }
            }
        }
        .background { Theme.paper.ignoresSafeArea() }
        .overlay { if !immersion.isSettled { ProgressView().controlSize(.regular) } }
        .jfFeedback(.warning, trigger: runtime?.problems.count ?? 0) { old, new in new > old && old == 0 }
    }
    #endif

    private var beside: some View {
        ZStack(alignment: .bottom) {
            if let runtime {
                WebViewHost(webView: runtime.webView)
                    .ignoresSafeArea(edges: .bottom)
                    .opacity(runtime.loads == 0 ? 0 : 1)
                    .animation(reduceMotion ? nil : Theme.Motion.gentle, value: runtime.loads == 0)
                if runtime.loads == 0, runtime.isLoading {
                    ProgressView()
                        .controlSize(.regular)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                HStack(alignment: .bottom, spacing: Theme.Space.s) {
                    console(runtime)
                    #if os(iOS)
                    if !isConsoleOpen {
                        Button { isWhole = true } label: {
                            GlyphIcon(.maximize, size: 19, weight: GlyphStroke.control).foregroundStyle(Theme.ink2).frame(width: 44, height: 44).contentShape(.circle)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .accessibilityLabel(Text("Full Screen"))
                        .agentButton("Full Screen") { isWhole = true }
                    }
                    #endif
                }
                .padding(.horizontal, Theme.Space.m)
                .padding(.bottom, Theme.Space.s)
            } else {
                Color.clear
            }
        }
        .background(Theme.page)
        #if os(iOS)
        .fullScreenCover(isPresented: $isWhole) { WebPreviewSheet(root: root, path: entry) }
        #endif
    }

    // MARK: - Bar

    #if os(iOS)
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(role: .close) { dismiss() }.agentButton("Close") { dismiss() }
        }
        // The page says its own name; only with more than one there's something to choose.
        if pages.count > 1 {
            ToolbarItem(placement: .principal) {
                Menu {
                    ForEach(pages, id: \.self) { page in
                        Button { open(page) } label: {
                            if page == entry { Label(verbatim: page, glyph: .check) } else { Text(verbatim: page) }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(verbatim: ((entry as NSString).lastPathComponent as NSString).deletingPathExtension).lineLimit(1)
                        ChatSymbol("chevron.down", size: 11, weight: .bold)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .modifier(CappedWidth(max: 170))
                    .modifier(BarTitleCapsule())
                }
                .menuIndicator(.hidden)
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Page: \(entry)"))
            }
            .sharedBackgroundVisibility(.hidden)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            let errors = runtime?.problems.count ?? 0
            Button { toggleConsole() } label: {
                HStack(spacing: 4) {
                    ChatSymbol(errors > 0 ? "xmark.octagon" : "terminal", size: GlyphStroke.controlSize)
                        .contentTransition(.symbolEffect(.replace))
                    if errors > 0 { Text(verbatim: "\(errors)").font(.subheadline.weight(.semibold).monospacedDigit()) }
                }
                .foregroundStyle(errors > 0 ? DiffInk.removed : Theme.ink)
            }
            .accessibilityLabel(Text("Console"))
            .accessibilityValue(errors > 0 ? Text("\(errors) errors") : Text("No errors"))
            .agentButton("Console") { toggleConsole() }
            Button { reload(withFiles: true) } label: {
                ChatSymbol("arrow.clockwise", size: GlyphStroke.controlSize)
                    .rotationEffect(.degrees(Double(runtime?.loads ?? 0) * 360))
                    .animation(Theme.Motion.standard, value: runtime?.loads ?? 0)
            }
            .accessibilityLabel(Text("Reload"))
            .agentButton("Reload") { reload(withFiles: true) }
            .keyboardShortcut("r", modifiers: .command)
        }
    }
    #endif

    // MARK: - Console

    @ViewBuilder
    private func console(_ runtime: WebRuntime) -> some View {
        let errors = runtime.entries.filter(\.isProblem).count
        let warnings = runtime.entries.filter { $0.level == .warn }.count
        GlassEffectContainer(spacing: Theme.Space.s) {
            if isConsoleOpen { panel(runtime) } else {
                Button(action: toggleConsole) {
                    HStack(spacing: Theme.Space.s) {
                        ChatSymbol(errors > 0 ? "xmark.octagon" : "terminal", size: 17.5, weight: .medium)
                            .foregroundStyle(errors > 0 ? DiffInk.removed : Theme.ink2)
                            .symbolEffect(.bounce, value: errors)
                            .contentTransition(.symbolEffect(.replace))
                        if errors > 0 {
                            Text("\(errors) errors")
                                .foregroundStyle(DiffInk.removed)
                        } else if warnings > 0 {
                            Text("\(warnings) warnings")
                        } else if runtime.entries.isEmpty {
                            Text("No errors")
                        } else {
                            Text("Console · \(runtime.entries.count)")
                        }
                    }
                    .font(.jfSecondary.weight(.medium))
                    .foregroundStyle(Theme.ink2)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .padding(.horizontal, Theme.Space.l)
                    .frame(height: 44)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .bottom)))
                .accessibilityLabel(Text("Console"))
                .accessibilityValue(Text("\(errors) errors"))
            }
        }
        .jfFeedback(.warning, trigger: errors) { old, new in new > old && old == 0 }
    }

    private func panel(_ runtime: WebRuntime) -> some View {
        let errors = runtime.problems.count
        return ConsolePanel(runtime: runtime, errors: errors, onClose: { toggleConsole() }, onAskToFix: errors > 0 ? { askToFix(runtime) } : nil)
            .glassEffect(.regular, in: .rect(cornerRadius: 26, style: .continuous))
            .frame(maxWidth: 640)
            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
    }

    private func toggleConsole() {
        withAnimation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.86)) { isConsoleOpen.toggle() }
    }

    // MARK: - Running

    private func start() {
        guard runtime == nil else { return }
        pages = repository.projectFiles(root).map(\.path).filter { $0.lowercased().hasSuffix(".html") || $0.lowercased().hasSuffix(".htm") }
        entry = repository.webEntry(of: root, path: path) ?? "index.html"
        var files = repository.projectWebFiles(root)
        #if DEBUG
        // Screenshots: `-webConsole` opens the console; `-webBroken` runs the page with a mistake.
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-webConsole") { isConsoleOpen = true }
        if arguments.contains("-webWhole"), isBeside { isWhole = true }
        if arguments.contains("-webBroken"), let script = files.keys.first(where: { $0.hasSuffix(".js") }),
           let text = files[script].map({ String(decoding: $0, as: UTF8.self) }) {
            files[script] = Data(text.replacingOccurrences(of: "console.log(", with: "hint.textContnt.trim();\nconsole.log(").utf8)
        }
        #endif
        let made = WebRuntime(root: root.uuid, path: entry, files: files)
        runtime = made
        signature = repository.projectSnapshotFiles(root).hashValue
        made.load()
    }

    private func open(_ page: String) {
        entry = page
        runtime?.load(path: page)
    }

    private func reload(withFiles: Bool) {
        runtime?.load(files: withFiles ? repository.projectWebFiles(root) : nil)
    }

    /// Reloads the page when the project's files change: the assistant fixing a bug, or an
    /// edit beside the preview on iPad and Mac.
    private func watch() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled, runtime != nil else { continue }
            let fresh = repository.projectSnapshotFiles(root).hashValue
            if fresh != signature {
                signature = fresh
                reload(withFiles: true)
            }
        }
    }

    private func askToFix(_ runtime: WebRuntime) {
        let lines = runtime.problems.prefix(12).map { problem -> String in
            let place = problem.place.map { "\($0): " } ?? ""
            let text = problem.level == .missing ? String(localized: "missing file \(problem.text)") : problem.text
            return "- " + place + text
        }
        let request = String(localized: "The preview of “\(entry)” in “\(root.displayTitle)” shows these errors:")
            + "\n" + lines.joined(separator: "\n") + "\n"
            + String(localized: "Fix them and check the page again.")
        if !isBeside { dismiss() }
        appModel.openJot()
        appModel.assistant.send(request, openPageID: root.uuid, context: modelContext)
    }
}

/// The console, open: what the page said, newest last, errors on a rose wash with their file
/// and line, and Ask to Fix when there are errors.
private struct ConsolePanel: View {
    let runtime: WebRuntime
    let errors: Int
    let onClose: () -> Void
    let onAskToFix: (() -> Void)?

    /// How tall the messages are, so the console is only as tall as what it holds.
    @State private var contentHeight: CGFloat = 44

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.s) {
                Text("Console")
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                if !runtime.entries.isEmpty {
                    Text("\(runtime.entries.count)")
                        .font(.jfSecondary)
                        .monospacedDigit()
                        .foregroundStyle(Theme.graphite)
                }
                Spacer(minLength: Theme.Space.s)
                if !runtime.entries.isEmpty {
                    Button("Clear") { runtime.clear() }
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        .buttonStyle(.pressable)
                }
                Button(action: onClose) {
                    ChatSymbol("chevron.down", size: 16.25, weight: .semibold)
                        .foregroundStyle(Theme.ink2)
                        .frame(width: 30, height: 30)
                        .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(Text("Hide the console"))
            }
            .padding(.horizontal, Theme.Space.l)
            .padding(.top, Theme.Space.m)
            .padding(.bottom, Theme.Space.s)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if runtime.entries.isEmpty {
                            Text("Nothing yet. What the page writes with console.log shows here, and so do its errors.")
                                .font(.jfSecondary)
                                .foregroundStyle(Theme.graphite)
                                .padding(.horizontal, Theme.Space.l)
                                .padding(.vertical, Theme.Space.s)
                        }
                        ForEach(runtime.entries) { entry in
                            ConsoleRow(entry: entry)
                                .id(entry.id)
                        }
                    }
                    .padding(.horizontal, Theme.Space.s)
                    .padding(.bottom, Theme.Space.s)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(max(contentHeight, 44), 280))
                .onChange(of: runtime.entries.count) {
                    if let last = runtime.entries.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }

            if let onAskToFix {
                Button(action: onAskToFix) {
                    Label("Ask to Fix", glyph: .bulb)
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.glassProminent)
                .tint(Theme.accent)
                .padding(.horizontal, Theme.Space.m)
                .padding(.bottom, Theme.Space.m)
                .padding(.top, Theme.Space.xs)
            }
        }
    }
}

private struct ConsoleRow: View {
    let entry: WebConsoleEntry

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            ChatSymbol(symbol, size: 13.75, weight: .semibold)
                .foregroundStyle(tint)
                .frame(width: 14)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: text)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(entry.level == .log ? Theme.ink2 : Theme.ink)
                    .lineLimit(6)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                if let place = entry.place {
                    Text(verbatim: place)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.graphite)
                }
            }
            Spacer(minLength: 0)
            if entry.count > 1 {
                Text(verbatim: "×\(entry.count)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.graphite)
            }
        }
        .padding(.horizontal, Theme.Space.s)
        .padding(.vertical, 6)
        .background(wash, in: .rect(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var text: String {
        entry.level == .missing ? String(localized: "Not found: \(entry.text)") : entry.text
    }

    private var symbol: String {
        switch entry.level {
        case .error: "xmark.octagon"
        case .warn: "exclamationmark.triangle"
        case .missing: "questionmark.folder"
        case .info: "info.circle"
        case .log: "chevron.right"
        }
    }

    private var tint: Color {
        switch entry.level {
        case .error, .missing: DiffInk.removed
        case .warn: Color.dynamic(light: 0x9A6A12, dark: 0xE7C06A)
        case .info: Theme.accent
        case .log: Theme.graphite
        }
    }

    private var wash: Color {
        switch entry.level {
        case .error, .missing: DiffInk.removedWash
        case .warn: Color.dynamic(light: 0xF8EED8, dark: 0x3A3020)
        default: .clear
        }
    }
}

#if os(iOS)
/// The page's web view, in SwiftUI.
struct WebViewHost: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
#else
struct WebViewHost: NSViewRepresentable {
    let webView: WKWebView

    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ view: WKWebView, context: Context) {}
}
#endif

extension View {
    /// The web preview of a project: over the whole screen on iPhone, as a large sheet elsewhere.
    @ViewBuilder
    func webPreview(isPresented: Binding<Bool>, root: Page, path: String? = nil) -> some View {
        #if os(iOS)
        fullScreenCover(isPresented: isPresented) {
            WebPreviewSheet(root: root, path: path)
        }
        #else
        sheet(isPresented: isPresented) {
            WebPreviewSheet(root: root, path: path)
        }
        #endif
    }
}
