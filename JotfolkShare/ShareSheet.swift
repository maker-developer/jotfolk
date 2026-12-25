import SwiftUI
import UIKit
import JotfolkDesign

struct ShareSheet: View {
    let providers: [NSItemProvider]
    /// What the other app calls it.
    let given: String?
    let desk: Inbox.Desk?
    let close: (Bool) -> Void

    /// Where it goes: a page of its own in a folder, or in Projects, or at the end of one that's there.
    private enum Spot: Hashable { case projects, folder(Inbox.Desk.Place), page(Inbox.Desk.Place) }

    @State private var things: [Arrival]?
    @State private var pictures: [UIImage] = []
    @State private var title = ""
    @State private var spot = Spot.projects
    @State private var hasFailed = false
    @State private var hasKept = false

    private var isNew: Bool { if case .page = spot { false } else { true } }
    private var canKeep: Bool { desk != nil && things?.isEmpty == false && !hasKept }

    var body: some View {
        NavigationStack {
            Group {
                if desk == nil {
                    word("Open Jotfolk and sign in", "Then share it again.")
                } else if things?.isEmpty == true {
                    word("This can't be saved here", "Jotfolk takes photos, links, words, PDFs and files of Word, PowerPoint or Excel.")
                } else {
                    form
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.page)
            .navigationTitle(Text(verbatim: "Jotfolk"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { close(false) }.tint(Theme.ink) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark", action: keep).buttonStyle(.glassProminent).tint(Theme.accent).disabled(!canKeep)
                }
            }
            .alert("It couldn't be saved", isPresented: $hasFailed) { Button("OK") {} } message: { Text("Try again in a moment.") }
        }
        .tint(Theme.accent)
        .sensoryFeedback(.success, trigger: hasKept)
        .task { await read() }
    }

    private var form: some View {
        ScrollView {
            VStack(spacing: Theme.Space.l) {
                preview
                if isNew {
                    TextField("Name", text: $title, axis: .vertical).lineLimit(1...3).font(.jfBody.weight(.semibold)).foregroundStyle(Theme.ink).submitLabel(.done)
                        .onChange(of: title) { if title.contains("\n") { title = title.replacingOccurrences(of: "\n", with: "") } }
                        .padding(Theme.Space.l)
                        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
                }
                places("New Page In", [(.projects, String(localized: "Projects"), 0, .fileText)] + (desk?.folders ?? []).map { (.folder($0), $0.name, $0.depth + 1, .folder) })
                if let pages = desk?.pages, !pages.isEmpty { places("Add To", pages.map { (.page($0), $0.name, 0, .fileText) }) }
            }
            .padding(Theme.Space.edge)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .animation(Theme.Motion.standard, value: isNew)
        .animation(Theme.Motion.standard, value: things == nil)
    }

    // MARK: What it is

    @ViewBuilder private var preview: some View {
        if let things {
            VStack(spacing: Theme.Space.s) {
                if !pictures.isEmpty { photos }
                ForEach(things.filter { $0.kind != .photo }) { thing in
                    HStack(spacing: Theme.Space.m) {
                        GlyphIcon(thing.kind == .link ? .link : .fileText, size: Theme.Icon.l).foregroundStyle(Theme.graphite)
                        Text(verbatim: thing.kind == .words ? thing.text ?? "" : thing.kind == .link ? Self.shown(thing.text) : thing.file?.lastPathComponent ?? "")
                            .font(.jfSecondary).foregroundStyle(Theme.ink2).lineLimit(thing.kind == .words ? 6 : 1).truncationMode(thing.kind == .file ? .middle : .tail)
                        Spacer(minLength: 0)
                    }
                    .padding(Theme.Space.l)
                    .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
                    .accessibilityElement(children: .combine)
                }
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, minHeight: 120)
        }
    }

    @ViewBuilder private var photos: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        if pictures.count == 1, let one = pictures.first {
            Image(uiImage: one).resizable().scaledToFit().clipShape(shape).frame(maxHeight: 300).accessibilityLabel(Text("Photo"))
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Space.s), count: min(pictures.count, 3)), spacing: Theme.Space.s) {
                ForEach(Array(pictures.enumerated()), id: \.offset) { _, picture in
                    Color.clear.aspectRatio(1, contentMode: .fit).overlay { Image(uiImage: picture).resizable().scaledToFill() }.clipShape(shape).accessibilityLabel(Text("Photo"))
                }
            }
        }
    }

    private static func shown(_ link: String?) -> String {
        guard let link, let url = URL(string: link), let host = url.host() else { return link ?? "" }
        return host.replacingOccurrences(of: "www.", with: "") + (url.path() == "/" ? "" : url.path())
    }

    // MARK: Where

    /// Every place on a line of its own, its name whole.
    private func places(_ title: LocalizedStringKey, _ all: [(spot: Spot, name: String, depth: Int, glyph: Glyph)]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(title).font(.jfSecondary.weight(.medium)).foregroundStyle(Theme.graphite).padding(.leading, Theme.Space.l).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(all, id: \.spot) { place in
                    let isChosen = spot == place.spot
                    Button { spot = place.spot } label: {
                        HStack(spacing: Theme.Space.m) {
                            if place.spot == .projects { Image(systemName: "tray.full").foregroundStyle(Theme.graphite).frame(width: Theme.Icon.l) } else { GlyphIcon(place.glyph, size: Theme.Icon.l).foregroundStyle(Theme.graphite) }
                            Text(verbatim: place.name).foregroundStyle(Theme.ink).lineLimit(1)
                            Spacer(minLength: Theme.Space.s)
                            GlyphIcon(.check, size: Theme.Icon.l).foregroundStyle(Theme.accent).opacity(isChosen ? 1 : 0)
                        }
                        .font(.jfBody.weight(isChosen ? .semibold : .regular))
                        .padding(.leading, CGFloat(max(place.depth - 1, 0)) * Theme.Space.xl)
                        .padding(.horizontal, Theme.Space.l)
                        .frame(minHeight: 46)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            .padding(.vertical, Theme.Space.xs)
            .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sensoryFeedback(.selection, trigger: spot)
    }

    private func word(_ title: LocalizedStringKey, _ more: LocalizedStringKey) -> some View {
        VStack(spacing: Theme.Space.s) {
            Text(title).font(.jfHeading3).foregroundStyle(Theme.ink)
            Text(more).font(.jfSecondary).foregroundStyle(Theme.graphite)
        }
        .multilineTextAlignment(.center)
        .padding(Theme.Space.xxl)
    }

    // MARK: Reading and keeping

    private func read() async {
        guard things == nil, desk != nil else { return }
        var found: [Arrival] = []
        for provider in providers { if let thing = await Arrival.load(provider) { found.append(thing) } }
        // A link comes with its page's name as words, which is what it's called.
        let links = found.filter { $0.kind == .link }.map(\.text)
        if !links.isEmpty { found.removeAll { $0.kind == .words && ($0.text == given || links.contains($0.text)) } }
        let photos = found.filter { $0.kind == .photo }
        pictures = photos.compactMap { $0.thumbnail(photos.count == 1 ? 1200 : 400) }
        title = Self.name(found, given: given)
        things = found
    }

    private static func name(_ things: [Arrival], given: String?) -> String {
        guard let first = things.first else { return "" }
        if things.allSatisfy({ $0.kind == .photo }) {
            if things.count > 1 { return String(localized: "Photos") }
            // What a camera calls them says nothing.
            guard let name = first.name.map({ ($0 as NSString).deletingPathExtension }), !name.isEmpty, name.range(of: #"^(IMG|DSC|PXL|Image|image)?[-_ ]?[0-9A-F-]*$"#, options: .regularExpression) == nil else { return String(localized: "Photo") }
            return name
        }
        if let given, first.kind == .link || first.kind == .words { return String(given.prefix { !$0.isNewline }.prefix(120)) }
        return first.name ?? ""
    }

    private func keep() {
        guard let desk, let things, canKeep else { return }
        var files: [String: URL] = [:]
        let kept = things.enumerated().map { place, thing in
            // Its own name stays, after its place, so two alike don't meet.
            let file = thing.file.map { "\(place)/".replacingOccurrences(of: "/", with: "-") + $0.lastPathComponent }
            if let file, let url = thing.file { files[file] = url }
            return Inbox.Thing(kind: thing.kind, text: thing.text, file: file)
        }
        var parcel = Inbox.Parcel(owner: desk.owner, title: title.trimmingCharacters(in: .whitespacesAndNewlines), things: kept)
        switch spot {
        case .projects: break
        case .folder(let place): parcel.folder = place.id
        case .page(let place): parcel.page = place.id
        }
        do {
            try Inbox.leave(parcel, files: files)
            hasKept = true
            // Time for the tap to be felt.
            Task { try? await Task.sleep(for: .milliseconds(180)); close(true) }
        } catch { hasFailed = true }
    }
}
