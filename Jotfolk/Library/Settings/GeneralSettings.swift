import SwiftUI
import JotfolkCore
import JotfolkDesign

/// Account › Settings › General: how the app looks, the day weeks start on, and the language.
struct GeneralSettings: View {
    // The device's own: every account on it looks the same.
    @AppStorage(Preferences.Key.appearance, store: .standard) private var appearance = Appearance.system
    // The account's.
    @AppStorage(Preferences.Key.weekStart) private var weekStart = WeekStart.system

    var body: some View {
        SettingsPage("General") {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                Text("Appearance")
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: Theme.Space.m) {
                    ForEach(Appearance.allCases, id: \.self) { option in
                        AppearanceSwatch(option: option, isChosen: appearance == option) {
                            withAnimation(Theme.Motion.standard) { appearance = option }
                        }
                    }
                }
                .jfFeedback(.jfSelect, trigger: appearance)
            }

            SettingsGroup {
                SettingsMenu(Text("Week Starts On"), selection: $weekStart.animation(Theme.Motion.standard)) {
                    Text("Region Default").tag(WeekStart.system)
                    Text("Monday").tag(WeekStart.monday)
                    Text("Sunday").tag(WeekStart.sunday)
                    Text("Saturday").tag(WeekStart.saturday)
                }
                WeekStrip(start: weekStart)
            }

            #if os(iOS)
            SettingsGroup {
                Button(action: openAppSettings) {
                    SettingsRow(Text("App Language"), detail: Locale.current.localizedString(forLanguageCode: Locale.current.language.languageCode?.identifier ?? "")?.localizedCapitalized, opens: true)
                }
                .buttonStyle(.pressableRow)
            }
            #endif
        }
    }

    #if os(iOS)
    private func openAppSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
    #endif
}

/// The week as calendars show it, its days changing places when it begins on another.
private struct WeekStrip: View {
    let start: WeekStart

    var body: some View {
        let calendar = start.applied(to: .current)
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let days = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 }
        HStack(spacing: 0) {
            ForEach(days, id: \.self) { day in
                Text(verbatim: symbols[day])
                    .font(.footnote.weight(day == days[0] ? .semibold : .regular))
                    .foregroundStyle(day == days[0] ? Theme.accent : Theme.graphite)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, Theme.Space.row)
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.control, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// One appearance as a tiny sheet of paper: a title line, a few lines of text and the ink-blue
/// dot, in that appearance's colors ("System" is half and half). The chosen one has its edge and
/// its name in ink.
private struct AppearanceSwatch: View {
    let option: Appearance
    let isChosen: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            VStack(spacing: Theme.Space.s) {
                sheet
                    .clipShape(.rect(cornerRadius: Theme.Radius.card, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                            .strokeBorder(isChosen ? Theme.accent : Theme.line, lineWidth: isChosen ? 2 : 0.75)
                    }
                    .frame(height: 104)
                Text(name)
                    .font(.footnote.weight(isChosen ? .semibold : .regular))
                    .foregroundStyle(isChosen ? Theme.ink : Theme.graphite)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(name))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var name: LocalizedStringKey {
        switch option {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    @ViewBuilder private var sheet: some View {
        switch option {
        case .light: MiniPaper(dark: false)
        case .dark: MiniPaper(dark: true)
        case .system:
            // Light on the left, dark on the right, split down a slight slant.
            ZStack {
                MiniPaper(dark: true)
                MiniPaper(dark: false)
                    .mask {
                        GeometryReader { proxy in
                            Path { path in
                                let w = proxy.size.width, h = proxy.size.height
                                path.move(to: .zero)
                                path.addLine(to: CGPoint(x: w * 0.58, y: 0))
                                path.addLine(to: CGPoint(x: w * 0.42, y: h))
                                path.addLine(to: CGPoint(x: 0, y: h))
                                path.closeSubpath()
                            }
                        }
                    }
            }
        }
    }
}

/// A page in miniature, in light or dark colors whatever the app shows now.
private struct MiniPaper: View {
    let dark: Bool

    var body: some View {
        let paper = dark ? Color(white: 0.11) : .white
        let ink = dark ? Color(white: 0.92) : Color(white: 0.13)
        let muted = dark ? Color(white: 0.38) : Color(white: 0.82)
        let accent = dark ? Color(red: 0.56, green: 0.71, blue: 0.88) : Color(red: 0.18, green: 0.36, blue: 0.55)
        VStack(alignment: .leading, spacing: 6) {
            Capsule().fill(ink).frame(width: 34, height: 5)
            Capsule().fill(muted).frame(height: 3)
            Capsule().fill(muted).frame(width: 44, height: 3)
            HStack(spacing: 4) {
                Circle().fill(accent).frame(width: 7, height: 7)
                Capsule().fill(muted).frame(width: 30, height: 3)
            }
            Capsule().fill(muted).frame(width: 38, height: 3)
            Spacer(minLength: 0)
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(paper)
    }
}
