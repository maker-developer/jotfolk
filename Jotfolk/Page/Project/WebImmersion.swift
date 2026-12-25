#if os(iOS)
import JotfolkDesign
import JotfolkCore
import Observation
import SwiftUI
import WebKit

/// A project's page on the whole glass of the device, from edge to edge, with the app's buttons
/// floating on it. The page is as tall as the screen, so what it centers is centered and what it
/// paints reaches the corners. One that has something at the very top, where the clock and the
/// buttons are, begins under them instead, and goes behind them as it scrolls.
@MainActor
@Observable
final class WebImmersion {
    /// It's in its place, and can be seen.
    private(set) var isSettled = false
    /// What's under the clock is dark, so the clock has to be light.
    private(set) var isDark = false

    /// What the app has floating at the foot of the page, over the safe area: the end of a long page
    /// can be scrolled clear of it.
    @ObservationIgnored var foot: CGFloat = 0

    @ObservationIgnored private weak var webView: WKWebView?
    @ObservationIgnored private var safe = UIEdgeInsets.zero
    @ObservationIgnored private var scrolling: NSKeyValueObservation?
    @ObservationIgnored private var looking: Task<Void, Never>?
    @ObservationIgnored private var settling: Task<Void, Never>?

    fileprivate func hold(_ webView: WKWebView) {
        guard self.webView !== webView else { return }
        self.webView = webView
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        // The app's look and not the clock's: a page that follows the system's stays as it was.
        webView.overrideUserInterfaceStyle = UITraitCollection.current.userInterfaceStyle
        scrolling = webView.scrollView.observe(\.contentOffset) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.look(after: .milliseconds(180)) }
        }
    }

    fileprivate func changed(_ insets: UIEdgeInsets) {
        guard safe != insets else { return }
        safe = insets
        if isSettled { settle() }
    }

    /// The page has loaded: puts it in its place, and looks again once its scripts have drawn.
    func settle() {
        settling?.cancel()
        settling = Task { [weak self] in
            for wait in [0, 350, 1200] {
                guard (try? await Task.sleep(for: .milliseconds(wait))) != nil, let self else { return }
                await self.place()
                self.look(after: .zero)
                withAnimation(Theme.Motion.quick) { self.isSettled = true }
            }
        }
    }

    private func place() async {
        guard let webView, webView.window != nil else { return }
        let answer = try? await webView.callAsyncJavaScript(Self.script, arguments: ["top": Double(safe.top), "bottom": Double(safe.bottom + foot), "side": Double(max(safe.left, safe.right))], contentWorld: .defaultClient)
        guard !Task.isCancelled, let said = answer as? [String: Any] else { return }
        func needs(_ edge: String) -> Bool { said[edge] as? Bool == true }
        let new = UIEdgeInsets(top: needs("top") ? safe.top : 0, left: needs("side") ? safe.left : 0, bottom: needs("bottom") ? safe.bottom + foot : 0, right: needs("side") ? safe.right : 0)
        let scroll = webView.scrollView, old = scroll.contentInset
        // What passes under the clock goes out softly; a page that's all there is left as it is.
        scroll.topEdgeEffect.isHidden = new.top == 0
        scroll.topEdgeEffect.style = .soft
        scroll.bottomEdgeEffect.isHidden = true
        guard old != new else { return }
        let wasAtTop = scroll.contentOffset.y <= -old.top + 1
        // Both: where it begins, and that its own bars, stuck to an edge, stay in sight.
        webView.obscuredContentInsets = new
        scroll.contentInset = new
        scroll.verticalScrollIndicatorInsets = UIEdgeInsets(top: safe.top, left: 0, bottom: safe.bottom + foot, right: 0)
        if wasAtTop { scroll.contentOffset = CGPoint(x: -new.left, y: -new.top) }
    }

    /// Sees what color the page has under the clock, once it rests.
    private func look(after wait: Duration) {
        looking?.cancel()
        looking = Task { [weak self] in
            guard (try? await Task.sleep(for: wait)) != nil, let self, let webView = self.webView, webView.window != nil, webView.bounds.width > 0 else { return }
            let scroll = webView.scrollView
            // Above a page that begins lower there's nothing yet: it takes the color of its first line.
            let gap = max(0, -scroll.contentOffset.y)
            let strip = CGRect(x: 0, y: gap > 1 ? gap + 1 : 0, width: webView.bounds.width, height: gap > 1 ? 3 : max(20, self.safe.top * 0.5))
            let configuration = WKSnapshotConfiguration()
            configuration.rect = strip
            configuration.snapshotWidth = 40
            guard let picture = try? await webView.takeSnapshot(configuration: configuration), !Task.isCancelled, let color = picture.averageColor else { return }
            if gap > 1 { webView.underPageBackgroundColor = color }
            var (red, green, blue): (CGFloat, CGFloat, CGFloat) = (1, 1, 1)
            color.getRed(&red, green: &green, blue: &blue, alpha: nil)
            let light = 0.299 * red + 0.587 * green + 0.114 * blue
            // With room between both, or a middling color would make the clock blink.
            let dark = self.isDark ? light < 0.62 : light < 0.5
            if dark != self.isDark { withAnimation(Theme.Motion.quick) { self.isDark = dark } }
        }
    }

    /// Whether the page has words, pictures or buttons where the app's are, as if it filled the
    /// screen. Painted backgrounds and big canvases don't count: those are meant to reach the edge.
    private static let script = """
    const height = window.innerHeight, width = window.innerWidth, scrolled = window.scrollY;
    const tall = document.documentElement.scrollHeight > height + 2;
    let atTop = false, atBottom = tall, atSide = side < 1;
    const visible = (el) => { const s = getComputedStyle(el); return s.visibility !== 'hidden' && s.display !== 'none' && Number(s.opacity) > 0.05; };
    const isFixed = (el) => { for (let e = el; e && e !== document.body; e = e.parentElement) { const p = getComputedStyle(e).position; if (p === 'fixed' || p === 'sticky') return true; } return false; };
    const see = (rect, el) => {
      if (rect.width < 2 || rect.height < 2 || rect.right <= 0 || rect.left >= width) return;
      if (rect.height > height * 0.6 && rect.width > width * 0.9) return;
      const y = isFixed(el) ? rect.top : rect.top + scrolled, end = isFixed(el) ? rect.bottom : rect.bottom + scrolled;
      if (!atTop && y < top - 2 && end > 0 && visible(el)) atTop = true;
      if (!atSide && (rect.left < side - 2 || rect.right > width - side + 2) && visible(el)) atSide = true;
      if (!atBottom && end > height - bottom + 2 && y < height && visible(el)) atBottom = true;
    };
    const words = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    const range = document.createRange();
    for (let n = 0, node; n < 3000 && !(atTop && atBottom && atSide) && (node = words.nextNode()); n++) {
      if (!node.data.trim() || !node.parentElement || ['SCRIPT', 'STYLE', 'NOSCRIPT'].includes(node.parentElement.tagName)) continue;
      range.selectNodeContents(node);
      see(range.getBoundingClientRect(), node.parentElement);
    }
    for (const el of [...document.querySelectorAll('a,button,input,select,textarea,img,video,svg,label')].slice(0, 800)) {
      if (atTop && atBottom && atSide) break;
      see(el.getBoundingClientRect(), el);
    }
    return { top: atTop, bottom: atBottom, side: atSide && side >= 1 };
    """
}

private extension UIImage {
    /// All of it as one color.
    var averageColor: UIColor? {
        guard let cgImage else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        let drawn = pixel.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard drawn else { return nil }
        return UIColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1)
    }
}

/// The page, filling all it's given, and telling how much of it the device and the bar cover.
struct ImmersiveWeb: UIViewRepresentable {
    let webView: WKWebView
    let immersion: WebImmersion

    final class Glass: UIView {
        var onInsets: ((UIEdgeInsets) -> Void)?
        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            onInsets?(safeAreaInsets)
        }
    }

    func makeUIView(context: Context) -> Glass {
        let view = Glass()
        webView.frame = view.bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(webView)
        immersion.hold(webView)
        view.onInsets = { [immersion] in immersion.changed($0) }
        return view
    }

    func updateUIView(_ view: Glass, context: Context) {
        // Another place had it for a moment: it's this one's again.
        guard webView.superview !== view else { return }
        webView.frame = view.bounds
        view.addSubview(webView)
    }
}
#endif
