import Foundation
import SwiftData
import UserNotifications
import JotfolkCore
import JotfolkData

/// Turns the reminders on to-dos into local notifications, or system alarms for the ones set
/// to ring as alarms (see `AlarmRinger`), and opens the to-do's page when a notification is
/// tapped.
///
/// The store is the source of truth: every refresh replaces Jotfolk's pending notifications
/// with the soonest open reminders (iOS keeps at most 64 per app). Refreshes run at launch,
/// after each save, and right after the editor or the Today list changes a reminder.
@MainActor
final class ReminderScheduler: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ReminderScheduler()

    private nonisolated static let identifierPrefix = "jotfolk.reminder."
    private nonisolated static let pageKey = "page"

    private let center = UNUserNotificationCenter.current()
    private var container: ModelContainer?
    private weak var appModel: AppModel?
    private var pendingRefresh: Task<Void, Never>?
    private var saveObserver: (any NSObjectProtocol)?
    /// What was last left scheduled, so that writing, which saves all the time, doesn't take every
    /// reminder off and put it back each time.
    private var scheduled: Int?

    /// Call once at launch, before the app finishes launching, so a tap on a notification
    /// that started the app still reaches the delegate.
    func prepare() {
        center.delegate = self
    }

    /// Schedules the signed-in account's reminders, replacing any other account's.
    func start(container: ModelContainer, appModel: AppModel) {
        self.container = container
        self.appModel = appModel
        if saveObserver == nil {
            saveObserver = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshSoon() }
            }
        }
        refreshSoon(after: .zero)
    }

    /// Signed out: nobody's reminders show until an account opens again.
    func stop() {
        pendingRefresh?.cancel()
        scheduled = nil
        container = nil
        appModel = nil
        AlarmRinger.cancelAll()
        Task {
            let ours = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.identifierPrefix) }
            // Another account opened meanwhile: its own refresh replaces these.
            guard container == nil else { return }
            center.removePendingNotificationRequests(withIdentifiers: ours)
        }
    }

    /// Whether notifications may be shown. With `ask`, the first time asks the person; the
    /// app only asks when they set a reminder themselves, never on its own at launch.
    func ensureAuthorization(ask: Bool = true) async -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined:
            guard ask else { return false }
            #if DEBUG
            // Command-line screenshots (see RootView) shouldn't be covered by the alert.
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("-openJot") || arguments.contains("-screenshots") { return false }
            #endif
            return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        case .denied:
            return false
        default:
            return true
        }
    }

    /// Refreshes after a short pause, so a burst of edits makes one refresh.
    func refreshSoon(after delay: Duration = .milliseconds(600)) {
        pendingRefresh?.cancel()
        // At once: something other than the to-dos changed (the account, what's allowed).
        if delay == .zero { scheduled = nil }
        pendingRefresh = Task { [weak self] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled else { return }
            await self?.refresh()
        }
    }

    private func refresh() async {
        guard let container else { return }
        // The account can change while this waits on the notification center: a refresh for
        // one that's no longer open stops there.
        let isCurrent = { [weak self] in self?.container === container }
        let now = Date.now
        let calendar = Calendar.current
        let blocks = reminderBlocks(in: container.mainContext)
        let byID = Dictionary(blocks.map { ($0.uuid, $0) }, uniquingKeysWith: { first, _ in first })
        let entries = blocks.compactMap { block -> ReminderPlan.Entry? in
            guard let due = block.dueDay, let time = block.reminderTime else { return nil }
            return ReminderPlan.Entry(id: block.uuid, due: due, time: time, isDone: block.isChecked)
        }
        // With reminders turned off in Settings nothing is scheduled, and what was goes.
        let alarms = AccountPreferences.current.reminders ? ReminderPlan.upcoming(entries, now: now, calendar: calendar) : []

        var hasher = Hasher()
        hasher.combine(Sounds.isEnabled)
        for alarm in alarms {
            hasher.combine(alarm.id)
            hasher.combine(alarm.date)
            guard let block = byID[alarm.id] else { continue }
            hasher.combine(block.isAlarm)
            hasher.combine(block.plainText)
            hasher.combine(block.page?.title)
        }
        let plan = hasher.finalize()
        guard plan != scheduled else { return }

        // To-dos set to ring as alarms ring that way once alarms are allowed; every other
        // reminder, and any alarm the system can't take, arrives as a notification.
        var rung = Set<UUID>()
        if AlarmRinger.isAvailable, await AlarmRinger.ensureAuthorization(ask: false), isCurrent() {
            let requests = alarms.compactMap { alarm -> AlarmRinger.Request? in
                guard let block = byID[alarm.id], block.isAlarm else { return nil }
                return AlarmRinger.Request(id: alarm.id, date: alarm.date, title: Self.title(of: block))
            }
            rung = await AlarmRinger.replace(with: requests)
            guard isCurrent() else { return }
        }

        let pending = await center.pendingNotificationRequests()
        guard isCurrent() else { return }
        let ours = pending.map(\.identifier).filter { $0.hasPrefix(Self.identifierPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: ours)

        // Schedules only once the person has said yes, which they are asked when they first
        // set a reminder (sample reminders don't ask on their own).
        let notified = alarms.filter { !rung.contains($0.id) }
        guard !notified.isEmpty else {
            scheduled = plan
            return
        }
        guard await ensureAuthorization(ask: false), isCurrent() else { return }
        for alarm in notified {
            guard isCurrent() else { return }
            guard let block = byID[alarm.id], let page = block.page else { continue }
            let content = UNMutableNotificationContent()
            content.title = Self.title(of: block)
            content.body = page.displayTitle
            content.sound = Sounds.isEnabled ? UNNotificationSound(named: UNNotificationSoundName("reminder.caf")) : .default
            content.threadIdentifier = page.uuid.uuidString
            content.userInfo = [Self.pageKey: page.uuid.uuidString]
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: alarm.date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            let request = UNNotificationRequest(identifier: Self.identifierPrefix + alarm.id.uuidString, content: content, trigger: trigger)
            try? await center.add(request)
        }
        if !Task.isCancelled { scheduled = plan }
    }

    private static func title(of block: Block) -> String {
        let title = block.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? String(localized: "Untitled task") : title
    }

    /// Open to-dos with a reminder, on pages outside the trash.
    private func reminderBlocks(in context: ModelContext) -> [Block] {
        let todo = BlockType.todo.rawValue
        let descriptor = FetchDescriptor<Block>(predicate: #Predicate { $0.typeRaw == todo && $0.isChecked == false })
        let blocks = (try? context.fetch(descriptor)) ?? []
        return blocks.filter { block in
            guard let page = block.page, page.trashedAt == nil else { return false }
            return block.reminderTime != nil && block.dueDay != nil
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    /// Shows reminders as banners even while Jotfolk is open.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    /// A tap on a reminder opens its page; a tap on the assistant's answer opens the assistant.
    /// UIKit wants the completion on the main thread: the async form of this method finished on
    /// a background thread, tripped UIKit's assertion and closed the app.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let userInfo = response.notification.request.content.userInfo
        let opensAssistant = userInfo[BackgroundAnswer.userInfoKey] != nil
        let pageID = (userInfo[Self.pageKey] as? String).flatMap(UUID.init(uuidString:))
        let agentID = (userInfo[AgentNotices.agentKey] as? String).flatMap(UUID.init(uuidString:))
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if let agentID {
                    self.appModel?.openAgent(agentID)
                } else if opensAssistant {
                    self.appModel?.openJot()
                } else if let pageID {
                    self.appModel?.pendingPageID = pageID
                }
                completionHandler()
            }
        }
    }
}
