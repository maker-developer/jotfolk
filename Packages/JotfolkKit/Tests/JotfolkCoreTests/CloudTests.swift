import Foundation
import Testing
@testable import JotfolkCore

@Suite("Cloud sign-in and Jot's allowance")
struct CloudTests {
    private let config = CloudConfig.jotfolk

    @Test func readsAGuestSession() throws {
        let body = """
        {"access_token":"a.b.c","token_type":"bearer","expires_in":3600,"expires_at":1800000000,
         "refresh_token":"r1","user":{"id":"u-1","email":"","is_anonymous":true}}
        """
        let session = try #require(CloudSession(authResponse: Data(body.utf8)))
        #expect(session.accessToken == "a.b.c")
        #expect(session.refreshToken == "r1")
        #expect(session.userID == "u-1")
        #expect(session.email == nil)
        #expect(session.isGuest)
        #expect(session.expiresAt == Date(timeIntervalSince1970: 1_800_000_000))
    }

    @Test func readsAPersonsSessionWithoutExpiresAt() throws {
        let now = Date(timeIntervalSince1970: 1_000)
        let body = """
        {"access_token":"t","expires_in":600,"refresh_token":"r","user":{"id":"u-2","email":"ana@example.com"}}
        """
        let session = try #require(CloudSession(authResponse: Data(body.utf8), now: now))
        #expect(session.email == "ana@example.com")
        #expect(!session.isGuest)
        #expect(session.expiresAt == now.addingTimeInterval(600))
    }

    @Test func rejectsAnAnswerWithoutTokens() {
        #expect(CloudSession(authResponse: Data(#"{"user":{"id":"x"}}"#.utf8)) == nil)
        #expect(CloudSession(authResponse: Data("not json".utf8)) == nil)
    }

    @Test func refreshesAMinuteBeforeExpiry() {
        let now = Date(timeIntervalSince1970: 10_000)
        var session = CloudSession(accessToken: "a", refreshToken: "r", expiresAt: now.addingTimeInterval(120), userID: "u", email: nil, isGuest: true)
        #expect(!session.needsRefresh(now: now))
        session.expiresAt = now.addingTimeInterval(59)
        #expect(session.needsRefresh(now: now))
        session.expiresAt = now.addingTimeInterval(-5)
        #expect(session.needsRefresh(now: now))
    }

    @Test func buildsTheAuthRequests() throws {
        let send = CloudAuth.sendCode(config, email: "  Ana@Example.COM ")
        #expect(send.url?.absoluteString == "https://xpwcibtudsdzpactqxzl.supabase.co/auth/v1/otp")
        #expect(send.httpMethod == "POST")
        #expect(send.value(forHTTPHeaderField: "apikey") == config.publishableKey)
        let sendBody = try JSONValue(data: try #require(send.httpBody))
        #expect(sendBody["email"]?.stringValue == "ana@example.com")
        #expect(sendBody["create_user"]?.boolValue == true)

        let verify = CloudAuth.verifyCode(config, email: "ana@example.com", code: "123 456")
        let verifyBody = try JSONValue(data: try #require(verify.httpBody))
        #expect(verifyBody["token"]?.stringValue == "123456")
        #expect(verifyBody["type"]?.stringValue == "email")

        let refresh = CloudAuth.refresh(config, refreshToken: "r9")
        #expect(refresh.url?.absoluteString == "https://xpwcibtudsdzpactqxzl.supabase.co/auth/v1/token?grant_type=refresh_token")

        let out = CloudAuth.signOut(config, accessToken: "tok")
        #expect(out.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
        #expect(out.url?.query == "scope=local")

        #expect(CloudAuth.signUpGuest(config).url?.path == "/auth/v1/signup")
        #expect(config.jotEndpoint.absoluteString == "https://xpwcibtudsdzpactqxzl.supabase.co/functions/v1/jot")
    }

    @Test func sendsCodesOfTheProjectsLength() throws {
        // The project's Email OTP Length is 8; the app takes any length Supabase allows.
        #expect(config.emailCodeLength == 8)
        #expect(CloudConfig.emailCodeDigits.contains(config.emailCodeLength))
        let verify = CloudAuth.verifyCode(config, email: "ana@example.com", code: "1234 5678")
        let body = try JSONValue(data: try #require(verify.httpBody))
        #expect(body["token"]?.stringValue == "12345678")
    }

    @Test func checksEmailsLightly() {
        #expect(CloudAuth.looksLikeEmail("ana@example.com"))
        #expect(CloudAuth.looksLikeEmail(" Ana.Perez+jot@mail.example.es "))
        #expect(!CloudAuth.looksLikeEmail("ana@example"))
        #expect(!CloudAuth.looksLikeEmail("ana.example.com"))
        #expect(!CloudAuth.looksLikeEmail("@example.com"))
        #expect(!CloudAuth.looksLikeEmail("ana@.com"))
        #expect(!CloudAuth.looksLikeEmail("ana@example."))
        #expect(!CloudAuth.looksLikeEmail("an a@example.com"))
    }

    @Test func readsAuthErrors() {
        func failure(_ status: Int, _ json: String) -> CloudFailure {
            CloudFailure.from(status: status, data: Data(json.utf8))
        }
        #expect(failure(403, #"{"code":403,"error_code":"otp_expired","msg":"Token has expired or is invalid"}"#) == .wrongCode)
        #expect(failure(429, #"{"code":429,"error_code":"over_email_send_rate_limit","msg":"email rate limit exceeded"}"#) == .tooManyTries)
        #expect(failure(400, #"{"error_code":"email_address_invalid","msg":"Email address is invalid"}"#) == .invalidEmail)
        #expect(failure(400, #"{"error_code":"email_address_not_authorized","msg":"Email address not authorized"}"#) == .emailNotAllowed)
        #expect(failure(400, #"{"error_code":"refresh_token_not_found","msg":"Invalid Refresh Token"}"#) == .sessionEnded)
        #expect(failure(400, #"{"error":"invalid_grant","error_description":"Invalid Refresh Token: Already Used"}"#) == .sessionEnded)
        #expect(failure(422, #"{"error_code":"anonymous_provider_disabled","msg":"Anonymous sign-ins are disabled"}"#) == .guestsOff)
        #expect(failure(429, "") == .tooManyTries)
        #expect(failure(500, #"{"msg":"Database error"}"#) == .server("Database error"))
    }

    @Test func readsTheAllowanceHeaders() throws {
        let allowance = try #require(JotAllowance(headers: [
            "X-Jot-Plan": "guest",
            "x-jot-limit": "100000",
            "X-JOT-REMAINING": "25000",
            "X-Jot-Resets": "2026-12-14T00:00:00.000Z",
        ]))
        #expect(allowance.plan == "guest")
        #expect(allowance.limit == 100_000)
        #expect(allowance.remaining == 25_000)
        #expect(allowance.fractionUsed == 0.75)
        #expect(allowance.resetsAt == Date(timeIntervalSince1970: 1_797_206_400))
        #expect(JotAllowance(headers: ["X-Jot-Limit": "10"]) == nil)
    }

    @Test func readsTheAllowanceFromTheServer() throws {
        let now = Date(timeIntervalSince1970: 1_797_190_000) // 2026-12-13, 19:26 UTC
        let body = #"[{"plan_id":"free","daily_limit":300000,"used":1000,"remaining":299000}]"#
        let allowance = try #require(JotAllowance(rpcResponse: Data(body.utf8), now: now))
        #expect(allowance.plan == "free")
        #expect(allowance.remaining == 299_000)
        #expect(allowance.resetsAt == Date(timeIntervalSince1970: 1_797_206_400))
        #expect(JotAllowance(rpcResponse: Data("[]".utf8)) == nil)

        let request = JotAllowance.request(config, accessToken: "tok")
        #expect(request.url?.absoluteString == "https://xpwcibtudsdzpactqxzl.supabase.co/rest/v1/rpc/my_jot_allowance")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
    }
}
