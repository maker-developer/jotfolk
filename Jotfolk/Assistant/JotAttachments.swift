import SwiftUI
import JotfolkCore
import JotfolkDesign

/// A PDF or photo added in the field, before it is sent: read on the device while the person
/// writes, so it is ready when they send.
struct PendingAttachment: Identifiable, Equatable {
    let id = UUID()
    var name: String
    var kind: JotDocument.Kind
    /// Its text, once read.
    var document: JotDocument?
    /// Pages read so far, of how many, while it is being read.
    var progress: (done: Int, total: Int)?
    var failed = false

    var isReady: Bool { document != nil }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.document == rhs.document && lhs.failed == rhs.failed
            && lhs.progress?.done == rhs.progress?.done && lhs.progress?.total == rhs.progress?.total
    }
}

/// An attachment in the field: its name, and while it is read, how far; × takes it off.
struct PendingAttachmentChip: View {
    let attachment: PendingAttachment
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.xs) {
            if attachment.kind == .pdf, !attachment.isReady, !attachment.failed {
                // While Jot reads it, the page fills with its peach from the foot.
                PageInk(progress: readShare, ink: .peach, size: Theme.Icon.m)
            } else {
                GlyphIcon(attachment.kind == .pdf ? .fileText : .image, size: Theme.Icon.s)
                    .foregroundStyle(Theme.graphite)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(attachment.name)
                    .font(.jfLabel.weight(.medium))
                    .foregroundStyle(Theme.ink2)
                    .lineLimit(1)
                Text(status)
                    .font(.caption2)
                    .foregroundStyle(attachment.failed ? Theme.overdue : Theme.graphite)
                    .contentTransition(.numericText())
                    .lineLimit(1)
            }
            Button(action: onRemove) {
                ChatSymbol("xmark", size: Theme.Icon.xs, weight: .medium)
                    .foregroundStyle(Theme.graphite)
                    .frame(width: 22, height: 22)
                    .contentShape(.circle)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(Text("Remove"))
        }
        .padding(.leading, Theme.Space.s)
        .padding(.trailing, Theme.Space.xxs)
        .padding(.vertical, Theme.Space.xs)
        .frame(maxWidth: 220, alignment: .leading)
        .background(Theme.well, in: .rect(cornerRadius: Theme.Radius.control, style: .continuous))
        .animation(Theme.Motion.quick, value: attachment)
        .accessibilityElement(children: .combine)
    }

    /// How much of the PDF has been read, once that is known.
    private var readShare: Double? {
        guard let progress = attachment.progress, progress.total > 0 else { return nil }
        return Double(progress.done) / Double(progress.total)
    }

    private var status: String {
        if attachment.failed { return String(localized: "No text found") }
        if let document = attachment.document {
            return document.kind == .pdf ? String(localized: "\(document.pages.count) pages") : String(localized: "Photo")
        }
        if let progress = attachment.progress, progress.total > 1 {
            return String(localized: "Reading \(progress.done) of \(progress.total)")
        }
        return String(localized: "Reading…")
    }
}

/// The files sent with a message, over its words.
struct AttachmentStack: View {
    let attachments: [AssistantModel.Attachment]

    var body: some View {
        VStack(alignment: .trailing, spacing: Theme.Space.xs) {
            ForEach(attachments) { attachment in
                HStack(spacing: Theme.Space.s) {
                    // Read by Jot: its icon in ink on a dab of Jot's peach.
                    GlyphIcon(attachment.kind == .pdf ? .fileText : .image, size: Theme.Icon.m)
                        .foregroundStyle(Theme.ink)
                        .background {
                            ZStack {
                                InkBlob(variant: 2).fill(InkPaint.peach.fill.opacity(0.85))
                                InkBlob(variant: 2).stroke(InkPaint.peach.rim.opacity(0.5), lineWidth: 0.8)
                            }
                            .frame(width: Theme.Icon.m * 0.8, height: Theme.Icon.m * 0.75)
                            .offset(y: Theme.Icon.m * 0.06)
                        }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(attachment.name)
                            .font(.jfSecondary.weight(.medium))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                        Text(attachment.kind == .pdf ? String(localized: "PDF · \(attachment.pages) pages") : String(localized: "Photo"))
                            .font(.jfLabel)
                            .foregroundStyle(Theme.graphite)
                    }
                }
                .padding(.horizontal, Theme.Space.m)
                .padding(.vertical, Theme.Space.s)
                .frame(maxWidth: 260, alignment: .leading)
                .jfCard(radius: Theme.Radius.card)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}
