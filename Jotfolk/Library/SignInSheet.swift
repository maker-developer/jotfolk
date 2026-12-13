import SwiftUI
import JotfolkCore
import JotfolkDesign

/// Signing in with an email: the person types their address, gets a 6-digit code by email and
/// types it here. No passwords, no links to leave the app for.
struct SignInSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var code = ""
    @State private var step = Step.email
    @State private var isWorking = false
    @State private var error: String?
    @State private var resendAvailableAt: Date?
    @State private var didSignIn = false
    @FocusState private var focus: Field?

    private enum Step { case email, code }
    private enum Field { case email, code }

    private var account: CloudAccount { CloudAccount.shared }

    var body: some View {
        NavigationStack {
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
                .padding(.top, Theme.Space.l)
                .frame(maxWidth: 480, alignment: .leading)
                .frame(maxWidth: .infinity)
                .animation(Theme.Motion.standard, value: step)
                .animation(Theme.Motion.quick, value: error)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.page)
            .navigationTitle("Sign In")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear { focus = .email }
            .sensoryFeedback(.success, trigger: didSignIn)
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 420)
        #endif
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(step == .email ? "Sign in with your email" : "Check your email")
                .jfText(.heading2)
                .foregroundStyle(Theme.ink)
            Group {
                if step == .email {
                    Text("We'll send you a 6-digit code. No password needed.")
                } else {
                    Text("We sent a 6-digit code to \(CloudAuth.normalized(email)).")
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
            Text("Signing in gives Jot a larger daily allowance, and later keeps your pages in sync. Your pages stay on this device either way.")
                .font(.jfLabel)
                .foregroundStyle(Theme.graphite)
        }
    }

    private var codeStep: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            TextField("123456", text: $code)
                .textFieldStyle(.plain)
                .font(.system(.title2, design: .monospaced, weight: .medium))
                .tracking(6)
                .focused($focus, equals: .code)
                #if os(iOS)
                .textContentType(.oneTimeCode)
                .keyboardType(.numberPad)
                #endif
                .onChange(of: code) {
                    let digits = String(code.filter(\.isNumber).prefix(6))
                    if digits != code { code = digits }
                    if digits.count == 6 { verify() }
                }
                .padding(Theme.Space.m)
                .jfCard(radius: Theme.Radius.control)
            primaryButton("Sign In", enabled: code.count == 6, action: verify)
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
        guard code.count == 6, !isWorking else { return }
        run {
            try await account.verify(email: email, code: code)
            didSignIn = true
            try? await Task.sleep(for: .milliseconds(350))
            dismiss()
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
