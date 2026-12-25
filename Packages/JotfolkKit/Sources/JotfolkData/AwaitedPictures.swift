import CryptoKit
import Foundation
import SwiftData
import JotfolkCore

/// A picture that an agent put in something with the app closed. The server can write the words and
/// keep the picture among the account's files, but not put one in the other: the block says which file
/// it is ("<account>/<hash>"), and the app does the rest when it opens.
public struct AwaitedPicture: Hashable, Sendable {
    public var block: UUID
    /// The thing on a slide that is the picture; none for a picture block.
    public var item: UUID?
    public var account: String
    public var hash: String

    init?(block: UUID, item: UUID? = nil, file: String) {
        let parts = file.lowercased().split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, UUID(uuidString: String(parts[0])) != nil, parts[1].count == 64, parts[1].allSatisfy(\.isHexDigit) else { return nil }
        self.block = block
        self.item = item
        account = String(parts[0])
        hash = String(parts[1])
    }

    /// The same on every device that brings it, so that two at once don't leave two.
    var asset: UUID {
        let bytes = Array(SHA256.hash(data: Data("\(block.uuidString)/\(hash)".utf8)).prefix(16))
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7], bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}

extension PageRepository {
    /// The pictures still to come of an account's pages. Another's, in a page they share, come with that
    /// person's own app.
    public func awaitedPictures(of account: String) -> [AwaitedPicture] {
        let image = BlockType.image.rawValue, slide = BlockType.slide.rawValue, none = Data()
        let blocks = (try? context.fetch(FetchDescriptor<Block>(predicate: #Predicate { ($0.typeRaw == image && $0.asset == nil && $0.payload != none) || $0.typeRaw == slide }))) ?? []
        return blocks.flatMap { block -> [AwaitedPicture] in
            guard block.page != nil else { return [] }
            if block.type == .image { return [block.payloadValue.file.flatMap { AwaitedPicture(block: block.uuid, file: $0) }].compactMap(\.self) }
            // A picture there is goes by its key, which has no bar.
            guard block.payload.contains(UInt8(ascii: "/")) else { return [] }
            return block.slide.items.compactMap { item in item.picture.flatMap { AwaitedPicture(block: block.uuid, item: item.id, file: $0) } }
        }.filter { $0.account == account.lowercased() }
    }

    /// Puts a picture that has come where it was awaited. Nothing if the person took that away meanwhile.
    @discardableResult
    public func bring(_ data: Data, for awaited: AwaitedPicture) -> Bool {
        let id = awaited.block
        var descriptor = FetchDescriptor<Block>(predicate: #Predicate { $0.uuid == id })
        descriptor.fetchLimit = 1
        guard let block = try? context.fetch(descriptor).first else { return false }
        if let item = awaited.item {
            var slide = block.slide
            guard let index = slide.items.firstIndex(where: { $0.id == item }), slide.items[index].picture?.lowercased() == awaited.account + "/" + awaited.hash else { return false }
            let canvas = slideCanvas(block)
            canvas.pictures[awaited.hash] = data
            canvas.updatedAt = .now
            slide.items[index].picture = awaited.hash
            setSlide(block, slide)
            return true
        }
        guard block.type == .image, block.asset == nil, block.payloadValue.file != nil else { return false }
        let asset = Asset(kind: .image, filename: "picture.jpg")
        asset.uuid = awaited.asset
        asset.data = data
        context.insert(asset)
        block.asset = asset
        var value = block.payloadValue
        value.file = nil
        block.payloadValue = value
        // A tall one on paper would take the whole sheet.
        if block.page?.paperBlock != nil, case .picture(let picture) = AssistantTools.paperPicture(data, words: ""), let share = picture.share {
            var look = block.paragraphLook
            look.width = share
            block.paragraphLook = look
        }
        block.updatedAt = .now
        return true
    }
}
