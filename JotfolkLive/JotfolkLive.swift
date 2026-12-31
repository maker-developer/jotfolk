import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit
import JotfolkDesign

@main
struct JotfolkLive: WidgetBundle {
    var body: some Widget { LiveWorkActivity() }
}

/// A call with an agent, or a meeting being recorded: in the Dynamic Island, and on the Lock Screen.
struct LiveWorkActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LiveWork.self) { context in
            LiveCard(work: context.attributes, now: context.state)
                .padding(Theme.Space.l)
                .activityBackgroundTint(nil)
                .widgetURL(context.attributes.link)
        } dynamicIsland: { context in
            let work = context.attributes, now = context.state
            return DynamicIsland {
                // All under the camera: around it, the name would sit lower than the face and the clock.
                DynamicIslandExpandedRegion(.bottom) { LiveCard(work: work, now: now) }
            } compactLeading: {
                LiveFace(work: work, now: now, size: 22).frame(width: 24, height: 24)
            } compactTrailing: {
                LiveClock(now: now).font(.subheadline.weight(.medium))
            } minimal: {
                LiveFace(work: work, now: now, size: 22).frame(width: 24, height: 24)
            }
            .widgetURL(work.link)
            .keylineTint(LiveFace.tint(work))
        }
    }
}

/// Open: in the Island, on the Lock Screen, and as a banner where there's no Island.
private struct LiveCard: View {
    let work: LiveWork
    let now: LiveWork.ContentState

    var body: some View {
        VStack(spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.m) {
                LiveFace(work: work, now: now, size: 40).frame(width: 44, height: 44)
                LiveName(work: work, now: now)
                Spacer(minLength: Theme.Space.s)
                LiveClock(now: now).font(.title3.weight(.medium))
            }
            .padding(.horizontal, Theme.Space.xs)
            LiveButtons(work: work, now: now)
        }
    }
}

/// The agent's own face; for a meeting, its waves in the red of what's recording.
private struct LiveFace: View {
    let work: LiveWork
    let now: LiveWork.ContentState
    let size: CGFloat

    static func tint(_ work: LiveWork) -> Color { work.kind == .meeting ? .red : (CursorLook(mark: work.mark) ?? .jot).color.body }

    var body: some View {
        switch work.kind {
        case .call:
            AgentCursor(CursorLook(mark: work.mark) ?? .jot, size: size, hasShadow: false)
        case .meeting:
            Image(systemName: now.phase == .rest ? "pause.fill" : "waveform").font(.system(size: size * 0.72, weight: .semibold)).foregroundStyle(now.phase == .rest ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                .contentTransition(.symbolEffect(.replace))
        }
    }
}

private struct LiveName: View {
    let work: LiveWork
    let now: LiveWork.ContentState

    private var state: LocalizedStringKey {
        switch (work.kind, now.phase) {
        case (.call, .starting): "Calling…"
        case (.call, .rest): "Muted"
        case (.call, _): "On a call"
        case (.meeting, .rest): "Paused"
        case (.meeting, .ending): "Finishing…"
        case (.meeting, _): "Recording"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: now.name).font(.headline).lineLimit(1)
            Text(state).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

/// It counts on its own. The system gives such a text all the width there is, so it's laid over
/// figures as wide as it will be.
private struct LiveClock: View {
    let now: LiveWork.ContentState

    var body: some View {
        Text(verbatim: now.isLong ? "0:00:00" : "00:00").hidden()
            .overlay(alignment: .trailing) {
                Group {
                    switch now.phase {
                    case .starting: Text(verbatim: "···")
                    case .on: Text(timerInterval: now.began...now.began.addingTimeInterval(8 * 3600), countsDown: false)
                    // A call goes on while it's muted; a meeting that's paused doesn't.
                    case .rest where now.elapsed == 0: Text(timerInterval: now.began...now.began.addingTimeInterval(8 * 3600), countsDown: false).foregroundStyle(.secondary)
                    case .rest, .ending: Text(verbatim: Duration.seconds(now.elapsed).formatted(.time(pattern: now.isLong ? .hourMinuteSecond : .minuteSecond))).foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.trailing)
            }
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
    }
}

/// Two, the same size, one at each side.
private struct LiveButtons: View {
    let work: LiveWork
    let now: LiveWork.ContentState

    var body: some View {
        let isResting = now.phase == .rest, isCall = work.kind == .call
        HStack(spacing: Theme.Space.s) {
            Button(intent: LiveRestIntent(work.kind)) {
                label(isCall ? (isResting ? "Unmute" : "Mute") : (isResting ? "Resume" : "Pause"), isCall ? (isResting ? "mic.slash.fill" : "mic.fill") : (isResting ? "record.circle" : "pause.fill"))
                    // Real colors: the named levels go by the text's own, and it would be ink on ink.
                    .background(isResting ? Color.primary : Color.primary.opacity(0.16), in: .capsule)
                    .foregroundStyle(isResting ? Color(uiColor: .systemBackground) : Color.primary)
            }
            Button(intent: LiveEndIntent(work.kind)) {
                label(isCall ? "Hang Up" : "Finish", isCall ? "phone.down.fill" : "stop.fill").background(.red, in: .capsule).foregroundStyle(.white)
            }
        }
        .buttonStyle(.plain)
        .disabled(now.phase == .ending)
    }

    private func label(_ name: LocalizedStringKey, _ symbol: String) -> some View {
        HStack(spacing: Theme.Space.s) {
            Image(systemName: symbol)
            Text(name)
        }
        .font(.subheadline.weight(.semibold))
        .lineLimit(1)
        .frame(maxWidth: .infinity, minHeight: 40)
        .contentShape(.capsule)
    }
}
