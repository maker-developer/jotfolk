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

    @Test func readsAGitHubSession() throws {
        let body = """
        {"access_token":"t","expires_in":3600,"refresh_token":"r","user":{"id":"u-3","email":"dev@example.com",
         "app_metadata":{"provider":"github","providers":["github"]},
         "user_metadata":{"user_name":"devcat","full_name":"  "}}}
        """
        let session = try #require(CloudSession(authResponse: Data(body.utf8)))
        #expect(session.provider == "github")
        #expect(session.displayName == "devcat")
        #expect(!session.isGuest)
    }

    @Test func keepsWhatARefreshLeavesOut() {
        let old = CloudSession(accessToken: "a", refreshToken: "r", expiresAt: .distantPast, userID: "u", email: "ana@example.com",
                               isGuest: false, provider: "google", displayName: "Ana")
        let fresh = CloudSession(accessToken: "b", refreshToken: "s", expiresAt: .distantFuture, userID: "u", email: nil, isGuest: false)
        let next = old.renewed(by: fresh)
        #expect(next.accessToken == "b" && next.refreshToken == "s")
        #expect(next.provider == "google" && next.displayName == "Ana" && next.email == "ana@example.com")
    }

    @Test func howThePersonSignedInOutlivesARenewal() {
        // Made with an email, back with Google: the server keeps saying "email".
        let old = CloudSession(accessToken: "a", refreshToken: "r", expiresAt: .distantPast, userID: "u", email: "ana@example.com",
                               isGuest: false, provider: "google", pictureURL: URL(string: "https://lh3.googleusercontent.com/a/x=s256-c"))
        let fresh = CloudSession(accessToken: "b", refreshToken: "s", expiresAt: .distantFuture, userID: "u", email: "ana@example.com", isGuest: false, provider: "email")
        let next = old.renewed(by: fresh)
        #expect(next.provider == "google" && next.pictureURL == old.pictureURL)
    }

    @Test func readsThePictureOfGoogleAndGitHub() throws {
        func picture(_ metadata: String) throws -> String? {
            let body = #"{"access_token":"t","expires_in":3600,"refresh_token":"r","user":{"id":"u","email":"a@b.co","user_metadata":\#(metadata)}}"#
            return try #require(CloudSession(authResponse: Data(body.utf8))).pictureURL?.absoluteString
        }
        #expect(try picture(#"{"avatar_url":"https://lh3.googleusercontent.com/a/ACg8oc=s96-c"}"#) == "https://lh3.googleusercontent.com/a/ACg8oc=s256-c")
        #expect(try picture(#"{"picture":"https://lh3.googleusercontent.com/a/ACg8oc"}"#) == "https://lh3.googleusercontent.com/a/ACg8oc")
        #expect(try picture(#"{"avatar_url":"https://avatars.githubusercontent.com/u/7?v=4"}"#) == "https://avatars.githubusercontent.com/u/7?v=4&s=256")
        #expect(try picture(#"{"avatar_url":"  "}"#) == nil)
        #expect(try picture("{}") == nil)
    }

    @Test func asksOnlyThoseTwoForAPicture() {
        for address in ["http://avatars.githubusercontent.com/u/7", "https://example.com/me.jpg", "https://googleusercontent.com.example.com/a",
                        "https://evilgoogleusercontent.com/a", "https://avatars.githubusercontent.com:8443/u/7", "https://a@lh3.googleusercontent.com/a",
                        "file:///etc/hosts", ""] {
            #expect(ProfilePicture.url(address) == nil, "\(address)")
        }
        #expect(ProfilePicture.url(nil) == nil)
    }

    @Test func readsSessionsSavedByOlderVersions() throws {
        let saved = #"{"accessToken":"a","refreshToken":"r","expiresAt":0,"userID":"u","email":"ana@example.com","isGuest":false}"#
        let session = try JSONDecoder().decode(CloudSession.self, from: Data(saved.utf8))
        #expect(session.provider == nil && session.displayName == nil && session.pictureURL == nil)
    }

    @Test func buildsTheOAuthRequests() throws {
        let url = CloudAuth.authorizeURL(config, provider: .google, codeChallenge: "abc_-")
        let items = Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(url.path == "/auth/v1/authorize")
        #expect(items["provider"] == "google")
        #expect(items["redirect_to"] == "jotfolk://auth-callback")
        #expect(items["code_challenge"] == "abc_-")
        #expect(items["code_challenge_method"] == "s256")
        #expect(items["prompt"] == "select_account")
        let github = CloudAuth.authorizeURL(config, provider: .github, codeChallenge: "x")
        #expect(github.query?.contains("prompt") == false)

        let exchange = CloudAuth.exchangeCode(config, code: "c1", verifier: "v1")
        #expect(exchange.url?.absoluteString == "https://xpwcibtudsdzpactqxzl.supabase.co/auth/v1/token?grant_type=pkce")
        let body = try JSONValue(data: try #require(exchange.httpBody))
        #expect(body["auth_code"]?.stringValue == "c1")
        #expect(body["code_verifier"]?.stringValue == "v1")
    }

    @Test func readsTheSignInCallback() {
        #expect(CloudAuth.callbackCode(URL(string: "jotfolk://auth-callback?code=abc")!) == .success("abc"))
        #expect(CloudAuth.callbackCode(URL(string: "jotfolk://auth-callback#error=access_denied&error_description=The+user+denied")!)
                == .failure(.providerRefused("The user denied")))
        #expect(CloudAuth.callbackCode(URL(string: "jotfolk://auth-callback?error=server_error")!) == .failure(.providerRefused("server_error")))
        #expect(CloudAuth.callbackCode(URL(string: "https://evil.example/?code=abc")!) == .failure(.providerRefused("Unexpected address.")))
    }

    @Test func asksToDeleteTheAccount() throws {
        let request = CloudAuth.deleteAccount(config, accessToken: "tok")
        #expect(request.url?.absoluteString == "https://xpwcibtudsdzpactqxzl.supabase.co/functions/v1/delete-account")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
        let body = try JSONValue(data: try #require(request.httpBody))
        #expect(body["confirm"]?.stringValue == "delete")
    }

    @Test func encodesBase64URL() {
        #expect(CloudAuth.base64URL(Data([0xfb, 0xff, 0xfe])) == "-__-")
        #expect(CloudAuth.base64URL(Data("a".utf8)) == "YQ")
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

    @Test func profileNameRoundTrip() throws {
        let id = "6A0F0C1E-0000-4000-8000-000000000101"
        let fetch = CloudProfile.fetch(.jotfolk, accessToken: "tok", userID: id)
        #expect(fetch.url?.absoluteString == "https://xpwcibtudsdzpactqxzl.supabase.co/rest/v1/profiles?select=display_name&id=eq.6a0f0c1e-0000-4000-8000-000000000101")
        let save = CloudProfile.setName("  Roberto  ", .jotfolk, accessToken: "tok", userID: id)
        #expect(save.httpMethod == "PATCH")
        #expect(save.url?.query == "id=eq.6a0f0c1e-0000-4000-8000-000000000101")
        #expect(try JSONValue(data: try #require(save.httpBody))["display_name"] == "Roberto")
        #expect(CloudProfile.name(from: Data(#"[{"display_name":"Ana"}]"#.utf8)) == "Ana")
        #expect(CloudProfile.name(from: Data(#"[{"display_name":null}]"#.utf8)) == nil)
        #expect(CloudProfile.name(from: Data("[]".utf8)) == nil)
    }
}
