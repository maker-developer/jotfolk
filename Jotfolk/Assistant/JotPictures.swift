import Foundation
import JotfolkCore
import JotfolkData
#if DEBUG
import UIKit
#endif

/// The pictures of what Jot and the agents make, ready before the call runs. The ones there are come to
/// this device from wherever they're kept; the ones to be made are drawn several at once, and aren't
/// paid for twice when a call has to be made again.
enum JotPictures {
    struct Ready {
        var args: JSONValue
        /// For the call's answer: what was made, by its id, and what couldn't be had.
        var told: JSONValue?
        fileprivate var wishes: [PictureWish] = []
    }

    /// How many are drawn at a time.
    private static let atOnce = 4
    /// The ones drawn for a call that came to nothing, for when it's made again.
    private static var spare: [PictureWish: UUID] = [:]
    private static var fetched: [URL: UUID] = [:]

    /// A call with its pictures on the device. `said` is what the person has written, `seen` the pictures of
    /// the web page in front by their number, and `file` finds one sent in the thread or kept in the account.
    static func ready(_ name: String, _ args: JSONValue, tools: AssistantTools, said: String, seen: [Int: String] = [:],
                      file: (String) async -> UUID?, progress: (Int, Int) -> Void) async -> Ready {
        let shape = tools.slideShape(args), all = AssistantTools.pictures(of: name, args, slideShape: shape)
        guard !all.isEmpty, !tools.failsBeforePictures(name, args) else { return Ready(args: args) }
        var ids: [AssistantTools.PictureSaid: UUID] = [:], made: [JSONValue] = [], missing: [String] = [], wishes: [PictureWish] = []
        for one in all {
            switch one {
            case .drawing(let wish): wishes.append(wish)
            case .named(let source):
                if let id = await find(source, tools: tools, said: said, seen: seen, file: file) { ids[one] = id } else {
                    missing.append("“\(source.prefix(80))”: no such picture. Use an image_id you've been given, or say in draw what it should show.")
                }
            }
        }
        if wishes.count > AssistantTools.mostDrawings {
            missing.append("Only \(AssistantTools.mostDrawings) are drawn for one call: ask for the other \(wishes.count - AssistantTools.mostDrawings) in the next.")
            wishes = Array(wishes.prefix(AssistantTools.mostDrawings))
        }
        for wish in wishes { if let id = spare[wish], GeneratedImageStore.data(id) != nil { ids[.drawing(wish)] = id } }
        let new = wishes.filter { ids[.drawing($0)] == nil }
        if !new.isEmpty {
            var done = 0
            progress(done, new.count)
            let drawn = await draw(new) { _, _ in done += 1; progress(done, new.count) }
            for wish in new {
                if let image = drawn[wish]?.image { ids[.drawing(wish)] = image.id; spare[wish] = image.id } else {
                    let why = drawn[wish]?.response["error"]?.stringValue ?? "It couldn't be made this time."
                    if !missing.contains(where: { $0.hasSuffix(why) }) { missing.append("“\(wish.prompt.prefix(60))”: \(why)") }
                }
            }
        }
        for wish in wishes {
            if let id = ids[.drawing(wish)] { made.append(["image_id": .string(id.uuidString), "shows": .string(String(wish.prompt.prefix(60)))]) }
        }
        var told: [String: JSONValue] = [:]
        if !made.isEmpty { told["made"] = .array(made) }
        if !missing.isEmpty { told["missing"] = .array(missing.map(JSONValue.string)) }
        return Ready(args: AssistantTools.settingPictures(name, args, slideShape: shape) { ids[$0] }, told: told.isEmpty ? nil : .object(told), wishes: wishes)
    }

    /// The call's answer with what's to be known of its pictures. Once it's done, they're no longer spare.
    static func telling(_ ready: Ready, in response: JSONValue) -> JSONValue {
        if response["error"] == nil { for wish in ready.wishes { spare[wish] = nil } }
        guard let told = ready.told, case .object(var answer) = response else { return response }
        answer["pictures"] = told
        return .object(answer)
    }

    /// Draws what's wished, a few at a time. `arrived` hears of each as it comes.
    static func draw(_ wishes: [PictureWish], ids: [PictureWish: UUID] = [:], arrived: (PictureWish, AssistantWeb.Picture) -> Void) async -> [PictureWish: AssistantWeb.Picture] {
        var made: [PictureWish: AssistantWeb.Picture] = [:], waiting = wishes[...]
        await withTaskGroup(of: (PictureWish, AssistantWeb.Picture).self) { group in
            func next() {
                guard !Task.isCancelled, let wish = waiting.popFirst() else { return }
                let id = ids[wish] ?? UUID()
                group.addTask { @MainActor in (wish, await AssistantWeb.createImage(prompt: wish.prompt, shape: AssistantWeb.Shape(rawValue: wish.shape) ?? .square, id: id)) }
            }
            for _ in 0..<atOnce { next() }
            for await (wish, picture) in group {
                made[wish] = picture
                arrived(wish, picture)
                next()
            }
        }
        return made
    }

    // MARK: The ones there are

    private static func find(_ source: String, tools: AssistantTools, said: String, seen: [Int: String], file: (String) async -> UUID?) async -> UUID? {
        if let id = UUID(uuidString: source), GeneratedImageStore.data(id) != nil { return id }
        if let kept = await file(source) { return kept }
        // One of the web page in front, by its number.
        if let number = Int(source), let address = seen[number], let url = URL(string: address) { return await fetch(url) }
        if let url = URL(string: source), url.scheme != nil {
            // Only an address the person gave or a page showed. One that comes from anywhere else could be
            // made to carry what's in their notes to whoever keeps that address.
            guard said.contains(source) || seen.values.contains(source) else { return nil }
            return await fetch(url)
        }
        guard let photo = tools.documentSource(source), photo.kind == .photo else { return nil }
        if GeneratedImageStore.data(photo.id) != nil { return photo.id }
        return await keep(photo.data, id: photo.id)
    }

    private static func fetch(_ url: URL) async -> UUID? {
        guard url.scheme?.lowercased() == "https", LinkReader.isAllowed(url) else { return nil }
        if let known = fetched[url], GeneratedImageStore.data(known) != nil { return known }
        var request = URLRequest(url: url, timeoutInterval: 25)
        request.setValue(LinkReader.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await LinkReader.session.data(for: request), response.url.map(LinkReader.isAllowed) ?? true,
              (response as? HTTPURLResponse)?.statusCode ?? 0 < 400, data.count < 30_000_000, let id = await keep(data, id: UUID()) else { return nil }
        fetched[url] = id
        return id
    }

    private static func keep(_ data: Data, id: UUID) async -> UUID? {
        guard let photo = await ChatFiles.photo(data) else { return nil }
        return (try? GeneratedImageStore.save(photo.data, id: id)) == nil ? nil : id
    }

    // MARK: The ones made before

    private struct Made: Codable {
        var id: UUID
        /// Where the account keeps it, for the agents that work with the app closed.
        var file: String?
        var words: String
        var at: Date
    }

    private static let madeKey = "account.picturesMade"
    private static var defaults: UserDefaults { AccountSpaces.shared.current?.defaults ?? .standard }

    /// So that “the one you made yesterday” can be found again.
    static func remember(_ image: GeneratedImage, file: String? = nil, at date: Date = .now) {
        var all = made()
        guard all.first(where: { $0.id == image.id })?.file != file || file == nil else { return }
        all.removeAll { $0.id == image.id }
        all.append(Made(id: image.id, file: file, words: String(image.prompt.prefix(90)), at: date))
        defaults.set(try? JSONEncoder().encode(all.sorted { $0.at > $1.at }.prefix(24).map { $0 }), forKey: madeKey)
    }

    private static func made() -> [Made] {
        defaults.data(forKey: madeKey).flatMap { try? JSONDecoder().decode([Made].self, from: $0) } ?? []
    }

    /// The last ones, for whoever's asked something about pictures; nothing for any other request.
    static func lately(for words: String, most: Int) -> String? {
        guard JotRequest.speaksOfPictures(words) else { return nil }
        let last = made().prefix(most).map { "“\($0.words.prefix(50))” \($0.file ?? $0.id.uuidString) (\(DueDay($0.at).string))" }
        return last.isEmpty ? nil : "Pictures made before, the last first, for any tool's image: " + last.joined(separator: "; ") + "."
    }
}

#if DEBUG
extension JotPictures {
    /// A pretend picture for the simulator, so nothing is drawn nor paid for: `-jotScript`.
    static func pretend(_ prompt: String, _ shape: AssistantWeb.Shape) -> Data? {
        let size = shape == .square ? CGSize(width: 900, height: 900) : shape == .portrait ? CGSize(width: 800, height: 1200) : CGSize(width: 1200, height: 800)
        let hue = CGFloat(prompt.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 360 }) / 360
        return UIGraphicsImageRenderer(size: size, format: { let format = UIGraphicsImageRendererFormat(); format.scale = 1; return format }()).image { context in
            let colors = [UIColor(hue: hue, saturation: 0.45, brightness: 0.95, alpha: 1).cgColor, UIColor(hue: (hue + 0.12).truncatingRemainder(dividingBy: 1), saturation: 0.7, brightness: 0.55, alpha: 1).cgColor]
            if let light = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1]) {
                context.cgContext.drawLinearGradient(light, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            UIColor(hue: hue, saturation: 0.2, brightness: 1, alpha: 0.9).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: size.width * 0.58, y: size.height * 0.16, width: size.width * 0.2, height: size.width * 0.2))
            for index in 0..<3 {
                let y = size.height * (0.62 + CGFloat(index) * 0.13), wave = UIBezierPath()
                wave.move(to: CGPoint(x: 0, y: y))
                wave.addCurve(to: CGPoint(x: size.width, y: y), controlPoint1: CGPoint(x: size.width * 0.3, y: y - 110), controlPoint2: CGPoint(x: size.width * 0.7, y: y + 110))
                wave.addLine(to: CGPoint(x: size.width, y: size.height)); wave.addLine(to: CGPoint(x: 0, y: size.height)); wave.close()
                UIColor(hue: (hue + 0.12).truncatingRemainder(dividingBy: 1), saturation: 0.75, brightness: 0.5 - CGFloat(index) * 0.12, alpha: 0.9).setFill()
                wave.fill()
            }
        }.jpegData(compressionQuality: 0.85)
    }
}
#endif
