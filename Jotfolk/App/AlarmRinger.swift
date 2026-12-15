import Foundation
import SwiftUI
#if os(iOS) && canImport(AlarmKit)
import AlarmKit
#endif

/// Rings to-dos as system alarms on iPhone and iPad (AlarmKit): full screen, with sound, even
/// in silent mode or a Focus. On the Mac, and wherever alarms aren't allowed, the same
/// reminders arrive as notifications instead (see `ReminderScheduler`).
@MainActor
enum AlarmRinger {
    /// One to-do to ring.
    struct Request: Equatable {
        var id: UUID
        var date: Date
        var title: String
    }

    /// Whether this device can ring alarms at all.
    static var isAvailable: Bool {
        #if os(iOS) && canImport(AlarmKit)
        true
        #else
        false
        #endif
    }

    /// Whether alarms may ring. With `ask`, the first time asks the person; the app only asks
    /// when they turn an alarm on themselves.
    static func ensureAuthorization(ask: Bool) async -> Bool {
        #if os(iOS) && canImport(AlarmKit)
        switch AlarmManager.shared.authorizationState {
        case .authorized:
            return true
        case .notDetermined:
            guard ask else { return false }
            return (try? await AlarmManager.shared.requestAuthorization()) == .authorized
        default:
            return false
        }
        #else
        return false
        #endif
    }

    /// The most alarms kept at once; later ones arrive as notifications.
    static let limit = 24

    /// What each scheduled alarm was made from, so a refresh only touches the ones that
    /// changed. Empty after a launch, which reschedules every alarm once.
    private static var scheduled: [UUID: Request] = [:]

    /// Makes the scheduled alarms match `requests`, soonest first. Returns the ids now set to
    /// ring as alarms; the rest are for notifications.
    static func replace(with requests: [Request]) async -> Set<UUID> {
        #if os(iOS) && canImport(AlarmKit)
        let manager = AlarmManager.shared
        let wanted = Array(requests.prefix(limit))
        let byID = Dictionary(wanted.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var ringing = Set<UUID>()
        // A ringing alarm is the person's to stop: a refresh never silences it.
        for alarm in (try? manager.alarms) ?? [] where alarm.state != .alerting {
            if let request = byID[alarm.id], scheduled[alarm.id] == request {
                ringing.insert(alarm.id)
            } else {
                try? manager.cancel(id: alarm.id)
                scheduled[alarm.id] = nil
            }
        }
        for request in wanted where !ringing.contains(request.id) {
            do {
                _ = try await manager.schedule(id: request.id, configuration: configuration(for: request))
                scheduled[request.id] = request
                ringing.insert(request.id)
            } catch {
                // Over the system's limit, or not allowed anymore: the rest stay notifications.
                break
            }
        }
        return ringing
        #else
        return []
        #endif
    }

    /// Signed out: nobody's alarms ring until an account opens again.
    static func cancelAll() {
        #if os(iOS) && canImport(AlarmKit)
        for alarm in (try? AlarmManager.shared.alarms) ?? [] where alarm.state != .alerting {
            try? AlarmManager.shared.cancel(id: alarm.id)
        }
        scheduled = [:]
        #endif
    }

    #if os(iOS) && canImport(AlarmKit)
    private struct Metadata: AlarmMetadata {}

    /// Jotfolk's accent, as a plain color: the system keeps it with the alarm.
    private static let tint = Color(red: 0x2F / 255, green: 0x5B / 255, blue: 0x8C / 255)

    private static func configuration(for request: Request) -> AlarmManager.AlarmConfiguration<Metadata> {
        let title = LocalizedStringResource(stringLiteral: request.title)
        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) {
            alert = AlarmPresentation.Alert(title: title)
        } else {
            // iOS 26.0 still asks for the stop button, which the system draws itself.
            alert = AlarmPresentation.Alert(title: title, stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.circle"))
        }
        let attributes = AlarmAttributes<Metadata>(presentation: AlarmPresentation(alert: alert), tintColor: tint)
        return .alarm(schedule: .fixed(request.date), attributes: attributes)
    }
    #endif
}
