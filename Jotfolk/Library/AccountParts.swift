import SwiftUI
import JotfolkDesign

// The pieces of the account sheet (`AccountView`), the settings screens and the sheets about a page
// (share, publish…): quiet groups of rows straight on the white page under plain gray headings,
// like Pages, Today and the assistant's drawer.

// MARK: - Closing

extension View {
    /// A sheet with nothing to confirm closes the same way everywhere: the X at the top left.
    func sheetClose(disabled: Bool = false) -> some View { modifier(SheetClose(isDisabled: disabled)) }
}

private struct SheetClose: ViewModifier {
    let isDisabled: Bool
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .close) { dismiss() }
                    .accessibilityLabel(Text("Close"))
                    .disabled(isDisabled)
            }
        }
    }
}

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
}

// MARK: - Icon

/// An Account row's icon: an open line drawing in ink, on nothing, like the rows of a
/// settings list. It keeps the badge's width, so the words still line up under each other.
struct AccountIcon<Mark: View>: View {
    private let mark: Mark

    init(@ViewBuilder mark: () -> Mark) {
        self.mark = mark()
    }

    var body: some View {
        mark
            .foregroundStyle(Theme.ink)
            .frame(width: AccountRowMetrics.badge, height: AccountRowMetrics.badge)
            .accessibilityHidden(true)
    }
}

extension AccountIcon where Mark == GlyphIcon {
    init(_ glyph: Glyph) {
        self.init { GlyphIcon(glyph, size: GlyphStroke.controlSize + 2, weight: GlyphStroke.control) }
    }
}

// MARK: - Row

/// One line of the account sheet: an icon, a title with an optional line under it, and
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

/// Who is signed in: their picture (or initials) in a fine ring of the app's watercolors that draws
/// itself in, the name to edit in place, the email with the mark of who they came in with, and how
/// their pages are syncing.
struct AccountHeader: View {
    @Binding var name: String
    let email: String
    let provider: String?
    /// What Google or GitHub calls them: what an empty name goes back to.
    let given: String?
    let sync: AccountSync?

    @State private var drawn: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let ring = AngularGradient(colors: Watercolors.ring + [Watercolors.ring[0]], center: .center)

    var body: some View {
        VStack(spacing: Theme.Space.xs) {
            AccountAvatar(name: name, size: 84, isMe: true)
                .padding(6)
                .overlay {
                    Circle()
                        .trim(from: 0, to: drawn)
                        .stroke(Self.ring, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .padding(.bottom, Theme.Space.s)
                .onAppear {
                    guard drawn == 0 else { return }
                    if reduceMotion {
                        drawn = 1
                    } else {
                        withAnimation(.easeInOut(duration: 1.1).delay(0.2)) { drawn = 1 }
                    }
                }
            TextField(text: $name) { given.map { Text(verbatim: $0) } ?? Text("Your Name") }
                .jfText(.heading2)
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
                .textFieldStyle(.plain)
                #if os(iOS)
                .textContentType(.name)
                #endif
                .submitLabel(.done)
            if !email.isEmpty {
                HStack(spacing: Theme.Space.xs + Theme.Space.xxs) {
                    ProviderMark(provider: provider)
                    Text(verbatim: email)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
                .accessibilityElement(children: .combine)
            }
            if let sync {
                SyncLine(sync: sync)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Theme.Space.s)
    }
}

/// How the account's sync is going, in a quiet line. Tapping it syncs now.
private struct SyncLine: View {
    let sync: AccountSync
    @State private var syncedCount = 0

    var body: some View {
        Button { sync.syncNow() } label: {
            // "Synced 2 minutes ago" keeps up while the sheet is open.
            TimelineView(.periodic(from: .now, by: 30)) { _ in
                HStack(spacing: Theme.Space.xs + Theme.Space.xxs) {
                    SyncMark(isWorking: sync.isWorking, done: syncedCount, size: 15)
                    Text(verbatim: detail)
                        .lineLimit(2)
                        .contentTransition(.opacity)
                }
                .font(.footnote)
                .foregroundStyle(failed ? Theme.overdue : Theme.graphite)
                .frame(minHeight: 36)
                .contentShape(.rect)
            }
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text("Sync"))
        .accessibilityValue(Text(verbatim: detail))
        .animation(Theme.Motion.quick, value: detail)
        // Each sync that ends well draws the check again.
        .onChange(of: sync.isWorking) { _, working in
            if !working, sync.status == .idle { syncedCount += 1 }
        }
    }

    private var failed: Bool {
        if case .failed = sync.status { true } else { false }
    }

    private var detail: String {
        switch sync.status {
        case .idle:
            if let last = sync.lastSynced {
                String(localized: "Synced \(last.formatted(.relative(presentation: .named)))")
            } else {
                String(localized: "Getting ready to sync…")
            }
        case .syncing: String(localized: "Syncing…")
        case .offline: String(localized: "Offline")
        case .failed(let message): String(localized: "Couldn't sync: \(message)")
        }
    }
}
