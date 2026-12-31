import Foundation
import Observation
import JotfolkCore

/// Up to where the person has read each thread, on this device: what an agent said while they were
/// elsewhere stands out in the list until they open it.
@MainActor @Observable
final class ThreadsRead {
    static let shared = ThreadsRead()

    private var marks: [String: String] = [:]
    @ObservationIgnored private var owner: String?
    private static func key(_ owner: String) -> String { "threads.read." + owner }

    private func settle() {
        let now = CloudAccount.shared.session?.userID ?? ""
        guard owner != now else { return }
        owner = now
        marks = UserDefaults.standard.dictionary(forKey: Self.key(now)) as? [String: String] ?? [:]
    }

    /// Its last word is on screen.
    func saw(_ agent: UUID, _ last: String) {
        settle()
        guard marks[agent.uuidString] != last else { return }
        marks[agent.uuidString] = last
        UserDefaults.standard.set(marks, forKey: Self.key(owner ?? ""))
    }

    /// It has said something since. One seen for the first time here has nothing pending.
    func isUnread(_ agent: UUID, _ last: String?) -> Bool {
        guard let last, let mark = marks[agent.uuidString] else { return false }
        return mark != last
    }

    /// Where those without a mark start from.
    func begin(_ all: [(agent: UUID, last: String)]) {
        settle()
        for one in all where marks[one.agent.uuidString] == nil { saw(one.agent, one.last) }
    }
}

extension AssistantModel {
    /// Jot's last word, as `ThreadsRead` marks it: messages have other ids each time the app opens.
    var lastWord: String? {
        messages.last { $0.role == .jot && $0.call == nil && $0.finishedAt != nil }?.finishedAt.map { String(Int($0.timeIntervalSince1970)) }
    }
}
