import Foundation
import Observation
import JotfolkCore

/// The person's Jotfolk account on the server.
///
/// Signing in is required: without a session the app shows the sign-in screen, and nothing
/// else. Signing in is an email and a code sent to it, no password. The session is kept in the
/// Keychain and renewed before it runs out, so the app opens signed in, even offline.
@MainActor
@Observable
final class CloudAccount {
    static let shared = CloudAccount()

    let config = CloudConfig.jotfolk
    private(set) var session: CloudSession?
    /// What is left of Jot's allowance today, from the last answer.
    var allowance: JotAllowance?
    private var renewing: Task<CloudSession, Error>?

    init() {
        let saved = KeychainStore.cloudSession()
        // A guest session from an older version doesn't count as signed in.
        if let saved, saved.isGuest {
            KeychainStore.setCloudSession(nil)
        } else {
            session = saved
        }
    }

    /// Signed in with an email. Until then the app shows only the sign-in screen.
    var isSignedIn: Bool { session.map { !$0.isGuest } ?? false }
    var email: String? { session?.email }

    /// A valid access token: the saved one or a renewed one. With `force`, renews even if the
    /// saved one looks valid (after the server turned it down). If the session can't be
    /// renewed (signed out elsewhere, or too old), it's dropped and the app asks to sign in.
    func accessToken(force: Bool = false) async throws -> String {
        if let renewing { return try await renewing.value.accessToken }
        guard let current = session else { throw CloudFailure.sessionEnded }
        if !force, !current.needsRefresh() { return current.accessToken }
        let config = config
        let task = Task { () throws -> CloudSession in
            try await Self.send(CloudAuth.refresh(config, refreshToken: current.refreshToken))
        }
        renewing = task
        defer { renewing = nil }
        do {
            let renewed = try await task.value
            // Signed out while it was renewing: stays signed out.
            guard session?.userID == renewed.userID else { throw CloudFailure.sessionEnded }
            save(renewed)
            return renewed.accessToken
        } catch CloudFailure.sessionEnded {
            if session?.refreshToken == current.refreshToken { save(nil) }
            throw CloudFailure.sessionEnded
        }
    }

    /// Asks the server what's left of today's allowance.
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

    /// Checks the code and signs in.
    func verify(email: String, code: String) async throws {
        let session = try await Self.send(CloudAuth.verifyCode(config, email: email, code: code))
        save(session)
        allowance = nil
    }

    /// Signs out on this device: the app goes back to the sign-in screen. Pages stay on the
    /// device.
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
        case .guestsOff: String(localized: "Sign-in isn't available right now. Try again in a minute.")
        case .server(let message): message
        }
    }
}
