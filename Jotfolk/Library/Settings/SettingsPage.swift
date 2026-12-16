import SwiftUI
import JotfolkDesign

// The pieces every settings screen is made of (Account › Settings › …): a mark colored in at
// the top with the screen's name and one line about it, then quiet groups of rows on paper.
// Rows inside settings carry no colored badge: the color is the screen's mark, once.

/// A settings screen: its painted mark, title and line, then its groups.
struct SettingsPage<Content: View>: View {
    private let title: LocalizedStringKey
    private let summary: LocalizedStringKey?
    private let ink: AccountInk
    private let glyph: Glyph
    private let content: Content

    init(_ title: LocalizedStringKey, summary: LocalizedStringKey? = nil, ink: AccountInk, glyph: Glyph,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.summary = summary
        self.ink = ink
        self.glyph = glyph
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    InkMark(ink, glyph: glyph, size: 56)
                        .padding(.bottom, Theme.Space.xxs)
                    VStack(alignment: .leading, spacing: Theme.Space.xs) {
                        Text(title)
                            .jfText(.heading1)
                            .foregroundStyle(Theme.ink)
                        if let summary {
                            Text(summary)
                                .font(.jfBody)
                                .foregroundStyle(Theme.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .jfArrival(0)

                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    content
                }
                .jfArrival(1)
            }
            .frame(maxWidth: 560, alignment: .leading)
            .padding(.horizontal, Theme.Space.l)
            .padding(.top, Theme.Space.s)
            .padding(.bottom, Theme.Space.xxl)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(Theme.page)
        .navigationTitle(title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

/// A group of settings rows: no badges, so the lines between them start at the words.
struct SettingsGroup<Content: View>: View {
    private let title: LocalizedStringKey?
    private let footer: Text?
    private let content: Content

    init(_ title: LocalizedStringKey? = nil, footer: Text? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        AccountGroup(title, footer: footer, lineInset: AccountRowMetrics.horizontal) { content }
    }
}

/// One settings line: a title, maybe a line under it, and what sits at the end.
struct SettingsRow<Trailing: View>: View {
    private let title: Text
    private let subtitle: Text?
    private let trailing: Trailing

    init(_ title: Text, subtitle: Text? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                title
                    .font(.jfBody)
                    .foregroundStyle(Theme.ink)
                if let subtitle {
                    subtitle
                        .font(.footnote)
                        .foregroundStyle(Theme.graphite)
                        .fixedSize(horizontal: false, vertical: true)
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

extension SettingsRow where Trailing == AccountRowEnd {
    /// A line with a value at the end, and a chevron when it opens something.
    init(_ title: Text, subtitle: Text? = nil, detail: String? = nil, opens: Bool = false) {
        self.init(title, subtitle: subtitle) { AccountRowEnd(detail: detail, opens: opens) }
    }
}

/// A switch on a settings line.
struct SettingsToggle: View {
    private let title: Text
    private let subtitle: Text?
    @Binding private var isOn: Bool

    init(_ title: Text, subtitle: Text? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.subtitle = subtitle
        _isOn = isOn
    }

    var body: some View {
        SettingsRow(title, subtitle: subtitle) {
            Toggle(isOn: $isOn) { title }
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Theme.accent)
        }
        .jfFeedback(.jfSelect, trigger: isOn)
    }
}

/// A choice among a few, as a menu at the end of a settings line.
struct SettingsMenu<Value: Hashable, Options: View>: View {
    private let title: Text
    private let subtitle: Text?
    @Binding private var selection: Value
    private let options: Options

    init(_ title: Text, subtitle: Text? = nil, selection: Binding<Value>, @ViewBuilder options: () -> Options) {
        self.title = title
        self.subtitle = subtitle
        _selection = selection
        self.options = options()
    }

    var body: some View {
        SettingsRow(title, subtitle: subtitle) {
            Picker(selection: $selection) { options } label: { title }
                .labelsHidden()
                .pickerStyle(.menu)
                .tint(Theme.graphite)
                .fixedSize()
        }
    }
}

/// A plain action on a settings line: tapping it does the thing; destructive ones in red.
struct SettingsAction: View {
    private let title: Text
    private let subtitle: Text?
    private let isDestructive: Bool
    private let action: () -> Void

    init(_ title: Text, subtitle: Text? = nil, isDestructive: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.subtitle = subtitle
        self.isDestructive = isDestructive
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            SettingsRow(title.foregroundColor(isDestructive ? Theme.overdue : Theme.accent), subtitle: subtitle) { EmptyView() }
        }
        .buttonStyle(.pressableRow)
    }
}
