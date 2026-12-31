import SwiftUI
import AuthenticationServices
import JotfolkCore
import JotfolkDesign

/// The way into Jotfolk: an account is required. Google or GitHub in the system's sign-in
/// sheet, or an email and the code sent to it. No passwords. Shown instead of the whole app
/// while nobody is signed in on this device.
///
/// A blank page where Jot, the cursor, is writing what it's for. One thing at a time: the ways in
/// at the foot; the email on a page of its own, and then its code.
///
/// The sign-in sheet is private (it shares no cookies with Safari), so each time it asks which
/// account: signing out and in with another Google or GitHub account never lands in the last
/// one by surprise.
struct SignInScreen: View {
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var email = ""
    @State private var code = ""
    @State private var step = Step.ways
    @State private var isWorking = false
    @State private var error: String?
    @State private var refusals = 0
    @State private var resendAvailableAt: Date?
    /// The provider whose sheet is open, for its button's spinner.
    @State private var signingInWith: OAuthProvider?
    @FocusState private var focus: Step?
    @Namespace private var jot

    private enum Step: Int { case ways, email, code }

    private var account: CloudAccount { CloudAccount.shared }
    private var codeLength: Int { account.config.emailCodeLength }
    private var maxDigits: Int { CloudConfig.emailCodeDigits.upperBound }

    var body: some View {
        ZStack {
            switch step {
            case .ways: ways.transition(turn(to: -1))
            case .email: emailPage.transition(turn(to: 1))
            case .code: codePage.transition(turn(to: 1))
            }
        }
        .frame(maxWidth: 440)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topLeading) { back }
        .background(Theme.page)
        .tint(Theme.accent)
        .animation(Theme.Motion.gentle, value: step)
        .animation(Theme.Motion.quick, value: error)
        .jfFeedback(.jfError, trigger: refusals)
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
        #if DEBUG
        .onAppear(perform: openForScreenshots)
        #endif
    }

    /// Each step comes from its own side and leaves by it.
    private func turn(to side: CGFloat) -> AnyTransition {
        AnyTransition.offset(x: 36 * side).combined(with: .opacity).jfMotion()
    }

    @ViewBuilder
    private var back: some View {
        if step != .ways {
            Button { go(to: step == .code ? .email : .ways) } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: Theme.Size.title, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel(Text("Back"))
            .padding(.horizontal, Theme.Space.l)
            .padding(.top, Theme.Space.s)
            .disabled(isWorking)
            .transition(.opacity)
        }
    }

    // MARK: - The ways in

    private var ways: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: Theme.Space.xxl)
            WrittenGreeting(jot: jot)
            Spacer(minLength: Theme.Space.xxl)
            Spacer(minLength: 0)
            VStack(spacing: Theme.Space.m) {
                providerButton(.google, title: "Continue with Google")
                providerButton(.github, title: "Continue with GitHub")
                Button { go(to: .email) } label: {
                    Text("Use an email")
                        .font(.jfBody)
                        .foregroundStyle(Theme.graphite)
                        .frame(maxWidth: .infinity, minHeight: Theme.Control.touch)
                        .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .disabled(isWorking)
                failure
            }
        }
        .padding(.horizontal, Theme.Space.xl)
        .padding(.bottom, Theme.Space.l)
    }

    private func providerButton(_ provider: OAuthProvider, title: LocalizedStringKey) -> some View {
        Button { signIn(with: provider) } label: {
            HStack(spacing: Theme.Space.row) {
                ZStack {
                    ProviderMark(provider: provider.rawValue, size: 19).opacity(signingInWith == provider ? 0 : 1)
                    if signingInWith == provider { ProgressView().controlSize(.small) }
                }
                Text(title)
            }
            .font(.jfBody.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Theme.card, in: .capsule)
            .overlay(Capsule().strokeBorder(Theme.line))
            .contentShape(.capsule)
        }
        .buttonStyle(.pressable)
        .disabled(isWorking)
        .opacity(isWorking && signingInWith != provider ? 0.5 : 1)
        .animation(Theme.Motion.quick, value: signingInWith)
    }

    // MARK: - The email

    private var emailPage: some View {
        page(title: Text("What's your email?"), line: Text("I'll send you a code. No passwords.")) {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                TextField("you@example.com", text: $email)
                    .textFieldStyle(.plain)
                    .font(.jfHeading2)
                    .foregroundStyle(Theme.ink)
                    .focused($focus, equals: .email)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    #endif
                    .submitLabel(.continue)
                    .onSubmit(sendCode)
                    .frame(minHeight: Theme.Control.touch)
                Rectangle().fill(focus == .email ? Theme.accent : Theme.line).frame(height: 1)
                    .animation(Theme.Motion.quick, value: focus)
                failure
            }
        } foot: {
            primaryButton("Send Code", enabled: CloudAuth.looksLikeEmail(email), action: sendCode)
        }
    }

    // MARK: - The code

    private var codePage: some View {
        page(title: Text("Write the code"), line: Text("I sent it to \(CloudAuth.normalized(email)).")) {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                ZStack {
                    CodeBoxes(code: code, count: max(codeLength, code.count), isWorking: isWorking)
                        .modifier(Shake(times: CGFloat(refusals)))
                    // The field itself is unseen: the boxes show what's in it.
                    TextField(text: $code) { Text(verbatim: "") }
                        .textFieldStyle(.plain)
                        .foregroundStyle(.clear)
                        .tint(.clear)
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
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .contentShape(.rect)
                        .accessibilityLabel(Text("Code"))
                }
                failure
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let wait = Int((resendAvailableAt ?? .distantPast).timeIntervalSince(context.date).rounded(.up))
                    Button { sendCode() } label: {
                        Text(wait > 0 ? "Send again in \(wait) s" : "Send again")
                            .font(.jfSecondary)
                            .foregroundStyle(wait > 0 ? Theme.graphite : Theme.accent)
                            .monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                            .frame(minHeight: Theme.Control.touch)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .disabled(wait > 0 || isWorking)
                }
            }
        } foot: {
            // A code of another length than expected gets in by hand, and so does one that couldn't be
            // checked (no connection): it's tried again as it is.
            if CloudConfig.emailCodeDigits.contains(code.count), code.count != codeLength || error != nil {
                primaryButton("Sign In", enabled: true, action: verify)
                    .transition(.opacity)
            }
        }
    }

    // MARK: - Pieces

    private func page(title: Text, line: Text, @ViewBuilder content: () -> some View, @ViewBuilder foot: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xxl) {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    AgentCursor(.jot, mood: isWorking ? .thinking : .calm, size: 48)
                        .matchedGeometryEffect(id: "jot", in: jot)
                        .padding(.bottom, Theme.Space.s)
                    title
                        .jfText(.heading1)
                        .foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    line
                        .font(.jfBody)
                        .foregroundStyle(Theme.graphite)
                        .fixedSize(horizontal: false, vertical: true)
                }
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Space.xl)
            .padding(.top, 76)
            .padding(.bottom, Theme.Space.l)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom) {
            foot()
                .padding(.horizontal, Theme.Space.xl)
                .padding(.bottom, Theme.Space.m)
                .animation(Theme.Motion.quick, value: code)
        }
    }

    @ViewBuilder
    private var failure: some View {
        if let error {
            Text(verbatim: error)
                .font(.jfSecondary)
                .foregroundStyle(Theme.overdue)
                .fixedSize(horizontal: false, vertical: true)
                .transition(.opacity)
        }
    }

    private func primaryButton(_ title: LocalizedStringKey, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Text(title).opacity(isWorking ? 0 : 1)
                if isWorking { ProgressView().tint(Theme.onAccent) }
            }
            .font(.jfBody.weight(.semibold))
            .foregroundStyle(enabled ? Theme.onAccent : Theme.graphite)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(enabled ? Theme.accent : Theme.paper, in: .capsule)
        }
        .buttonStyle(.pressable)
        .disabled(!enabled || isWorking)
        .animation(Theme.Motion.quick, value: enabled)
    }

    // MARK: - Work

    private func go(to next: Step) {
        error = nil
        code = ""
        step = next
        focus = next == .ways ? nil : next
    }

    private func sendCode() {
        guard CloudAuth.looksLikeEmail(email), !isWorking else { return }
        run {
            try await account.sendCode(to: email)
            resendAvailableAt = .now.addingTimeInterval(60)
            go(to: .code)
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
                refuse(failure.localizedDescription)
                if failure == .wrongCode { code = "" }
            } catch let urlError as URLError where urlError.code == .notConnectedToInternet {
                refuse(String(localized: "You're offline. Connect to the internet and try again."))
            } catch {
                refuse(error.localizedDescription)
            }
            isWorking = false
        }
    }

    private func refuse(_ words: String) {
        error = words
        withAnimation(reduceMotion ? nil : .linear(duration: 0.4)) { refusals += 1 }
    }

    #if DEBUG
    /// Screenshots, without `-screenshots`: `-signIn email|code|wrong`.
    private func openForScreenshots() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-signIn"), index + 1 < arguments.count else { return }
        email = "lucia@estudio.com"
        switch arguments[index + 1] {
        case "email": go(to: .email)
        case "code":
            resendAvailableAt = .now.addingTimeInterval(42)
            go(to: .code)
            code = "4827"
        case "wrong":
            go(to: .code)
            refuse(CloudFailure.wrongCode.localizedDescription)
        default: break
        }
    }
    #endif
}

/// Google's or GitHub's own mark; nothing for an email.
struct ProviderMark: View {
    let provider: String?
    var size: CGFloat = 14

    var body: some View {
        switch provider {
        case "google": mark("GoogleMark")
        case "github": mark("GitHubMark").foregroundStyle(Theme.ink)
        default: EmptyView()
        }
    }

    private func mark(_ name: String) -> some View {
        Image(name)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

// MARK: - What Jot writes

/// "A place for" and, under it, what Jot writes letter by letter and takes back: notes, the week,
/// projects. It goes round twice and rests on the last. With Reduce Motion it's already written.
private struct WrittenGreeting: View {
    let jot: Namespace.ID
    @State private var written = ""
    @State private var isWriting = false
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 40
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static var things: [String] {
        [String(localized: "your notes"), String(localized: "your week"), String(localized: "your projects"), String(localized: "your ideas")]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("A place for")
                .foregroundStyle(Theme.ink)
            HStack(alignment: .bottom, spacing: 2) {
                Text(verbatim: written.isEmpty ? " " : written)
                    .foregroundStyle(Theme.accent)
                    .lineLimit(1)
                // Where the cursor would be, there's Jot.
                AgentCursor(.jot, mood: isWriting ? .writing : .calm, size: size * 1.05)
                    .matchedGeometryEffect(id: "jot", in: jot)
                    .offset(y: size * 0.34)
            }
        }
        .font(.system(size: min(size, 64), weight: .bold))
        .tracking(-1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("A place for \(Self.things.formatted(.list(type: .and)))"))
        .accessibilityAddTraits(.isHeader)
        .task { await write() }
    }

    private func write() async {
        let things = Self.things
        guard !reduceMotion else {
            written = things[0]
            return
        }
        guard written.isEmpty, (try? await Task.sleep(for: .milliseconds(500))) != nil else { return }
        let last = things.count * 2 - 1
        for turn in 0...last {
            let word = things[turn % things.count]
            isWriting = true
            for (index, letter) in word.enumerated() {
                written.append(letter)
                // A hand's rhythm: never quite even, slower between words.
                let pause = letter == " " ? 120 : 55 + (index * 37 + turn * 13) % 50
                guard (try? await Task.sleep(for: .milliseconds(pause))) != nil else { return }
            }
            isWriting = false
            guard turn < last, (try? await Task.sleep(for: .seconds(1.9))) != nil else { return }
            while !written.isEmpty {
                written.removeLast()
                guard (try? await Task.sleep(for: .milliseconds(28))) != nil else { return }
            }
            guard (try? await Task.sleep(for: .milliseconds(220))) != nil else { return }
        }
    }
}

// MARK: - The code's boxes

/// A box for each digit, the next one waiting with its edge in ink.
private struct CodeBoxes: View {
    let code: String
    let count: Int
    let isWorking: Bool

    var body: some View {
        let digits = Array(code)
        HStack(spacing: count > 6 ? 6 : Theme.Space.s) {
            ForEach(0..<count, id: \.self) { index in
                let digit = index < digits.count ? String(digits[index]) : ""
                Text(verbatim: digit.isEmpty ? " " : digit)
                    .font(.system(.title2, design: .rounded, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .contentTransition(.numericText())
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.control, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                            .strokeBorder(Theme.accent, lineWidth: 1.5)
                            .opacity(index == digits.count && !isWorking ? 1 : 0)
                    }
            }
        }
        .opacity(isWorking ? 0.55 : 1)
        .animation(Theme.Motion.quick, value: code)
        .animation(Theme.Motion.quick, value: isWorking)
        .accessibilityHidden(true)
    }
}

/// A small no, from side to side.
private struct Shake: GeometryEffect {
    var times: CGFloat
    var animatableData: CGFloat {
        get { times }
        set { times = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: sin(times * .pi * 6) * 7, y: 0))
    }
}
