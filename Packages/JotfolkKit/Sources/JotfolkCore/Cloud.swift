import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Jotfolk's server, on Supabase: sign-in (Supabase Auth over plain HTTP) and Jot's own
// endpoint. The requests and the answers are built and read here, free of any UI, so they can
// be tested anywhere; the app sends them and keeps the session.

/// Where Jotfolk's server is.
///
/// The publishable key is public by design: it only identifies the project, and every table
/// is guarded by row level security. Secret keys never leave the server.
public struct CloudConfig: Sendable, Equatable {
    public let url: URL
    public let publishableKey: String
    /// How many digits the sign-in code by email has: the project's Email OTP Length
    /// (Authentication › Providers › Email). The app signs in on its own once that many are typed.
    public let emailCodeLength: Int

    public init(url: URL, publishableKey: String, emailCodeLength: Int = 6) {
        self.url = url
        self.publishableKey = publishableKey
        self.emailCodeLength = emailCodeLength
    }

    public static let jotfolk = CloudConfig(
        url: URL(string: "https://xpwcibtudsdzpactqxzl.supabase.co")!,
        publishableKey: "sb_publishable_NgiSNrPHy9POphFfnP8b-Q_5cByhi06",
        emailCodeLength: 8
    )

    /// The digits a sign-in code can have: Supabase allows 6 to 10. Anything in that range can
    /// be sent, so a change of length on the server never locks anyone out.
    public static let emailCodeDigits = 6...10

    /// Where Google and GitHub send the person back to the app after they sign in. It must be
    /// in the project's Redirect URLs (Authentication › URL Configuration).
    public static let signInRedirect = URL(string: "jotfolk://auth-callback")!
    /// The scheme of `signInRedirect`, for the system's sign-in sheet.
    public static let signInScheme = "jotfolk"

    /// Jot's endpoint: a Chat Completions request in, the service's streamed answer out.
    public var jotEndpoint: URL { url.appendingPathComponent("functions/v1/jot") }

    func authURL(_ path: String, query: String? = nil) -> URL {
        var components = URLComponents(url: url.appendingPathComponent("auth/v1/\(path)"), resolvingAgainstBaseURL: false)!
        components.percentEncodedQuery = query
        return components.url!
    }
}

/// A signed-in session: a person's, after they confirm their email with a code. (Older
/// versions made guest sessions on their own; those no longer open the app.)
public struct CloudSession: Codable, Sendable, Equatable {
    public var accessToken: String
    public var refreshToken: String
    public var expiresAt: Date
    public var userID: String
    public var email: String?
    /// A guest (anonymous) session, with no email. Kept to tell old guest sessions apart.
    public var isGuest: Bool
    /// How the person signed in: "email", "google" or "github". (Missing in sessions saved by
    /// older versions, which were all by email.)
    public var provider: String?
    /// The name the provider gave (Google and GitHub do; email doesn't).
    public var displayName: String?
    /// The person's picture at Google or GitHub, if they have one there.
    public var pictureURL: URL?

    public init(accessToken: String, refreshToken: String, expiresAt: Date, userID: String, email: String?, isGuest: Bool,
                provider: String? = nil, displayName: String? = nil, pictureURL: URL? = nil) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.userID = userID
        self.email = email
        self.isGuest = isGuest
        self.provider = provider
        self.displayName = displayName
        self.pictureURL = pictureURL
    }

    /// Reads Supabase Auth's session answer (sign-up, refresh or code check).
    public init?(authResponse data: Data, now: Date = .now) {
        guard let json = try? JSONValue(data: data),
              let access = json["access_token"]?.stringValue, !access.isEmpty,
              let refresh = json["refresh_token"]?.stringValue, !refresh.isEmpty,
              let user = json["user"], let id = user["id"]?.stringValue
        else { return nil }
        let expiry: Date
        if let at = json["expires_at"]?.intValue {
            expiry = Date(timeIntervalSince1970: TimeInterval(at))
        } else {
            expiry = now.addingTimeInterval(TimeInterval(json["expires_in"]?.intValue ?? 3600))
        }
        let email = user["email"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
        let metadata = user["user_metadata"]
        let name = ["full_name", "name", "user_name", "preferred_username"]
            .lazy.compactMap { metadata?[$0]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        self.init(
            accessToken: access,
            refreshToken: refresh,
            expiresAt: expiry,
            userID: id,
            email: email,
            isGuest: user["is_anonymous"]?.boolValue ?? (email == nil),
            provider: user["app_metadata"]?["provider"]?.stringValue,
            displayName: name,
            pictureURL: ["avatar_url", "picture"].lazy.compactMap { ProfilePicture.url(metadata?[$0]?.stringValue) }.first
        )
    }

    /// True when the token is about to run out and should be renewed before it's used: within
    /// `margin` (a minute by default).
    public func needsRefresh(now: Date = .now, margin: TimeInterval = 60) -> Bool {
        expiresAt.timeIntervalSince(now) < margin
    }

    /// The same session with fresh tokens. A refresh answer can leave out what the session
    /// already knows (the provider, the name), so those are kept when it does. How the person
    /// signed in stays as it was: the server names the first way the account was made, which for
    /// someone who began with an email and came back with Google is still "email".
    public func renewed(by fresh: CloudSession) -> CloudSession {
        var next = fresh
        next.provider = provider ?? fresh.provider
        next.displayName = fresh.displayName ?? displayName
        next.pictureURL = fresh.pictureURL ?? pictureURL
        next.email = fresh.email ?? email
        return next
    }
}

/// Why signing in failed, in words the person can act on.
public enum CloudFailure: Error, Equatable, Sendable {
    /// The code is wrong or too old.
    case wrongCode
    /// Too many codes or tries for now.
    case tooManyTries
    /// That doesn't look like an email address.
    case invalidEmail
    /// The session was ended on the server (signed out elsewhere, or too old).
    case sessionEnded
    /// The server can't send email to this address yet (Supabase's built-in mailer only
    /// writes to the project's team until a mail service is set up).
    case emailNotAllowed
    /// Google or GitHub said no, or the sign-in there didn't finish, with their words.
    case providerRefused(String)
    /// Anything else, with the server's words.
    case server(String)

    /// Reads a Supabase Auth error answer.
    public static func from(status: Int, data: Data) -> CloudFailure {
        let json = try? JSONValue(data: data)
        let code = json?["error_code"]?.stringValue ?? json?["error"]?.stringValue ?? ""
        let message = json?["msg"]?.stringValue ?? json?["message"]?.stringValue
            ?? json?["error_description"]?.stringValue ?? "HTTP \(status)"
        switch code {
        case "otp_expired", "invalid_credentials", "otp_invalid":
            return .wrongCode
        case "over_email_send_rate_limit", "over_request_rate_limit", "over_sms_send_rate_limit":
            return .tooManyTries
        case "email_address_invalid":
            return .invalidEmail
        case "validation_failed" where message.localizedCaseInsensitiveContains("email"):
            return .invalidEmail
        case "email_address_not_authorized":
            return .emailNotAllowed
        case "refresh_token_not_found", "refresh_token_already_used", "session_not_found", "session_expired", "bad_jwt", "user_not_found":
            return .sessionEnded
        case "flow_state_not_found", "flow_state_expired", "bad_code_verifier", "bad_oauth_callback", "bad_oauth_state":
            return .providerRefused(message)
        case "invalid_grant":
            return message.localizedCaseInsensitiveContains("refresh token") ? .sessionEnded : .server(message)
        default:
            if status == 429 { return .tooManyTries }
            return .server(message)
        }
    }
}

/// The services besides email that Jotfolk signs in with (enabled in Supabase › Authentication
/// › Sign In / Providers).
public enum OAuthProvider: String, CaseIterable, Sendable {
    case google
    case github
}

/// The requests to Supabase Auth that Jotfolk uses.
public enum CloudAuth {
    /// A fresh access token from the refresh token.
    public static func refresh(_ config: CloudConfig, refreshToken: String) -> URLRequest {
        request(config, config.authURL("token", query: "grant_type=refresh_token"), body: ["refresh_token": .string(refreshToken)])
    }

    /// Emails a sign-in code, making the account the first time.
    public static func sendCode(_ config: CloudConfig, email: String) -> URLRequest {
        request(config, config.authURL("otp"), body: ["email": .string(normalized(email)), "create_user": true])
    }

    /// Checks the emailed code; answers with the session.
    public static func verifyCode(_ config: CloudConfig, email: String, code: String) -> URLRequest {
        let digits = code.filter(\.isNumber)
        return request(config, config.authURL("verify"), body: [
            "type": "email",
            "email": .string(normalized(email)),
            "token": .string(digits),
        ])
    }

    /// The address that starts signing in with Google or GitHub, for the system's sign-in
    /// sheet. PKCE: only this device, which holds the verifier, can turn the code that comes
    /// back into a session. Google always lets the person pick the account, so switching
    /// between accounts never signs into the last one by surprise.
    public static func authorizeURL(_ config: CloudConfig, provider: OAuthProvider, codeChallenge: String) -> URL {
        var items = [
            URLQueryItem(name: "provider", value: provider.rawValue),
            URLQueryItem(name: "redirect_to", value: CloudConfig.signInRedirect.absoluteString),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "s256"),
        ]
        if provider == .google { items.append(URLQueryItem(name: "prompt", value: "select_account")) }
        var components = URLComponents(url: config.authURL("authorize"), resolvingAgainstBaseURL: false)!
        components.queryItems = items
        return components.url!
    }

    /// Turns the code Google or GitHub sent back into a session, with the verifier this
    /// device made for it.
    public static func exchangeCode(_ config: CloudConfig, code: String, verifier: String) -> URLRequest {
        request(config, config.authURL("token", query: "grant_type=pkce"), body: [
            "auth_code": .string(code),
            "code_verifier": .string(verifier),
        ])
    }

    /// Reads the address the sign-in sheet came back to: the code, or why there is none.
    /// Supabase puts errors in the query or, for some, after the #.
    public static func callbackCode(_ url: URL) -> Result<String, CloudFailure> {
        guard url.scheme == CloudConfig.signInRedirect.scheme else { return .failure(.providerRefused("Unexpected address.")) }
        var values: [String: String] = [:]
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        for item in components?.queryItems ?? [] { values[item.name] = item.value }
        if let fragment = components?.fragment {
            for item in URLComponents(string: "?" + fragment)?.queryItems ?? [] where values[item.name] == nil {
                values[item.name] = item.value
            }
        }
        if let code = values["code"], !code.isEmpty { return .success(code) }
        let reason = values["error_description"] ?? values["error"] ?? "No code came back."
        return .failure(.providerRefused(reason.replacingOccurrences(of: "+", with: " ")))
    }

    /// Bytes as base64url without padding, as PKCE wants the verifier and the challenge.
    public static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Deletes the account and everything the server keeps for it. The body confirms it, so
    /// a stray request can't.
    public static func deleteAccount(_ config: CloudConfig, accessToken: String) -> URLRequest {
        var request = request(config, config.url.appendingPathComponent("functions/v1/delete-account"), body: ["confirm": "delete"])
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        return request
    }

    /// Ends this device's session on the server.
    public static func signOut(_ config: CloudConfig, accessToken: String) -> URLRequest {
        var request = request(config, config.authURL("logout", query: "scope=local"), body: [:])
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        return request
    }

    /// Trimmed and lowercased, as Supabase stores it.
    public static func normalized(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// A light check before sending: one @, something on each side, a dot in the domain.
    public static func looksLikeEmail(_ email: String) -> Bool {
        let parts = normalized(email).split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[0].contains(" ") else { return false }
        let domain = parts[1]
        guard !domain.contains(" "), let dot = domain.lastIndex(of: "."),
              dot != domain.startIndex, domain.index(after: dot) != domain.endIndex
        else { return false }
        return true
    }

    private static func request(_ config: CloudConfig, _ url: URL, body: JSONValue) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        request.httpBody = try? body.data()
        return request
    }
}

/// What is left of Jot's daily allowance, as the server reports it with each answer.
public struct JotAllowance: Sendable, Equatable {
    public var plan: String
    public var limit: Int
    public var remaining: Int
    /// The server's daily limit is switched off: nothing runs out.
    public var isUnlimited: Bool { plan == "unlimited" }
    /// When it starts again (00:00 UTC).
    public var resetsAt: Date?

    public init(plan: String, limit: Int, remaining: Int, resetsAt: Date?) {
        self.plan = plan
        self.limit = limit
        self.remaining = remaining
        self.resetsAt = resetsAt
    }

    /// From the answer's `X-Jot-*` headers. Header names are matched without regard to case.
    public init?(headers: [String: String]) {
        let lower = Dictionary(headers.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { first, _ in first })
        guard let limit = lower["x-jot-limit"].flatMap(Int.init),
              let remaining = lower["x-jot-remaining"].flatMap(Int.init)
        else { return nil }
        let resets = lower["x-jot-resets"].flatMap { value -> Date? in
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter.date(from: value) ?? ISO8601DateFormatter().date(from: value)
        }
        self.init(plan: lower["x-jot-plan"] ?? "free", limit: limit, remaining: remaining, resetsAt: resets)
    }

    /// From `my_jot_allowance()`'s answer: one row with plan_id, daily_limit and remaining.
    /// It starts again at the next 00:00 UTC after `now`.
    public init?(rpcResponse data: Data, now: Date = .now) {
        guard let row = (try? JSONValue(data: data))?.arrayValue?.first,
              let limit = row["daily_limit"]?.intValue,
              let remaining = row["remaining"]?.intValue
        else { return nil }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let resets = utc.date(byAdding: .day, value: 1, to: utc.startOfDay(for: now))
        self.init(plan: row["plan_id"]?.stringValue ?? "free", limit: limit, remaining: remaining, resetsAt: resets)
    }

    /// Asks the server for the caller's allowance today.
    public static func request(_ config: CloudConfig, accessToken: String) -> URLRequest {
        var request = URLRequest(url: config.url.appendingPathComponent("rest/v1/rpc/my_jot_allowance"), timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = Data("{}".utf8)
        return request
    }

    /// How much of today's allowance is used, from 0 to 1.
    public var fractionUsed: Double {
        guard limit > 0 else { return 1 }
        return min(max(Double(limit - remaining) / Double(limit), 0), 1)
    }
}

/// A person's picture at Google or GitHub. The address comes in the sign-in answer, in a field its
/// owner can write, so only those two services' own servers are ever asked for one.
public enum ProfilePicture {
    /// As large as the app ever shows it, in pixels.
    public static let side = 256

    public static func url(_ text: String?) -> URL? {
        guard let text, var parts = URLComponents(string: text), parts.scheme == "https",
              parts.port == nil, parts.user == nil, let host = parts.host?.lowercased()
        else { return nil }
        if host == "avatars.githubusercontent.com" {
            parts.queryItems = (parts.queryItems ?? []).filter { $0.name != "s" } + [URLQueryItem(name: "s", value: "\(side)")]
            return parts.url
        }
        guard host.hasSuffix(".googleusercontent.com") else { return nil }
        // Google says the size at the end of the address ("…=s96-c"), too small for Account.
        if let size = parts.path.range(of: #"=s\d+(-c)?$"#, options: .regularExpression) {
            parts.path.replaceSubrange(size, with: "=s\(side)-c")
        }
        return parts.url
    }
}

/// The account's profile on the server; the app reads and writes its name, so it's the same
/// on every device.
public enum CloudProfile {
    /// The longest name the server keeps.
    public static let nameLimit = 80

    public static func fetch(_ config: CloudConfig, accessToken: String, userID: String) -> URLRequest {
        var components = URLComponents(url: config.url.appendingPathComponent("rest/v1/profiles"), resolvingAgainstBaseURL: false)!
        components.percentEncodedQuery = "select=display_name&id=eq.\(userID.lowercased())"
        var request = URLRequest(url: components.url!, timeoutInterval: 20)
        request.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        return request
    }

    public static func setName(_ name: String, _ config: CloudConfig, accessToken: String, userID: String) -> URLRequest {
        var request = fetch(config, accessToken: accessToken, userID: userID)
        var components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
        components.percentEncodedQuery = "id=eq.\(userID.lowercased())"
        request.url = components.url
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        let body: JSONValue = ["display_name": .string(cleaned(name))]
        request.httpBody = try? body.data()
        return request
    }

    /// The name in `fetch`'s answer; `nil` if there's none.
    public static func name(from data: Data) -> String? {
        guard let name = (try? JSONValue(data: data))?.arrayValue?.first?["display_name"]?.stringValue else { return nil }
        let clean = cleaned(name)
        return clean.isEmpty ? nil : clean
    }

    public static func cleaned(_ name: String) -> String {
        String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(nameLimit))
    }
}
