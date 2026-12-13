import SwiftUI
import JotfolkCore
import JotfolkDesign

/// The way into Jotfolk: an account is required. The person types their email, gets a code by
/// email and types it here. No passwords, no links to leave the app for. Shown instead of the
/// whole app while nobody is signed in on this device.
struct SignInScreen: View {
    @State private var email = ""
    @State private var code = ""
    @State private var step = Step.email
    @State private var isWorking = false
    @State private var error: String?
    @State private var resendAvailableAt: Date?
    @FocusState private var focus: Field?

    private enum Step { case email, code }
    private enum Field { case email, code }

    private var account: CloudAccount { CloudAccount.shared }
    private var codeLength: Int { account.config.emailCodeLength }
    private var maxDigits: Int { CloudConfig.emailCodeDigits.upperBound }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                JotCat(mood: catMood, size: 72)
                    .frame(maxWidth: .infinity, alignment: .leading)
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
            .padding(.top, Theme.Space.xxxl * 2)
            .padding(.bottom, Theme.Space.xxl)
            .frame(maxWidth: 440, alignment: .leading)
            .frame(maxWidth: .infinity)
            .animation(Theme.Motion.standard, value: step)
            .animation(Theme.Motion.quick, value: error)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            Text("Your pages are saved on this device. Your account lets Jot help you, and soon keeps your pages in sync across iPhone, iPad and Mac.")
                .font(.jfLabel)
                .foregroundStyle(Theme.graphite)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
                .padding(.horizontal, Theme.Space.xl)
                .padding(.bottom, Theme.Space.l)
                .frame(maxWidth: .infinity)
        }
        .background(Theme.page)
        .tint(Theme.accent)
        .onAppear { focus = .email }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
    }

    private var catMood: JotCat.Mood {
        if isWorking { return .thinking }
        if error != nil { return .sad }
        return step == .code ? .reading : .idle
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(step == .email ? "Welcome to Jotfolk" : "Check your email")
                .jfText(.heading1)
                .foregroundStyle(Theme.ink)
            Group {
                if step == .email {
                    Text("Sign in with your email. We'll send you a code; no password needed.")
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
