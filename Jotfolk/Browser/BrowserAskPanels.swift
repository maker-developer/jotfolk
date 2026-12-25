#if os(iOS)
import SwiftUI
import JotfolkCore
import JotfolkDesign

/// The user and the password of a site, asked by the app itself in the thread or over the page. They go
/// from here to the page, and to the vault if the person wants: never to the thread nor to the AI.
struct WebLoginPanel: View {
    let permission: AssistantPermissionRequest
    let onReply: (AssistantModel.RequestReply) -> Void
    @State private var user = ""
    @State private var password = ""
    @State private var keeps = true
    @FocusState private var focus: Field?
    @Environment(AppModel.self) private var appModel

    private enum Field { case user, password }

    var body: some View {
        RequestCard(title: Text("Sign in to \(permission.place)"), subtitle: Text("\(Crew.shared.front.name) won't see it: it goes straight to the page."), onClose: { onReply(.decline) }) {
            VStack(spacing: Theme.Space.s) {
                AskField(icon: "person") {
                    TextField("User or email", text: $user).textContentType(.username).keyboardType(.emailAddress).focused($focus, equals: .user).submitLabel(.next).onSubmit { focus = .password }
                }
                AskField(icon: "key") {
                    // Not told as a password: iOS takes it for a new account and offers to make one up.
                    SecureField("Password", text: $password).textContentType(.oneTimeCode).focused($focus, equals: .password).submitLabel(.go).onSubmit(go)
                }
                Toggle(isOn: $keeps) { Text("Save it on this device").font(.jfSecondary).foregroundStyle(Theme.ink) }
                    .tint(Theme.accent)
                    .padding(.horizontal, 4)
                    .padding(.top, 4)
            }
        } actions: {
            VStack(spacing: Theme.Space.xs) {
                RequestButton("Sign In", isEnabled: !password.isEmpty) { go() }
                Button {
                    JotBrowser.shared.signsOnPage = true
                    JotBrowser.shared.showHand(of: appModel.webPartner.id)
                } label: {
                    Text("I'll Do It on the Page").font(.jfSecondary.weight(.medium)).foregroundStyle(Theme.graphite).frame(maxWidth: .infinity, minHeight: 40).contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .padding(.bottom, -Theme.Space.m)
            }
        }
        .onAppear { user = permission.target }
        .onDisappear { password = "" }
    }

    private func go() {
        guard !password.isEmpty else { return }
        JotBrowser.shared.typed = JotBrowser.Typed(site: permission.place, user: user.trimmingCharacters(in: .whitespacesAndNewlines), secret: password, keeps: keeps)
        password = ""
        onReply(.allow(always: false))
    }
}

/// The code a site has sent the person: iOS offers it from Messages by itself.
struct WebCodePanel: View {
    let permission: AssistantPermissionRequest
    let onReply: (AssistantModel.RequestReply) -> Void
    @State private var code = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        RequestCard(title: Text("The code from \(permission.place)"), subtitle: Text("The one they've just sent you. \(Crew.shared.front.name) won't see it."), onClose: { onReply(.decline) }) {
            AskField(icon: "ellipsis.message") {
                TextField("Code", text: $code).textContentType(.oneTimeCode).keyboardType(.asciiCapableNumberPad).font(.system(.title3, design: .monospaced).weight(.medium)).kerning(3).focused($isFocused).onSubmit(go)
            }
        } actions: {
            RequestButton("Continue", isEnabled: code.count > 2) { go() }
        }
        .onAppear { isFocused = true }
    }

    private func go() {
        let code = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard code.count > 2 else { return }
        JotBrowser.shared.typed = JotBrowser.Typed(site: permission.place, secret: code)
        onReply(.allow(always: false))
    }
}

private struct AskField<Content: View>: View {
    let icon: String
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            Image(systemName: icon).font(.system(size: Theme.Size.control)).foregroundStyle(Theme.graphite).frame(width: 22)
            content.textFieldStyle(.plain).font(.jfBody).foregroundStyle(Theme.ink).textInputAutocapitalization(.never).autocorrectionDisabled()
        }
        .padding(.horizontal, Theme.Space.l)
        .frame(minHeight: 50)
        .background(Theme.well, in: .capsule)
    }
}
#endif
