import SwiftUI
import AuthenticationServices
import JotfolkCore
import JotfolkDesign

/// The way into Jotfolk: an account is required. Google or GitHub in the system's sign-in
/// sheet, or an email and the code sent to it. No passwords. Shown instead of the whole app
/// while nobody is signed in on this device.
///
/// The sign-in sheet is private (it shares no cookies with Safari), so each time it asks which
/// account: signing out and in with another Google or GitHub account never lands in the last
/// one by surprise.
struct SignInScreen: View {
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var email = ""
    @State private var code = ""
    @State private var step = Step.email
    @State private var isWorking = false
    @State private var error: String?
    @State private var resendAvailableAt: Date?
    /// The provider whose sheet is open, for its button's spinner.
    @State private var signingInWith: OAuthProvider?
    @FocusState private var focus: Field?

    private enum Step { case email, code }
    private enum Field { case email, code }

    private var account: CloudAccount { CloudAccount.shared }
    private var codeLength: Int { account.config.emailCodeLength }
    private var maxDigits: Int { CloudConfig.emailCodeDigits.upperBound }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                header
                switch step {
                case .email: emailStep
                case .code: codeStep
                }
                if let error {
                    Text(error)
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.overdue)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, Theme.Space.xl)
            .padding(.top, Theme.Space.xxxl)
            .padding(.bottom, Theme.Space.xxl)
            .frame(maxWidth: 440, alignment: .leading)
            .frame(maxWidth: .infinity)
            .animation(Theme.Motion.standard, value: step)
            .animation(Theme.Motion.quick, value: error)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.page)
        .tint(Theme.accent)
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            // A desk with its lamp on to come in; then the code's letter, flying off.
            Group {
                if step == .email {
                    InkSceneDrawIn(scene: .welcome, width: 220, accent: .glow)
                } else {
                    InkSceneDrawIn(scene: .letter, width: 220)
                        .transition(.asymmetric(
                            insertion: .offset(x: -60).combined(with: .opacity),
                            removal: .opacity
                        ))
                        .phaseAnimator([0.0, 1.0]) { content, phase in
                            content.offset(y: phase * -5).rotationEffect(.degrees(phase * 1.5))
                        } animation: { _ in .easeInOut(duration: 1.6) }
                }
            }
            .padding(.leading, -Theme.Space.l)
            .padding(.bottom, Theme.Space.s)
            Text(step == .email ? "Welcome to Jotfolk" : "Check your email")
                .jfText(.heading1)
                .foregroundStyle(Theme.ink)
            Group {
                if step == .email {
                    Text("Sign in to start. No password needed.")
                } else {
                    Text("We sent a code to \(CloudAuth.normalized(email)).")
                }
            }
            .font(.jfBody)
            .foregroundStyle(Theme.graphite)
        }
    }

    private var emailStep: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            providerButton(.google, title: "Continue with Google")
            providerButton(.github, title: "Continue with GitHub")
            HStack(spacing: Theme.Space.m) {
                Rectangle().fill(Theme.line).frame(height: 1)
                Text("or").font(.jfLabel).foregroundStyle(Theme.graphite)
                Rectangle().fill(Theme.line).frame(height: 1)
            }
            .padding(.vertical, Theme.Space.xs)
            TextField("you@example.com", text: $email)
                .textFieldStyle(.plain)
                .font(.jfBody)
                .focused($focus, equals: .email)
                .autocorrectionDisabled()
                #if os(iOS)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                #endif
                .submitLabel(.continue)
                .onSubmit(sendCode)
                .padding(Theme.Space.m)
                .jfCard(radius: Theme.Radius.control)
            primaryButton("Send Code", enabled: CloudAuth.looksLikeEmail(email), action: sendCode)
        }
    }

    /// Google or GitHub: a quiet button, so the accent stays on the email's Send Code.
    private func providerButton(_ provider: OAuthProvider, title: LocalizedStringKey) -> some View {
        Button { signIn(with: provider) } label: {
            ZStack {
                Text(title).opacity(signingInWith == provider ? 0 : 1)
                if signingInWith == provider { ProgressView() }
            }
            .font(.jfBody.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Space.m)
            .background(Theme.card, in: .capsule)
            .overlay(Capsule().strokeBorder(Theme.line))
            .contentShape(.capsule)
        }
        .buttonStyle(.pressable)
        .disabled(isWorking)
    }

    private var codeStep: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            TextField(text: $code) {
                Text(verbatim: String("1234567890".prefix(codeLength)))
            }
            .textFieldStyle(.plain)
            .font(.system(.title2, design: .monospaced, weight: .medium))
            .tracking(codeLength > 6 ? 4 : 6)
            .focused($focus, equals: .code)
            #if os(iOS)
            .textContentType(.oneTimeCode)
            .keyboardType(.numberPad)
            #endif
            .onSubmit(verify)
            .onChange(of: code) {
                let digits = String(code.filter(\.isNumber).prefix(maxDigits))
                if digits != code { code = digits }
                if digits.count == codeLength { verify() }
            }
            .padding(Theme.Space.m)
            .jfCard(radius: Theme.Radius.control)
            primaryButton("Sign In", enabled: CloudConfig.emailCodeDigits.contains(code.count), action: verify)
            HStack(spacing: Theme.Space.l) {
                Button("Use Another Email") {
                    step = .email
                    code = ""
                    error = nil
                    focus = .email
                }
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let wait = Int((resendAvailableAt ?? .distantPast).timeIntervalSince(context.date).rounded(.up))
                    Button(wait > 0 ? String(localized: "Send Again in \(wait) s") : String(localized: "Send Again")) {
                        sendCode()
                    }
                    .disabled(wait > 0 || isWorking)
                    .monospacedDigit()
                }
            }
            .font(.jfSecondary)
            .buttonStyle(.pressable)
            .foregroundStyle(Theme.accent)
        }
    }

    private func primaryButton(_ title: LocalizedStringKey, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Text(title).opacity(isWorking ? 0 : 1)
                if isWorking { ProgressView().tint(Theme.onAccent) }
            }
            .font(.jfBody.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Space.m)
            .foregroundStyle(Theme.onAccent)
            .background(Theme.accent.opacity(enabled ? 1 : 0.4), in: .capsule)
        }
        .buttonStyle(.pressable)
        .disabled(!enabled || isWorking)
    }

    private func sendCode() {
        guard CloudAuth.looksLikeEmail(email), !isWorking else { return }
        run {
            try await account.sendCode(to: email)
            step = .code
            code = ""
            resendAvailableAt = .now.addingTimeInterval(60)
            focus = .code
        }
    }

    private func signIn(with provider: OAuthProvider) {
        guard !isWorking else { return }
        focus = nil
        signingInWith = provider
        run {
            defer { signingInWith = nil }
            try await account.signIn(with: provider) { url in
                try await webAuthenticationSession.authenticate(
                    using: url,
                    callback: .customScheme(CloudConfig.signInScheme),
                    preferredBrowserSession: .ephemeral,
                    additionalHeaderFields: [:]
                )
            }
        }
    }

    private func verify() {
        guard CloudConfig.emailCodeDigits.contains(code.count), !isWorking else { return }
        run {
            try await account.verify(email: email, code: code)
        }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        isWorking = true
        error = nil
        Task {
            do {
                try await work()
            } catch let failure as ASWebAuthenticationSessionError where failure.code == .canceledLogin {
                // The person closed the sheet: nothing to say.
            } catch let failure as CloudFailure {
                error = failure.localizedDescription
                if failure == .wrongCode { code = "" }
            } catch let urlError as URLError where urlError.code == .notConnectedToInternet {
                error = String(localized: "You're offline. Connect to the internet and try again.")
            } catch {
                self.error = error.localizedDescription
            }
            isWorking = false
        }
    }
}
