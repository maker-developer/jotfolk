import Foundation
import SwiftData
import JotfolkCore
import Testing
@testable import JotfolkData

@MainActor
struct BlockRepositoryTests {
    let container: ModelContainer
    let repository: PageRepository
    let page: Page

    init() throws {
        container = try Persistence.makeContainer(inMemory: true)
        repository = PageRepository(context: container.mainContext)
        page = repository.createPage(title: "Notes")
    }

    /// Everything a block keeps in its payload comes back from what's written: a field left out of
    /// its keys compiles, and is lost.
    @Test func everythingInThePayloadIsReallySaved() throws {
        let page = repository.createPage(title: "Página")
        let block = repository.appendBlock(to: page, type: .todo, text: "Tarea")
        block.dueDay = DueDay(string: "2030-01-02")
        block.reminderTime = ReminderTime(hour: 9, minute: 30)
        block.plannedMinutes = 45
        block.isAlarm = true
        block.repeatRule = .weekdays
        block.priority = .high
        block.linkedPageID = page.uuid
        block.codeLanguage = .swift
        block.isToggleHeading = true
        block.embedViewID = page.uuid
        block.table = TableContent(rows: [["Celda", ""], ["", ""]])
        // Read as it would be after closing the app: only from what was written.
        let copy = repository.appendBlock(to: page, type: .todo, text: "Copia")
        copy.payload = block.payload
        let saved = try #require(JSONSerialization.jsonObject(with: copy.payload) as? [String: Any])
        #expect(Set(saved.keys).isSuperset(of: ["due", "remind", "minutes", "alarm", "repeat", "priority", "page", "lang", "toggle", "view", "table"]))
        #expect(copy.dueDay?.string == "2030-01-02" && copy.reminderTime == ReminderTime(hour: 9, minute: 30) && copy.plannedMinutes == 45)
        #expect(copy.isAlarm && copy.repeatRule == .weekdays && copy.priority == .high && copy.linkedPageID == page.uuid)
        #expect(copy.codeLanguage == .swift && copy.isToggleHeading && copy.embedViewID == page.uuid && copy.table[0, 0] == "Celda")
    }

    /// An older version edits a to-do made on a newer one: what it doesn't know stays.
    @Test func whatANewerVersionWroteSurvivesAnEdit() throws {
        let page = repository.createPage(title: "Página")
        let block = repository.appendBlock(to: page, type: .todo, text: "Tarea")
        block.payload = Data(#"{"due":"2030-01-02","fromTheFuture":{"a":1}}"#.utf8)
        #expect(block.dueDay?.string == "2030-01-02")
        block.dueDay = DueDay(string: "2030-01-05")
        #expect(block.dueDay?.string == "2030-01-05")
        #expect(String(decoding: block.payload, as: UTF8.self).contains("fromTheFuture"))
        block.dueDay = nil
        #expect(block.dueDay == nil && String(decoding: block.payload, as: UTF8.self).contains("fromTheFuture"))
        // One of ours only, taken away, leaves nothing behind.
        let plain = repository.appendBlock(to: page, type: .todo, text: "Otra")
        plain.dueDay = DueDay(string: "2030-01-02")
        plain.dueDay = nil
        #expect(plain.payload.isEmpty)
    }

    @Test func insertsBlocksWhereAsked() {
        let a = repository.insertBlock(in: page, after: nil, text: "A")
        let c = repository.insertBlock(in: page, after: a, text: "C")
        repository.insertBlock(in: page, after: a, text: "B")
        repository.insertBlock(in: page, after: nil, text: "Top")
        repository.insertBlock(in: page, after: c, text: "End")
        #expect(page.orderedBlocks.map(\.plainText) == ["Top", "A", "B", "C", "End"])
    }

    @Test func editingKeepsTheSearchTextCurrent() {
        let block = repository.insertBlock(in: page, after: nil, text: "Mitochondria")
        repository.setText(block, "Mitochondria make ATP")
        #expect(page.plainTextCache == "Mitochondria make ATP")
        repository.deleteBlock(block)
        #expect(page.plainTextCache.isEmpty)
        #expect(page.orderedBlocks.isEmpty)
    }

    @Test func aSpreadsheetLeftEmptyIsBlank() {
        let made = repository.createPage(icon: "spreadsheet")
        let block = repository.insertSheet(in: made, after: nil)
        #expect(repository.isBlank(made))
        var book = block.workbook
        book.sheets[0][CellAddress(column: 0, row: 0)].input = "=1+1"
        repository.setWorkbook(block, book)
        #expect(!repository.isBlank(made))
        #expect(!repository.isBlank(repository.createPage(icon: "star")))
    }

    @Test func pdfsKeepHandwritingPerPage() throws {
        let block = repository.insertPDF(in: page, after: nil, data: Data([0x25]), filename: "Tema 4.pdf", pageCount: 3)
        let asset = try #require(block.asset)
        #expect(block.type == .pdf)
        #expect(asset.pageCount == 3)
        #expect(page.plainTextCache == "Tema 4.pdf")
        repository.setAnnotation(of: asset, page: 1, drawing: Data([1]), isEmpty: false)
        repository.setAnnotation(of: asset, page: 1, drawing: Data([2]), isEmpty: false)
        #expect(repository.annotation(of: asset, page: 1)?.drawing == Data([2]))
        #expect(repository.annotatedPageCount(of: asset) == 1)
        repository.setAnnotation(of: asset, page: 1, drawing: Data(), isEmpty: true)
        #expect(repository.annotation(of: asset, page: 1) == nil)
    }

    @Test func coversReplaceEachOther() throws {
        repository.setCover(page, preset: "dawn")
        let preset = try #require(repository.cover(of: page))
        #expect(PageRepository.coverPreset(of: preset) == "dawn")
        repository.setCover(page, imageData: Data([1, 2, 3]))
        let photo = try #require(repository.cover(of: page))
        #expect(PageRepository.coverPreset(of: photo) == nil)
        #expect(photo.data == Data([1, 2, 3]))
        let assets = try container.mainContext.fetch(FetchDescriptor<Asset>())
        #expect(assets.count == 1)
        repository.removeCover(page)
        #expect(repository.cover(of: page) == nil)
        #expect(page.coverAssetUUID == nil)
    }

    @Test func backlinksListPagesThatLinkHere() {
        let target = repository.createPage(title: "Krebs")
        let a = repository.createPage(title: "Tema 3")
        let b = repository.createPage(title: "Repaso")
        let trashed = repository.createPage(title: "Old")
        repository.insertPageLink(in: a, after: nil, to: target)
        repository.insertPageLink(in: a, after: nil, to: target)
        repository.insertPageLink(in: b, after: nil, to: target)
        repository.insertPageLink(in: trashed, after: nil, to: target)
        repository.insertPageLink(in: target, after: nil, to: target)
        repository.trash(trashed)
        #expect(Set(repository.backlinks(to: target).map(\.title)) == ["Tema 3", "Repaso"])
        #expect(repository.backlinks(to: a).isEmpty)
    }

    @Test func tablesKeepTheirCellsAndAreSearchable() {
        let intro = repository.insertBlock(in: page, after: nil, text: "Timetable")
        let block = repository.insertTable(in: page, after: intro)
        #expect(block.type == .table)
        #expect(block.table == .empty())
        var table = block.table
        table[0, 0] = "Mon"
        table[1, 0] = "Anatomy"
        repository.setTable(block, table)
        #expect(block.table[1, 0] == "Anatomy")
        #expect(page.plainTextCache == "Timetable\nMon\nAnatomy")
        // The table lives beside other payload keys without losing them.
        block.dueDay = DueDay(year: 2027, month: 1, day: 20)
        #expect(block.table[0, 0] == "Mon")
        block.dueDay = nil
        #expect(block.table[0, 0] == "Mon")
    }

    @Test func changingTypeClearsStateThatNoLongerApplies() {
        let block = repository.insertBlock(in: page, after: nil, type: .todo, text: "Read")
        repository.setChecked(block, true)
        repository.setType(block, .paragraph)
        #expect(block.isChecked == false)
    }

    @Test func movesBlocksUpAndDown() {
        let a = repository.insertBlock(in: page, after: nil, text: "A")
        let b = repository.insertBlock(in: page, after: a, text: "B")
        let c = repository.insertBlock(in: page, after: b, text: "C")
        repository.moveBlock(c, by: -1)
        #expect(page.orderedBlocks.map(\.plainText) == ["A", "C", "B"])
        repository.moveBlock(a, by: 1)
        #expect(page.orderedBlocks.map(\.plainText) == ["C", "A", "B"])
        repository.moveBlock(c, by: -1)
        #expect(page.orderedBlocks.map(\.plainText) == ["C", "A", "B"])
    }

    @Test func clampsIndentation() {
        let block = repository.insertBlock(in: page, after: nil, indent: 3)
        #expect(block.indent == 3)
        repository.setIndent(block, -1)
        #expect(block.indent == 0)
        repository.setIndent(block, 99)
        #expect(block.indent == 6)
    }

    @Test func keepsFormattingAlignedWithTheText() {
        let block = repository.insertBlock(in: page, after: nil, text: "Hello world")
        repository.setText(block, "Hello world", rich: RichText.empty.toggling(.bold, in: 6..<11, textLength: 11))
        #expect(block.rich.runs == [.init(location: 6, length: 5, marks: .bold)])
        repository.setText(block, "Hello wo")
        #expect(block.rich.runs == [.init(location: 6, length: 2, marks: .bold)])
    }

    @Test func reordersBlocksLikeAList() {
        let a = repository.insertBlock(in: page, after: nil, text: "A")
        let b = repository.insertBlock(in: page, after: a, text: "B")
        repository.insertBlock(in: page, after: b, text: "C")
        repository.reorderBlocks(in: page, fromOffsets: IndexSet(integer: 0), toOffset: 3)
        #expect(page.orderedBlocks.map(\.plainText) == ["B", "C", "A"])
        repository.reorderBlocks(in: page, fromOffsets: IndexSet(integer: 2), toOffset: 1)
        #expect(page.orderedBlocks.map(\.plainText) == ["B", "A", "C"])
    }

    @Test func linksToOtherPages() {
        let target = repository.createPage(title: "Tema 4")
        let first = repository.insertBlock(in: page, after: nil)
        repository.makePageLink(first, to: target)
        let second = repository.insertPageLink(in: page, after: first, to: target)
        #expect(first.type == .pageLink && first.linkedPageID == target.uuid)
        #expect(second.linkedPageID == target.uuid)
    }

    @Test func dueDatesLiveBesideOtherPayloadKeys() {
        let target = repository.createPage(title: "Exam")
        let block = repository.insertBlock(in: page, after: nil, type: .todo, text: "Revise")
        let day = DueDay(year: 2026, month: 12, day: 15)
        repository.setDue(block, day)
        #expect(block.dueDay == day)

        // Setting one payload key keeps the other.
        block.linkedPageID = target.uuid
        #expect(block.dueDay == day)
        repository.setDue(block, nil)
        #expect(block.dueDay == nil)
        #expect(block.linkedPageID == target.uuid)
    }

    @Test func canvasesKeepTheirDrawingHeightAndPaper() throws {
        let intro = repository.insertBlock(in: page, after: nil, text: "Intro")
        let block = repository.insertCanvas(in: page, after: intro, paper: .lined, height: 20)
        let canvas = try #require(block.canvas)
        #expect(block.type == .canvas)
        #expect(page.orderedBlocks.map(\.type) == [.paragraph, .canvas])
        #expect(canvas.height == CanvasMetrics.minHeight)
        #expect(canvas.paper == .lined)

        let stamp = canvas.updatedAt
        repository.setHeight(canvas, 900)
        repository.setPaper(canvas, .grid)
        #expect(canvas.height == 900)
        #expect(canvas.paper == .grid)
        // Only a new drawing changes the canvas's own stamp.
        #expect(canvas.updatedAt == stamp)

        repository.setDrawing(canvas, Data([1, 2, 3]))
        #expect(canvas.drawing == Data([1, 2, 3]))
        #expect(canvas.updatedAt > stamp)

        repository.deleteBlock(block)
        try container.mainContext.save()
        #expect(try container.mainContext.fetchCount(FetchDescriptor<PageCanvas>()) == 0)
    }

    @Test func remindersRideOnTheDueDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let morning = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 8)))
        let today = DueDay(year: 2026, month: 12, day: 12)

        // A reminder on an undated to-do picks the next day that time comes round.
        let early = repository.insertBlock(in: page, after: nil, type: .todo, text: "Call")
        repository.setReminder(early, .morning, now: morning, calendar: calendar)
        #expect(early.dueDay == today)
        #expect(early.reminderTime == .morning)

        let late = repository.insertBlock(in: page, after: early, type: .todo, text: "Pay")
        repository.setReminder(late, ReminderTime(hour: 7), now: morning, calendar: calendar)
        #expect(late.dueDay == today.adding(days: 1, calendar: calendar))

        // Moving the day keeps the time; removing the day removes the reminder.
        repository.setDue(early, today.adding(days: 3, calendar: calendar))
        #expect(early.reminderTime == .morning)
        repository.setDue(early, nil)
        #expect(early.reminderTime == nil)

        // Removing the reminder keeps the day.
        repository.setReminder(late, nil)
        #expect(late.reminderTime == nil)
        #expect(late.dueDay != nil)
    }

    @Test func alarmsNeedAReminder() throws {
        let task = repository.insertBlock(in: page, after: nil, type: .todo, text: "Gym")

        // Without a time there is nothing to ring.
        repository.setAlarm(task, true)
        #expect(task.isAlarm == false)

        repository.setReminder(task, ReminderTime(hour: 6, minute: 30))
        repository.setAlarm(task, true)
        #expect(task.isAlarm)
        // A new time keeps it an alarm; the flag survives with the other payload keys.
        repository.setReminder(task, ReminderTime(hour: 7))
        #expect(task.isAlarm)
        #expect(task.reminderTime == ReminderTime(hour: 7))
        #expect(task.dueDay != nil)

        // Removing the reminder, or the day, removes the alarm too.
        repository.setReminder(task, nil)
        #expect(task.isAlarm == false)
        repository.setReminder(task, .morning)
        repository.setAlarm(task, true)
        repository.setDue(task, nil)
        #expect(task.isAlarm == false)
        #expect(task.payload.isEmpty)
    }

    @Test func repeatingTasksMoveOnInsteadOfStayingDone() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let saturday = DueDay(year: 2026, month: 12, day: 12)

        // An undated task set to repeat on weekdays starts on Monday.
        let review = repository.insertBlock(in: page, after: nil, type: .todo, text: "Review")
        repository.setRepeat(review, .weekdays, today: saturday, calendar: calendar)
        #expect(review.dueDay == DueDay(year: 2026, month: 12, day: 14))

        // A weekly task takes the weekday of its due day.
        let plan = repository.insertBlock(in: page, after: review, type: .todo, text: "Plan")
        repository.setDue(plan, DueDay(year: 2026, month: 12, day: 13))
        repository.setReminder(plan, .morning)
        repository.setRepeat(plan, .weekly(weekday: 2), today: saturday, calendar: calendar)
        #expect(plan.repeatRule == .weekly(weekday: 1))

        // Checking it off moves it a week on, open, with its reminder.
        repository.toggleDone(plan, today: saturday, calendar: calendar)
        #expect(plan.isChecked == false)
        #expect(plan.dueDay == DueDay(year: 2026, month: 12, day: 20))
        #expect(plan.reminderTime == .morning)

        // A plain task just checks off.
        let once = repository.insertBlock(in: page, after: plan, type: .todo, text: "Once")
        repository.setDue(once, saturday)
        repository.toggleDone(once, today: saturday, calendar: calendar)
        #expect(once.isChecked)
        #expect(once.dueDay == saturday)

        // Removing the day removes the repeat.
        repository.setDue(plan, nil)
        #expect(plan.repeatRule == nil)
    }
}
