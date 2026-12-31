import QuickLook
import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// What an agent leaves in the thread for the person to take, Jot's and everyone's alike: a file to open
// or send, a picture, a message that only needs their thumb, something it put in their calendar.

struct HandoutList: View {
    let given: [Handout]
    /// Opens a page a picture was put in.
    var onOpen: (UUID) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            ForEach(given) { one in
                switch one.kind {
                case .picture: HandedPicture(given: one, onOpen: onOpen)
                case .file: HandedFile(given: one)
                case .event: HandedEvent(given: one)
                case .watch: HandedWatch(given: one)
                case .mail, .message, .whatsapp, .call: HandedMessage(given: one)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The ones to show: a picture that went on to something else, or that other one was made of, is in
    /// there already.
    static func loose(_ given: [Handout], used: String) -> [Handout] {
        given.filter { $0.kind != .picture || !used.localizedCaseInsensitiveContains($0.id.uuidString) }
    }
}

/// Its picture, as any the chat shows: to put in a page, share or see large.
private struct HandedPicture: View {
    let given: Handout
    let onOpen: (UUID) -> Void
    @State private var image: GeneratedImage?

    var body: some View {
        GeneratedImageCard(image: image, aspect: given.aspect ?? 1, menu: given.subject == "code" ? .beside : given.subject == nil ? .corner : .top, isOnWhite: given.subject == "chart", onOpen: onOpen)
            .task(id: given.id) {
                guard image == nil else { return }
                // One that can't be brought says so in its place, instead of being waited for.
                if let file = AssistantModel.Attachment(given) { _ = await ChatFiles.shared.file(file) }
                image = GeneratedImage(id: given.id, prompt: given.title, model: "")
            }
    }
}

/// A line in a block like those of the pages it makes: its mark, its words, and what can be done.
private struct HandedRow<Mark: View, Trailing: View>: View {
    let title: String
    var line: String?
    var isGone = false
    @ViewBuilder var mark: Mark
    @ViewBuilder var trailing: Trailing
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        // Very large type takes the lines it needs.
        let most = type.isAccessibilitySize ? 7 : 2
        HStack(spacing: Theme.Space.m) {
            mark
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(.jfBody).foregroundStyle(isGone ? Theme.graphite : Theme.ink).lineLimit(most).multilineTextAlignment(.leading).animatedStrikethrough(isGone)
                if let line, !line.isEmpty { Text(verbatim: line).font(.jfLabel).foregroundStyle(Theme.graphite).lineLimit(most).multilineTextAlignment(.leading) }
            }
            Spacer(minLength: Theme.Space.s)
            trailing
        }
        .padding(.horizontal, MadeRow.inset)
        .padding(.vertical, 6)
        .frame(minHeight: 46)
        .contentShape(.rect)
    }
}

/// A file it made: a touch opens it over the thread, and the arrow sends it or saves it.
private struct HandedFile: View {
    let given: Handout
    @State private var picture: CGImage?
    @State private var place: URL?
    @State private var open: URL?
    @State private var isLost = false

    private var file: AssistantModel.Attachment? { AssistantModel.Attachment(given) }

    var body: some View {
        MadeWell {
            Button { open = place } label: {
                HandedRow(title: given.title, line: isLost ? String(localized: "It isn't here any more") : file.map(AttachmentLabels.sent)) { mark } trailing: {
                    // It holds the button's own room: the one that shares is on top, apart.
                    Color.clear.frame(width: 28, height: 28)
                }
            }
            .buttonStyle(.pressableRow)
            .disabled(place == nil)
            .overlay(alignment: .trailing) {
                if let place {
                    ShareLink(item: place) {
                        GlyphIcon(.upload, size: 19).foregroundStyle(Theme.accent).frame(width: 44, height: 44).contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(Text("Share"))
                    .padding(.trailing, MadeRow.inset - 8)
                    .transition(.opacity)
                }
            }
        }
        .quickLookPreview($open)
        .task(id: given.id) {
            guard place == nil, let file else { return }
            let found = await ChatFiles.shared.opened(file), first = format == nil ? await ChatFiles.shared.picture(file, side: 240) : nil
            withAnimation(Theme.Motion.quick) { place = found; picture = first; isLost = found == nil }
        }
    }

    /// The app's own face for each kind; a PDF, which has none, its first page.
    private var format: PageFormat? {
        switch (given.title as NSString).pathExtension.lowercased() {
        case "docx": .paper
        case "pptx": .deck
        case "xlsx", "csv": .sheet
        case "zip": .project
        case "pdf": nil
        default: .document
        }
    }

    @ViewBuilder
    private var mark: some View {
        if let format {
            FormatFace(format: format, size: 32).frame(width: 34, height: 44)
        } else if let picture {
            Image(decorative: picture, scale: 1).resizable().scaledToFill()
                .frame(width: 34, height: 44)
                .clipShape(.rect(cornerRadius: Theme.Radius.small, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).strokeBorder(Theme.ink.opacity(0.1), lineWidth: 0.75) }
                .transition(.opacity)
        } else {
            GlyphIcon(.fileText, size: 21).foregroundStyle(Theme.ink2).frame(width: 34, height: 44)
        }
    }
}

/// Something it put in their calendar: a touch goes there, and it can be taken off here.
private struct HandedEvent: View {
    let given: Handout

    private var isThere: Bool { given.event.map(PhoneEvents.shared.has) ?? false }

    /// When it is, and under it where.
    private var line: String {
        guard let at = given.at else { return given.text ?? "" }
        let day = at.formatted(.written.weekday(.abbreviated).day().month(.abbreviated)).capitalizedFirst
        let hours = given.until.map { (at..<max($0, at)).formatted(date: .omitted, time: .shortened) } ?? String(localized: "All day")
        return day + " · " + hours + (given.text.map { "\n" + $0 } ?? "")
    }

    var body: some View {
        let isThere = isThere
        MadeWell {
            Button { if let at = given.at { PhoneEvents.shared.open(at: at) } } label: {
                HandedRow(title: given.title, line: line, isGone: !isThere) {
                    GlyphIcon(.calendarDays, size: 19).foregroundStyle(isThere ? Theme.ink2 : Theme.graphite).frame(width: 25)
                } trailing: { if isThere { Text("Remove").font(.jfLabel.weight(.medium)).hidden() } }
            }
            .buttonStyle(.pressableRow)
            .disabled(!isThere)
            .overlay(alignment: .trailing) {
                if isThere {
                    Button { withAnimation(Theme.Motion.standard) { given.event.map(PhoneEvents.shared.remove) } } label: {
                        Text("Remove").font(.jfLabel.weight(.medium)).foregroundStyle(Theme.accent).frame(minHeight: 44).padding(.horizontal, MadeRow.inset).contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .transition(.opacity)
                }
            }
        }
        .animation(Theme.Motion.standard, value: isThere)
    }
}

/// Something an agent does by itself from then on: when, and what. It can be taken off here.
private struct HandedWatch: View {
    let given: Handout

    private var id: UUID? { given.event.flatMap(UUID.init(uuidString:)) }
    private var watch: WatchNote.Watch? { Watches.shared.kept.note.watches.first { $0.id == id } }

    var body: some View {
        let watch = watch
        MadeWell {
            HandedRow(title: watch?.when ?? given.title, line: given.text, isGone: watch == nil) {
                GlyphIcon(.eye, size: 19).foregroundStyle(watch == nil ? Theme.graphite : Theme.ink2).frame(width: 25)
            } trailing: {
                if let watch {
                    Button { withAnimation(Theme.Motion.standard) { Watches.shared.kept.change { $0.erase(watch.id) } } } label: {
                        Text("Remove").font(.jfLabel.weight(.medium)).foregroundStyle(Theme.accent).frame(minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .transition(.opacity)
                }
            }
        }
        .animation(Theme.Motion.standard, value: watch == nil)
    }
}

/// A message ready to go. It opens where it's sent from, already written: the person sends it.
private struct HandedMessage: View {
    let given: Handout
    @State private var isWhole = false
    @State private var failed = false
    @Environment(\.openURL) private var openURL

    private var action: LocalizedStringKey {
        switch given.kind {
        case .mail: "Open in Mail"
        case .whatsapp: "Open in WhatsApp"
        case .call: "Call"
        default: "Open in Messages"
        }
    }

    private var symbol: String {
        switch given.kind {
        case .mail: "envelope"
        case .call: "phone"
        default: "message"
        }
    }

    var body: some View {
        if given.text == nil, given.subject == nil { short } else { whole }
    }

    private func go() {
        guard let address = given.address else { return }
        openURL(address) { opened in withAnimation(Theme.Motion.quick) { failed = !opened } }
    }

    /// With nothing written, as a call: who, and the button beside.
    private var short: some View {
        MadeWell {
            Button(action: go) {
                HandedRow(title: given.title, line: failed ? String(localized: "There's no app here to open it with. You can copy it.") : nil) {
                    ChatSymbol(symbol, size: 17, weight: .medium).foregroundStyle(Theme.ink2).frame(width: 25)
                } trailing: { Text(action).font(.jfLabel.weight(.semibold)).foregroundStyle(Theme.accent) }
            }
            .buttonStyle(.pressableRow)
            .contextMenu { Button { UIPasteboard.general.string = given.title } label: { Label("Copy", glyph: .copy) } }
        }
    }

    private var whole: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.m) {
                ChatSymbol(symbol, size: 17, weight: .medium).foregroundStyle(Theme.ink2).frame(width: 25)
                VStack(alignment: .leading, spacing: 2) {
                    if !given.title.isEmpty { Text(verbatim: given.title).font(.jfSecondary.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2) }
                    if let subject = given.subject { Text(verbatim: subject).font(.jfSecondary).foregroundStyle(Theme.ink2).lineLimit(3) }
                    if given.title.isEmpty, given.subject == nil { Text("Message").font(.jfSecondary.weight(.semibold)).foregroundStyle(Theme.ink) }
                }
                Spacer(minLength: 0)
            }
            if let text = given.text {
                Text(verbatim: text).font(.jfSecondary).foregroundStyle(Theme.ink).lineLimit(isWhole ? nil : 7).multilineTextAlignment(.leading)
                    .contentShape(.rect)
                    .onTapGesture { withAnimation(Theme.Motion.standard) { isWhole.toggle() } }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint(Text(isWhole ? "Shows less" : "Shows all of it"))
            }
            HStack(spacing: Theme.Space.m) {
                Button(action: go) { Text(action).font(.jfLabel.weight(.semibold)).foregroundStyle(Theme.accent).frame(minHeight: 36).contentShape(.rect) }
                .buttonStyle(.pressable)
                Spacer(minLength: 0)
                if let text = given.text { CopyButton(text: text) }
            }
            if failed { Text("There's no app here to open it with. You can copy it.").font(.jfLabel).foregroundStyle(Theme.graphite).transition(.opacity) }
        }
        .padding(MadeRow.inset)
        .padding(.bottom, -Theme.Space.s)
        .background(ChatInk.bubble, in: .rect(cornerRadius: MadeRow.radius, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}
