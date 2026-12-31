import Foundation
import Observation
import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData

/// Keeps one account's pages and Jot's conversations in step with its other devices.
///
/// When: as the account opens, a few seconds after each change, every half minute while the
/// app is in front, when it comes back to the front, and once more as it goes to the back.
/// Offline it simply waits; what changed here goes up the next time.
@MainActor
@Observable
final class AccountSync {
    enum Status: Equatable {
        case idle
        case syncing
        case offline
        case failed(String)
    }

    private(set) var status: Status = .idle
    private(set) var lastSynced: Date?
    /// True while a sync runs, whether or not anything moves.
    private(set) var isWorking = false
    /// Goes up each time changes made here reached the account.
    private(set) var savedCount = 0
    /// The live channel: other devices' changes at once, and which page each one shows.
    let live: LiveSync
    /// The pages this account shares, and those shared with it, as the server last said.
    private(set) var shares: [ShareInfo] = []
    /// Comments on the account's pages.
    let comments: CommentStore
    /// The account's pages published to the web.
    let published = PublishStore()
    /// The account's public form links, and the answers sent through them.
    let forms: FormLinkStore

    @ObservationIgnored private let engine: SyncEngine
    @ObservationIgnored private let container: ModelContainer
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var runAgain = false
    @ObservationIgnored private var soon: Task<Void, Never>?
    @ObservationIgnored private var ticking: Task<Void, Never>?
    @ObservationIgnored private var saveObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var isStopped = false
    @ObservationIgnored private var claimedInvites = false
    /// Whether the pictures still to come have been looked for since the app came to the front.
    @ObservationIgnored private var hasLookedForPictures = false
    /// When the list of shared pages was last asked for, and whether it must be asked again
    /// at the next sync (the server said it changed, or this device changed it).
    @ObservationIgnored private var sharesLoadedAt: Date?
    @ObservationIgnored private var sharesStale = true
    /// Called with the shared pages this account is about to lose (taken out, or the owner
    /// stopped sharing), before they go from the device, so screens showing them close first.
    @ObservationIgnored var onLosingPages: ((Set<UUID>) -> Void)?
    @ObservationIgnored private let userID: String

    /// How long after a change it goes up, so a burst of typing is one sync.
    private static let settle: Duration = .seconds(3)
    /// How often it looks for changes from other devices while the app is in front. With
    /// the live channel open, changes are announced, so it only checks now and then.
    private static let interval: Duration = .seconds(30)
    private static let liveInterval: Duration = .seconds(120)

    init(userID: String, container: ModelContainer, stateURL: URL, conversations: ConversationStore, assistant: AssistantModel) {
        self.container = container
        self.userID = userID
        forms = FormLinkStore(container: container)
        live = LiveSync(userID: userID)
        let comments = CommentStore(userID: userID, folder: stateURL.deletingLastPathComponent())
        self.comments = comments
        let side = SyncSide(
            kind: .conversation,
            pending: { await conversations.pendingRecords() + Crew.shared.kept.pendingRecords(for: userID) + Known.shared.kept.pendingRecords(for: userID) + Watches.shared.kept.pendingRecords(for: userID) },
            sent: { records in
                await conversations.sent(records)
                await Crew.shared.kept.sent(records, for: userID)
                await Known.shared.kept.sent(records, for: userID)
                await Watches.shared.kept.sent(records, for: userID)
            },
            apply: { records in
                await MainActor.run {
                    Crew.shared.kept.apply(records, for: userID)
                    Known.shared.kept.apply(records, for: userID)
                    Watches.shared.kept.apply(records, for: userID)
                    if conversations.apply(records) { assistant.threadSynced() }
                }
            }
        )
        engine = SyncEngine(
            container: container,
            config: CloudAccount.shared.config,
            userID: userID,
            stateURL: stateURL,
            side: side,
            accessToken: { force in try await CloudAccount.shared.accessToken(for: userID, force: force) }
        )
        conversations.onChange = { [weak self] in self?.syncSoon() }
        Crew.shared.kept.onChange = { [weak self] in self?.syncSoon() }
        Known.shared.kept.onChange = { [weak self] in self?.syncSoon() }
        Watches.shared.kept.onChange = { [weak self] in self?.syncSoon() }
        live.onChanged = { [weak self] in self?.syncNow() }
        live.onComments = { page in
            Task {
                if let page { await comments.refresh(page: page) }
                await comments.refreshCounts(force: true)
            }
        }
        live.onSharesChanged = { [weak self] in
            self?.sharesStale = true
            self?.syncNow()
        }
        live.shareOfPage = { [weak self] id in
            guard let self, !shares.isEmpty, let page = PageRepository(context: container.mainContext).page(with: id) else { return nil }
            return share(of: page)?.id
        }
    }

    /// Starts following changes, and syncs.
    func start() {
        isStopped = false
        saveObserver = NotificationCenter.default.addObserver(
            forName: ModelContext.didSave, object: container.mainContext, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncSoon() }
        }
        Task { lastSynced = await engine.lastSynced }
        resume()
    }

    /// Stops for good (the account closed). A sync under way ends at its next step.
    func stop() {
        isStopped = true
        live.stop()
        if let saveObserver { NotificationCenter.default.removeObserver(saveObserver) }
        saveObserver = nil
        soon?.cancel()
        ticking?.cancel()
        running?.cancel()
    }

    /// The app came to the front: sync now, then every half minute.
    func resume() {
        guard !isStopped else { return }
        PictureBringer.tryAgain()
        hasLookedForPictures = false
        syncNow()
        Task { [comments, published, forms] in
            await comments.refreshCounts()
            await published.refresh()
            await forms.importAnswers()
            await AgentsStore.shared.refresh()
        }
        Task {
            let device = await engine.deviceID
            if !isStopped { live.start(deviceID: device) }
        }
        ticking?.cancel()
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                // Changes to pages shared with this account aren't announced yet: it looks more often.
                let wait = self?.live.sharesAreLive == true ? Self.liveInterval : Self.interval
                try? await Task.sleep(for: wait)
                guard !Task.isCancelled else { return }
                self?.syncNow()
            }
        }
    }

    /// The app went to the back: what changed goes up now, then it rests.
    func pause() {
        ticking?.cancel()
        ticking = nil
        soon?.cancel()
        live.stop()
        syncNow()
    }

    /// Syncs now, or right after the sync under way.
    func syncNow() {
        guard !isStopped else { return }
        guard running == nil else {
            runAgain = true
            return
        }
        running = Task { [weak self] in
            guard let self else { return }
            isWorking = true
            repeat {
                runAgain = false
                await run()
            } while runAgain && !isStopped && !Task.isCancelled
            isWorking = false
            running = nil
        }
    }

    /// Syncs now and waits until it's done (pull to refresh).
    func refresh() async {
        syncNow()
        await running?.value
    }

    private func syncSoon() {
        guard !isStopped else { return }
        soon?.cancel()
        soon = Task { [weak self] in
            try? await Task.sleep(for: Self.settle)
            guard !Task.isCancelled else { return }
            self?.syncNow()
        }
    }

    private func run() async {
        if status != .idle, status != .syncing { status = .syncing }
        do {
            await loadShares()
            let report = try await engine.sync()
            lastSynced = await engine.lastSynced
            if report.sent > 0 { savedCount += 1 }
            if report.received > 0 || !hasLookedForPictures {
                hasLookedForPictures = true
                Task { [userID, container] in await PictureBringer.bring(for: userID, into: container) }
            }
            status = .idle
        } catch SyncFailure.offline {
            status = .offline
        } catch CloudFailure.sessionEnded {
            // Signed out, or the session ended: the account closes on its own.
            status = .idle
        } catch let failure as SyncFailure {
            status = .failed(failure.message)
        } catch {
            status = .failed(error.localizedDescription)
        }
    }
}

// MARK: - Sharing

extension AccountSync {
    /// Asks the server which pages are shared, and tells the engine: when it said they
    /// changed, after a change here, and otherwise at most once a minute. A failed answer
    /// changes nothing (never "shared with nobody").
    private func loadShares() async {
        if !sharesStale, let sharesLoadedAt, Date.now.timeIntervalSince(sharesLoadedAt) < 60 { return }
        let config = CloudAccount.shared.config
        let userID = userID
        guard let token = try? await CloudAccount.shared.accessToken(for: userID, force: false) else { return }
        if !claimedInvites {
            if let (_, response) = try? await URLSession.shared.data(for: SharingAPI.claimInvites(config, accessToken: token)),
               (response as? HTTPURLResponse)?.statusCode == 200 {
                claimedInvites = true
            }
        }
        guard let (data, response) = try? await URLSession.shared.data(for: SharingAPI.myShares(config, accessToken: token)),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let list = try? SharingAPI.shares(from: data)
        else { return }
        let kept = Set(list.map(\.id))
        let losing = Set(shares.filter { !$0.isMine && !kept.contains($0.id) }.map(\.rootPage))
        if !losing.isEmpty { onLosingPages?(losing) }
        do {
            try await engine.setShares(list)
            if list != shares { shares = list }
            sharesStale = false
            sharesLoadedAt = .now
            live.follow(shares: kept)
        } catch {}
    }

    /// The shared page a page is in (itself or one above it), if any.
    func share(of page: Page) -> ShareInfo? {
        guard !shares.isEmpty else { return nil }
        var current: Page? = page
        var hops = 0
        while let candidate = current, hops < 500 {
            if let share = shares.first(where: { $0.rootPage == candidate.uuid }) { return share }
            current = candidate.parent ?? candidate.rowOf?.hostPage
            hops += 1
        }
        return nil
    }

    /// The pages shared with this account (not its own), by their page.
    var sharedWithMeRoots: Set<UUID> {
        Set(shares.filter { !$0.isMine }.map(\.rootPage))
    }

    #if DEBUG
    /// Someone else's page among this account's, without a server, for screenshots.
    func pretendSharedWithMe(_ page: Page) {
        shares = [ShareInfo(id: UUID(), rootPage: page.uuid, title: page.title, ownerID: UUID().uuidString, ownerName: "Ana Ruiz", role: .editor, people: 2)]
    }
    #endif

    /// After a change to sharing: the list again, and a sync (a page just shared goes up whole).
    func sharingChanged() async {
        sharesStale = true
        syncNow()
        await running?.value
    }
}

extension SyncFailure {
    var message: String {
        switch self {
        case .offline: String(localized: "No connection.")
        case .unauthorized: String(localized: "Your session ended. Sign in again.")
        case .server(_, let message): message
        }
    }
}
