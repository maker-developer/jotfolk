import SwiftUI
import UIKit
import JotfolkDesign

/// The share sheet's own screen: what's being shared, its name and where it goes.
@objc(ShareController)
final class ShareController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let items = (extensionContext?.inputItems ?? []).compactMap { $0 as? NSExtensionItem }
        // Safari says the page's name here.
        let name = items.lazy.compactMap { ($0.attributedTitle ?? $0.attributedContentText)?.string.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
        let providers = Array(items.flatMap { $0.attachments ?? [] }.filter(Arrival.canTake).prefix(Inbox.most))
        let sheet = ShareSheet(providers: providers, given: name, desk: Inbox.desk) { [weak self] isKept in
            if isKept { self?.extensionContext?.completeRequest(returningItems: nil) } else { self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled)) }
        }
        let host = UIHostingController(rootView: sheet)
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }
}
