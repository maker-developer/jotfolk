import SwiftUI
import JotfolkCore
import JotfolkDesign

/// Account › Settings › Sounds and Vibration. Both are the device's own. Turning one on plays
/// it once, so the person hears (or feels) what they turned on.
struct SoundSettings: View {
    @AppStorage(Preferences.Key.sounds, store: .standard) private var sounds = true
    @AppStorage(Preferences.Key.haptics, store: .standard) private var haptics = true
    @State private var tapped = 0

    var body: some View {
        SettingsPage("Sounds and Vibration", summary: "Small sounds made for Jotfolk, and a light touch under your finger.", ink: .lavender, glyph: .sparkle) {
            SettingsGroup(footer: Text("Only on this device. Sounds stay quiet with the iPhone in silent mode.")) {
                SettingsToggle(Text("Sounds"), subtitle: Text("Checking off a task, an answer arriving, a new page."), isOn: $sounds)
                #if os(iOS)
                SettingsToggle(Text("Vibration"), subtitle: Text("Choosing, finishing, sending."), isOn: $haptics)
                #endif
            }

            if sounds {
                SettingsGroup("Listen") {
                    ForEach(Self.samples) { sample in
                        Button {
                            Sounds.play(sample.effect)
                            tapped += 1
                        } label: {
                            SettingsRow(Text(sample.name)) {
                                GlyphIcon(.arrowRight, size: Theme.Icon.s)
                                    .foregroundStyle(Theme.graphite.opacity(0.6))
                            }
                        }
                        .buttonStyle(.pressableRow)
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(Theme.Motion.standard, value: sounds)
        .jfFeedback(.jfDone, trigger: tapped)
        .onChange(of: sounds) { _, on in if on { Sounds.play(.done) } }
    }

    private struct Sample: Identifiable {
        let effect: Sounds.Effect
        let name: LocalizedStringKey
        var id: Sounds.Effect { effect }
    }

    private static let samples: [Sample] = [
        Sample(effect: .done, name: "A Task Done"),
        Sample(effect: .dayDone, name: "The Whole Day Done"),
        Sample(effect: .reply, name: "An Answer Arrives"),
        Sample(effect: .newPage, name: "A New Page"),
        Sample(effect: .wake, name: "The Assistant Wakes"),
    ]
}
