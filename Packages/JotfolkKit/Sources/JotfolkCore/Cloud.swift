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

    public init(accessToken: String, refreshToken: String, expiresAt: Date, userID: String, email: String?, isGuest: Bool) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.userID = userID
        self.email = email
        self.isGuest = isGuest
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
        self.init(
            accessToken: access,
            refreshToken: refresh,
            expiresAt: expiry,
            userID: id,
            email: email,
            isGuest: user["is_anonymous"]?.boolValue ?? (email == nil)
        )
    }

    /// True when the token is about to run out (within a minute) and should be renewed first.
    public func needsRefresh(now: Date = .now) -> Bool {
        expiresAt.timeIntervalSince(now) < 60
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
    /// The server doesn't allow guest sessions.
    case guestsOff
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
        case "anonymous_provider_disabled":
            return .guestsOff
        case "invalid_grant":
            return message.localizedCaseInsensitiveContains("refresh token") ? .sessionEnded : .server(message)
        default:
            if status == 429 { return .tooManyTries }
            return .server(message)
        }
    }
}

/// The requests to Supabase Auth that Jotfolk uses.
public enum CloudAuth {
    /// A new guest session (an anonymous user).
    public static func signUpGuest(_ config: CloudConfig) -> URLRequest {
        request(config, config.authURL("signup"), body: ["data": [:]])
    }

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
