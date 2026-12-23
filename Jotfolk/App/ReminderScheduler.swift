import Foundation
import SwiftData
import UserNotifications
import JotfolkCore
import JotfolkData

/// Turns the reminders on to-dos into local notifications, or system alarms for the ones set
/// to ring as alarms (see `AlarmRinger`), and opens the to-do where it is when a notification is
/// tapped. From the notification itself it can be done, or put off an hour.
///
/// The store is the source of truth: every refresh replaces Jotfolk's pending notifications
/// with the soonest open reminders (iOS keeps at most 64 per app). Refreshes run at launch,
/// after each save, and right after the editor or the Today list changes a reminder.
@MainActor
final class ReminderScheduler: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ReminderScheduler()

    private nonisolated static let identifierPrefix = "jotfolk.reminder."
    /// One put off an hour from its notification: a ring of its own, apart from the task's.
    private nonisolated static let snoozePrefix = "jotfolk.later."
    private nonisolated static let pageKey = "page"
    private nonisolated static let blockKey = "block"
    private nonisolated static let category = "jotfolk.reminder"
    private nonisolated static let doneAction = "done"
    private nonisolated static let laterAction = "later"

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
        center.setNotificationCategories([UNNotificationCategory(identifier: Self.category, actions: [
            UNNotificationAction(identifier: Self.doneAction, title: String(localized: "Mark as done"), icon: UNNotificationActionIcon(systemImageName: "checkmark")),
            UNNotificationAction(identifier: Self.laterAction, title: String(localized: "In an hour"), icon: UNNotificationActionIcon(systemImageName: "clock.arrow.circlepath")),
        ], intentIdentifiers: [])])
    }

    /// Jot or an agent just set one for the person: iOS is asked now, while they're here, and it's
    /// scheduled as soon as they say yes.
    func reminderWasSet() {
        Task {
            _ = await ensureAuthorization()
            refreshSoon(after: .zero)
        }
    }

    /// Takes out of Notification Center what the person has already dealt with here.
    func clearDelivered(where isOver: @escaping @Sendable (UNNotificationRequest) -> Bool) {
        Task {
            let ids = await center.deliveredNotifications().map(\.request).filter(isOver).map(\.identifier)
            if !ids.isEmpty { center.removeDeliveredNotifications(withIdentifiers: ids) }
        }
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
            let ours = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.identifierPrefix) || $0.hasPrefix(Self.snoozePrefix) }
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
            if arguments.contains("-openJot") || arguments.contains("-screenshots"), !arguments.contains("-notices") { return false }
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

    /// Refreshes at once and waits for it, where the app may be put to sleep right after.
    func refreshNow() async {
        pendingRefresh?.cancel()
        scheduled = nil
        await refresh()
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
        // What rang for something done since, gone, or moved to another day has nothing left to say,
        // and neither does what was put off.
        let isOn = AccountPreferences.current.reminders
        let rang = Set(blocks.filter { isOn && Self.date(of: $0).map { $0 <= now } ?? false }.map(\.uuid.uuidString))
        let isOver: @Sendable (String) -> Bool = { id in
            for prefix in [Self.identifierPrefix, Self.snoozePrefix] where id.hasPrefix(prefix) { return !rang.contains(String(id.dropFirst(prefix.count))) }
            return false
        }
        clearDelivered { isOver($0.identifier) }
        let putOff = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.snoozePrefix) && isOver($0) }
        if !putOff.isEmpty { center.removePendingNotificationRequests(withIdentifiers: putOff) }
        guard isCurrent() else { return }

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
            let content = Self.content(for: block, on: page)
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
        // The focus timer already plays its own.
        completionHandler(notification.request.identifier == FocusTimer.notice ? [.banner, .list] : [.banner, .list, .sound])
    }

    /// A tap on a reminder opens its page; a tap on the assistant's answer opens the assistant.
    /// UIKit wants the completion on the main thread: the async form of this method finished on
    /// a background thread, tripped UIKit's assertion and closed the app.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let userInfo = response.notification.request.content.userInfo
        let opensAssistant = userInfo[BackgroundAnswer.userInfoKey] != nil
        let pageID = (userInfo[Self.pageKey] as? String).flatMap(UUID.init(uuidString:))
        let blockID = (userInfo[Self.blockKey] as? String).flatMap(UUID.init(uuidString:))
        let agentID = (userInfo[AgentNotices.agentKey] as? String).flatMap(UUID.init(uuidString:))
        let action = response.actionIdentifier
        let rangAt = response.notification.date
        // UIKit takes it back on the main thread, once.
        nonisolated(unsafe) let finish = completionHandler
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if let blockID, action == Self.doneAction || action == Self.laterAction {
                    // iOS may put the app back to sleep as soon as it's told: only when all is done.
                    Task {
                        await self.act(on: blockID, isDone: action == Self.doneAction, rangAt: rangAt)
                        finish()
                    }
                    return
                }
                if action == UNNotificationDismissActionIdentifier {
                    // Put aside: nothing to open.
                } else if let agentID {
                    self.appModel?.openAgent(agentID)
                } else if opensAssistant {
                    self.appModel?.openJot()
                } else if let pageID {
                    self.appModel?.pendingBlock = blockID.map { .init(page: pageID, block: $0) }
                    self.appModel?.pendingPageID = pageID
                }
                finish()
            }
        }
    }

    /// Done, or an hour later, from the notification: without opening the app.
    private func act(on id: UUID, isDone: Bool, rangAt: Date) async {
        guard let container else { return }
        let context = container.mainContext
        guard let block = reminderBlocks(in: context).first(where: { $0.uuid == id }), let page = block.page else { return }
        guard isDone else {
            // The task keeps its hour, which for one that repeats is every day's: only this ring moves.
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3600, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: Self.snoozePrefix + id.uuidString, content: Self.content(for: block, on: page), trigger: trigger))
            return
        }
        // Done elsewhere since it rang, so it's already on its next day: that one isn't done.
        guard let due = Self.date(of: block), due <= max(rangAt, .now) else { return }
        PageRepository(context: context).toggleDone(block)
        try? context.save()
        await refreshNow()
        // Up to the account, so it doesn't ring on the others; a slow network doesn't hold iOS.
        guard let sync = AccountSpaces.shared.current?.sync else { return }
        var isUp = false
        Task {
            await sync.refresh()
            isUp = true
        }
        for _ in 0..<60 where !isUp { try? await Task.sleep(for: .milliseconds(250)) }
    }

    private static func date(of block: Block) -> Date? {
        guard let day = block.dueDay, let time = block.reminderTime else { return nil }
        return time.date(on: day)
    }

    private static func content(for block: Block, on page: Page) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title(of: block)
        content.body = page.displayTitle
        content.sound = Sounds.isEnabled ? UNNotificationSound(named: UNNotificationSoundName("reminder.caf")) : .default
        content.threadIdentifier = page.uuid.uuidString
        content.categoryIdentifier = category
        content.userInfo = [pageKey: page.uuid.uuidString, blockKey: block.uuid.uuidString]
        return content
    }
}
