import Foundation
import SwiftData
import Testing
import JotfolkCore
@testable import JotfolkData

/// What an agent writes with the app closed says which file each picture is; the app puts them in.
@MainActor
struct AwaitedPicturesTests {
    private let account = "11111111-1111-4111-8111-111111111111", hash = String(repeating: "a", count: 64)

    private func repository() throws -> PageRepository {
        let container = try ModelContainer(for: Schema(versionedSchema: SchemaV1.self), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        return PageRepository(context: ModelContext(container))
    }

    private func block(_ type: BlockType, payload: String, in page: Page, _ repository: PageRepository) -> Block {
        let block = repository.insertBlock(in: page, after: page.orderedBlocks.last, type: type)
        block.payload = Data(payload.utf8)
        return block
    }

    @Test func aPictureAmongAPagesWordsIsPutThereOnce() throws {
        let repository = try repository(), page = repository.createPage(title: "Mar")
        let mine = block(.image, payload: #"{"file":"\#(account)/\#(hash)"}"#, in: page, repository)
        _ = block(.image, payload: #"{"file":"22222222-2222-4222-8222-222222222222/\#(hash)"}"#, in: page, repository)
        _ = block(.image, payload: #"{"file":"../secrets"}"#, in: page, repository)
        let awaited = repository.awaitedPictures(of: account.uppercased())
        #expect(awaited.map(\.block) == [mine.uuid])
        #expect(awaited.first?.hash == hash)

        let one = try #require(awaited.first)
        #expect(repository.bring(Data([1, 2, 3]), for: one))
        #expect(mine.asset?.data == Data([1, 2, 3]))
        // Another device bringing it at the same time makes the same record, not a second one.
        #expect(mine.asset?.uuid == one.asset)
        #expect(repository.awaitedPictures(of: account).isEmpty)
        #expect(!repository.bring(Data([4]), for: one))
    }

    @Test func aSlidesPictureGoesWithTheSlide() throws {
        let repository = try repository()
        let page = repository.makeDeck(title: "Mar", parent: nil, setup: DeckSetup(), slides: [Slide(layout: .pictureRight, items: [.place(.title), .place(.picture)]), Slide(layout: .pictureFull, items: [.place(.picture)])])
        let blocks = page.slideBlocks
        var slide = blocks[0].slide
        let index = try #require(slide.items.firstIndex { $0.role == .picture })
        slide.items[index].picture = "\(account)/\(hash)"
        repository.setSlide(blocks[0], slide)
        var other = blocks[1].slide
        other.items[0].picture = repository.addSlidePicture(Data([9]), to: blocks[1])
        repository.setSlide(blocks[1], other)

        let awaited = repository.awaitedPictures(of: account)
        #expect(awaited.map(\.item) == [slide.items[index].id])
        #expect(repository.bring(Data([7]), for: awaited[0]))
        let key = try #require(blocks[0].slide.items[index].picture)
        #expect(blocks[0].canvas?.pictures[key] == Data([7]))
        #expect(repository.awaitedPictures(of: account).isEmpty)
    }

    @Test func oneTheyTookAwayMeanwhileIsNotBrought() throws {
        let repository = try repository(), page = repository.createPage(title: "Mar")
        let block = block(.image, payload: #"{"file":"\#(account)/\#(hash)"}"#, in: page, repository)
        let awaited = repository.awaitedPictures(of: account)
        repository.deleteBlock(block)
        #expect(!repository.bring(Data([1]), for: awaited[0]))
    }
}
