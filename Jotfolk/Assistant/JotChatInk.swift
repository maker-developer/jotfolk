import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The small watercolor touches inside a conversation with Jot, in the same paints as the tab
// bar and the Details sheet (`InkPaint`, `InkPatch`): a patch of color behind what Jot made,
// Jot's thinking cube in drops of paint, and the cat on its patch under each answer.
// Drawn with SwiftUI shapes, so they work on iOS and macOS and follow light and dark mode.
// With Reduce Motion everything is simply there, at rest.

// MARK: - Colors

extension InkPaint {
    /// A deep shade of the paint, for a mark drawn on top of it (the icon on a patch).
    var deep: Color {
        switch self {
        case .peach: Color.dynamic(light: 0x7A3F14, dark: 0xFBE3CF)
        case .honey: Color.dynamic(light: 0x6B4B12, dark: 0xFBEBC8)
        case .sky: Color.dynamic(light: 0x1F3F7A, dark: 0xE3ECFC)
        case .sage: Color.dynamic(light: 0x2F5E33, dark: 0xE8F5E4)
        }
    }
}

enum ChatInk {
    /// The person's words: a soft gray that reads on the white page and on the dark one.
    static let bubble = Color.dynamic(light: 0xF5F5F5, dark: 0x262626)
    /// The widest a conversation's column grows on iPad and Mac, so lines stay easy to read.
    static let readingWidth: CGFloat = 680
    /// Behind `code` written inline in an answer: a little darker than the bubble.
    static let inlineCode = Color.dynamic(light: 0xEEEEEE, dark: 0x2C2C2C)
    /// Under a pointer (Mac, iPad with a trackpad): a breath of ink over what it rests on.
    static let hover = Color.dynamic(light: 0x111111, dark: 0xEDEDED).opacity(0.06)
}

extension AssistantChange.Kind {
    /// The paint behind a card of this kind: pages in sky, to-dos in sage, tables in honey,
    /// edits and moves in Jot's own peach. The same colors the tab bar gives those places.
    var inkPaint: InkPaint {
        switch self {
        case .createdPage, .addedBlocks: .sky
        case .addedTask, .updatedTask: .sage
        case .editedDatabase: .honey
        case .editedPage, .renamedPage, .movedPage, .trashedPage: .peach
        }
    }
}

// MARK: - Bubble

/// The person's bubble: round, with the corner nearest the field a little tighter, so it reads
/// as said from this side.
struct ChatBubbleShape: Shape {
    func path(in rect: CGRect) -> Path {
        UnevenRoundedRectangle(
            topLeadingRadius: 18,
            bottomLeadingRadius: 18,
            bottomTrailingRadius: 6,
            topTrailingRadius: 18,
            style: .continuous
        )
        .path(in: rect)
    }
}

// MARK: - Badge

/// An icon on a patch of paint, at the head of a card. When the card arrives while Jot is still
/// answering, the paint blooms past its size and settles, and the icon is drawn stroke by
/// stroke. Undone, the paint drains to gray.
struct InkBadge: View {
    let paint: InkPaint
    let glyph: Glyph
    var size: CGFloat = 38
    var variant = 0
    var isFaded = false
    @State private var bloom: CGFloat
    /// Whether it arrived just now: fixed when the badge first appears, so the icon doesn't
    /// switch from drawn to plain when the answer finishes.
    @State private var drawsIcon: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(paint: InkPaint, glyph: Glyph, size: CGFloat = 38, variant: Int = 0, isFaded: Bool = false, isFresh: Bool = false) {
        self.paint = paint
        self.glyph = glyph
        self.size = size
        self.variant = variant
        self.isFaded = isFaded
        _bloom = State(initialValue: isFresh ? 0 : 1)
        _drawsIcon = State(initialValue: isFresh)
    }

    var body: some View {
        ZStack {
            InkPatch(paint: paint, variant: variant, pooled: true)
                .opacity(isFaded ? 0 : 1)
            InkBlob(variant: variant)
                .fill(Theme.well)
                .opacity(isFaded ? 1 : 0)
            Group {
                if drawsIcon, !reduceMotion {
                    InkGlyph(glyph, size: size * 0.47, weight: 1.9, delay: 0.18)
                } else {
                    GlyphIcon(glyph, size: size * 0.47, weight: 1.9)
                }
            }
            .foregroundStyle(isFaded ? Theme.graphite : paint.deep)
        }
        .frame(width: size, height: size)
        .scaleEffect(0.35 + 0.65 * bloom)
        .opacity(Double(min(1, bloom * 1.6)))
        .animation(Theme.Motion.standard, value: isFaded)
        .onAppear {
            guard bloom < 1 else { return }
            if reduceMotion {
                bloom = 1
            } else {
                withAnimation(Theme.Motion.lively) { bloom = 1 }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Thinking

/// Jot's thinking cube (nine dots on a 3 x 3 grid that keep twisting like a Rubik's cube) in
/// watercolor: each dot a small drop of paint with its own wobbly edge, three of them in the
/// tab bar's colors (Jot's peach, sky and sage) and the rest a pale wash of ink. The twists are
/// the same as `ThinkingCube`'s: a corner block of four turns a quarter, now one way, now the
/// other. Still with Reduce Motion on.
struct InkThinkingCube: View {
    var size: CGFloat = 14
    /// `cells[position]` is the dot at that place on the grid, positions row by row.
    @State private var cells = Array(0..<9)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let pitch = size / 3
        ZStack(alignment: .topLeading) {
            ForEach(0..<9, id: \.self) { dot in
                let place = cells.firstIndex(of: dot) ?? dot
                drop(dot, side: pitch * 0.78)
                    .position(x: pitch * (CGFloat(place % 3) + 0.5), y: pitch * (CGFloat(place / 3) + 0.5))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task {
            guard !reduceMotion else { return }
            var step = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(420))
                guard !Task.isCancelled else { return }
                withAnimation(.spring(duration: 0.34, bounce: 0.22)) { twist(step) }
                step += 1
            }
        }
    }

    @ViewBuilder
    private func drop(_ dot: Int, side: CGFloat) -> some View {
        if let paint = Self.paint(of: dot) {
            ZStack {
                InkBlob(variant: dot).fill(paint.fill)
                InkBlob(variant: dot).stroke(paint.rim, lineWidth: max(0.6, side * 0.12))
            }
            .frame(width: side, height: side)
        } else {
            InkBlob(variant: dot)
                .fill(Theme.ink2.opacity(0.3))
                .frame(width: side * 0.88, height: side * 0.88)
        }
    }

    /// The three painted dots start on a diagonal, so the first twists already move them apart.
    private static func paint(of dot: Int) -> InkPaint? {
        switch dot {
        case 0: .peach
        case 4: .sky
        case 8: .sage
        default: nil
        }
    }

    /// The same wandering order of corner turns as `ThinkingCube`, so both move alike.
    private static let moves: [(corner: Int, clockwise: Bool)] = [
        (0, true), (3, true), (1, false), (2, true), (3, false), (0, false), (2, false), (1, true),
    ]

    private func twist(_ step: Int) {
        let move = Self.moves[step % Self.moves.count]
        // The block's top-left place: corner 0 top left, 1 top right, 2 bottom left, 3 bottom right.
        let origin = [0, 1, 3, 4][move.corner]
        // Around the block: top left, top right, bottom right, bottom left.
        let ring = [origin, origin + 1, origin + 4, origin + 3]
        var next = cells
        for index in 0..<4 {
            let from = ring[index]
            let to = ring[(index + (move.clockwise ? 1 : 3)) % 4]
            next[to] = cells[from]
        }
        cells = next
    }
}

/// Before Jot's first step or word: its watercolor cube, a little larger, so the answer starts
/// with the same animation that then sits beside each step.
struct JotThinking: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            InkThinkingCube(size: 16)
                .foregroundStyle(Theme.ink2)
            // A band of the ring's watercolors drifts through the word, again and again.
            TimelineView(.animation(paused: reduceMotion)) { context in
                let cycle = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4) / 2.4
                let x = reduceMotion ? 0.5 : CGFloat(cycle) * 2.4 - 0.7
                Text("Thinking")
                    .font(.jfSecondary.weight(.medium))
                    .foregroundStyle(LinearGradient(
                        stops: [
                            .init(color: Theme.graphite, location: 0),
                            .init(color: AssistantRing.paintColors[0], location: 0.38),
                            .init(color: AssistantRing.paintColors[2], location: 0.5),
                            .init(color: AssistantRing.paintColors[3], location: 0.62),
                            .init(color: Theme.graphite, location: 1),
                        ],
                        startPoint: UnitPoint(x: x - 0.6, y: 0.5),
                        endPoint: UnitPoint(x: x + 0.6, y: 0.5)
                    ))
            }
        }
        .frame(height: 22, alignment: .leading)
        .padding(.leading, 1)
        .accessibilityElement()
        .accessibilityLabel(Text("Answering…"))
    }
}

// MARK: - Jot's mark

/// The cat on its patch of peach, at the start of the line under each answer: who wrote it,
/// the way a signature closes a letter. On an answer that has just finished, the patch blooms in
/// and the cat gives its happy little hop once, then settles.
struct JotMark: View {
    @State private var mood: JotCat.Mood
    @State private var bloom: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(isJustFinished: Bool = false) {
        _mood = State(initialValue: isJustFinished ? .happy : .idle)
        _bloom = State(initialValue: isJustFinished ? 0.4 : 1)
    }

    var body: some View {
        ZStack {
            // The assistant's ring, alone: no paint behind it, no face.
            AssistantRing(AssistantRing.State(mood), size: 18, isAnimated: mood != .idle && !reduceMotion)
                .foregroundStyle(Theme.ink)
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
        .task {
            guard mood == .happy else { return }
            if reduceMotion {
                bloom = 1
                mood = .idle
                return
            }
            withAnimation(Theme.Motion.lively) { bloom = 1 }
            try? await Task.sleep(for: .seconds(2.4))
            withAnimation(Theme.Motion.standard) { mood = .idle }
        }
    }
}

// MARK: - Answer actions

/// A quiet round icon button under an answer: graphite, no label on screen (VoiceOver reads it).
struct AnswerIconLabel: View {
    let symbol: String

    var body: some View {
        ChatSymbol(symbol, size: Theme.Icon.s, weight: .medium)
            .foregroundStyle(Theme.graphite)
            .frame(width: 32, height: 32)
            .chatHover(Circle())
            .contentShape(.circle)
    }
}

// MARK: - Sent files

/// The files sent with a message, over its words: each on a small card, a patch of sky for a
/// PDF and of honey for a photo.
struct SentAttachments: View {
    let attachments: [AssistantModel.Attachment]

    var body: some View {
        VStack(alignment: .trailing, spacing: Theme.Space.xs) {
            ForEach(Array(attachments.enumerated()), id: \.element.id) { index, attachment in
                HStack(spacing: Theme.Space.s + 2) {
                    InkBadge(
                        paint: attachment.kind == .pdf ? .sky : .honey,
                        glyph: attachment.kind == .pdf ? .fileText : .image,
                        size: 32,
                        variant: index + 2
                    )
                    VStack(alignment: .leading, spacing: 0) {
                        Text(attachment.name)
                            .font(.jfSecondary.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                        Text(attachment.kind == .pdf ? String(localized: "PDF · \(attachment.pages) pages") : String(localized: "Photo"))
                            .font(.jfLabel)
                            .foregroundStyle(Theme.graphite)
                    }
                }
                .padding(.leading, Theme.Space.s)
                .padding(.trailing, Theme.Space.m + 2)
                .padding(.vertical, Theme.Space.s)
                .frame(maxWidth: 260, alignment: .leading)
                .jfCard(radius: Theme.Radius.card)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

// MARK: - Lists

/// A list's mark in Jot's answers: a round dot of ink, hollow for a nested item.
struct BulletDot: View {
    var isHollow = false

    var body: some View {
        Group {
            if isHollow {
                Circle().strokeBorder(Theme.graphite, lineWidth: 1.2)
            } else {
                Circle().fill(Theme.graphite)
            }
        }
        .frame(width: 5, height: 5)
    }
}

// MARK: - Tasks in an answer

/// "- [ ] Call Ana" in Jot's answer: the words after the box, and whether it's ticked.
struct AnswerTaskItem {
    let text: String
    let isDone: Bool

    init?(_ line: String) {
        let marks: [(prefix: String, isDone: Bool)] = [("[ ] ", false), ("[x] ", true), ("[X] ", true)]
        guard let mark = marks.first(where: { line.hasPrefix($0.prefix) }) else { return nil }
        text = String(line.dropFirst(mark.prefix.count))
        isDone = mark.isDone
    }
}

/// The box of a to-do in an answer: an outline, or a patch of sage with a check.
struct AnswerTaskMark: View {
    let isDone: Bool

    var body: some View {
        ZStack {
            if isDone {
                RoundedRectangle(cornerRadius: Theme.Radius.mark, style: .continuous)
                    .fill(InkPaint.sage.fill)
                ChatSymbol("checkmark", size: 10, weight: .semibold)
                    .foregroundStyle(InkPaint.sage.deep)
            } else {
                RoundedRectangle(cornerRadius: Theme.Radius.mark, style: .continuous)
                    .strokeBorder(Theme.graphite, lineWidth: 1.2)
            }
        }
        .frame(width: 13, height: 13)
    }
}

// MARK: - Headings and rules

/// A short stroke of peach under a heading in Jot's answer, like a pen underlining a title.
/// Other places give it their own paint (Today's sage).
struct HeadingStroke: View {
    var paint: InkPaint = .peach

    var body: some View {
        InkStroke()
            .fill(paint.fill.opacity(0.75))
            .frame(width: 30, height: 5)
            .accessibilityHidden(true)
    }
}

/// A list section's name over a short stroke of its tab's paint, as written (not in capitals),
/// like the sections of Jot's conversations.
struct InkSectionLabel: View {
    let title: LocalizedStringKey
    var paint: InkPaint = .peach

    init(_ title: LocalizedStringKey, paint: InkPaint = .peach) {
        self.title = title
        self.paint = paint
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.jfLabel.weight(.semibold))
                .foregroundStyle(Theme.graphite)
                .textCase(nil)
            HeadingStroke(paint: paint)
        }
        .padding(.top, Theme.Space.s)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A `---` in Jot's answer: one small brushstroke in the middle of the column, not a full line.
struct InkRule: View {
    var body: some View {
        InkStroke()
            .fill(Theme.graphite.opacity(0.22))
            .frame(width: 72, height: 5)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Space.xs)
            .accessibilityHidden(true)
    }
}

// MARK: - Time while working

/// How long Jot has been at it, beside the step it's on: "12s", then "1m 4s". It shows from the
/// third second, so a quick answer never flashes a number.
struct ElapsedTime: View {
    let since: Date

    var body: some View {
        TimelineView(.periodic(from: since, by: 1)) { context in
            let seconds = max(0, Int(context.date.timeIntervalSince(since)))
            if seconds >= 3 {
                Text(Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .narrow)))
                    .font(.jfLabel)
                    .monospacedDigit()
                    .foregroundStyle(Theme.graphite.opacity(0.8))
                    .contentTransition(.numericText(countsDown: false))
                    .transition(.opacity)
            }
        }
        .fixedSize()
    }
}

// MARK: - Arrivals and hover

/// What arrives under an answer the moment it finishes (Jot's mark, Copy, Share, the pages it
/// read) comes in one after another, a few hundredths of a second apart. Anything drawn later,
/// like an old answer scrolled back into view, is simply there.
struct ChatArrival: ViewModifier {
    private let delay: Double
    @State private var isShown: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(index: Int, isOn: Bool) {
        delay = Double(min(index, Theme.Motion.staggerLimit)) * Theme.Motion.stagger * 2
        _isShown = State(initialValue: !isOn)
    }

    func body(content: Content) -> some View {
        content
            .opacity(isShown ? 1 : 0)
            .offset(y: isShown || reduceMotion ? 0 : 5)
            .onAppear {
                guard !isShown else { return }
                withAnimation(reduceMotion ? Theme.Motion.quick : Theme.Motion.standard.delay(delay)) {
                    isShown = true
                }
            }
    }
}

/// Under a pointer, a button in the chat gets a faint wash in its own shape, so on a Mac or an
/// iPad with a trackpad it's clear what a click will press.
struct ChatHover<S: Shape>: ViewModifier {
    let shape: S
    /// Over the button's own background (a capsule that already has a fill) instead of under it.
    var onTop = false
    @State private var isHovering = false

    func body(content: Content) -> some View {
        Group {
            if onTop {
                content.overlay {
                    shape.fill(ChatInk.hover).opacity(isHovering ? 1 : 0).allowsHitTesting(false)
                }
            } else {
                content.background {
                    shape.fill(ChatInk.hover).opacity(isHovering ? 1 : 0)
                }
            }
        }
        .onHover { hovering in
            withAnimation(Theme.Motion.quick) { isHovering = hovering }
        }
    }
}

extension View {
    /// Arrives a moment after the one before it, when `isOn`; see `ChatArrival`.
    func chatArrival(_ index: Int, isOn: Bool) -> some View {
        modifier(ChatArrival(index: index, isOn: isOn))
    }

    /// A faint wash in `shape` under a pointer; see `ChatHover`.
    func chatHover<S: Shape>(_ shape: S, onTop: Bool = false) -> some View {
        modifier(ChatHover(shape: shape, onTop: onTop))
    }
}

// MARK: - Symbols

/// A native symbol in outline, the icons of the assistant's screens, in the square a glyph of
/// that size took. `drawsOn`: it draws itself in when it appears, like a check made in ink.
struct ChatSymbol: View {
    let name: String
    var size: CGFloat
    var weight: Font.Weight
    var drawsOn: Bool
    @State private var isHidden: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ name: String, size: CGFloat = 20, weight: Font.Weight = .regular, drawsOn: Bool = false) {
        self.name = name
        self.size = size
        self.weight = weight
        self.drawsOn = drawsOn
        _isHidden = State(initialValue: drawsOn)
    }

    var body: some View {
        Image(systemName: name)
            .font(.system(size: size * 0.8, weight: weight))
            .symbolEffect(.drawOn, isActive: isHidden)
            .frame(width: size, height: size)
            .onAppear {
                guard isHidden else { return }
                if reduceMotion { isHidden = false } else { withAnimation { isHidden = false } }
            }
    }
}
