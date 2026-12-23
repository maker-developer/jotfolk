import SwiftUI
import JotfolkCore
import JotfolkDesign

/// The voices there are for a call, in a row like the shapes and the colors: touched, one says a
/// sentence and it's the one.
struct VoicePicker: View {
    @Binding var voice: CallVoice
    var color = CursorColor.blue
    @State private var samples = VoiceSamples.shared

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(CallVoice.offered(inSpanish: CallVoice.isSpanish)) { one in
                        Button { pick(one) } label: { chip(one) }
                            .buttonStyle(.pressable)
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(one == voice ? .isSelected : [])
                            .id(one)
                    }
                }
                .padding(.horizontal, Theme.Space.l)
            }
            .scrollIndicators(.hidden)
            .onAppear { proxy.scrollTo(voice, anchor: .center) }
        }
        .jfFeedback(.jfSelect, trigger: voice)
        .onDisappear { samples.stop() }
    }

    private func pick(_ one: CallVoice) {
        // Touched again while it's talking, it's quiet.
        if samples.playing == one || samples.loading == one { samples.stop() } else { samples.play(one) }
        withAnimation(Theme.Motion.quick) { voice = one }
    }

    private func chip(_ one: CallVoice) -> some View {
        let isOn = one == voice, isLoud = samples.playing == one
        return HStack(spacing: 9) {
            ZStack {
                Image(systemName: "waveform", variableValue: isLoud ? 0.25 + samples.level * 0.75 : isOn ? 0.6 : 0.35)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isOn ? color.deep : Theme.graphite)
                    .opacity(samples.loading == one ? 0 : 1)
                if samples.loading == one { ProgressView().controlSize(.mini) }
            }
            .frame(width: 22)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: one.name).font(.jfSecondary.weight(.semibold)).foregroundStyle(Theme.ink)
                Text("\(one.toneWord) · \(one.accentWord)").font(.caption).foregroundStyle(Theme.graphite)
            }
        }
        .padding(.leading, 11)
        .padding(.trailing, 15)
        .frame(height: 50)
        .background(Theme.ink.opacity(isOn ? 0.075 : 0.03), in: .rect(cornerRadius: 18, style: .continuous))
        .overlay { if isOn { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(color == .pearl ? Theme.graphite : color.body, lineWidth: 2) } }
        .contentShape(.rect(cornerRadius: 18))
    }
}

extension CallVoice {
    /// How it sounds, said of the voice.
    var toneWord: String {
        switch tone {
        case .bright: String(localized: "Bright")
        case .soft: String(localized: "Soft")
        case .serious: String(localized: "Serious")
        case .deep: String(localized: "Deep")
        case .calm: String(localized: "Calm")
        case .sunny: String(localized: "Sunny")
        case .friendly: String(localized: "Friendly")
        case .warm: String(localized: "Warm")
        case .easygoing: String(localized: "Easygoing")
        case .smooth: String(localized: "Velvety")
        case .cheerful: String(localized: "Cheerful")
        case .light: String(localized: "Airy")
        case .rich: String(localized: "Full")
        }
    }

    var accentWord: String {
        switch accent {
        case .mexico: String(localized: "Mexico")
        case .spain: String(localized: "Spain")
        case .english: String(localized: "English")
        }
    }
}
