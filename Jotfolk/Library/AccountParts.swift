import SwiftUI
import JotfolkDesign

// The pieces of the account sheet (`AccountView`): quiet groups of rows on paper, each row with
// its glyph on a soft color, like the pages on Home and the conversations in Jot's list.

// MARK: - Group

/// A group of rows under a small label, on one paper card, with a hairline between rows.
struct AccountGroup<Content: View>: View {
    private let title: LocalizedStringKey?
    private let footer: Text?
    private let lineInset: CGFloat
    private let content: Content

    /// - `lineInset`: where the hairlines between rows start; past the badge by default, at the
    ///   words' edge for rows without one (`SettingsRow`).
    init(_ title: LocalizedStringKey? = nil, footer: Text? = nil, lineInset: CGFloat = AccountRowMetrics.textInset,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.lineInset = lineInset
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if let title {
                SectionLabel(title)
                    .padding(.leading, Theme.Space.xs)
            }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        row
                        if row.id != rows.last?.id {
                            Rectangle()
                                .fill(Theme.line)
                                .frame(height: 0.5)
                                // Lines start where the words do, past the badge.
                                .padding(.leading, lineInset)
                        }
                    }
                }
            }
            .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
            if let footer {
                footer
                    .font(.footnote)
                    .foregroundStyle(Theme.graphite)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Theme.Space.xs)
            }
        }
    }
}

enum AccountRowMetrics {
    static let badge: CGFloat = 30
    static let horizontal: CGFloat = Theme.Space.m + Theme.Space.xxs
    /// Where a row's words start: the padding, the badge and the space after it.
    static var textInset: CGFloat { horizontal + badge + Theme.Space.m }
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
        .padding(.horizontal, AccountRowMetrics.horizontal)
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
                GlyphIcon(.chevronRight, size: Theme.Icon.s)
                    .foregroundStyle(Theme.graphite.opacity(0.6))
            }
        }
    }
}

// MARK: - Header

/// Who is signed in: the avatar, the name to edit in place, the email and how they signed in.
struct AccountHeader: View {
    @Binding var name: String
    let email: String
    let provider: String

    var body: some View {
        VStack(spacing: Theme.Space.s) {
            AccountAvatar(name: name, size: 76)
                .padding(.bottom, Theme.Space.xs)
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
