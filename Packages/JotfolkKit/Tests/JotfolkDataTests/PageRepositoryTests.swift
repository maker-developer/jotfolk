import Foundation
import SwiftData
import Testing
import JotfolkCore
@testable import JotfolkData

/// The samples have drawings, and PencilKit closes a process that isn't an app with an identifier
/// of its own, as the one `swift test` runs.
private let canDraw = Bundle.main.bundleIdentifier != nil

@MainActor
struct PageRepositoryTests {
    let container: ModelContainer
    let repository: PageRepository

    init() throws {
        container = try Persistence.makeContainer(inMemory: true)
        repository = PageRepository(context: container.mainContext)
    }

    @Test func createdPagesKeepCreationOrder() {
        let a = repository.createPage(title: "A")
        let b = repository.createPage(title: "B")
        let c = repository.createPage(title: "C")
        #expect(repository.rootPages().map(\.title) == ["A", "B", "C"])
        #expect(a.sortKey < b.sortKey && b.sortKey < c.sortKey)
    }

    @Test func subpagesBelongToTheirParent() {
        let parent = repository.createPage(title: "Parent")
        repository.createPage(title: "One", parent: parent)
        repository.createPage(title: "Two", parent: parent)
        #expect(parent.visibleChildren.map(\.title) == ["One", "Two"])
        #expect(repository.rootPages().map(\.title) == ["Parent"])
    }

    @Test func reorderMovesOnlyTheMovedPage() {
        let pages = ["A", "B", "C", "D"].map { repository.createPage(title: $0) }
        let keysBefore = pages.map(\.sortKey)
        // Move "D" to the front.
        repository.reorder(pages, fromOffsets: IndexSet(integer: 3), toOffset: 0)
        #expect(repository.rootPages().map(\.title) == ["D", "A", "B", "C"])
        #expect(Array(pages.prefix(3)).map(\.sortKey) == Array(keysBefore.prefix(3)))
        // Move "D" between "B" and "C".
        repository.reorder(repository.rootPages(), fromOffsets: IndexSet(integer: 0), toOffset: 3)
        #expect(repository.rootPages().map(\.title) == ["A", "B", "D", "C"])
    }

    @Test func reorderRenumbersWhenKeysCollide() {
        let pages = ["A", "B", "C"].map { repository.createPage(title: $0) }
        pages.forEach { $0.sortKey = "V" }
        let ordered = repository.rootPages()
        // Insert the last page between two pages that share the same key.
        repository.reorder(ordered, fromOffsets: IndexSet(integer: 2), toOffset: 1)
        #expect(repository.rootPages().map(\.title) == [ordered[0], ordered[2], ordered[1]].map(\.title))
        #expect(Set(repository.rootPages().map(\.sortKey)).count == 3)
    }

    @Test func moveIntoAnotherPage() throws {
        let a = repository.createPage(title: "A")
        let b = repository.createPage(title: "B")
        let child = repository.createPage(title: "Child", parent: b)
        try repository.move(a, to: b, at: 0)
        #expect(b.visibleChildren.map(\.title) == ["A", "Child"])
        #expect(repository.rootPages().map(\.title) == ["B"])
        try repository.move(child, to: nil)
        #expect(repository.rootPages().map(\.title) == ["B", "Child"])
    }

    @Test func moveRejectsCycles() {
        let parent = repository.createPage(title: "Parent")
        let child = repository.createPage(title: "Child", parent: parent)
        let grandchild = repository.createPage(title: "Grandchild", parent: child)
        #expect(throws: RepositoryError.cycle) { try repository.move(parent, to: grandchild) }
        #expect(throws: RepositoryError.cycle) { try repository.move(parent, to: parent) }
    }

    @Test func trashHidesSubtreeAndRestoreBringsItBack() {
        let parent = repository.createPage(title: "Parent")
        let child = repository.createPage(title: "Child", parent: parent)
        repository.trash(parent)
        #expect(repository.rootPages().isEmpty)
        #expect(child.trashedAt != nil)
        #expect(repository.trashedRoots().map(\.title) == ["Parent"])
        repository.restore(parent)
        #expect(repository.rootPages().map(\.title) == ["Parent"])
        #expect(child.trashedAt == nil)
        #expect(repository.trashedRoots().isEmpty)
    }

    @Test func restoringAChildOfATrashedPageMovesItToTheTop() {
        let parent = repository.createPage(title: "Parent")
        let child = repository.createPage(title: "Child", parent: parent)
        repository.trash(child)
        repository.trash(parent)
        repository.restore(child)
        #expect(child.parent == nil)
        #expect(repository.rootPages().map(\.title) == ["Child"])
    }

    @Test func purgeDeletesOnlyOldTrash() throws {
        let old = repository.createPage(title: "Old")
        let recent = repository.createPage(title: "Recent")
        repository.trash(old)
        repository.trash(recent)
        old.trashedAt = Date.now.addingTimeInterval(-31 * 24 * 60 * 60)
        repository.purgeTrash(olderThan: 30)
        try container.mainContext.save()
        #expect(repository.trashedRoots().map(\.title) == ["Recent"])
    }

    @Test func emptyTrashDeletesSubpagesToo() throws {
        let parent = repository.createPage(title: "Parent")
        repository.createPage(title: "Child", parent: parent)
        repository.appendBlock(to: parent, text: "Hello")
        repository.trash(parent)
        repository.emptyTrash()
        try container.mainContext.save()
        #expect(try container.mainContext.fetchCount(FetchDescriptor<Page>()) == 0)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<Block>()) == 0)
    }

    @Test func blocksKeepOrderAndFeedSearchText() {
        let page = repository.createPage(title: "Notes")
        repository.appendBlock(to: page, type: .heading2, text: "Title")
        repository.appendBlock(to: page, text: "First")
        repository.appendBlock(to: page, type: .todo, text: "Second", isChecked: true)
        #expect(page.orderedBlocks.map(\.plainText) == ["Title", "First", "Second"])
        #expect(page.plainTextCache == "Title\nFirst\nSecond")
    }

    @Test(.enabled(if: canDraw)) func seedingRunsOnce() throws {
        let defaults = try #require(UserDefaults(suiteName: "jotfolk.tests.\(UUID().uuidString)"))
        SampleContent.seedIfNeeded(in: container.mainContext, defaults: defaults)
        let count = try container.mainContext.fetchCount(FetchDescriptor<Page>())
        #expect(count > 0)
        SampleContent.seedIfNeeded(in: container.mainContext, defaults: defaults)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<Page>()) == count)
    }

    /// An install that got the original samples before due dates existed still gets the
    /// dated examples, once, and they fill every section of the Today tab.
    @Test(.enabled(if: canDraw)) func dueDateSamplesReachEarlierInstalls() throws {
        let defaults = try #require(UserDefaults(suiteName: "jotfolk.tests.\(UUID().uuidString)"))
        SampleContent.seed(using: repository)
        defaults.set(true, forKey: SampleContent.seededKey)

        SampleContent.seedIfNeeded(in: container.mainContext, defaults: defaults)
        let week = try #require(repository.page(with: SampleContent.IDs.week))
        #expect(week.isFavorite)
        #expect(repository.page(with: SampleContent.IDs.classTasks)?.parent?.uuid == SampleContent.IDs.medicine)
        #expect(repository.page(with: SampleContent.IDs.launchTasks)?.parent?.uuid == SampleContent.IDs.work)

        let today = DueDay.today()
        let dated = try container.mainContext.fetch(FetchDescriptor<Block>()).compactMap(\.dueDay)
        let sections = Set(dated.map { DueSection(due: $0, today: today) })
        #expect(sections == Set(DueSection.allCases))

        let count = try container.mainContext.fetchCount(FetchDescriptor<Page>())
        SampleContent.seedIfNeeded(in: container.mainContext, defaults: defaults)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<Page>()) == count)
    }

    /// Reminder samples join "Mi semana" on installs that already have it, all still ahead.
    @Test func reminderSamplesReachEarlierInstalls() throws {
        let defaults = try #require(UserDefaults(suiteName: "jotfolk.tests.\(UUID().uuidString)"))
        SampleContent.seed(using: repository)
        SampleContent.seedDueDates(using: repository, today: .today())
        defaults.set(true, forKey: SampleContent.seededKey)
        defaults.set(true, forKey: SampleContent.dueDatesKey)
        // Later samples that add pages of their own are tested on their own.
        // Repeating to-dos also carry reminders (some earlier today): they are tested on their own.
        defaults.set(true, forKey: SampleContent.repeatsKey)
        defaults.set(true, forKey: SampleContent.canvasKey)
        defaults.set(true, forKey: SampleContent.assistantKey)
        // Samples added later have tests of their own.
        for key in [SampleContent.studyPlanKey, SampleContent.groupsKey, SampleContent.roadmapKey, SampleContent.peopleKey,
                    SampleContent.templatesKey, SampleContent.chartsKey, SampleContent.formsKey, SampleContent.macGuideKey,
                    SampleContent.projectKey, SampleContent.webProjectKey] {
            defaults.set(true, forKey: key)
        }
        let pages = try container.mainContext.fetchCount(FetchDescriptor<Page>())

        let now = Date.now
        SampleContent.seedIfNeeded(in: container.mainContext, defaults: defaults)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<Page>()) == pages)

        let week = try #require(repository.page(with: SampleContent.IDs.week))
        let reminders = week.orderedBlocks.filter { $0.reminderTime != nil }
        #expect(reminders.count == 5)
        for block in reminders {
            let due = try #require(block.dueDay)
            let time = try #require(block.reminderTime)
            #expect(time.date(on: due) > now)
        }

        SampleContent.seedIfNeeded(in: container.mainContext, defaults: defaults)
        #expect(week.orderedBlocks.filter { $0.reminderTime != nil }.count == 5)
    }

    /// The handwriting sample lands under Medicina › Fisiología with two drawn canvases, once.
    @Test(.enabled(if: canDraw)) func canvasSampleReachesEarlierInstalls() throws {
        let defaults = try #require(UserDefaults(suiteName: "jotfolk.tests.\(UUID().uuidString)"))
        SampleContent.seed(using: repository)
        for key in [SampleContent.seededKey, SampleContent.dueDatesKey, SampleContent.remindersKey, SampleContent.repeatsKey] {
            defaults.set(true, forKey: key)
        }

        SampleContent.seedIfNeeded(in: container.mainContext, defaults: defaults)
        let notes = try #require(repository.page(with: SampleContent.IDs.handNotes))
        #expect(notes.parent?.title == "Fisiología")
        let canvases = notes.orderedBlocks.compactMap(\.canvas)
        #expect(canvases.count == 2)
        #if canImport(PencilKit)
        #expect(canvases.allSatisfy { !$0.drawing.isEmpty })
        #endif

        SampleContent.seedIfNeeded(in: container.mainContext, defaults: defaults)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<PageCanvas>()) == 2)
    }

    @Test func assistantGuideReachesEarlierInstallsOnce() throws {
        let defaults = try #require(UserDefaults(suiteName: "jotfolk.tests.\(UUID().uuidString)"))
        SampleContent.seed(using: repository)
        for key in [SampleContent.seededKey, SampleContent.dueDatesKey, SampleContent.remindersKey, SampleContent.repeatsKey, SampleContent.canvasKey] {
            defaults.set(true, forKey: key)
        }
        // Samples added later have tests of their own.
        for key in [SampleContent.studyPlanKey, SampleContent.groupsKey, SampleContent.roadmapKey, SampleContent.peopleKey,
                    SampleContent.templatesKey, SampleContent.chartsKey, SampleContent.formsKey, SampleContent.macGuideKey,
                    SampleContent.projectKey, SampleContent.webProjectKey] {
            defaults.set(true, forKey: key)
        }

        SampleContent.seedIfNeeded(in: container.mainContext, defaults: defaults)
        let guide = try #require(repository.page(with: SampleContent.IDs.assistant))
        #expect(guide.title == "Tu asistente")
        #expect(guide.isFavorite)
        #expect(guide.plainTextCache.contains("Ponme repasar Krebs el jueves a las 9"))

        SampleContent.seedIfNeeded(in: container.mainContext, defaults: defaults)
        #expect(repository.rootPages().filter { $0.title == "Tu asistente" }.count == 1)
    }

    /// Repeat samples join "Mi semana": one of each kind, each on a day its rule allows.
    @Test(.enabled(if: canDraw)) func repeatSamplesCoverEachKind() throws {
        let defaults = try #require(UserDefaults(suiteName: "jotfolk.tests.\(UUID().uuidString)"))
        SampleContent.seed(using: repository)
        SampleContent.seedDueDates(using: repository, today: .today())
        for key in [SampleContent.seededKey, SampleContent.dueDatesKey, SampleContent.remindersKey] {
            defaults.set(true, forKey: key)
        }

        SampleContent.seedIfNeeded(in: container.mainContext, defaults: defaults)
        let week = try #require(repository.page(with: SampleContent.IDs.week))
        let repeating = week.orderedBlocks.filter { $0.repeatRule != nil }
        #expect(repeating.count == 4)
        for block in repeating {
            let rule = try #require(block.repeatRule)
            let due = try #require(block.dueDay)
            #expect(rule.matches(due))
            #expect(due >= DueDay.today())
        }
    }
}

@MainActor
struct LibraryRepositoryTests {
    let container: ModelContainer
    let repository: PageRepository

    init() throws {
        container = try Persistence.makeContainer(inMemory: true)
        repository = PageRepository(context: container.mainContext)
    }

    @Test func severalPagesGoTogetherAndComeBack() throws {
        let folder = repository.createPage(title: "Folder"), inside = repository.createPage(title: "Inside", parent: folder)
        let a = repository.createPage(title: "A"), b = repository.createPage(title: "B"), c = repository.createPage(title: "C")
        let old = Date(timeIntervalSince1970: 1000)
        for page in [a, b, c] { page.updatedAt = old }
        let before = repository.remember([a, c])

        try repository.place([a, c], in: folder, before: inside)
        #expect(folder.visibleChildren.map(\.title) == ["A", "C", "Inside"])
        #expect(repository.rootPages().map(\.title) == ["Folder", "B"])
        // Being put somewhere isn't being edited.
        #expect(a.updatedAt == old)

        repository.putBack(before)
        #expect(repository.rootPages().map(\.title) == ["Folder", "A", "B", "C"])
        #expect(folder.visibleChildren.map(\.title) == ["Inside"])
    }

    @Test func aPlaceInsideWhatMovesIsRefused() {
        let folder = repository.createPage(title: "Folder"), inside = repository.createPage(title: "Inside", parent: folder)
        #expect(throws: RepositoryError.self) { try repository.place([folder], in: inside) }
        // What's under something that moves goes with it, once.
        #expect(repository.topmost([folder, inside]).map(\.title) == ["Folder"])
    }

    @Test func keysThatCollideAreMadeAnew() throws {
        let pages = ["A", "B", "C"].map { repository.createPage(title: $0) }
        pages[1].sortKey = pages[0].sortKey
        let new = repository.createPage(title: "New")
        let second = repository.rootPages()[1]
        try repository.place([new], in: nil, before: second)
        #expect(repository.rootPages()[1].title == "New")
        #expect(Set(repository.rootPages().map(\.sortKey)).count == 4)
    }

    @Test func theTrashIsTakenBack() {
        let folder = repository.createPage(title: "Folder", icon: "folder#rose"), inside = repository.createPage(title: "Inside", parent: folder)
        folder.updatedAt = Date(timeIntervalSince1970: 1000)
        let before = repository.remember([folder])
        repository.trash(folder)
        repository.putBack(before)
        #expect(folder.trashedAt == nil && inside.trashedAt == nil && folder.updatedAt == Date(timeIntervalSince1970: 1000))
    }
}
