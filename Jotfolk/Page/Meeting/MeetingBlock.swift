import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI
import UniformTypeIdentifiers

/// A meeting in its page: ready to be recorded, being recorded, and then to be heard again and read.
/// What Jot makes of it goes under it, as the page's own writing.
struct MeetingBlockView: View {
    let block: Block
    let editor: PageEditor
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isReading = false
    @State private var isBringing = false
    private var recorder: MeetingRecorder { .shared }

    private var paint: Color { PageFormat.meeting.paint }
    private var work: MeetingRecorder.Work? { recorder.work[block.uuid] }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if recorder.isRecording(block) {
                recording.transition(.opacity)
            } else if block.meeting.isNew, block.asset == nil {
                if work == nil { ready.transition(.opacity) } else { working }
            } else {
                recorded.transition(.opacity)
            }
            if let problem = recorder.problems[block.uuid] {
                Text(problem).font(.jfSecondary).foregroundStyle(Theme.overdue).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Theme.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
        .padding(.top, Theme.Space.xs)
        .padding(.bottom, Theme.Space.m)
        .animation(reduceMotion ? nil : Theme.Motion.standard, value: work)
        .contextMenu {
            if !recorder.isRecording(block) {
                Button(role: .destructive) { editor.delete(block) } label: { Label("Delete", glyph: .trash) }
            }
        }
        .sheet(isPresented: $isReading) { MeetingTranscript(block: block) }
        .fileImporter(isPresented: $isBringing, allowedContentTypes: [.audio]) { result in
            guard case .success(let url) = result else { return }
            Task { await recorder.bring(url, into: block, in: modelContext) }
        }
        #if DEBUG
        .onAppear { if MeetingDemo.shows == "said" { isReading = true } }
        #endif
    }

    // MARK: Ready

    private var ready: some View {
        HStack(spacing: 14) {
            Button {
                Task { await recorder.start(block, in: modelContext) }
            } label: {
                ZStack {
                    Circle().strokeBorder(paint.opacity(0.28), lineWidth: 2.5)
                    Circle().fill(paint).padding(6)
                }
                .frame(width: 58, height: 58)
                .contentShape(.circle)
            }
            .buttonStyle(.pressable)
            .disabled(recorder.isOn)
            .accessibilityLabel(Text("Record"))
            VStack(alignment: .leading, spacing: 3) {
                Text("Record").font(.jfHeading3).foregroundStyle(Theme.ink)
                Text("Let the others know. Jot makes the notes when it ends.")
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: Theme.Space.l) {
                    MeetingLanguageMenu()
                    Button { isBringing = true } label: { Text("Bring an Audio") }
                        .buttonStyle(.plain)
                }
                .font(.jfSecondary.weight(.medium))
                .foregroundStyle(Theme.accent)
                .padding(.top, 5)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Recording

    @ViewBuilder
    private var recording: some View {
        let isPaused = recorder.phase == .paused, isEnding = recorder.phase == .finishing
        HStack(spacing: 9) {
            MeetingDot(isStill: isPaused || isEnding)
            Text(Meeting.clock(recorder.elapsed))
                .font(.title2.weight(.semibold).monospacedDigit())
                .foregroundStyle(isPaused ? Theme.graphite : Theme.ink)
                .contentTransition(.numericText())
                .animation(Theme.Motion.quick, value: Int(recorder.elapsed))
            Spacer(minLength: 0)
            if let download = recorder.download {
                Text("Getting the language: \(Int(download * 100)) %").font(.jfLabel.monospacedDigit()).foregroundStyle(Theme.graphite)
            }
        }
        .accessibilityElement(children: .combine)
        LiveWaveform(levels: recorder.levels, isSweeping: isEnding)
            .frame(height: 40)
            .opacity(isPaused ? 0.4 : 1)
            .accessibilityHidden(true)
        // The last of what's been said, always as tall, so nothing under it jumps.
        Text(said)
            .font(.jfBody)
            .lineSpacing(2)
            .lineLimit(3, reservesSpace: true)
            .truncationMode(.head)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentTransition(.opacity)
            .animation(Theme.Motion.quick, value: recorder.lines.last?.text)
        if isEnding {
            Text("Writing down the last of it…").font(.jfSecondary).foregroundStyle(Theme.graphite)
        } else {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button { isPaused ? recorder.resume() : recorder.pause() } label: {
                        GlyphIcon(isPaused ? .mic : .pause, size: 20, weight: GlyphStroke.control)
                            .foregroundStyle(Theme.ink)
                            .frame(width: 50, height: 50)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .accessibilityLabel(isPaused ? Text("Go On") : Text("Pause"))
                    Button { recorder.finish() } label: {
                        Text("Finish")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.tint(paint).interactive(), in: .capsule)
                }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: isPaused)
        }
    }

    private var said: AttributedString {
        if recorder.isDeaf {
            var text = AttributedString(String(localized: "It will be written down when it ends."))
            text.foregroundColor = Theme.graphite
            return text
        }
        var sure = AttributedString(recorder.lines.last.map { String($0.text.suffix(220)) } ?? "")
        sure.foregroundColor = Theme.ink
        var coming = AttributedString(recorder.hearing.isEmpty ? "" : (recorder.lines.isEmpty ? "" : " ") + String(recorder.hearing.suffix(160)))
        coming.foregroundColor = Theme.graphite
        guard recorder.lines.isEmpty, recorder.hearing.isEmpty else { return sure + coming }
        var waiting = AttributedString(String(localized: "What's said is written here. Your own notes, below."))
        waiting.foregroundColor = Theme.graphite.opacity(0.8)
        return waiting
    }

    // MARK: Recorded

    @ViewBuilder
    private var recorded: some View {
        let meeting = block.meeting
        if block.asset != nil { MeetingPlayerRow(block: block, paint: paint) }
        if work != nil { working } else if !meeting.lines.isEmpty || block.asset != nil {
            HStack(spacing: 10) {
                if !meeting.lines.isEmpty {
                    Button { isReading = true } label: {
                        HStack(spacing: 6) {
                            Text("What Was Said")
                            ChatSymbol("chevron.right", size: 13, weight: .semibold).foregroundStyle(Theme.graphite.opacity(0.6))
                        }
                        .font(.jfSecondary.weight(.medium))
                        .foregroundStyle(Theme.ink)
                        .frame(minHeight: 34)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                }
                Spacer(minLength: 0)
                if !meeting.isWritten {
                    Button {
                        Task { meeting.lines.isEmpty ? await recorder.hear(block, in: modelContext) : await recorder.write(block, in: modelContext) }
                    } label: {
                        Text(meeting.lines.isEmpty ? "Write It Down" : "Make the Notes")
                            .font(.jfSecondary.weight(.semibold))
                            .foregroundStyle(Theme.onAccent)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 34)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.tint(Theme.accent).interactive(), in: .capsule)
                }
            }
        }
    }

    private var working: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Group {
                if case .fetching(let part)? = work {
                    Text("Getting the language: \(Int(part * 100)) %").monospacedDigit()
                } else if case .hearing(let part)? = work {
                    Text(part > 0.02 ? "Writing it down… \(Int(part * 100)) %" : "Writing it down…").monospacedDigit()
                } else {
                    Text("Jot is making the notes…")
                }
            }
            .font(.jfSecondary)
            .foregroundStyle(Theme.graphite)
            .contentTransition(.numericText())
        }
        .frame(minHeight: 34)
    }
}

/// The red of something being recorded, breathing.
struct MeetingDot: View {
    var isStill = false
    var size: CGFloat = 10
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Circle()
            .fill(isStill ? Theme.graphite : PageFormat.meeting.paint)
            .frame(width: size, height: size)
            .phaseAnimator(reduceMotion || isStill ? [1.0] : [1.0, 0.35]) { dot, opacity in
                dot.opacity(opacity)
            } animation: { _ in Theme.Motion.gentle }
            .id(isStill)
            .accessibilityHidden(true)
    }
}

/// The language it's heard in, to be changed for the next one.
private struct MeetingLanguageMenu: View {
    @State private var chosen = MeetingRecorder.chosen
    @State private var all: [Locale] = []

    var body: some View {
        Menu {
            Picker("Language", selection: Binding { chosen.identifier } set: { id in
                chosen = Locale(identifier: id)
                MeetingRecorder.chosen = chosen
            }) {
                ForEach(all, id: \.identifier) { Text(verbatim: Self.name($0, isWhole: true)).tag($0.identifier) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 4) {
                Text(verbatim: Self.name(chosen, isWhole: false))
                Image(systemName: "chevron.up.chevron.down").font(.system(size: Theme.Size.micro, weight: .semibold))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .task {
            all = await MeetingEar.languages().sorted { Self.name($0, isWhole: true).localizedStandardCompare(Self.name($1, isWhole: true)) == .orderedAscending }
            if let found = await MeetingEar.language(like: chosen) { chosen = found }
        }
        .accessibilityLabel(Text("Language"))
        .accessibilityValue(Text(verbatim: Self.name(chosen, isWhole: true)))
    }

    private static func name(_ locale: Locale, isWhole: Bool) -> String {
        let here = Locale.current
        let name = isWhole ? here.localizedString(forIdentifier: locale.identifier) : locale.language.languageCode.flatMap { here.localizedString(forLanguageCode: $0.identifier) }
        return (name ?? locale.identifier).localizedCapitalized
    }
}

/// Play, and the whole of it drawn by how loud it was: touch it anywhere to go there.
struct MeetingPlayerRow: View {
    let block: Block
    let paint: Color
    private var player: MeetingPlayer { .shared }

    var body: some View {
        let meeting = block.meeting, time = player.time(of: block), isPlaying = player.isPlaying(block)
        HStack(spacing: 12) {
            Button { player.toggle(block) } label: {
                GlyphIcon(isPlaying ? .pause : .play, size: 20, weight: GlyphStroke.control)
                    .foregroundStyle(Theme.ink)
                    .contentTransition(.opacity)
                    .frame(width: 46, height: 46)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel(isPlaying ? Text("Pause") : Text("Play"))
            MeetingWave(wave: meeting.wave, part: meeting.seconds > 0 ? time / meeting.seconds : 0, paint: paint) { part in
                player.seek(block, to: part * meeting.seconds)
            }
            .frame(height: 34)
            .accessibilityElement()
            .accessibilityLabel(Text("Recording"))
            .accessibilityValue(Text(verbatim: "\(Meeting.clock(time)) / \(Meeting.clock(meeting.seconds))"))
            .accessibilityAdjustableAction { player.seek(block, to: time + ($0 == .increment ? 15 : -15)) }
            VStack(alignment: .trailing, spacing: 1) {
                Text(verbatim: Meeting.clock(isPlaying || time > 0 ? time : meeting.seconds))
                    .font(.jfLabel.monospacedDigit())
                    .foregroundStyle(Theme.graphite)
                if isPlaying || time > 0 {
                    Button {
                        let all = MeetingPlayer.speeds
                        player.speed = all[((all.firstIndex(of: player.speed) ?? 0) + 1) % all.count]
                    } label: {
                        Text(verbatim: "\(player.speed.formatted())×").font(.jfLabel.weight(.semibold)).foregroundStyle(Theme.ink).frame(minWidth: 34, minHeight: 24, alignment: .trailing).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Speed"))
                    .accessibilityValue(Text(verbatim: "\(player.speed.formatted())×"))
                }
            }
            .frame(minWidth: 40, alignment: .trailing)
        }
        .animation(Theme.Motion.quick, value: isPlaying)
    }
}

private struct MeetingWave: View {
    let wave: [Int]
    /// How much of it has been heard, 0 to 1.
    let part: Double
    let paint: Color
    let onMove: (Double) -> Void

    var body: some View {
        GeometryReader { proxy in
            Canvas { context, size in
                let bar: CGFloat = 2.5, gap: CGFloat = 2.5
                let count = max(1, Int((size.width + gap) / (bar + gap)))
                // Spread to the very edge, however wide it is.
                let step = count > 1 ? (size.width - bar) / CGFloat(count - 1) : 0
                for index in 0..<count {
                    let level = wave.isEmpty ? 12 : wave[min(index * wave.count / count, wave.count - 1)]
                    let height = max(bar, CGFloat(level) / 100 * size.height), x = CGFloat(index) * step
                    let isHeard = part > 0 && Double(x / max(size.width, 1)) <= part
                    context.fill(Path(roundedRect: CGRect(x: x, y: (size.height - height) / 2, width: bar, height: height), cornerRadius: bar / 2),
                                 with: .color(isHeard ? paint : Theme.graphite.opacity(0.38)))
                }
            }
            .contentShape(.rect)
            .gesture(SpatialTapGesture().onEnded { onMove(min(max($0.location.x / max(proxy.size.width, 1), 0), 1)) })
            .gesture(DragGesture(minimumDistance: 8).onChanged { onMove(min(max($0.location.x / max(proxy.size.width, 1), 0), 1)) })
        }
    }
}
