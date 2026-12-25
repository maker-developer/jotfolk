#if os(iOS)
import SwiftUI
import Photos
import JotfolkDesign

/// What + opens under the chat's field: a sheet of glass, low on the screen. On top, Photos
/// and Camera as two large soft tiles, then the latest photos to tap and attach; under them
/// the other things to add, each with a line saying what it's for.
struct ComposerAddSheet: View {
    /// The page open behind the chat, offered first when it isn't in the message yet.
    var currentPage: String?
    var onCurrentPage: () -> Void = {}
    var onChoosePage: () -> Void
    var onFiles: () -> Void
    var onPhotos: () -> Void
    var onCamera: () -> Void
    /// A recent photo, tapped: its data, to read like the photos picked.
    var onPhoto: (Data) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var recent = RecentPhotos()

    private static let tile: CGFloat = 118

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            ScrollView(.horizontal) {
                HStack(spacing: Theme.Space.s) {
                    tile("Photos", glyph: .image) { close(then: onPhotos) }
                    if CameraPicker.isAvailable {
                        tile("Camera", glyph: .camera) { close(then: onCamera) }
                    }
                    ForEach(recent.assets, id: \.localIdentifier) { asset in
                        RecentPhotoTile(asset: asset, size: Self.tile, manager: recent.manager) {
                            recent.data(of: asset) { data in
                                guard let data else { return }
                                onPhoto(data)
                                dismiss()
                            }
                        }
                    }
                }
                .padding(.horizontal, Theme.Space.l)
            }
            .scrollIndicators(.hidden)
            .frame(height: Self.tile)

            VStack(alignment: .leading, spacing: 0) {
                if let currentPage {
                    row(Text(verbatim: currentPage), detail: "Use the page you have open", glyph: .fileText) { close(then: onCurrentPage) }
                }
                row(Text("Choose a Page"), detail: "It's read before answering", glyph: currentPage == nil ? .fileText : .folder) { close(then: onChoosePage) }
                row(Text("Files"), detail: "PDF, Word, PowerPoint, Excel…", glyph: .paperclip) { close(then: onFiles) }
            }
            .padding(.top, Theme.Space.s)
        }
        .padding(.top, Theme.Space.xl)
        .padding(.bottom, Theme.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .presentationDetents([.height(currentPage == nil ? 330 : 400)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(44)
        .task { await recent.load() }
    }

    private func tile(_ title: LocalizedStringKey, glyph: Glyph, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: Theme.Space.s) {
                GlyphIcon(glyph, size: 26)
                Text(title)
                    .font(.system(size: Theme.Size.title))
            }
            .foregroundStyle(Theme.ink)
            .frame(width: Self.tile, height: Self.tile)
            .background(Theme.ink.opacity(0.05), in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
            .contentShape(.rect(cornerRadius: Theme.Radius.panel))
        }
        .buttonStyle(.pressable)
    }

    private func row(_ title: Text, detail: LocalizedStringKey, glyph: Glyph, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.l) {
                GlyphIcon(glyph, size: 24)
                    .foregroundStyle(Theme.ink)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    title
                        .font(.system(size: Theme.Size.title))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Text(detail)
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.Space.l + 4)
            .padding(.vertical, Theme.Space.s + 2)
            .contentShape(.rect)
        }
        .buttonStyle(.pressableRow)
    }

    /// Closes the sheet first, so what the action opens comes up over the chat.
    private func close(then action: @escaping () -> Void) {
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            action()
        }
    }
}

/// The latest photos in the library, when the person lets Jotfolk see them.
@Observable @MainActor
private final class RecentPhotos {
    var assets: [PHAsset] = []
    let manager = PHCachingImageManager()

    func load() async {
        var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        guard status == .authorized || status == .limited else { return }
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = 24
        let result = PHAsset.fetchAssets(with: .image, options: options)
        var found: [PHAsset] = []
        result.enumerateObjects { asset, _, _ in found.append(asset) }
        assets = found
    }

    func data(of asset: PHAsset, done: @escaping @MainActor (Data?) -> Void) {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
            Task { @MainActor in done(data) }
        }
    }
}

private struct RecentPhotoTile: View {
    let asset: PHAsset
    let size: CGFloat
    let manager: PHCachingImageManager
    let action: () -> Void

    @State private var image: UIImage?
    @Environment(\.displayScale) private var scale

    var body: some View {
        Button(action: action) {
            ZStack {
                Theme.ink.opacity(0.05)
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .frame(width: size, height: size)
            .clipShape(.rect(cornerRadius: Theme.Radius.panel, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous)
                    .strokeBorder(Theme.ink.opacity(0.06), lineWidth: 0.75)
            }
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text("Photo"))
        .onAppear {
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .opportunistic
            let side = size * scale
            manager.requestImage(for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFill, options: options) { picture, _ in
                Task { @MainActor in withAnimation(Theme.Motion.quick) { image = picture } }
            }
        }
    }
}
#endif
