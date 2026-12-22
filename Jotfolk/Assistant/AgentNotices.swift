import Foundation
import SwiftUI
import UserNotifications
import BackgroundTasks
import JotfolkCore

/// Agents tell the person when they bring something new. The server can't reach the phone
/// itself (a Personal Team has no push), so the app looks: when it opens, when Home refreshes,
/// and now and then in the background when iOS lets it. A run on its schedule that found
/// nothing new is quiet and never told.
@MainActor
enum AgentNotices {
    /// The background refresh, as Info.plist permits it.
    static let taskID = "com.jotfolk.app.agents"
    /// The agent a notice opens.
    nonisolated static let agentKey = "jotfolk.agent"
    private static let toldKey = "account.agentsToldUntil"

    private static var defaults: UserDefaults { AccountSpaces.shared.current?.defaults ?? .standard }

    /// Posts a notice for each run that brought news since the last one told. While the app is
    /// open nothing is posted: the person sees it on Home and in the chat.
    static func tell(about runs: [AgentRun], agents: [Agent]) async {
        guard !AgentsStore.isSample else { return }
        let told = defaults.object(forKey: toldKey) as? Date
        let fresh = runs.filter { $0.isNews && ($0.finishedAt ?? .distantPast) > (told ?? .distantFuture) }
        let newest = runs.compactMap(\.finishedAt).max()
        // The first look only sets the mark: older reports aren't news any more.
        if told == nil || (newest ?? .distantPast) > (told ?? .distantPast) {
            defaults.set(max(newest ?? .now, told ?? .distantPast), forKey: toldKey)
        }
        guard !fresh.isEmpty, UIApplication.shared.applicationState != .active else { return }
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }
        for run in fresh.prefix(4) {
            guard let agent = agents.first(where: { $0.id == run.agent }) else { continue }
            let content = UNMutableNotificationContent()
            content.title = agent.name
            content.body = headline(run.summary ?? "")
            content.sound = .default
            content.threadIdentifier = agent.id.uuidString
            content.userInfo = [agentKey: agent.id.uuidString]
            try? await center.add(UNNotificationRequest(identifier: "agent-\(run.id.uuidString)", content: content, trigger: nil))
        }
    }

    /// The first lines of a reply, without Markdown marks, as a notice shows them.
    nonisolated static func headline(_ summary: String) -> String {
        let lines = summary.split(whereSeparator: \.isNewline).map { line in
            line.replacingOccurrences(of: #"^\s*(#+|[-*•]|\d+\.)\s+"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"\*\*|__|`|\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }
        let text = lines.prefix(3).joined(separator: " ")
        return text.count > 180 ? String(text.prefix(179)) + "…" : text
    }

    /// Asks iOS to wake the app in a while to look for news.
    static func schedule() {
        guard CloudAccount.shared.isSignedIn else { return }
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = .now.addingTimeInterval(20 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// The background wake: looks for news, then asks for the next one.
    static func refreshInBackground() async {
        schedule()
        await AgentsStore.shared.refresh()
    }
}
