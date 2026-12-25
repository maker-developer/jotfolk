import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The box of a task, as on its page: in ink.
private struct TaskTick: View {
    let isDone: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous)
        ZStack {
            shape.strokeBorder(isDone ? Theme.ink : Theme.graphite, lineWidth: 1.5)
            shape.fill(Theme.ink).scaleEffect(isDone ? 1 : 0.3).opacity(isDone ? 1 : 0)
            GlyphIcon(.check, size: 13, weight: 3.2).foregroundStyle(Theme.page).opacity(isDone ? 1 : 0)
        }
        .frame(width: 20, height: 20)
    }
}

/// A task in one line and its page under it: ticked on the left, opened by its words, slid to tomorrow.
struct TaskLine: View {
    let block: Block
    let page: Page
    let today: DueDay
    let open: (Page) -> Void
    let toggle: (Block) -> Void
    let postpone: (Block) -> Void

    private var due: DueDay { block.dueDay ?? today }

    var body: some View {
        let isDone = block.isChecked
        HStack(alignment: .center, spacing: 9) {
            Button { toggle(block) } label: { TaskTick(isDone: isDone).contentShape(.rect.inset(by: -10)) }
            .buttonStyle(.pressable)
            .jfFeedback(.jfDone, trigger: isDone)
            .accessibilityLabel(isDone ? Text("Mark as not done") : Text("Mark as done"))
            VStack(alignment: .leading, spacing: 0) {
                Text(CalendarTaskRow.text(of: block))
                    .font(.subheadline.weight(.medium))
                    .strikethrough(isDone)
                    .foregroundStyle(isDone ? Theme.graphite : Theme.ink)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    if due != today {
                        Text(DueFormat.label(for: due, today: today))
                            .foregroundStyle(due < today && !isDone ? Theme.overdue : Theme.graphite)
                        Text(verbatim: "·")
                    } else if let time = block.reminderTime {
                        Text(verbatim: ReminderFormat.label(for: time))
                        Text(verbatim: "·")
                    }
                    Text(page.displayTitle)
                    if block.priority == .high, !isDone {
                        Image(systemName: "flag.fill").font(.system(size: Theme.Size.micro, weight: .semibold))
                            .foregroundStyle(Theme.overdue)
                            .accessibilityLabel(Text(TaskPriority.high.title))
                    }
                }
                .font(.caption)
                .foregroundStyle(Theme.graphite)
                .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .animation(Theme.Motion.quick, value: isDone)
        .contentShape(.rect)
        .onTapGesture { open(page) }
        .modifier(PutsOff(isOn: !isDone && due <= today) { postpone(block) })
        .accessibilityElement(children: .contain)
    }
}

/// Slid to the left, a task goes to tomorrow.
struct PutsOff: ViewModifier {
    let isOn: Bool
    let action: () -> Void
    @State private var slide: CGFloat = 0
    @State private var isGone = false

    private static let far: CGFloat = 58

    func body(content: Content) -> some View {
        content
            .offset(x: slide)
            .opacity(isGone ? 0 : 1)
            .background(alignment: .trailing) {
                HStack(spacing: 6) {
                    Text("Tomorrow").font(.footnote.weight(.semibold))
                    GlyphIcon(.calendarNext, size: 19, weight: 2)
                }
                .foregroundStyle(slide < -Self.far ? Theme.accent : Theme.graphite)
                .scaleEffect(slide < -Self.far ? 1.06 : 0.94, anchor: .trailing)
                .opacity(isGone ? 0 : min(1, Double(-slide / Self.far)))
                .animation(Theme.Motion.quick, value: slide < -Self.far)
            }
            .gesture(SidePan(isOn: isOn) { x, ended in
                if !ended {
                    // It gives less the further it goes.
                    slide = x > 0 ? 0 : x > -Self.far * 1.6 ? x : -Self.far * 1.6 + (x + Self.far * 1.6) * 0.3
                } else if slide < -Self.far {
                    withAnimation(Theme.Motion.standard) { isGone = true; slide = -300 }
                    action()
                } else {
                    withAnimation(Theme.Motion.lively) { slide = 0 }
                }
            })
            .jfFeedback(.jfSelect, trigger: slide < -Self.far)
            .accessibilityAction(named: Text("Move to Tomorrow")) { if isOn { action() } }
            // Taken back, the row is itself again.
            .onChange(of: isOn) { isGone = false; slide = 0 }
            .onAppear { isGone = false; slide = 0 }
    }
}

/// A drag to the side only: up and down stay the page's.
struct SidePan: UIGestureRecognizerRepresentable {
    let isOn: Bool
    let action: (_ x: CGFloat, _ ended: Bool) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: pan.view)
            return speed.x < 0 && abs(speed.x) > abs(speed.y) * 1.4
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        pan.maximumNumberOfTouches = 1
        pan.isEnabled = isOn
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        if pan.isEnabled != isOn { pan.isEnabled = isOn }
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        switch pan.state {
        case .began, .changed: action(pan.translation(in: pan.view).x, false)
        case .ended, .cancelled, .failed: action(pan.translation(in: pan.view).x, true)
        default: break
        }
    }
}
