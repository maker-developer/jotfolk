#if os(macOS)
import SwiftUI
import JotfolkCore
import JotfolkDesign

/// Jotfolk › Settings… (⌘,) on the Mac: the same screens as Account › Settings, one per tab
/// along the top as Mac apps have them, for the account that is open.
struct SettingsWindow: View {
    private enum Pane: Hashable {
        case general, tasks, notifications, sounds, privacy, data, about
    }

    @State private var pane = Pane.general
    @AppStorage(Preferences.Key.appearance, store: .standard) private var appearance = Appearance.system
    private var spaces: AccountSpaces { AccountSpaces.shared }

    var body: some View {
        Group {
            if let space = spaces.current {
                TabView(selection: $pane) {
                    tab(.general, "General", glyph: .settings) { GeneralSettings() }
                    tab(.tasks, "Tasks", glyph: .listTodo) { TaskSettings() }
                    tab(.notifications, "Notifications", glyph: .bellClassic) { NotificationSettings() }
                    tab(.sounds, "Sounds", glyph: .sparkle) { SoundSettings() }
                    tab(.privacy, "Privacy", glyph: .lock) { PrivacySettings() }
                    tab(.data, "Data", glyph: .folder) { DataSettings() }
                    tab(.about, "About", glyph: .penNib) { AboutJotfolk() }
                }
                .modelContainer(space.container)
                .defaultAppStorage(space.defaults)
                .id(space.userID)
            } else {
                ContentUnavailableView {
                    Label {
                        Text("Sign in to see your settings")
                    } icon: {
                        InkGlyph(.user, size: Theme.Icon.empty)
                    }
                }
                .foregroundStyle(Theme.graphite)
            }
        }
        .frame(width: 620, height: 640)
        .background(Theme.page)
        .tint(Theme.accent)
        .preferredColorScheme(appearance.colorScheme)
    }

    private func tab<Content: View>(_ value: Pane, _ title: LocalizedStringKey, glyph: Glyph,
                                    @ViewBuilder content: () -> Content) -> some View {
        content()
            .tabItem {
                Label {
                    Text(title)
                } icon: {
                    glyph.image(size: 20, weight: GlyphStroke.bar)
                }
            }
            .tag(value)
    }
}
#endif
