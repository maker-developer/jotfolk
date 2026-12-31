import Foundation
import Observation
import CryptoKit
import JotfolkCore

/// The person's Jotfolk account on the server.
///
/// Signing in is required: without a session the app shows the sign-in screen, and nothing
/// else. People sign in with Google, GitHub, or an email and a code sent to it (no
/// passwords). One account is signed in at a time; each keeps its own data on the device
/// (`AccountSpace`), so switching accounts never mixes them.
///
/// The session lives in the Keychain, this device only, and is renewed before it runs out:
/// when Jot needs it and when the app comes back to the front. The app opens signed in, even
/// offline. Only the server ending the session (signed out elsewhere, the account removed)
/// signs out here; a lost connection never does.
@MainActor
@Observable
final class CloudAccount {
    static let shared = CloudAccount()

    let config = CloudConfig.jotfolk
    private(set) var session: CloudSession?
    /// What is left of Jot's allowance today, from the last answer.
    var allowance: JotAllowance?
    private var renewing: (userID: String, task: Task<CloudSession, Error>)?

    init() {
        let saved = KeychainStore.cloudSession()
        // A guest session from an older version doesn't count as signed in.
        if let saved, saved.isGuest {
            KeychainStore.setCloudSession(nil)
        } else {
            session = saved
        }
    }

    /// Signed in with an account. Until then the app shows only the sign-in screen.
    var isSignedIn: Bool { session.map { !$0.isGuest } ?? false }
    var email: String? { session?.email }

    /// How the person signed in, for Account.
    var providerName: String {
        switch session?.provider {
        case "google": "Google"
        case "github": "GitHub"
        case "email", nil: String(localized: "Email")
        case let other?: other.capitalized
        }
    }

    // MARK: - Tokens

    /// A valid access token: the saved one or a renewed one. With `force`, renews even if the
    /// saved one looks valid (after the server turned it down). If the server ended the
    /// session, it's dropped and the app goes back to the sign-in screen. Calls that come
    /// while one renewal is running share it, so the refresh token is used once.
    func accessToken(force: Bool = false) async throws -> String {
        // A renewal under way is shared, but only by the account it's for.
        if let renewing, renewing.userID == session?.userID { return try await renewing.task.value.accessToken }
        guard let current = session else { throw CloudFailure.sessionEnded }
        if !force, !current.needsRefresh() { return current.accessToken }
        let config = config
        let task = Task { () throws -> CloudSession in
            try await Self.send(CloudAuth.refresh(config, refreshToken: current.refreshToken))
        }
        renewing = (current.userID, task)
        defer { if renewing?.task == task { renewing = nil } }
        do {
            let fresh = try await task.value
            // Signed out, or in as someone else, while it was renewing: that stands.
            guard session?.userID == fresh.userID else { throw CloudFailure.sessionEnded }
            save(current.renewed(by: fresh))
            return fresh.accessToken
        } catch CloudFailure.sessionEnded {
            if session?.refreshToken == current.refreshToken { endSession() }
            throw CloudFailure.sessionEnded
        }
    }

    /// A valid access token for this account only. Sync asks with the account it works for:
    /// if someone else is signed in by then, it gets no token, so one account's notes can
    /// never go into another's.
    func accessToken(for userID: String, force: Bool) async throws -> String {
        let wanted = userID.lowercased()
        guard session?.userID.lowercased() == wanted else { throw CloudFailure.sessionEnded }
        let token = try await accessToken(force: force)
        guard session?.userID.lowercased() == wanted else { throw CloudFailure.sessionEnded }
        return token
    }

    /// Renews the session if it runs out within five minutes. Called when the app comes back
    /// to the front, so Jot's first answer doesn't wait on it. Offline, it waits for later.
    func renewIfNeeded() async {
        guard let session, session.needsRefresh(margin: 300) else { return }
        _ = try? await accessToken(force: true)
    }

    // MARK: - Signing in

    /// Emails a sign-in code.
    func sendCode(to email: String) async throws {
        let (data, response) = try await URLSession.shared.data(for: CloudAuth.sendCode(config, email: email))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw CloudFailure.from(status: status, data: data) }
    }

    /// Checks the emailed code and signs in.
    func verify(email: String, code: String) async throws {
        var session = try await Self.send(CloudAuth.verifyCode(config, email: email, code: code))
        // The way they came in this time, whatever the account was made with.
        session.provider = "email"
        begin(session)
    }

    /// Signs in with Google or GitHub. `authenticate` shows the provider's page in the
    /// system's sign-in sheet and gives back the address it returned to.
    ///
    /// PKCE: the code that comes back is useless without the verifier, which never leaves this
    /// device, so another app catching the address can't sign in with it.
    func signIn(with provider: OAuthProvider, authenticate: (URL) async throws -> URL) async throws {
        var random = SystemRandomNumberGenerator()
        let verifier = CloudAuth.base64URL(Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &random) }))
        let challenge = CloudAuth.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        let callback = try await authenticate(CloudAuth.authorizeURL(config, provider: provider, codeChallenge: challenge))
        let code = try CloudAuth.callbackCode(callback).get()
        var session = try await Self.send(CloudAuth.exchangeCode(config, code: code, verifier: verifier))
        // The server names the first way the account was made, not the one just used.
        session.provider = provider.rawValue
        begin(session)
    }

    // MARK: - Signing out

    /// Signs out on this device, at once: the app goes back to the sign-in screen and the
    /// account's data stays on the device for when it signs in again. The server is told in
    /// the background (with a renewed token if needed), so it ends this device's session too.
    func signOut() {
        guard let ending = session else { return }
        endSession()
        let config = config
        Task.detached {
            var token = ending.accessToken
            if ending.needsRefresh(), let fresh = try? await Self.send(CloudAuth.refresh(config, refreshToken: ending.refreshToken)) {
                token = fresh.accessToken
            }
            _ = try? await URLSession.shared.data(for: CloudAuth.signOut(config, accessToken: token))
        }
    }

    // MARK: - Deleting the account

    /// Deletes the account on the server, with everything it keeps, then ends the session
    /// here. The account's data on this device is erased by `AccountSpaces.deleteAccount`.
    func deleteAccount() async throws {
        var token = try await accessToken()
        for attempt in 0..<2 {
            let (data, response) = try await URLSession.shared.data(for: CloudAuth.deleteAccount(config, accessToken: token))
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(status) { break }
            if status == 401, attempt == 0 {
                // The token was turned down: renew it once and ask again.
                token = try await accessToken(force: true)
                continue
            }
            let message = (try? JSONValue(data: data))?["error"]?["message"]?.stringValue
            throw CloudFailure.server(message ?? String(localized: "The account couldn't be deleted. Try again in a minute."))
        }
        endSession()
    }

    // MARK: - Name and picture

    /// The account's name on the server, `nil` if it has none. Throws when it can't be asked, so
    /// being offline is never taken for having no name.
    func profileName() async throws -> String? {
        guard let userID = session?.userID else { throw CloudFailure.sessionEnded }
        let token = try await accessToken()
        let (data, response) = try await URLSession.shared.data(for: CloudProfile.fetch(config, accessToken: token, userID: userID))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return CloudProfile.name(from: data)
    }

    /// Saves the account's name on the server, for its other devices. Answers whether it got there.
    @discardableResult
    func setProfileName(_ name: String) async -> Bool {
        guard let userID = session?.userID, let token = try? await accessToken(),
              let (_, response) = try? await URLSession.shared.data(for: CloudProfile.setName(name, config, accessToken: token, userID: userID))
        else { return false }
        return (200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    // MARK: - Allowance

    /// Asks the server what's left of today's allowance.
    func refreshAllowance() async {
        guard session != nil, let token = try? await accessToken() else { return }
        guard let (data, response) = try? await URLSession.shared.data(for: JotAllowance.request(config, accessToken: token)),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let fresh = JotAllowance(rpcResponse: data)
        else { return }
        allowance = fresh
    }

    // MARK: - Private

    private func begin(_ session: CloudSession) {
        allowance = nil
        save(session)
    }

    private func endSession() {
        allowance = nil
        save(nil)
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
        case .providerRefused(let reason): String(localized: "Signing in didn't finish: \(reason)")
        case .server(let message): message
        }
    }
}
