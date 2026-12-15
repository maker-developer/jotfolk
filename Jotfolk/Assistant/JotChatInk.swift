import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The small watercolor touches inside a conversation with Jot, in the same paints as the tab
// bar and the Details sheet (`InkPaint`, `InkPatch`): a patch of color behind what Jot made,
// three drops of ink while it starts to answer, and the cat on its patch under each answer.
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

// MARK: - Drops

/// Three drops of peach ink that rise and fall a little out of step: Jot has started and the
/// first words are on their way. At rest with Reduce Motion.
struct InkDrops: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if reduceMotion {
                drops(at: nil)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                    drops(at: timeline.date.timeIntervalSinceReferenceDate)
                }
            }
        }
        .frame(height: 22, alignment: .leading)
        .accessibilityElement()
        .accessibilityLabel(Text("Jot is answering…"))
    }

    private func drops(at time: TimeInterval?) -> some View {
        HStack(spacing: 6) {
            ForEach(0..<3, id: \.self) { index in
                // One full rise and fall every 1.1 s, each drop 0.15 s after the one before.
                let wave = time.map { 0.5 + 0.5 * sin(($0 - Double(index) * 0.15) * 2 * .pi / 1.1) } ?? 0.6
                ZStack {
                    InkBlob(variant: index).fill(InkPaint.peach.fill)
                    InkBlob(variant: index).stroke(InkPaint.peach.rim.opacity(0.5), lineWidth: 0.8)
                }
                .frame(width: 9, height: 9)
                .offset(y: -4 * wave)
                .opacity(0.55 + 0.45 * wave)
            }
        }
        .padding(.leading, 2)
    }
}

// MARK: - Jot's mark

/// The cat on its patch of peach, at the start of the line under each answer: who wrote it,
/// the way a signature closes a letter.
struct JotMark: View {
    var body: some View {
        ZStack {
            InkPatch(paint: .peach, variant: 1, pooled: false, strength: 0.9)
            JotCat(mood: .idle, size: 13, isAnimated: false)
                .foregroundStyle(Theme.ink)
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }
}

// MARK: - Answer actions

/// A quiet round icon button under an answer: graphite, no label on screen (VoiceOver reads it).
struct AnswerIconLabel: View {
    let glyph: Glyph

    var body: some View {
        GlyphIcon(glyph, size: Theme.Icon.s, weight: 1.9)
            .foregroundStyle(Theme.graphite)
            .frame(width: 32, height: 32)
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
