import SwiftUI
import ImageIO
import JotfolkCore
import JotfolkData
import JotfolkDesign

// MARK: - Web pages under an answer

/// The web pages an answer drew on, under "Sources" with the pages it read: the page's title,
/// its site under it, and a tap opens it in the browser.
struct WebSourceLinks: View {
    let sources: [WebSource]
    var animatesIn = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(sources.enumerated()), id: \.element.id) { index, source in
                Button {
                    openURL(source.url)
                } label: {
                    HStack(spacing: Theme.Space.s + 2) {
                        Image(systemName: "globe")
                            .font(.system(size: 15, weight: .regular))
                            .foregroundStyle(Theme.graphite)
                            .frame(width: 17)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: source.title)
                                .font(.jfSecondary)
                                .foregroundStyle(Theme.ink2)
                                .lineLimit(1)
                            Text(verbatim: source.site)
                                .font(.jfLabel)
                                .foregroundStyle(Theme.graphite)
                                .lineLimit(1)
                        }
                        Spacer(minLength: Theme.Space.s)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.graphite.opacity(0.7))
                    }
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.pressableRow)
                .chatArrival(index, isOn: animatesIn)
                .accessibilityLabel(Text(verbatim: "\(source.title), \(source.site)"))
                .accessibilityHint(Text("Opens in the browser"))
                .contextMenu {
                    Button { openURL(source.url) } label: { Label("Open in Browser", systemImage: "safari") }
                    ShareLink(item: source.url) { Label("Share", systemImage: "square.and.arrow.up") }
                }
            }
        }
    }
}

// MARK: - A picture the assistant made

/// A picture the assistant made, in the conversation: the image itself with rounded corners,
/// and one Liquid Glass button on it with what to do with it: add it to a page, make it a
/// page's cover, share it or see it whole. A tap on the picture opens it whole.
struct GeneratedImageCard: View {
    let image: GeneratedImage
    let onOpen: (UUID) -> Void

    @Environment(\.modelContext) private var modelContext
    @State private var picture: CGImage?
    @State private var isMissing = false
    @State private var placing: Placement?
    @State private var isViewing = false
    @State private var placedCount = 0

    private enum Placement: String, Identifiable {
        case add, cover
        var id: String { rawValue }
    }

    static let radius: CGFloat = 20
    static let maxHeight: CGFloat = 380

    var body: some View {
        Group {
            if let picture {
                Image(decorative: picture, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: Self.maxHeight, alignment: .leading)
                    .clipShape(.rect(cornerRadius: Self.radius, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                            .strokeBorder(Theme.line.opacity(0.7))
                    }
                    .overlay(alignment: .bottomTrailing) {
                        actions
                            .padding(Theme.Space.s + 2)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .contentShape(.rect(cornerRadius: Self.radius))
                    .onTapGesture { isViewing = true }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(Text(verbatim: image.prompt))
                    .accessibilityAddTraits(.isImage)
                    .transition(AnyTransition.opacity.combined(with: .scale(scale: 0.97, anchor: .top)).jfMotion())
            } else if isMissing {
                missing
            } else {
                RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                    .fill(Theme.paper)
                    .frame(height: 220)
            }
        }
        .animation(Theme.Motion.standard, value: picture != nil)
        .task(id: image.id) { load() }
        .sheet(item: $placing) { placement in
            JotPagePicker(current: nil) { id in place(placement, on: id) }
        }
        .sheet(isPresented: $isViewing) {
            if let picture {
                GeneratedImageViewer(picture: picture, image: image)
            }
        }
        .jfFeedback(.jfSuccess, trigger: placedCount)
    }

    /// The glass button on the picture, with everything it can do.
    private var actions: some View {
        Menu {
            Button { placing = .add } label: { Label("Add to a Page…", systemImage: "doc.badge.plus") }
            Button { placing = .cover } label: { Label("Use as a Page Cover…", systemImage: "photo.on.rectangle") }
            ShareLink(item: GeneratedImageStore.fileURL(image.id)) { Label("Share", systemImage: "square.and.arrow.up") }
            Button { isViewing = true } label: { Label("View Full Size", systemImage: "arrow.up.left.and.arrow.down.right") }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .frame(width: 38, height: 38)
                .contentShape(.circle)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(Text("Picture Actions"))
    }

    /// A picture made on another device: its file stayed there.
    private var missing: some View {
        HStack(spacing: Theme.Space.s + 2) {
            Image(systemName: "photo")
                .font(.system(size: 17))
                .foregroundStyle(Theme.graphite)
            Text("This picture is on the device that made it.")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
            Spacer(minLength: 0)
        }
        .padding(Theme.Space.l)
        .background(Theme.paper, in: .rect(cornerRadius: Self.radius, style: .continuous))
    }

    private func load() {
        guard picture == nil else { return }
        guard let data = GeneratedImageStore.data(image.id),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let decoded = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            isMissing = true
            return
        }
        picture = decoded
    }

    /// Puts the picture at the end of a page, or across its top, then opens the page.
    private func place(_ placement: Placement, on id: UUID) {
        let repository = PageRepository(context: modelContext)
        guard let page = repository.page(with: id), let data = GeneratedImageStore.data(image.id) else { return }
        switch placement {
        case .add:
            repository.insertImage(in: page, after: page.orderedBlocks.last, data: data, filename: "picture.jpg")
        case .cover:
            repository.setCover(page, imageData: data)
        }
        try? modelContext.save()
        placedCount += 1
        placing = nil
        onOpen(page.uuid)
    }
}

/// A picture the assistant made, whole, on its own: pinch or double-tap to look closer, share
/// it from the bar.
private struct GeneratedImageViewer: View {
    let picture: CGImage
    let image: GeneratedImage
    @Environment(\.dismiss) private var dismiss
    @State private var zoom: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1

    var body: some View {
        NavigationStack {
            Image(decorative: picture, scale: 1)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .scaleEffect(zoom * pinch)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(Theme.Space.l)
                .gesture(
                    MagnifyGesture()
                        .updating($pinch) { value, state, _ in state = value.magnification }
                        .onEnded { value in zoom = min(4, max(1, zoom * value.magnification)) }
                )
                .onTapGesture(count: 2) {
                    withAnimation(Theme.Motion.standard) { zoom = zoom > 1 ? 1 : 2 }
                }
                .background(Theme.page)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) { dismiss() }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        ShareLink(item: GeneratedImageStore.fileURL(image.id)) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel(Text("Share"))
                    }
                }
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
        }
    }
}

#if DEBUG
/// A stand-in picture for screenshots: soft washes of the palette on paper.
struct DebugPicture: View {
    static func jpegData() -> Data? {
        let renderer = ImageRenderer(content: DebugPicture().frame(width: 768, height: 512))
        return renderer.cgImage.flatMap(AssistantWeb.jpeg)
    }

    var body: some View {
        ZStack {
            Color(red: 0.98, green: 0.96, blue: 0.92)
            Circle().fill(Color(red: 0.86, green: 0.36, blue: 0.38).opacity(0.55)).frame(width: 300).blur(radius: 40).offset(x: -60, y: 10)
            Circle().fill(Color(red: 0.36, green: 0.55, blue: 0.86).opacity(0.45)).frame(width: 260).blur(radius: 46).offset(x: 110, y: -40)
            Circle().fill(Color(red: 0.95, green: 0.75, blue: 0.45).opacity(0.4)).frame(width: 220).blur(radius: 50).offset(x: 40, y: 120)
            Image(systemName: "heart")
                .font(.system(size: 150, weight: .ultraLight))
                .foregroundStyle(Color(red: 0.55, green: 0.18, blue: 0.22).opacity(0.75))
        }
    }
}
#endif
