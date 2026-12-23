import SwiftUI
import JotfolkCore
import JotfolkDesign

/// Account › Settings › Sounds and Vibration. Both are the device's own. Turning one on plays
/// it once, so the person hears (or feels) what they turned on, and touching a sound plays it.
struct SoundSettings: View {
    @AppStorage(Preferences.Key.sounds, store: .standard) private var sounds = true
    @AppStorage(Preferences.Key.haptics, store: .standard) private var haptics = true
    @State private var tapped = 0
    /// The sound playing now: its waves move.
    @State private var playing: Sounds.Effect?

    var body: some View {
        SettingsPage("Sounds and Vibration") {
            SettingsGroup {
                SettingsToggle(Text("Sounds"), subtitle: Text("Quiet when the iPhone is in silent mode."), isOn: $sounds)
                #if os(iOS)
                SettingsToggle(Text("Vibration"), isOn: $haptics)
                #endif
            }

            if sounds {
                SettingsGroup("Listen") {
                    ForEach(Self.samples) { sample in
                        Button { play(sample.effect) } label: {
                            SettingsRow(Text(sample.name)) {
                                Image(systemName: "waveform")
                                    .font(.system(size: 17))
                                    .foregroundStyle(playing == sample.effect ? Theme.accent : Theme.graphite.opacity(0.55))
                                    .symbolEffect(.variableColor.iterative, isActive: playing == sample.effect)
                            }
                        }
                        .buttonStyle(.pressableRow)
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(Theme.Motion.standard, value: sounds)
        .animation(Theme.Motion.quick, value: playing)
        .jfFeedback(.jfDone, trigger: tapped)
        .onChange(of: sounds) { _, on in if on { Sounds.play(.done) } }
        .task(id: tapped) {
            guard playing != nil, (try? await Task.sleep(for: .seconds(1.1))) != nil else { return }
            playing = nil
        }
    }

    private func play(_ effect: Sounds.Effect) {
        Sounds.play(effect)
        playing = effect
        tapped += 1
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
    ]
}
