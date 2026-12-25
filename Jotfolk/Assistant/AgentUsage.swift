import SwiftUI
import JotfolkCore
import JotfolkDesign

/// How much an agent has read and written this week, a bar a day. A finger on a day says that one's;
/// with none, the whole week's. Under them, the most it may use in a day: with one, a line across the
/// bars says where it is.
struct AgentUsageCard: View {
    /// By day; `nil` until it's known.
    let spent: [DueDay: Int]?
    let color: CursorColor
    /// The day's limit, when it can have one.
    var limit: Binding<Int?>?
    @State private var picked: DueDay?
    @State private var hasGrown = false
    @State private var width: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let height: CGFloat = 92
    private let days = (0..<7).map { DueDay.today().adding(days: $0 - 6) }
    private var total: Int { picked.map(tokens) ?? days.map(tokens).reduce(0, +) }
    private var busiest: Int { max(days.map(tokens).max() ?? 0, 1) }
    /// The limit, when it's near enough what it uses to be drawn with it.
    private var line: Int? { limit?.wrappedValue.flatMap { $0 <= busiest * 3 ? $0 : nil } }
    private var most: Int { max(busiest, line ?? 0) }
    private var isReached: Bool { limit?.wrappedValue.map { tokens(.today()) >= $0 } ?? false }
    private static let limits = [250_000, 500_000, 1_000_000, 3_000_000, 10_000_000]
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
            if let limit { limitRow(limit) }
        }
        .padding(Theme.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        .animation(Theme.Motion.quick, value: picked)
        .animation(reduceMotion ? nil : Theme.Motion.lively, value: limit?.wrappedValue)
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
        .background(alignment: .top) {
            if let line, spent != nil {
                Line().stroke(isReached ? Theme.overdue : Theme.graphite, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 5]))
                    .frame(height: 1.5)
                    .offset(y: Self.height * (1 - CGFloat(line) / CGFloat(most)))
                    .transition(.opacity)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(.rect)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onTapGesture { place in
            let day = day(at: place.x)
            picked = picked == day ? nil : day
        }
    }

    private func limitRow(_ limit: Binding<Int?>) -> some View {
        VStack(spacing: Theme.Space.m) {
            Rectangle().fill(Theme.line).frame(height: 0.5)
            HStack(spacing: Theme.Space.m) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Daily Limit").font(.jfBody).foregroundStyle(Theme.ink)
                    if isReached { Text("Reached until tomorrow").font(.jfSecondary).foregroundStyle(Theme.overdue) }
                }
                Spacer(minLength: 0)
                Menu {
                    Picker("Daily Limit", selection: limit) {
                        Text("None").tag(Int?.none)
                        ForEach(Self.limits + (limit.wrappedValue.map { Self.limits.contains($0) ? [] : [$0] } ?? []), id: \.self) { tokens in
                            Text("\(tokens.formatted(.number.notation(.compactName))) tokens").tag(Int?.some(tokens))
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        if let tokens = limit.wrappedValue { Text(verbatim: tokens.formatted(.number.notation(.compactName))) } else { Text("None") }
                        GlyphIcon(.chevronDown, size: 14, weight: GlyphStroke.control)
                    }
                    .font(.jfBody).foregroundStyle(Theme.graphite)
                    .padding(.leading, Theme.Space.l)
                    .frame(minHeight: Theme.Control.touch)
                    .contentShape(.rect)
                }
                .accessibilityLabel(Text("Daily Limit"))
                .accessibilityValue(limit.wrappedValue.map { Text("\($0.formatted(.number.notation(.compactName))) tokens") } ?? Text("None"))
            }
        }
        // The row's own height is a finger's: the card's padding is enough around it.
        .padding(.bottom, -Theme.Space.s)
    }

    private func day(at x: CGFloat) -> DueDay { days[min(max(Int(x / max(width, 1) * 7), 0), 6)] }

    private var ink: [Color] { color.mark == color.body ? [color.body, color.deep] : [color.mark] }

    private func grow() {
        guard spent != nil, !hasGrown else { return }
        Task { hasGrown = true }
    }
}

private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        Path { $0.move(to: CGPoint(x: rect.minX, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
