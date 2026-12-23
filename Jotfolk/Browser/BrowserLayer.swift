#if os(iOS)
import SwiftUI
import QuickLook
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

    /// Something is being written in a card of the app's over the page.
    private var asksHere: Bool {
        guard case .permission(let permission) = appModel.assistant.openRequest else { return false }
        return [.webLogin, .webCode].contains(permission.action) && !browser.signsOnPage
    }

    /// How wide the small window is: a phone's page is tall and an iPad's is wide.
    private static func small(_ width: CGFloat) -> CGFloat { width > 700 ? 210 : 104 }

    var body: some View {
        if browser.window == nil || browser.window === appModel { layer }
    }

    private var layer: some View {
        GeometryReader { proxy in
            // Pages someone is working on that aren't in front: in the window, so they go on living, and
            // out of sight.
            ZStack {
                ForEach(browser.tabs.filter { tab in browser.hand(on: tab) != nil && (browser.size == .closed || browser.front !== tab) }) { tab in
                    ImmersiveWeb(webView: tab.view, immersion: tab.immersion).id(tab.id)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .offset(x: proxy.size.width * 3)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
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
                    BrowserPageView(browser: browser, isWriting: $isWriting)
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
                        .environment(\.colorScheme, browser.front?.url == nil ? colorScheme : browser.front?.immersion.isDark == true ? .dark : .light)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        // The keyboard is the page's unless it's for the address: nothing goes up with
                        // it to cover what's being filled in.
                        .ignoresSafeArea(.keyboard, edges: isWriting || asksHere ? [] : .bottom)
                        .transition(.opacity)
                    if browser.showsTabs {
                        BrowserTabsView(browser: browser).transition(AnyTransition.opacity.combined(with: .scale(scale: 1.04)).jfMotion())
                    }
                }
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.48, bounce: 0.14), value: browser.size)
        .animation(Theme.Motion.standard, value: browser.showsTabs)
        .quickLookPreview(Binding(get: { browser.file }, set: { browser.file = $0 }))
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
        browser.window = appModel
        browser.open(index + 1 < arguments.count ? BrowserAddress.url(arguments[index + 1]) : nil)
        // Made-up places and pages, to see the start and the tabs full.
        if arguments.contains("-browserPlaces") {
            for (address, title) in [("https://es.wikipedia.org", "Wikipedia"), ("https://github.com", "GitHub"), ("https://www.apple.com/es", "Apple"), ("https://www.rtve.es", "RTVE")] { if let url = URL(string: address) { BrowserLibrary.shared.addFavorite(url, title: title) } }
            for (address, title) in [("https://www.amazon.es", "Amazon.es: compra online"), ("https://elpais.com", "EL PAÍS: el periódico global"), ("https://www.idealista.com", "idealista — Casas y pisos")] { BrowserLibrary.shared.visited(URL(string: address), title: title) }
        }
        if arguments.contains("-browserTabs") {
            Task {
                try? await Task.sleep(for: .seconds(4))
                for address in ["jotfolk-sample://tienda.prueba", "jotfolk-sample://banco.prueba", "jotfolk-sample://correo.prueba"] {
                    if let url = BrowserAddress.url(address) { browser.open(url, inNewTab: true) }
                    try? await Task.sleep(for: .seconds(2))
                }
                await browser.front?.takePicture()
                browser.showsTabs = true
            }
        }
        if arguments.contains("-browserRead") { Task { try? await Task.sleep(for: .seconds(6)); browser.reading = await browser.article() } }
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
    @Binding var isWriting: Bool

    var body: some View {
        ZStack {
            Theme.page
            if let tab = browser.front {
                ImmersiveWeb(webView: tab.view, immersion: tab.immersion).id(tab.id).transition(.opacity)
                if let problem = tab.problem { trouble(problem, tab) }
            } else {
                BrowserStart(browser: browser, isWriting: $isWriting).transition(.opacity)
            }
        }
        .animation(Theme.Motion.quick, value: browser.front?.id)
    }

    private func trouble(_ problem: String, _ tab: BrowserTab) -> some View {
        VStack(spacing: Theme.Space.m) {
            InkSceneDrawIn(scene: .unplugged, width: 150, accent: .sparks)
            Text("It couldn't be opened").font(.jfHeading3).foregroundStyle(Theme.ink)
            Text(verbatim: problem).font(.jfSecondary).foregroundStyle(Theme.graphite).multilineTextAlignment(.center)
            Button("Try Again") { tab.reload() }.buttonStyle(.glass).tint(Theme.ink).padding(.top, Theme.Space.s)
        }
        .padding(Theme.Space.xl)
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.page)
    }
}
#endif
