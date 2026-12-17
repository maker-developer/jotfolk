import SwiftUI
import JotfolkDesign

// The pieces of the account sheet (`AccountView`) and the settings screens: quiet groups of rows
// straight on the white page under plain gray headings, like Pages, Today and the assistant's
// drawer. Account's rows carry an outline Apple symbol on paper (`AccountIcon`); a few sheets keep
// a soft color where it tells kinds apart (`AccountBadge`).

// MARK: - Group

/// A group of rows under a small plain heading, with a footer under it if it needs one.
struct AccountGroup<Content: View>: View {
    private let title: LocalizedStringKey?
    private let footer: Text?
    private let content: Content

    init(_ title: LocalizedStringKey? = nil, footer: Text? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
            if let title {
                Text(title)
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0) {
                content
            }
            if let footer {
                footer
                    .font(.footnote)
                    .foregroundStyle(Theme.graphite)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Theme.Space.xxs)
            }
        }
    }
}

enum AccountRowMetrics {
    static let badge: CGFloat = 30
    /// The padding inside a card that still sits on paper (a link to copy, a field to type in).
    static let horizontal: CGFloat = Theme.Space.m + Theme.Space.xxs
    /// Rows sit at the page's own margin, as in Pages.
    static let row: CGFloat = 0
    /// Where a row's words start: the badge and the space after it.
    static var textInset: CGFloat { row + badge + Theme.Space.m }
}

// MARK: - Icon

/// An Account row's outline Apple symbol on paper, in a rounded square like the pages in Pages.
struct AccountIcon<Mark: View>: View {
    private let mark: Mark

    init(@ViewBuilder mark: () -> Mark) {
        self.mark = mark()
    }

    var body: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(Theme.paper)
            .frame(width: AccountRowMetrics.badge, height: AccountRowMetrics.badge)
            .overlay { mark.foregroundStyle(Theme.ink2) }
            .accessibilityHidden(true)
    }
}

extension AccountIcon where Mark == AccountSymbol {
    init(_ systemName: String) {
        self.init { AccountSymbol(name: systemName) }
    }
}

struct AccountSymbol: View {
    let name: String

    var body: some View {
        Image(systemName: name)
            .font(.system(size: 14, weight: .regular))
    }
}

// MARK: - Badge

/// A row's glyph on its soft color, in a rounded square.
struct AccountBadge<Mark: View>: View {
    let tint: TagColor
    private let mark: Mark

    init(_ tint: TagColor, @ViewBuilder mark: () -> Mark) {
        self.tint = tint
        self.mark = mark()
    }

    var body: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(tint.background)
            .frame(width: AccountRowMetrics.badge, height: AccountRowMetrics.badge)
            .overlay { mark.foregroundStyle(Theme.ink2) }
            .accessibilityHidden(true)
    }
}

extension AccountBadge where Mark == GlyphIcon {
    init(_ glyph: Glyph, _ tint: TagColor) {
        self.init(tint) { GlyphIcon(glyph, size: Theme.Icon.s + 2) }
    }
}

// MARK: - Row

/// One line of the account sheet: a badge, a title with an optional line under it, and
/// whatever sits at the end (a value, a switch, a chevron).
struct AccountRow<Badge: View, Trailing: View>: View {
    private let badge: Badge
    private let title: Text
    private let subtitle: Text?
    private let trailing: Trailing

    init(
        title: Text,
        subtitle: Text? = nil,
        @ViewBuilder badge: () -> Badge,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.badge = badge()
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            badge
            VStack(alignment: .leading, spacing: 1) {
                title
                    .font(.jfBody)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                if let subtitle {
                    subtitle
                        .font(.footnote)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: Theme.Space.s)
            trailing
        }
        .padding(.horizontal, AccountRowMetrics.row)
        .padding(.vertical, Theme.Space.row)
        .frame(minHeight: 52)
        .contentShape(.rect)
    }
}

extension AccountRow where Trailing == AccountRowEnd {
    /// A row with a value at the end (or nothing), and a chevron when it opens something.
    init(
        title: Text,
        subtitle: Text? = nil,
        detail: String? = nil,
        opens: Bool = false,
        @ViewBuilder badge: () -> Badge
    ) {
        self.init(title: title, subtitle: subtitle, badge: badge) {
            AccountRowEnd(detail: detail, opens: opens)
        }
    }
}

/// The end of a row: a quiet value and, for rows that open something, a small chevron.
struct AccountRowEnd: View {
    let detail: String?
    let opens: Bool

    var body: some View {
        HStack(spacing: Theme.Space.xs + Theme.Space.xxs) {
            if let detail {
                Text(verbatim: detail)
                    .font(.jfBody)
                    .foregroundStyle(Theme.graphite)
                    .lineLimit(1)
                    .monospacedDigit()
            }
            if opens {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.graphite.opacity(0.5))
            }
        }
    }
}

// MARK: - Header

/// Who is signed in: the avatar in a fine ring of the app's watercolors that draws itself in,
/// the name to edit in place, the email and how they signed in.
struct AccountHeader: View {
    @Binding var name: String
    let email: String
    let provider: String

    @State private var drawn: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let ring = AngularGradient(colors: AssistantRing.paintColors + [AssistantRing.paintColors[0]], center: .center)

    var body: some View {
        VStack(spacing: Theme.Space.s) {
            AccountAvatar(name: name, size: 76)
                .padding(6)
                .overlay {
                    Circle()
                        .trim(from: 0, to: drawn)
                        .stroke(Self.ring, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .padding(.bottom, Theme.Space.xs)
                .onAppear {
                    guard drawn == 0 else { return }
                    if reduceMotion {
                        drawn = 1
                    } else {
                        withAnimation(.easeInOut(duration: 1.1).delay(0.2)) { drawn = 1 }
                    }
                }
            TextField("Your Name", text: $name)
                .jfText(.heading2)
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
                .textFieldStyle(.plain)
                #if os(iOS)
                .textContentType(.name)
                #endif
                .submitLabel(.done)
            VStack(spacing: 2) {
                if !email.isEmpty {
                    Text(verbatim: email)
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if !provider.isEmpty {
                    Text("Signed in with \(provider)")
                        .font(.caption)
                        .foregroundStyle(Theme.graphite.opacity(0.85))
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Theme.Space.s)
    }
}
