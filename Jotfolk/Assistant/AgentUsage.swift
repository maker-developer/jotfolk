import SwiftUI
import JotfolkCore
import JotfolkDesign

/// How much an agent has read and written this week, a bar a day. A finger on a day says that one's;
/// with none, the whole week's.
struct AgentUsageCard: View {
    /// By day; `nil` until it's known.
    let spent: [DueDay: Int]?
    let color: CursorColor
    @State private var picked: DueDay?
    @State private var hasGrown = false
    @State private var width: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let height: CGFloat = 92
    private let days = (0..<7).map { DueDay.today().adding(days: $0 - 6) }
    private var total: Int { picked.map(tokens) ?? days.map(tokens).reduce(0, +) }
    private var most: Int { max(days.map(tokens).max() ?? 0, 1) }
    private func tokens(_ day: DueDay) -> Int { spent?[day] ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            VStack(alignment: .leading, spacing: 1) {
                Text(when).font(.jfSecondary).foregroundStyle(Theme.graphite).contentTransition(.opacity)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(verbatim: total.formatted(.number.notation(.compactName).precision(.significantDigits(1...3))))
                        .font(.system(.largeTitle, design: .rounded, weight: .semibold)).foregroundStyle(Theme.ink)
                        .contentTransition(.numericText(value: Double(total)))
                    Text("tokens").font(.jfBody).foregroundStyle(Theme.graphite)
                }
                .opacity(spent == nil ? 0.25 : 1)
            }
            bars
        }
        .padding(Theme.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        .animation(Theme.Motion.quick, value: picked)
        .jfFeedback(.jfSelect, trigger: picked)
        .onAppear { grow() }
        .onChange(of: spent == nil) { grow() }
        .accessibilityElement(children: .contain)
    }

    private var when: String {
        guard let picked else { return String(localized: "Last 7 Days") }
        if picked == .today() { return String(localized: "Today") }
        return picked.date().formatted(.dateTime.weekday(.wide).day()).capitalizedFirst
    }

    private var bars: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.element) { place, day in
                let isOn = picked == nil || picked == day
                VStack(spacing: 7) {
                    UnevenRoundedRectangle(topLeadingRadius: 7, bottomLeadingRadius: 2, bottomTrailingRadius: 2, topTrailingRadius: 7, style: .continuous)
                        .fill(tokens(day) == 0 ? AnyShapeStyle(Theme.ink.opacity(0.1)) : AnyShapeStyle(LinearGradient(colors: ink, startPoint: .top, endPoint: .bottom)))
                        .frame(width: 24, height: hasGrown ? max(4, Self.height * CGFloat(tokens(day)) / CGFloat(most)) : 4)
                        .opacity(isOn ? 1 : 0.32)
                        .animation(reduceMotion ? nil : .spring(duration: 0.6, bounce: 0.2).delay(Double(place) * 0.045), value: hasGrown)
                        .frame(height: Self.height, alignment: .bottom)
                    Text(verbatim: day.date().formatted(.dateTime.weekday(.narrow)))
                        .font(.caption.weight(day == .today() ? .bold : .regular))
                        .foregroundStyle(day == .today() || picked == day ? Theme.ink : Theme.graphite)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement()
                .accessibilityLabel(Text(verbatim: day.date().formatted(.dateTime.weekday(.wide).day())))
                .accessibilityValue(Text("\(tokens(day).formatted(.number.notation(.compactName))) tokens"))
            }
        }
        .contentShape(.rect)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onTapGesture { place in
            let day = day(at: place.x)
            picked = picked == day ? nil : day
        }
    }

    private func day(at x: CGFloat) -> DueDay { days[min(max(Int(x / max(width, 1) * 7), 0), 6)] }

    private var ink: [Color] { color.mark == color.body ? [color.body, color.deep] : [color.mark] }

    private func grow() {
        guard spent != nil, !hasGrown else { return }
        Task { hasGrown = true }
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
