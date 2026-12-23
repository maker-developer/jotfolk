import SwiftUI
import Observation
import JotfolkCore
import JotfolkDesign

/// The signed-in person's picture, as Google or GitHub gave it with the sign-in. It's kept as a
/// small file in the account's folder, so it's there at once and without a connection, and only
/// downloaded again when its address changes. Someone who came in with an email has none, and
/// keeps their initials.
@MainActor
@Observable
final class ProfilePictureStore {
    static let shared = ProfilePictureStore()
    static let fileName = "Profile Picture.jpg"

    private(set) var image: UIImage?
    @ObservationIgnored private var file: URL?
    @ObservationIgnored private var defaults: UserDefaults?
    @ObservationIgnored private var loading: Task<Void, Never>?

    /// Where the picture on the device came from.
    private static let sourceKey = "account.picture"

    /// Follows the account that's open; `nil` when nobody is signed in.
    func use(folder: URL?, defaults: UserDefaults?) {
        loading?.cancel()
        file = folder?.appendingPathComponent(Self.fileName)
        self.defaults = defaults
        image = file.flatMap { UIImage(contentsOfFile: $0.path) }
    }

    /// Takes the picture at this address, if it isn't the one already here.
    func adopt(_ address: URL?) {
        guard let address, let file, let defaults else { return }
        if image != nil, defaults.string(forKey: Self.sourceKey) == address.absoluteString { return }
        loading?.cancel()
        loading = Task { [weak self] in
            var request = URLRequest(url: address, timeoutInterval: 30)
            request.httpShouldHandleCookies = false
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200, data.count < 4_000_000,
                  let small = await Self.small(data), let jpeg = small.jpegData(compressionQuality: 0.88),
                  !Task.isCancelled, let self, self.file == file
            else { return }
            guard (try? jpeg.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil else { return }
            defaults.set(address.absoluteString, forKey: Self.sourceKey)
            withAnimation(Theme.Motion.gentle) { self.image = small }
        }
    }

    private nonisolated static func small(_ data: Data) async -> UIImage? {
        let side = CGFloat(ProfilePicture.side)
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        let scale = side / min(image.size.width, image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        }
    }

    #if DEBUG
    /// `-pictureDemo`: a made-up portrait, for screenshots.
    func pretend() {
        let side: CGFloat = 256
        image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            UIColor(red: 0.96, green: 0.78, blue: 0.62, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            UIColor(red: 0.29, green: 0.42, blue: 0.55, alpha: 1).setFill()
            UIBezierPath(ovalIn: CGRect(x: 38, y: 170, width: 180, height: 170)).fill()
            UIColor(red: 0.24, green: 0.17, blue: 0.15, alpha: 1).setFill()
            UIBezierPath(ovalIn: CGRect(x: 72, y: 40, width: 112, height: 124)).fill()
            UIColor(red: 0.90, green: 0.66, blue: 0.52, alpha: 1).setFill()
            UIBezierPath(ovalIn: CGRect(x: 84, y: 66, width: 88, height: 108)).fill()
        }
    }
    #endif
}

/// Someone in a circle: their picture when it's the person signed in and they have one, or their
/// initials, in the color that's theirs everywhere; an outline person when there's no name yet.
struct AccountAvatar: View {
    let name: String
    var size: CGFloat = 32
    /// Whose it is, for their color; none is the signed-in person's own accent.
    var userID: String?
    /// The signed-in person, whose picture is on the device.
    var isMe = false

    private var picture: UIImage? {
        guard isMe || (userID != nil && userID.map(People.id) == People.currentID) else { return nil }
        return ProfilePictureStore.shared.image
    }

    /// Someone known only by their email is its first letter, not a piece of its domain.
    private var initials: String {
        let known = name.contains("@") ? String(name.prefix { $0 != "@" }) : name
        return known.trimmingCharacters(in: .whitespaces).isEmpty ? "" : People.initials(known)
    }

    var body: some View {
        let color = userID.map { People.color(for: $0) }
        ZStack {
            if let picture {
                Image(uiImage: picture)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else {
                Circle().fill(color?.fill ?? Theme.accent.opacity(0.16))
                Group {
                    if initials.isEmpty {
                        Image(systemName: "person").font(.system(size: size * 0.42, weight: .regular))
                    } else {
                        Text(verbatim: initials).font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
                    }
                }
                .foregroundStyle(color?.text ?? Theme.accent)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
    }
}
