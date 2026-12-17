import Foundation
import UserNotifications
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Lets Jot finish an answer after the person leaves the app, and tells them when it is ready.
///
/// iOS gives an app a short while to finish what it started before it is suspended; Jot asks
/// for it while it answers. If the answer is ready while the person is elsewhere, and they
/// already allow Jotfolk's notifications (for reminders), a notification brings it to them.
final class BackgroundAnswer {
    /// The notification's userInfo key; a tap on it opens Jot.
    nonisolated static let userInfoKey = "jot"

    #if os(iOS)
    private var identifier: UIBackgroundTaskIdentifier = .invalid
    #endif

    /// Asks for time to keep answering in the background. `onExpiry` runs if that time runs
    /// out first, so the answer can stop cleanly instead of breaking off.
    func begin(onExpiry: @escaping () -> Void) {
        #if os(iOS)
        end()
        identifier = UIApplication.shared.beginBackgroundTask(withName: "Jot's answer") { [weak self] in
            MainActor.assumeIsolated {
                onExpiry()
                self?.end()
            }
        }
        #endif
    }

    func end() {
        #if os(iOS)
        guard identifier != .invalid else { return }
        UIApplication.shared.endBackgroundTask(identifier)
        identifier = .invalid
        #endif
    }

    /// True while the person is in another app (or another window has focus on Mac).
    var isAway: Bool {
        #if os(iOS)
        UIApplication.shared.applicationState != .active
        #elseif os(macOS)
        !NSApplication.shared.isActive
        #else
        false
        #endif
    }

    /// Tells the person Jot's answer is ready, if they are away and allow notifications.
    /// Never asks for permission: reminders do that.
    func announce(_ text: String) async {
        guard isAway else { return }
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Assistant")
        content.body = Self.preview(of: text)
        content.sound = .default
        content.threadIdentifier = Self.userInfoKey
        content.userInfo = [Self.userInfoKey: true]
        // One at a time: a newer answer replaces the older notification.
        let request = UNNotificationRequest(identifier: "jotfolk.jot.answer", content: content, trigger: nil)
        try? await center.add(request)
    }

    /// An answer without its Markdown marks (bold, italics), for the clipboard.
    static func plainText(of text: String) -> String {
        let text = FollowUps.split(text).text
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)).map { String($0.characters) } ?? text
    }

    /// The answer as plain text, short enough for a notification.
    static func preview(of text: String) -> String {
        let oneLine = plainText(of: text).split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        guard oneLine.count > 180 else { return oneLine.isEmpty ? String(localized: "Done.") : oneLine }
        return String(oneLine.prefix(179)).trimmingCharacters(in: .whitespaces) + "…"
    }
}
