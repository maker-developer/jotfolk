import Foundation
import SwiftData
import Testing
import JotfolkCore
@testable import JotfolkData

@MainActor
struct DatabaseRepositoryTests {
    let container: ModelContainer
    let repository: PageRepository

    init() throws {
        container = try Persistence.makeContainer(inMemory: true)
        repository = PageRepository(context: container.mainContext)
    }

    /// An install with the roadmap from before people: its sample "Responsable" becomes a
    /// person property, with a "Mis tareas" view, and the account takes the "Equipo" task.
    @Test func roadmapOwnersBecomePeople() throws {
        SampleContent.seedRoadmap(using: repository, today: .now)
        SampleContent.seedTemplates(using: repository)
        let page = try #require(repository.page(with: SampleContent.IDs.roadmap))
        let tasks = try #require(page.orderedBlocks.first { $0.type == .databaseEmbed }?.linkedPageID.flatMap(repository.page(with:))?.database)
        let owner = try #require(tasks.orderedProperties.first { $0.name == "Responsable" })
        // Back to how older installs have it: plain names.
        let names = tasks.liveRows.map { row in
            owner.settings.option(repository.value(of: owner.uuid, in: row).optionIDs.first)?.name ?? ""
        }
        owner.type = .text
        var config = owner.settings
        config.options = []
        owner.settings = config
        for (row, name) in zip(tasks.liveRows, names) {
            repository.setValue(CellValue(text: name == "Tú" ? "Equipo" : name), for: owner, in: row)
        }
        tasks.orderedViews.filter { $0.name == "Mis tareas" }.forEach(repository.deleteView)
        let lucia = try #require(tasks.orderedViews.first { $0.name == "De Lucía" })
        #expect(lucia.settings.filters.first?.optionID == "sample-lucia")
        var filters = lucia.settings
        filters.filters[0].optionID = nil
        repository.setSettings(filters, of: lucia)

        SampleContent.seedPeople(using: repository, me: ("ABC-123", "Rosa"))
        #expect(owner.type == .person)
        #expect(Set(owner.settings.options.map(\.name)) == ["Lucía", "Marcos", "Ana", "Rosa"])
        let launch = try #require(tasks.liveRows.first { $0.title == "Lanzamiento" })
        #expect(repository.value(of: owner.uuid, in: launch).optionIDs == ["abc-123"])
        #expect(tasks.orderedViews.contains { $0.name == "Mis tareas" })
        // "De Lucía" filtered her name as words: now it picks her.
        #expect(lucia.settings.filters.first?.optionID == "sample-lucia")
        #expect(repository.rows(of: tasks, in: lucia).allSatisfy { row in
            repository.value(of: owner.uuid, in: row).optionIDs == ["sample-lucia"]
        })
    }

    /// Someone's own words in the column stop the change: nothing of theirs is rewritten.
    @Test func ownOwnersStayText() throws {
        SampleContent.seedRoadmap(using: repository, today: .now)
        let page = try #require(repository.page(with: SampleContent.IDs.roadmap))
        let tasks = try #require(page.orderedBlocks.first { $0.type == .databaseEmbed }?.linkedPageID.flatMap(repository.page(with:))?.database)
        let owner = try #require(tasks.orderedProperties.first { $0.name == "Responsable" })
        owner.type = .text
        let row = try #require(tasks.liveRows.first)
        repository.setValue(CellValue(text: "Mi jefa"), for: owner, in: row)
        SampleContent.seedPeople(using: repository, me: nil)
        #expect(owner.type == .text)
        #expect(repository.value(of: owner.uuid, in: row).text == "Mi jefa")
    }

    /// "Assigned to You": dated rows given to the person, not done, soonest first.
    @Test func formsAskWhatAPersonCanAnswer() throws {
        let parent = repository.createPage(title: "Equipo")
        let (_, page) = repository.insertDatabase(in: parent, after: nil)
        let database = try #require(page.database)
        let status = try #require(database.orderedProperties.first { $0.type == .status })
        let date = try #require(database.orderedProperties.first { $0.type == .date })
        let hours = repository.addProperty("Horas", type: .number, to: database)
        let double = repository.addProperty("Doble", type: .formula, to: database)
        let owner = repository.addProperty("Responsable", type: .person, to: database)

        // A new form asks for the name and what a person can answer; status is the team's.
        let form = repository.addView("Pedir", type: .form, to: database)
        let asked = repository.formQuestions(of: form, in: database).map(\.uuid)
        #expect(asked == [date.uuid, hours.uuid])
        #expect(form.settings.formRequired == [DatabaseField.title])
        #expect(form.settings.hidden.contains(status.uuid))

        // Answers to questions the form doesn't ask are left out of the row.
        let row = repository.submitForm(form, to: database, title: "  Lucía ", values: [
            hours.uuid: CellValue(number: 6),
            status.uuid: CellValue(optionIDs: [status.settings.options[0].id]),
            double.uuid: CellValue(number: 99),
            owner.uuid: CellValue(optionIDs: ["someone"]),
        ])
        #expect(row.title == "Lucía")
        #expect(row.rowOf === database)
        #expect(repository.value(of: hours.uuid, in: row).number == 6)
        #expect(repository.value(of: status.uuid, in: row).optionIDs.isEmpty)
        #expect(repository.value(of: owner.uuid, in: row).optionIDs.isEmpty)
        #expect(database.liveRows.contains(row))
    }

    @Test func publicAnswersBecomeOneRowEach() throws {
        let parent = repository.createPage(title: "Gimnasio")
        let (_, page) = repository.insertDatabase(in: parent, after: nil)
        let database = try #require(page.database)
        let hours = repository.addProperty("Horas", type: .number, to: database)
        let form = repository.addView("Apúntate", type: .form, to: database)
        var config = form.settings
        config.formTitleQuestion = "Tu nombre"
        repository.setSettings(config, of: form)

        let questions = repository.publicQuestions(of: form, in: database)
        #expect(questions.first?.id == PublicForm.titleID)
        #expect(questions.first?.name == "Tu nombre")
        #expect(questions.first?.isRequired == true)
        #expect(questions.contains { $0.id == hours.uuid.uuidString && $0.kind == .number })
        #expect(repository.view(with: form.uuid) === form)

        let id = UUID()
        let answers = JSONValue.object(["title": .string(" Carla "), hours.uuid.uuidString: .number(3)])
        let row = try #require(repository.importFormAnswer(id, answers: answers, view: form))
        #expect(row.uuid == id)
        #expect(row.title == "Carla")
        #expect(repository.value(of: hours.uuid, in: row).number == 3)
        // The same answer fetched again (by another device, or after a failed take) adds nothing.
        let before = database.liveRows.count
        #expect(repository.importFormAnswer(id, answers: answers, view: form) == nil)
        #expect(database.liveRows.count == before)
    }

    @Test func formSampleLandsUnderWork() throws {
        SampleContent.seed(using: repository)
        SampleContent.seedForms(using: repository, today: .now)
        let page = try #require(repository.databasePages().first { $0.title == "Solicitudes de días libres" })
        let database = try #require(page.database)
        let form = try #require(database.orderedViews.first)
        #expect(form.type == .form)
        #expect((form.settings.formRequired ?? []).count == 4)
        #expect(database.liveRows.count == 2)
        // Seeding again adds nothing.
        SampleContent.seedForms(using: repository, today: .now)
        #expect(repository.databasePages().filter { $0.title == "Solicitudes de días libres" }.count == 1)
    }

    @Test func assignedRowsAreDatedAndOpen() throws {
        let parent = repository.createPage(title: "Estudio")
        let (_, page) = repository.insertDatabase(in: parent, after: nil)
        let database = try #require(page.database)
        let status = try #require(database.orderedProperties.first { $0.type == .status })
        let dates = try #require(database.orderedProperties.first { $0.type == .date })
        let owner = repository.addProperty("Responsable", type: .person, to: database)
        repository.addPeople([("me", "Yo"), ("other", "Ana")], to: owner)
        let done = try #require(status.settings.options.first { $0.group == .done })
        let day = Calendar.current.startOfDay(for: .now)
        func add(_ title: String, _ people: [String], in days: Int?, done isDone: Bool = false) {
            var values: [UUID: CellValue] = [owner.uuid: CellValue(optionIDs: people)]
            if let days { values[dates.uuid] = CellValue(date: Calendar.current.date(byAdding: .day, value: days, to: day)) }
            if isDone { values[status.uuid] = CellValue(optionIDs: [done.id]) }
            repository.addRow(to: database, title: title, values: values)
        }
        add("Logo", ["me"], in: 3)
        add("Tarjetas", ["other", "me"], in: -1)
        add("Sin fecha", ["me"], in: nil)
        add("Hecha", ["me"], in: 1, done: true)
        add("De Ana", ["other"], in: 0)
        #expect(repository.assignedRows(to: "ME").map(\.row.title) == ["Tarjetas", "Logo"])
        #expect(repository.assignedRows(to: "me").first?.database.uuid == page.uuid)
        repository.trash(parent)
        #expect(repository.assignedRows(to: "me").isEmpty)
    }

    @Test func newDatabasesHaveStatusDateAndTwoViews() throws {
        let parent = repository.createPage(title: "Curso")
        let (block, page) = repository.insertDatabase(in: parent, after: nil)
        let database = try #require(page.database)
        #expect(page.kind == .database)
        #expect(block.type == .databaseEmbed)
        #expect(block.linkedPageID == page.uuid)
        #expect(database.orderedProperties.map(\.type) == [.status, .date])
        #expect(database.orderedProperties[0].settings.options.map(\.group) == [.toDo, .inProgress, .done])
        #expect(database.orderedViews.map(\.type) == [.table, .board])
        #expect(database.orderedViews[1].settings.groupBy == database.orderedProperties[0].uuid)
        #expect(parent.visibleChildren.map(\.uuid) == [page.uuid])
    }

    @Test func rowsKeepValuesAndStayOutOfTheSidebar() throws {
        let page = repository.createDatabase(title: "Tareas", parent: nil)
        let database = try #require(page.database)
        let status = database.orderedProperties[0]
        let done = status.settings.options[2]
        let row = repository.addRow(to: database, title: "Leer tema 1", values: [status.uuid: CellValue(optionIDs: [done.id, "x"])])
        #expect(row.kind == .row)
        #expect(repository.value(of: status.uuid, in: row).optionIDs == [done.id])
        #expect(repository.value(of: DatabaseField.title, in: row).text == "Leer tema 1")
        #expect(!repository.rootPages().contains { $0.uuid == row.uuid })
        repository.deleteRow(row)
        #expect(database.liveRows.isEmpty)
    }

    @Test func viewsFilterAndSort() throws {
        let page = repository.createDatabase(title: "Exámenes", parent: nil)
        let database = try #require(page.database)
        let grade = repository.addProperty("Nota", type: .number, to: database)
        let view = database.orderedViews[0]
        repository.addRow(to: database, title: "Bio", values: [grade.uuid: CellValue(number: 7)])
        repository.addRow(to: database, title: "Quím", values: [grade.uuid: CellValue(number: 9)])
        repository.addRow(to: database, title: "Física")
        var config = view.settings
        config.sorts = [ViewSort(property: grade.uuid, ascending: false)]
        repository.setSettings(config, of: view)
        #expect(repository.rows(of: database, in: view).map(\.title) == ["Quím", "Bio", "Física"])
        var filter = ViewFilter(property: grade.uuid, op: .greaterThan)
        filter.number = 8
        config.filters = [filter]
        repository.setSettings(config, of: view)
        #expect(repository.rows(of: database, in: view).map(\.title) == ["Quím"])
        repository.deleteProperty(grade)
        #expect(view.settings.filters.isEmpty && view.settings.sorts.isEmpty)
        #expect(repository.rows(of: database, in: view).count == 3)
    }

    @Test func boardGroupsByStatus() throws {
        let page = repository.createDatabase(title: "Proyecto", parent: nil)
        let database = try #require(page.database)
        let status = database.orderedProperties[0]
        let options = status.settings.options
        repository.addRow(to: database, title: "A", values: [status.uuid: CellValue(optionIDs: [options[1].id])])
        repository.addRow(to: database, title: "B")
        let groups = repository.groups(of: database.liveRows, by: status)
        #expect(groups.map { $0.option?.id } == [nil, options[0].id, options[1].id, options[2].id])
        #expect(groups.map(\.rows.count) == [1, 0, 1, 0])
    }

    @Test func rowsReorder() throws {
        let page = repository.createDatabase(title: "Orden", parent: nil)
        let database = try #require(page.database)
        let a = repository.addRow(to: database, title: "A")
        let b = repository.addRow(to: database, title: "B")
        let c = repository.addRow(to: database, title: "C")
        repository.moveRow(c, before: a)
        #expect(database.liveRows.map(\.title) == ["C", "A", "B"])
        repository.moveRow(c, before: nil)
        #expect(database.liveRows.map(\.title) == ["A", "B", "C"])
        _ = b
    }
}

@MainActor
struct DatabaseExportTests {
    @Test func exportsIncludeEmbeddedDatabases() throws {
        let container = try Persistence.makeContainer(inMemory: true)
        let repository = PageRepository(context: container.mainContext)
        let host = repository.createPage(title: "Curso")
        let (_, page) = repository.insertDatabase(in: host, after: nil)
        repository.rename(page, to: "Entregas")
        let database = try #require(page.database)
        repository.addRow(to: database, title: "Informe", values: [database.orderedProperties[0].uuid: CellValue(optionIDs: [database.orderedProperties[0].settings.options[2].id])])
        let exporter = PageExporter(page: host, databaseTable: { id in
            guard let target = repository.page(with: id), let database = target.database else { return nil }
            return (target.title, repository.tableContent(of: database))
        })
        #expect(exporter.markdown.contains("**Entregas**"))
        #expect(exporter.markdown.contains("| Informe | Done |"))
        #expect(exporter.html.contains("<h3>Entregas</h3>"))
        #expect(repository.outline(of: database) == "- Informe · Status: Done")
    }
}
