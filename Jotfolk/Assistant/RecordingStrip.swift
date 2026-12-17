import SwiftUI
import JotfolkDesign

/// What the field shows while a voice is recorded for AI transcription: the voice as a
/// waveform that runs in from the right, a small red dot that breathes and the time. When it
/// ends, the waveform stays, dimmed, and a band of the accent sweeps it while the words come.
struct RecordingStrip: View {
    let levels: [Double]
    let elapsed: TimeInterval
    let isTranscribing: Bool
    let progress: Double

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            LiveWaveform(levels: levels, isSweeping: isTranscribing)
                .frame(height: 26)
                .frame(maxWidth: .infinity)
            if isTranscribing {
                Text(progress > 0.06 ? String(localized: "Transcribing \(Int(progress * 100)) %") : String(localized: "Transcribing…"))
                    .font(.jfLabel.weight(.medium))
                    .foregroundStyle(Theme.accent)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    // The words stay whole; the waveform gives way.
                    .fixedSize()
                    .layoutPriority(1)
                    .transition(.opacity.combined(with: .offset(x: 6)))
            } else {
                HStack(spacing: 6) {
                    RecordingDot()
                    Text(timeText)
                        .font(.jfLabel.monospacedDigit())
                        .foregroundStyle(Theme.graphite)
                        .contentTransition(.numericText())
                }
                .transition(.opacity)
            }
        }
        .animation(Theme.Motion.standard, value: isTranscribing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isTranscribing ? Text("Transcribing") : Text("Recording"))
        .accessibilityValue(Text(timeText))
    }

    private var timeText: String {
        Duration.seconds(elapsed).formatted(.time(pattern: elapsed >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}

/// The red of a recording, breathing slowly. Still with Reduce Motion.
private struct RecordingDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Circle()
            .fill(Theme.overdue)
            .frame(width: 7, height: 7)
            .phaseAnimator(reduceMotion ? [1.0] : [1.0, 0.35]) { dot, opacity in
                dot.opacity(opacity)
            } animation: { _ in .easeInOut(duration: 0.8) }
    }
}

/// Bars for the last moments of the voice, newest on the right. Quiet moments are small dots,
/// so the line never goes empty.
struct LiveWaveform: View {
    let levels: [Double]
    var isSweeping = false

    var body: some View {
        TimelineView(.animation(paused: !isSweeping)) { timeline in
            let sweep = isSweeping ? (timeline.date.timeIntervalSinceReferenceDate * 0.7).truncatingRemainder(dividingBy: 1.4) - 0.2 : nil
            Canvas { context, size in
                let bar: CGFloat = 2.5
                let gap: CGFloat = 2.5
                let fits = max(1, Int((size.width + gap) / (bar + gap)))
                let shown = Array(levels.suffix(fits))
                let start = size.width - CGFloat(shown.count) * (bar + gap) + gap
                for (index, level) in shown.enumerated() {
                    // A little lift so speech reads clearly; never below a dot.
                    let height = max(bar, CGFloat(pow(level, 0.8)) * size.height)
                    let x = start + CGFloat(index) * (bar + gap)
                    let rect = CGRect(x: x, y: (size.height - height) / 2, width: bar, height: height)
                    let color: Color
                    if let sweep {
                        let place = Double(x / max(size.width, 1))
                        let near = max(0, 1 - abs(place - sweep) / 0.18)
                        color = near > 0 ? Theme.accent.opacity(0.35 + 0.65 * near) : Theme.graphite.opacity(0.3)
                    } else {
                        color = Theme.ink2
                    }
                    context.fill(Path(roundedRect: rect, cornerRadius: bar / 2), with: .color(color))
                }
            }
        }
        .animation(.linear(duration: 0.06), value: levels)
    }
}
