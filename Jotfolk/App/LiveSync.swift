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

    /// Called when another device's changes were stored on the server.
    @ObservationIgnored var onChanged: (() -> Void)?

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
                }
            }
        })
    }

    private func handle(_ message: RealtimeMessage, generation current: Int) {
        switch LiveChannel.signal(of: message, joinRef: joinRef) {
        case .joined:
            isConnected = true
            failures = 0
            track()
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
