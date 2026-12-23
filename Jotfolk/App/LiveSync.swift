import Foundation
import Observation
import JotfolkCore
#if canImport(UIKit)
import UIKit
#endif

/// The account's live channel with the server: changes from the account's other devices come
/// in at once, and each device shares which page it shows ("also open on your iPad").
///
/// It runs while the app is in front. If the connection drops it comes back on its own, a
/// little later each time; meanwhile the regular sync carries on as before.
@MainActor
@Observable
final class LiveSync {
    /// Another device of the account that's open now.
    struct Device: Equatable, Identifiable {
        var id: String
        /// "iPhone", "iPad" or "Mac".
        var kind: String
        var page: UUID?
    }

    private(set) var isConnected = false
    private(set) var devices: [Device] = []
    /// Who is on each shared page's channel, by share.
    private(set) var shareRosters: [UUID: PresenceRoster] = [:]

    /// Called when another device's changes were stored on the server (this account's, or a
    /// shared page's).
    @ObservationIgnored var onChanged: (() -> Void)?
    /// Called when the account's shared pages changed (added to one, removed...).
    @ObservationIgnored var onSharesChanged: (() -> Void)?
    /// Called when a page's comments changed (`nil`: some page's).
    @ObservationIgnored var onComments: ((UUID?) -> Void)?
    /// Called when the account has new activity.
    @ObservationIgnored var onActivity: (() -> Void)?
    /// The name others see on shared pages.
    @ObservationIgnored var name: () -> String = { "" }
    /// The shared page a page is in, so it's announced only there.
    @ObservationIgnored var shareOfPage: (UUID) -> UUID? = { _ in nil }

    @ObservationIgnored private let userID: String
    @ObservationIgnored private var deviceID: String?
    @ObservationIgnored private var socket: URLSessionWebSocketTask?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var ref = 0
    @ObservationIgnored private var joinRef: String?
    @ObservationIgnored private var roster = PresenceRoster()
    @ObservationIgnored private var page: UUID?
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var wanted = false
    /// Counts connections, so a late message from an old one is ignored.
    @ObservationIgnored private var generation = 0
    /// The shared pages whose channels this device wants, and the join of each one sent.
    @ObservationIgnored private var wantedShares: Set<UUID> = []
    @ObservationIgnored private var shareJoins: [UUID: String] = [:]
    @ObservationIgnored private var joinedShares: Set<UUID> = []

    init(userID: String) {
        self.userID = userID
    }

    /// What this device is, as the others show it.
    static var deviceKind: String {
        #if os(macOS)
        "Mac"
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #endif
    }

    /// The other devices that show `page` now.
    func devices(on page: UUID) -> [Device] {
        devices.filter { $0.page == page }
    }

    /// The other people who show `page` (of the shared page `share`) now.
    func people(on page: UUID, share: UUID, me: String) -> [SharePresence] {
        guard let roster = shareRosters[share] else { return [] }
        return SharePresence.people(in: roster, on: page, except: me)
    }

    /// True when every shared page's channel is open, so their changes are announced.
    var sharesAreLive: Bool { isConnected && wantedShares.isSubset(of: joinedShares) }

    /// The shared pages to follow: joins the new ones' channels, leaves the others'.
    func follow(shares: Set<UUID>) {
        let gone = wantedShares.subtracting(shares)
        wantedShares = shares
        for share in gone {
            if let joinRef = shareJoins[share] { send(ShareChannel.leave(share: share, ref: nextRef(), joinRef: joinRef)) }
            shareJoins[share] = nil
            joinedShares.remove(share)
            shareRosters[share] = nil
        }
        if isConnected { joinShares() }
    }

    /// Connects (or stays connected).
    func start(deviceID: String) {
        self.deviceID = deviceID
        wanted = true
        if socket == nil { connect() }
    }

    /// Disconnects; the other devices see this one leave.
    func stop() {
        wanted = false
        disconnect()
    }

    /// The page this device shows, or `nil` when it leaves `previous`.
    func show(_ page: UUID?, leaving previous: UUID? = nil) {
        if page == nil, let previous, self.page != previous { return }
        guard self.page != page else { return }
        self.page = page
        track()
    }

    // MARK: - Connection

    private func connect() {
        generation += 1
        let current = generation
        let config = CloudAccount.shared.config
        let userID = userID
        tasks.append(Task { [weak self] in
            guard let token = try? await CloudAccount.shared.accessToken(for: userID, force: false) else {
                self?.retryLater(current)
                return
            }
            guard let self, wanted, current == generation, let deviceID else { return }
            let socket = URLSession.shared.webSocketTask(with: LiveChannel.url(config))
            self.socket = socket
            socket.resume()
            let joinRef = nextRef()
            self.joinRef = joinRef
            send(LiveChannel.join(userID: userID, accessToken: token, device: deviceID, ref: joinRef))
            receive(on: socket, generation: current)
            keepAlive(generation: current)
        })
    }

    private func disconnect() {
        generation += 1
        for task in tasks { task.cancel() }
        tasks = []
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        joinRef = nil
        isConnected = false
        roster = PresenceRoster()
        devices = []
        shareJoins = [:]
        joinedShares = []
        if !shareRosters.isEmpty { shareRosters = [:] }
    }

    /// Joins the channels of the shared pages not joined yet.
    private func joinShares() {
        let missing = wantedShares.filter { shareJoins[$0] == nil }
        guard !missing.isEmpty, let deviceID else { return }
        let userID = userID
        let current = generation
        for share in missing { shareJoins[share] = nextRef() }
        tasks.append(Task { [weak self] in
            guard let token = try? await CloudAccount.shared.accessToken(for: userID, force: false) else { return }
            guard let self, current == generation else { return }
            for share in missing {
                guard let ref = shareJoins[share] else { continue }
                send(ShareChannel.join(share: share, accessToken: token, device: deviceID, ref: ref))
            }
        })
    }

    /// Tries again after 1, 2, 5, 10, then 30 seconds.
    private func retryLater(_ from: Int) {
        guard wanted, from == generation else { return }
        disconnect()
        failures += 1
        let delays: [Duration] = [.seconds(1), .seconds(2), .seconds(5), .seconds(10), .seconds(30)]
        let delay = delays[min(failures - 1, delays.count - 1)]
        let current = generation
        tasks.append(Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, wanted, current == generation else { return }
            connect()
        })
    }

    private func receive(on socket: URLSessionWebSocketTask, generation current: Int) {
        tasks.append(Task { [weak self] in
            while !Task.isCancelled {
                let message: URLSessionWebSocketTask.Message
                do {
                    message = try await socket.receive()
                } catch {
                    self?.retryLater(current)
                    return
                }
                guard let self, current == generation else { return }
                if case .string(let text) = message, let parsed = RealtimeMessage(text: text) {
                    handle(parsed, generation: current)
                }
            }
        })
    }

    /// A heartbeat every 25 seconds, and a fresh token every 5 minutes, so the server keeps
    /// the channel open.
    private func keepAlive(generation current: Int) {
        let userID = userID
        tasks.append(Task { [weak self] in
            var beats = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(25))
                guard !Task.isCancelled, let self, current == generation else { return }
                send(LiveChannel.heartbeat(ref: nextRef()))
                beats += 1
                if beats % 12 == 0, let joinRef,
                   let token = try? await CloudAccount.shared.accessToken(for: userID, force: false) {
                    send(LiveChannel.accessToken(userID: userID, token: token, ref: nextRef(), joinRef: joinRef))
                    for (share, shareJoin) in shareJoins {
                        send(ShareChannel.accessToken(share: share, token: token, ref: nextRef(), joinRef: shareJoin))
                    }
                }
            }
        })
    }

    private func handle(_ message: RealtimeMessage, generation current: Int) {
        if let share = ShareChannel.share(ofTopic: message.topic) {
            handle(message, share: share)
            return
        }
        switch LiveChannel.signal(of: message, joinRef: joinRef) {
        case .joined:
            isConnected = true
            failures = 0
            track()
            joinShares()
        case .sharesChanged:
            onSharesChanged?()
        case .comments(let page):
            onComments?(page)
        case .activity:
            onActivity?()
        case .agent(let signal):
            AgentsStore.shared.heard(signal.run)
            if let status = signal.status { AgentsStore.shared.changed(signal.run, to: status) }
        case .refused(_, let expired):
            if expired {
                Task { _ = try? await CloudAccount.shared.accessToken(for: userID, force: true) }
            }
            retryLater(current)
        case .changed(let device):
            if device != deviceID { onChanged?() }
        case .presenceState(let state):
            roster.replace(with: state)
            updateDevices()
        case .presenceDiff(let diff):
            roster.apply(diff: diff)
            updateDevices()
        case .closed:
            retryLater(current)
        case .other:
            break
        }
    }

    private func track() {
        guard isConnected, let joinRef else { return }
        send(LiveChannel.track(userID: userID, kind: Self.deviceKind, page: page, ref: nextRef(), joinRef: joinRef))
        for share in joinedShares { track(share) }
    }

    /// Tells a shared page's people which of its pages this device shows (none, when the
    /// page is elsewhere).
    private func track(_ share: UUID) {
        guard let shareJoin = shareJoins[share] else { return }
        let shown = page.flatMap { shareOfPage($0) == share ? $0 : nil }
        send(ShareChannel.track(share: share, userID: userID, name: name(), page: shown, ref: nextRef(), joinRef: shareJoin))
    }

    private func handle(_ message: RealtimeMessage, share: UUID) {
        guard let shareJoin = shareJoins[share] else { return }
        switch LiveChannel.signal(of: message, joinRef: shareJoin) {
        case .joined:
            joinedShares.insert(share)
            track(share)
        case .changed(let device):
            if device != deviceID { onChanged?() }
        case .presenceState(let state):
            var roster = PresenceRoster()
            roster.replace(with: state)
            shareRosters[share] = roster
        case .presenceDiff(let diff):
            var roster = shareRosters[share] ?? PresenceRoster()
            roster.apply(diff: diff)
            shareRosters[share] = roster
        case .agent: break
        case .refused, .closed:
            // Not (or no longer) in it: joined again when the list of shared pages says so.
            shareJoins[share] = nil
            joinedShares.remove(share)
            shareRosters[share] = nil
        case .comments(let page):
            onComments?(page)
        case .sharesChanged, .activity, .other:
            break
        }
    }

    private func updateDevices() {
        let fresh = roster.devices(except: deviceID).map { key, meta in
            Device(id: key, kind: meta["kind"]?.stringValue ?? "", page: meta["page"]?.stringValue.flatMap(UUID.init(uuidString:)))
        }
        if fresh != devices { devices = fresh }
    }

    private func send(_ message: RealtimeMessage) {
        socket?.send(.string(message.text)) { _ in }
    }

    private func nextRef() -> String {
        ref += 1
        return String(ref)
    }
}
