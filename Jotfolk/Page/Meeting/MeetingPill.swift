import JotfolkCore
import JotfolkDesign
import SwiftUI

/// While a meeting is recorded and its page isn't the one in sight: that it goes on, for how long,
/// and the way back to it.
struct MeetingPill: View {
    @Environment(AppModel.self) private var appModel
    private var recorder: MeetingRecorder { .shared }

    private var isSeen: Bool {
        guard recorder.isOn, recorder.phase != .starting, let page = recorder.pageID else { return false }
        return appModel.pageInSight != page
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
            if isSeen {
                Button {
                    if let page = recorder.pageID { appModel.show(.page(page)) }
                } label: {
                    HStack(spacing: 8) {
                        MeetingDot(isStill: recorder.phase != .recording, size: 9)
                        Text(verbatim: Meeting.clock(recorder.elapsed))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Theme.ink)
                            .contentTransition(.numericText())
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .accessibilityLabel(recorder.phase == .paused ? Text("Meeting paused") : Text("Recording the meeting"))
                .accessibilityHint(Text("Goes back to it"))
                .padding(.leading, Theme.Space.l)
                // Above the bar, the chat's field, or the foot of a page.
                .padding(.bottom, appModel.hasTabBar ? 70 : Theme.Space.s)
                .transition(.scale(scale: 0.6, anchor: .leading).combined(with: .opacity))
            }
        }
        .animation(Theme.Motion.standard, value: isSeen)
        .animation(Theme.Motion.quick, value: Int(recorder.elapsed))
        .ignoresSafeArea(.keyboard)
    }
}
