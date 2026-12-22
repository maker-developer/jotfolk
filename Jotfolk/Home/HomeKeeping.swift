import SwiftUI
import UserNotifications
import JotfolkCore
import JotfolkDesign

// What Home's widgets keep on this device for the account: the days of each habit, the focus
// under way, and the pictures behind widgets.

// MARK: - Habits

@MainActor
@Observable
final class HabitStore {
    private static let key = "account.habits"
    private static var made: (owner: String?, store: HabitStore)?

    static var shared: HabitStore {
        let owner = AccountSpaces.shared.current?.userID
        if let made, made.owner == owner { return made.store }
        let store = HabitStore(defaults: AccountSpaces.shared.current?.defaults ?? .standard)
        made = (owner, store)
        return store
    }

    /// The days of each habit, by its widget.
    private(set) var days: [UUID: Set<DueDay>] = [:]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        let kept = defaults.dictionary(forKey: Self.key) as? [String: [String]] ?? [:]
        for (id, list) in kept { if let id = UUID(uuidString: id) { days[id] = Set(list.compactMap(DueDay.init(string:))) } }
    }

    func toggle(_ habit: UUID, on day: DueDay) {
        if days[habit, default: []].contains(day) { days[habit]?.remove(day) } else { days[habit, default: []].insert(day) }
        defaults.set(Dictionary(uniqueKeysWithValues: days.map { ($0.key.uuidString, $0.value.map(\.string).sorted()) }), forKey: Self.key)
    }
}

// MARK: - Focus

/// One stretch of concentration at a time. It goes on with the app closed: what's kept is when it
/// ends, and the iPhone rings then.
@MainActor
@Observable
final class FocusTimer {
    private struct Kept: Codable {
        var total: Double = 0
        var ends: Date?
        /// Seconds left while it's paused.
        var left: Double?
        /// Minutes done, by day.
        var minutes: [String: Int] = [:]
    }

    private static let key = "account.focus"
    private static let notice = "jotfolk.focus"
    private static var made: (owner: String?, timer: FocusTimer)?

    static var shared: FocusTimer {
        let owner = AccountSpaces.shared.current?.userID
        if let made, made.owner == owner { return made.timer }
        let timer = FocusTimer(defaults: AccountSpaces.shared.current?.defaults ?? .standard)
        made = (owner, timer)
        return timer
    }

    private var kept: Kept
    /// Bumps each time one is completed.
    private(set) var completed = 0
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var waiting: Task<Void, Never>?

    init(defaults: UserDefaults) {
        self.defaults = defaults
        kept = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) } ?? Kept()
        wait()
    }

    var isRunning: Bool { kept.ends != nil }
    var isPaused: Bool { kept.left != nil }
    var isOn: Bool { isRunning || isPaused }
    var total: Double { kept.total }

    func left(at now: Date) -> Double {
        if let ends = kept.ends { return max(0, ends.timeIntervalSince(now)) }
        return kept.left ?? 0
    }

    func minutes(on day: DueDay) -> Int { kept.minutes[day.string] ?? 0 }

    func start(minutes: Int) {
        kept.total = Double(minutes * 60)
        kept.left = nil
        run(for: kept.total)
        Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]); ring() }
    }

    func pause() {
        guard isRunning else { return }
        kept.left = left(at: .now)
        kept.ends = nil
        save()
        wait()
        ring()
    }

    func resume() {
        guard let left = kept.left else { return }
        kept.left = nil
        run(for: left)
        ring()
    }

    func stop() {
        kept.ends = nil
        kept.left = nil
        save()
        wait()
        ring()
    }

    private func run(for seconds: Double) {
        kept.ends = .now.addingTimeInterval(seconds)
        save()
        wait()
    }

    private func save() { defaults.set(try? JSONEncoder().encode(kept), forKey: Self.key) }

    /// Finishes when the time comes, or at once when it came with the app closed.
    private func wait() {
        waiting?.cancel()
        guard let ends = kept.ends else { return }
        waiting = Task { [weak self] in
            let left = ends.timeIntervalSinceNow
            if left > 0 { try? await Task.sleep(for: .seconds(left)) }
            guard !Task.isCancelled, let self, self.kept.ends == ends else { return }
            let day = DueDay(ends).string
            self.kept.minutes[day, default: 0] += Int(self.kept.total / 60)
            self.kept.ends = nil
            self.save()
            self.completed += 1
            if left > 0 { Sounds.play(.dayDone) }
        }
    }

    private func ring() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.notice])
        guard let left = kept.ends?.timeIntervalSinceNow, left > 1 else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Focus complete")
        content.body = String(localized: "\(Int(kept.total / 60)) minutes done. Take a break.")
        content.sound = .default
        center.add(UNNotificationRequest(identifier: Self.notice, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: left, repeats: false)))
    }
}

// MARK: - Pictures

/// The person's pictures behind widgets. Like Home itself, they stay on the device.
@MainActor
enum HomePhotos {
    private static let cache = NSCache<NSString, UIImage>()

    private static var folder: URL? {
        AccountSpaces.shared.current?.historyFolder.deletingLastPathComponent().appendingPathComponent("Home Pictures", isDirectory: true)
    }

    /// Keeps a picture, no larger than a widget needs, and answers its name.
    static func keep(_ data: Data) -> String? {
        guard let folder, let image = UIImage(data: data) else { return nil }
        let scale = min(1, 1400 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let jpeg = small.jpegData(compressionQuality: 0.82) else { return nil }
        let name = UUID().uuidString + ".jpg"
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try jpeg.write(to: folder.appendingPathComponent(name), options: .atomic)
        } catch { return nil }
        cache.setObject(small, forKey: name as NSString)
        return name
    }

    static func image(_ name: String) -> UIImage? {
        if let image = cache.object(forKey: name as NSString) { return image }
        guard let folder, let image = UIImage(contentsOfFile: folder.appendingPathComponent(name).path) else { return nil }
        cache.setObject(image, forKey: name as NSString)
        return image
    }

    /// Lets go of the pictures no widget uses.
    static func tidy(keeping names: Set<String>) {
        guard let folder, let files = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        for file in files where !names.contains(file) { try? FileManager.default.removeItem(at: folder.appendingPathComponent(file)) }
    }
}
