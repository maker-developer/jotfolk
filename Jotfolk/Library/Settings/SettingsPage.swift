import SwiftUI
import JotfolkDesign

// The pieces every settings screen is made of (Account › Settings › …): its name in the bar and,
// under it, quiet groups of rows on the page. Nothing is said twice: a line explains only what its
// title can't, and the screen comes in with the push, not a second time by itself.

/// A settings screen: its name in the bar, then its groups.
struct SettingsPage<Content: View>: View {
    private let title: LocalizedStringKey
    private let content: Content

    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                content
            }
            .frame(maxWidth: 560, alignment: .leading)
            .padding(.horizontal, Theme.Space.l)
            .padding(.top, Theme.Space.m)
            .padding(.bottom, Theme.Space.xxl)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.page)
        .navigationTitle(title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

/// A group of settings rows, without badges.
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
        AccountGroup(title, footer: footer) { content }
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
        .padding(.horizontal, AccountRowMetrics.row)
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
