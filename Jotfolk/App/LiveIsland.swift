#if os(iOS)
import ActivityKit
import SwiftUI
import UIKit
import JotfolkData
import JotfolkDesign

/// Keeps the Dynamic Island and the Lock Screen saying what goes on with a call or a meeting. It only
/// watches them: neither knows it's there.
@MainActor
final class LiveIsland {
    static let shared = LiveIsland()
    private var shown: [LiveWork.Kind: Activity<LiveWork>] = [:]
    private var past: [LiveWork.Kind: Task<Void, Never>] = [:]
    private var isWatching = false

    func start() {
        guard !isWatching else { return }
        isWatching = true
        // Left from a time the app was closed in the middle of one.
        for old in Activity<LiveWork>.activities { Task { await old.end(nil, dismissalPolicy: .immediate) } }
        LiveHands.rest = { kind in
            switch kind {
            case .call: if JotCall.shared.isOn { JotCall.shared.toggleMute() }
            case .meeting: MeetingRecorder.shared.phase == .paused ? MeetingRecorder.shared.resume() : MeetingRecorder.shared.pause()
            }
        }
        LiveHands.end = { kind in
            switch kind {
            case .call: JotCall.shared.hangUp()
            case .meeting: MeetingRecorder.shared.finish()
            }
        }
        let center = NotificationCenter.default
        // One that couldn't be shown from the background is when they come back.
        center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { LiveIsland.shared.show() } }
        center.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { _ in LiveIsland.goOut() }
        watch()
    }

    /// Closed for good: nothing stays counting on its own.
    nonisolated private static func goOut() {
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            for one in Activity<LiveWork>.activities { await one.end(nil, dismissalPolicy: .immediate) }
            done.signal()
        }
        _ = done.wait(timeout: .now() + 1.5)
    }

    /// Again each time something they say changes.
    private func watch() {
        withObservationTracking {
            let call = JotCall.shared, meeting = MeetingRecorder.shared
            _ = (call.phase, call.who, call.isMuted, call.began, meeting.phase, meeting.pageID, name(of: meeting.pageID))
        } onChange: {
            Task { @MainActor in LiveIsland.shared.watch() }
        }
        show()
    }

    private func name(of page: UUID?) -> String? {
        guard let page, let context = AccountSpaces.shared.current?.container.mainContext else { return nil }
        return PageRepository(context: context).page(with: page)?.displayTitle
    }

    private func show() {
        let call = JotCall.shared
        if call.isOn, let partner = call.partner {
            let began = call.began ?? .now
            set(LiveWork(kind: .call, mark: partner.look.mark, link: URL(string: "jotfolk://call")),
                .init(phase: call.phase == .connecting ? .starting : call.isMuted ? .rest : .on, name: partner.name, began: began, elapsed: 0, isLong: Date.now.timeIntervalSince(began) >= 3600))
        } else { drop(.call) }

        let meeting = MeetingRecorder.shared, elapsed = meeting.elapsed
        if meeting.phase == .recording || meeting.phase == .paused || meeting.phase == .finishing, let page = meeting.pageID {
            set(LiveWork(kind: .meeting, mark: "", link: URL(string: "jotfolk://page/\(page.uuidString.lowercased())")),
                .init(phase: meeting.phase == .recording ? .on : meeting.phase == .paused ? .rest : .ending, name: name(of: page) ?? String(localized: "Meeting"),
                      began: .now.addingTimeInterval(-elapsed), elapsed: max(elapsed, 0.001), isLong: elapsed >= 3600))
        } else { drop(.meeting) }
    }

    private func set(_ work: LiveWork, _ now: LiveWork.ContentState) {
        // The clock gets wider at the hour.
        past[work.kind]?.cancel()
        if !now.isLong, now.phase == .on || work.kind == .call {
            past[work.kind] = Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(1, 3600 - Date.now.timeIntervalSince(now.began)) + 0.5))
                if !Task.isCancelled { self?.show() }
            }
        }
        let content = ActivityContent(state: now, staleDate: .now.addingTimeInterval(4 * 3600))
        if let one = shown[work.kind], one.attributes.link == work.link, one.attributes.mark == work.mark {
            // Put away by the person: it stays away until the next one.
            guard one.activityState == .active || one.activityState == .stale, one.content.state != now else { return }
            Task { await one.update(content) }
            return
        }
        drop(work.kind, keepsClock: true)
        guard ActivityAuthorizationInfo().areActivitiesEnabled, UIApplication.shared.applicationState != .background else { return }
        shown[work.kind] = try? Activity.request(attributes: work, content: content, pushType: nil)
    }

    private func drop(_ kind: LiveWork.Kind, keepsClock: Bool = false) {
        if !keepsClock { past.removeValue(forKey: kind)?.cancel() }
        guard let one = shown.removeValue(forKey: kind) else { return }
        Task { await one.end(nil, dismissalPolicy: .immediate) }
    }
}
#endif
