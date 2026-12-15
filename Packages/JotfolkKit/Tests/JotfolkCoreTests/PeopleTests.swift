import Foundation
import Testing
@testable import JotfolkCore

@Suite("People in person properties", .serialized)
struct PeopleTests {
    @Test func colorsStayTheSameForTheSamePerson() {
        let id = "6f1c2a8e-0000-4000-8000-000000000001"
        #expect(People.color(for: id) == People.color(for: id.uppercased()))
        #expect(People.color(for: id) != .gray)
        // Different people spread over the palette rather than all landing on one colour.
        let colors = Set((0..<40).map { People.color(for: "person-\($0)") })
        #expect(colors.count > 4)
    }

    @Test func initialsFromNamesAndEmails() {
        #expect(People.initials("Lucía Martín") == "LM")
        #expect(People.initials("ana") == "A")
        #expect(People.initials("María José de la Peña") == "MP")
        #expect(People.initials("") == "?")
        #expect(People.displayName(name: "  ", email: "marcos.ruiz@estudio.com") == "marcos.ruiz")
        #expect(People.displayName(name: "Ana", email: "ana@x.com") == "Ana")
    }

    @Test func mergingAddsNewPeopleAndRenamesKnownOnes() {
        var config = PropertyConfig()
        #expect(People.merge([("ID-A", "Ana"), ("id-b", "Luis")], into: &config))
        #expect(config.options.map(\.id) == ["id-a", "id-b"])
        #expect(config.options[0].color == People.color(for: "id-a"))
        // Same names again: nothing to change.
        #expect(!People.merge([("id-a", "Ana")], into: &config))
        #expect(People.merge([("id-a", "Ana Gil")], into: &config))
        #expect(config.options.map(\.name) == ["Ana Gil", "Luis"])
        // A blank name or id adds nobody.
        #expect(!People.merge([("", "Nadie"), ("id-c", " ")], into: &config))
    }

    @Test func filtersFindPeopleAndMe() {
        let saved = People.currentID
        defer { People.currentID = saved }
        var someone = ViewFilter(property: UUID(), op: .contains)
        someone.optionID = "id-a"
        #expect(someone.matches(CellValue(optionIDs: ["id-b", "id-a"]), type: .person))
        #expect(!someone.matches(CellValue(optionIDs: ["id-b"]), type: .person))

        var mine = ViewFilter(property: UUID(), op: .contains)
        mine.optionID = People.me
        People.currentID = "id-b"
        #expect(mine.matches(CellValue(optionIDs: ["id-b"]), type: .person))
        #expect(!mine.matches(CellValue(optionIDs: ["id-a"]), type: .person))
        var notMine = mine
        notMine.op = .doesNotContain
        #expect(notMine.matches(CellValue(optionIDs: ["id-a"]), type: .person))
        // Nobody signed in: "me" is no one.
        People.currentID = nil
        #expect(!mine.matches(CellValue(optionIDs: ["id-b"]), type: .person))
        #expect(FilterOperator.available(for: .person) == [.contains, .doesNotContain, .isEmpty, .isNotEmpty])
    }

    @Test func peopleSortByNameAndShowTheirNames() {
        let options = [
            PropertyOption(id: "z", name: "Zoe", color: .blue),
            PropertyOption(id: "a", name: "Álvaro", color: .red),
        ]
        let zoe = CellValue(optionIDs: ["z"])
        let alvaro = CellValue(optionIDs: ["a"])
        #expect(CellValue.compare(alvaro, zoe, type: .person, options: options) == .orderedAscending)
        #expect(CellValue(optionIDs: ["z", "a"]).display(for: .person, options: options) == "Zoe, Álvaro")
        #expect(CellValue().isEmpty(for: .person))
        #expect(DatabaseGrouping.canGroup(by: .person))
        #expect(DatabaseGrouping.key(of: zoe, type: .person, dates: .week) == .option("z"))
    }

    @Test func jotNamesPeople() {
        #expect(JotCell.propertyType("assignee") == .person)
        #expect(JotCell.propertyType("Person") == .person)
        #expect(JotCell.input(["Ana", "Luis"], for: .person) == .options(["Ana", "Luis"]))
        #expect(JotCell.input("Ana, Luis", for: .person) == .options(["Ana", "Luis"]))
    }

    /// Builds that don't know the type read it as text, so nothing breaks there.
    @Test func storedAsItsOwnRawValue() {
        #expect(PropertyType(rawValue: "person") == .person)
        #expect(PropertyType.person.isComputed == false)
    }
}
