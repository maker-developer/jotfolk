import Foundation
import Observation
import JotfolkCore

/// The person's Jotfolk account on the server.
///
/// Nobody has to sign in: the first time Jot is used, a guest session is made on its own, so
/// Jot just works. Signing in with an email code is optional and lives in Account; it gives
/// Jot a larger daily allowance now, and later keeps pages in sync. The session is kept in the
/// Keychain and renewed before it runs out.
@MainActor
@Observable
final class CloudAccount {
    static let shared = CloudAccount()

    private let config = CloudConfig.jotfolk
    private(set) var session: CloudSession?
    /// What is left of Jot's allowance today, from the last answer.
    var allowance: JotAllowance?
    private var renewing: Task<CloudSession, Error>?

    init() {
        session = KeychainStore.cloudSession()
    }

    /// Signed in with an email (not a guest).
    var isSignedIn: Bool { session.map { !$0.isGuest } ?? false }
    var email: String? { session?.email }

    /// A valid access token: the saved one, a renewed one, or a new guest's. With `force`,
    /// renews even if the saved one looks valid (after the server turned it down).
    func accessToken(force: Bool = false) async throws -> String {
        if let renewing { return try await renewing.value.accessToken }
        if !force, let session, !session.needsRefresh() { return session.accessToken }
        let current = session
        let task = Task { () throws -> CloudSession in
            if let current {
                do {
                    return try await Self.send(CloudAuth.refresh(config, refreshToken: current.refreshToken))
                } catch CloudFailure.sessionEnded {
                    // Signed out elsewhere or too old: Jot goes on as a guest.
                }
            }
            return try await Self.send(CloudAuth.signUpGuest(config))
        }
        renewing = task
        defer { renewing = nil }
        let renewed = try await task.value
        save(renewed)
        return renewed.accessToken
    }

    /// Asks the server what's left of today's allowance. Only with a session: opening a screen
    /// doesn't make a guest.
    func refreshAllowance() async {
        guard session != nil, let token = try? await accessToken() else { return }
        guard let (data, response) = try? await URLSession.shared.data(for: JotAllowance.request(config, accessToken: token)),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let fresh = JotAllowance(rpcResponse: data)
        else { return }
        allowance = fresh
    }

    /// Emails a sign-in code.
    func sendCode(to email: String) async throws {
        let (data, response) = try await URLSession.shared.data(for: CloudAuth.sendCode(config, email: email))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw CloudFailure.from(status: status, data: data) }
    }

    /// Checks the code and signs in. The guest session, if any, is left behind: it only held
    /// today's count of Jot's use.
    func verify(email: String, code: String) async throws {
        let session = try await Self.send(CloudAuth.verifyCode(config, email: email, code: code))
        save(session)
        allowance = nil
    }

    /// Signs out on this device. Jot carries on as a guest the next time it's used.
    func signOut() async {
        if let token = session?.accessToken {
            _ = try? await URLSession.shared.data(for: CloudAuth.signOut(config, accessToken: token))
        }
        save(nil)
        allowance = nil
    }

    private func save(_ session: CloudSession?) {
        self.session = session
        KeychainStore.setCloudSession(session)
    }

    /// Sends an auth request whose answer is a session.
    private nonisolated static func send(_ request: URLRequest) async throws -> CloudSession {
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw CloudFailure.from(status: status, data: data) }
        guard let session = CloudSession(authResponse: data) else { throw CloudFailure.server("HTTP \(status)") }
        return session
    }
}

extension CloudFailure: @retroactive LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .wrongCode: String(localized: "That code isn't right, or it's too old. Check the latest email, or ask for a new code.")
        case .tooManyTries: String(localized: "Too many tries for now. Wait a minute and try again.")
        case .invalidEmail: String(localized: "That doesn't look like an email address.")
        case .emailNotAllowed: String(localized: "We can't send codes to this address yet. Try again soon.")
        case .sessionEnded: String(localized: "Your session ended. Sign in again.")
        case .guestsOff: String(localized: "Jot isn't available right now. Try again in a minute.")
        case .server(let message): message
        }
    }
}
