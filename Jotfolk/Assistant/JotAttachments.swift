import SwiftUI
import JotfolkCore
import JotfolkDesign

/// A PDF or photo added in the field, before it is sent: read on the device while the person
/// writes, so it is ready when they send.
struct PendingAttachment: Identifiable, Equatable {
    var id = UUID()
    var name: String
    var kind: JotDocument.Kind
    /// Its text, once read.
    var document: JotDocument?
    /// Pages read so far, of how many, while it is being read.
    var progress: (done: Int, total: Int)?
    var failed = false
    /// What it looks like: the photo, or a PDF's first page.
    var picture: CGImage?
    /// Why it couldn't be read or transcribed, when that is known.
    var problem: String?

    var isReady: Bool { document != nil }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.document == rhs.document && lhs.failed == rhs.failed && lhs.picture === rhs.picture
            && lhs.progress?.done == rhs.progress?.done && lhs.progress?.total == rhs.progress?.total
    }
}

/// An attachment in the field: its name, and while it is read, how far; × takes it off.
struct PendingAttachmentChip: View {
    let attachment: PendingAttachment
    let onRemove: () -> Void

    var body: some View { if attachment.kind == .photo { photo } else { file } }

    /// A photo is itself, with its way out on its corner.
    private var photo: some View {
        ZStack {
            Theme.ink.opacity(0.06)
            if let picture = attachment.picture {
                Image(decorative: picture, scale: 1).resizable().scaledToFill().transition(.opacity)
            } else if attachment.failed {
                GlyphIcon(.info, size: 20).foregroundStyle(Theme.overdue)
            } else { ProgressView().controlSize(.small) }
        }
        .frame(width: 64, height: 64)
        .clipShape(.rect(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(alignment: .topTrailing) {
            Button(action: onRemove) {
                Image(systemName: "xmark").font(.system(size: Theme.Size.micro, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 20, height: 20).background(.black.opacity(0.55), in: .circle).padding(4).contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(Text("Remove"))
        }
        .animation(Theme.Motion.quick, value: attachment)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Photo"))
    }

    private var file: some View {
        HStack(spacing: Theme.Space.xs) {
            if let picture = attachment.picture, attachment.isReady || attachment.failed {
                Image(decorative: picture, scale: 1).resizable().scaledToFill().frame(width: 34, height: 44)
                    .clipShape(.rect(cornerRadius: Theme.Radius.small, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).strokeBorder(Theme.ink.opacity(0.1), lineWidth: 0.75) }
            } else if [.pdf, .file].contains(attachment.kind), !attachment.isReady, !attachment.failed {
                // While Jot reads it, the page fills with its blue from the foot.
                PageInk(progress: readShare, ink: .sky, size: Theme.Icon.m)
            } else if attachment.kind == .audio {
                // While it is transcribed, the waveform moves; then it rests.
                ChatSymbol("waveform", size: 18.75, weight: .regular)
                    .foregroundStyle(attachment.isReady || attachment.failed ? Theme.graphite : Theme.accent)
                    .symbolEffect(.variableColor.iterative, isActive: !attachment.isReady && !attachment.failed)
                    .frame(width: Theme.Icon.m, height: Theme.Icon.m)
            } else {
                GlyphIcon(attachment.kind == .photo ? .image : .fileText, size: Theme.Icon.s)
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
        .frame(maxWidth: 220, minHeight: 64, alignment: .leading)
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
        if attachment.kind == .audio {
            if attachment.failed { return attachment.problem ?? String(localized: "Couldn't transcribe it") }
            if let document = attachment.document { return AttachmentLabels.transcript(seconds: document.seconds ?? 0) }
            if let progress = attachment.progress, progress.done > 0 {
                return String(localized: "Transcribing \(progress.done) %")
            }
            return String(localized: "Transcribing…")
        }
        if attachment.failed { return String(localized: "No text found") }
        if let document = attachment.document {
            return document.kind == .pdf ? String(localized: "\(document.pages.count) pages") : document.kind == .file ? AttachmentLabels.kind(document.name) : String(localized: "Photo")
        }
        if let progress = attachment.progress, progress.total > 1 {
            return String(localized: "Reading \(progress.done) of \(progress.total)")
        }
        return String(localized: "Reading…")
    }
}

/// How attachments read under their names.
enum AttachmentLabels {
    static func sent(_ attachment: AssistantModel.Attachment) -> String {
        switch attachment.kind {
        case .pdf: String(localized: "PDF · \(attachment.pages) pages")
        case .photo: String(localized: "Photo")
        case .file: kind(attachment.name)
        case .audio: transcript(seconds: attachment.seconds ?? 0)
        }
    }

    /// What a file is, by its name.
    static func kind(_ name: String) -> String {
        switch (name as NSString).pathExtension.lowercased() {
        case "docx", "docm", "dotx": "Word"
        case "pptx", "pptm", "potx", "ppsx": "PowerPoint"
        case "xlsx", "xlsm": "Excel"
        case "md", "markdown": "Markdown"
        case let other: other.isEmpty ? String(localized: "File") : other.uppercased()
        }
    }

    /// "Transcript · 12 min", or seconds for a short one.
    static func transcript(seconds: Double) -> String {
        if seconds < 60 { return String(localized: "Transcript · \(Int(seconds.rounded())) s") }
        return String(localized: "Transcript · \(Int((seconds / 60).rounded())) min")
    }
}
