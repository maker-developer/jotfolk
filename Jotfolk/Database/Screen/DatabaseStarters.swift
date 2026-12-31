import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI

/// Ready-made databases offered on an empty one, with a few rows to see how they work.
enum DatabaseStarter: String, CaseIterable, Identifiable {
    case clients, tasks, stock, subjects

    var id: Self { self }

    var name: LocalizedStringKey {
        switch self {
        case .clients: "Clients"
        case .tasks: "Tasks"
        case .stock: "Inventory"
        case .subjects: "Subjects"
        }
    }

    var title: String {
        switch self {
        case .clients: String(localized: "Clients")
        case .tasks: String(localized: "Tasks")
        case .stock: String(localized: "Inventory")
        case .subjects: String(localized: "Subjects")
        }
    }

    var glyph: Glyph {
        switch self {
        case .clients: .users
        case .tasks: .checkCircle
        case .stock: .bag
        case .subjects: .graduationCap
        }
    }

    var paint: OptionColor {
        switch self {
        case .clients: .blue
        case .tasks: .green
        case .stock: .orange
        case .subjects: .purple
        }
    }

    /// Turns an untouched database into this one.
    func fill(_ database: Database, with repository: PageRepository) {
        func say(_ english: String, _ spanish: String) -> String { SheetWords.isSpanish ? spanish : english }
        let today = Calendar.current.startOfDay(for: .now)
        func day(_ days: Int) -> CellValue { CellValue(date: Calendar.current.date(byAdding: .day, value: days, to: today)) }
        func number(_ value: Double) -> CellValue { CellValue(number: value) }

        repository.clearProperties(of: database)
        func property(_ name: String, _ type: PropertyType, _ options: [(String, OptionColor, StatusGroup?)] = [], look: NumberLook? = nil) -> PropertyDefinition {
            let property = repository.addProperty(name, type: type, to: database, names: .localized)
            var config = property.settings
            if !options.isEmpty { config.options = options.map { PropertyOption(name: $0.0, color: $0.1, group: $0.2) } }
            config.number = look
            property.settings = config
            return property
        }
        func pick(_ property: PropertyDefinition, _ index: Int...) -> CellValue { CellValue(optionIDs: index.map { property.settings.options[$0].id }) }
        func add(_ rows: [(String, [(PropertyDefinition, CellValue)])]) {
            repository.addRows(rows.map { row in (row.0, Dictionary(row.1.map { ($0.0.uuid, $0.1) }, uniquingKeysWith: { a, _ in a })) }, to: database)
        }
        func view(_ type: DatabaseViewType, _ change: (inout ViewConfig) -> Void = { _ in }) {
            let view = database.orderedViews.first { $0.type == type } ?? repository.addView(type.defaultName, type: type, to: database)
            var config = view.settings
            change(&config)
            repository.setSettings(config, of: view)
        }
        let money = NumberLook(.currency, currency: Locale.current.currency?.identifier ?? "EUR", decimals: 0)

        switch self {
        case .clients:
            let stage = property(say("Stage", "Fase"), .status, [
                (say("Contact", "Contacto"), .gray, .toDo), (say("Proposal", "Propuesta"), .yellow, .inProgress),
                (say("Active", "Activo"), .blue, .inProgress), (say("Closed", "Cerrado"), .green, .done),
            ])
            let value = property(say("Value", "Valor"), .number, look: money)
            let next = property(say("Next call", "Próxima llamada"), .date)
            let phone = property(say("Phone", "Teléfono"), .text)
            let source = property(say("Came from", "Origen"), .select, [(say("Referral", "Recomendación"), .purple, nil), (say("Web", "Web"), .orange, nil), (say("Social", "Redes"), .pink, nil)])
            add([
                (say("Luna Café", "Café Luna"), [(stage, pick(stage, 2)), (value, number(1200)), (next, day(2)), (phone, CellValue(text: "600 111 222")), (source, pick(source, 0))]),
                (say("Rivera Studio", "Estudio Rivera"), [(stage, pick(stage, 1)), (value, number(3400)), (next, day(0)), (source, pick(source, 1))]),
                (say("Green Garden", "Jardín Verde"), [(stage, pick(stage, 0)), (value, number(800)), (next, day(5)), (source, pick(source, 2))]),
                (say("Norte Books", "Librería Norte"), [(stage, pick(stage, 3)), (value, number(2100)), (phone, CellValue(text: "600 333 444")), (source, pick(source, 0))]),
                (say("Ana's Bakery", "Panadería Ana"), [(stage, pick(stage, 0)), (value, number(650)), (next, day(8)), (source, pick(source, 1))]),
            ])
            view(.table) { $0.setCalculation(.sum, for: value.uuid) }
            view(.board) { $0.groupBy = stage.uuid; $0.boardTotal = value.uuid }
            view(.calendar) { $0.dateProperty = next.uuid; $0.tint = stage.uuid }
        case .tasks:
            let status = property(say("Status", "Estado"), .status)
            let due = property(say("Due", "Para"), .date)
            let priority = property(say("Priority", "Prioridad"), .select, [(say("High", "Alta"), .red, nil), (say("Medium", "Media"), .orange, nil), (say("Low", "Baja"), .gray, nil)])
            let area = property(say("Area", "Área"), .multiSelect, [(say("Home", "Casa"), .green, nil), (say("Work", "Trabajo"), .blue, nil), (say("Study", "Estudio"), .purple, nil)])
            add([
                (say("Prepare the presentation", "Preparar la presentación"), [(status, pick(status, 1)), (due, day(1)), (priority, pick(priority, 0)), (area, pick(area, 1))]),
                (say("Buy paint for the room", "Comprar pintura para el cuarto"), [(status, pick(status, 0)), (due, day(3)), (priority, pick(priority, 2)), (area, pick(area, 0))]),
                (say("Review unit 4", "Repasar el tema 4"), [(status, pick(status, 0)), (due, day(0)), (priority, pick(priority, 0)), (area, pick(area, 2))]),
                (say("Answer the emails", "Responder los correos"), [(status, pick(status, 2)), (due, day(-1)), (priority, pick(priority, 1)), (area, pick(area, 1))]),
                (say("Book the dentist", "Pedir cita en el dentista"), [(status, pick(status, 0)), (due, day(6)), (priority, pick(priority, 1))]),
            ])
            view(.table) { $0.sorts = [ViewSort(property: due.uuid)] }
            view(.board) { $0.groupBy = status.uuid }
            view(.calendar) { $0.dateProperty = due.uuid; $0.tint = priority.uuid }
        case .stock:
            let kind = property(say("Kind", "Tipo"), .select, [(say("Paper", "Papel"), .yellow, nil), (say("Paint", "Pintura"), .pink, nil), (say("Tools", "Útiles"), .blue, nil)])
            let units = property(say("Units", "Unidades"), .number, look: NumberLook(.bar, top: 30))
            let price = property(say("Price", "Precio"), .number, look: NumberLook(.currency, currency: money.currency, decimals: 2))
            let total = property(say("Worth", "Valor"), .formula)
            repository.setFormula("prop(\"\(units.name)\") * prop(\"\(price.name)\")", of: total)
            let order = property(say("Order", "Pedir"), .checkbox)
            add([
                (say("Notebooks", "Cuadernos"), [(kind, pick(kind, 0)), (units, number(24)), (price, number(3.5))]),
                (say("Watercolours", "Acuarelas"), [(kind, pick(kind, 1)), (units, number(3)), (price, number(18)), (order, CellValue(bool: true))]),
                (say("Brushes", "Pinceles"), [(kind, pick(kind, 2)), (units, number(15)), (price, number(4.2))]),
                (say("Pencils", "Lápices"), [(kind, pick(kind, 2)), (units, number(8)), (price, number(0.9)), (order, CellValue(bool: true))]),
                (say("Cotton paper", "Papel de algodón"), [(kind, pick(kind, 0)), (units, number(12)), (price, number(9.75))]),
            ])
            view(.table) { $0.setCalculation(.sum, for: units.uuid); $0.setCalculation(.sum, for: total.uuid); $0.widths = [price.uuid.uuidString: 100, total.uuid.uuidString: 100, order.uuid.uuidString: 84] }
            view(.board) { $0.groupBy = kind.uuid }
        case .subjects:
            let status = property(say("Status", "Estado"), .status, [(say("To start", "Por empezar"), .gray, .toDo), (say("Studying", "Estudiando"), .blue, .inProgress), (say("Passed", "Aprobada"), .green, .done)])
            let exam = property(say("Exam", "Examen"), .date)
            let progress = property(say("Progress", "Progreso"), .number, look: NumberLook(.bar, top: 100))
            let grade = property(say("Grade", "Nota"), .number)
            let hard = property(say("Difficulty", "Dificultad"), .number, look: NumberLook(.stars))
            add([
                (say("Maths", "Matemáticas"), [(status, pick(status, 1)), (exam, day(9)), (progress, number(60)), (hard, number(5))]),
                (say("History", "Historia"), [(status, pick(status, 1)), (exam, day(4)), (progress, number(85)), (hard, number(2))]),
                (say("Biology", "Biología"), [(status, pick(status, 0)), (exam, day(16)), (progress, number(10)), (hard, number(4))]),
                (say("Language", "Lengua"), [(status, pick(status, 2)), (exam, day(-6)), (progress, number(100)), (grade, number(8.5)), (hard, number(3))]),
            ])
            view(.table) { $0.sorts = [ViewSort(property: exam.uuid)]; $0.setCalculation(.average, for: grade.uuid); $0.widths = [grade.uuid.uuidString: 80] }
            view(.board) { $0.groupBy = status.uuid }
            view(.calendar) { $0.dateProperty = exam.uuid; $0.tint = status.uuid }
        }
    }
}

/// Over an untouched database's lower half: start from an example or a file.
struct DatabaseStartersCard: View {
    let onPick: (DatabaseStarter) -> Void
    let onImport: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text("Tap + and write, or start from here")
                .font(.system(size: Theme.Size.label, weight: .medium))
                .foregroundStyle(Theme.graphite)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: Theme.Space.s)], spacing: Theme.Space.s) {
                ForEach(Array(DatabaseStarter.allCases.enumerated()), id: \.element) { index, starter in
                    Button { onPick(starter) } label: { StarterTile(glyph: starter.glyph, name: starter.name, paint: starter.paint.chart, variant: index) }
                        .jfArrival(index, rise: 8)
                }
                Button(action: onImport) { StarterTile(glyph: .upload, name: "Excel or CSV", paint: OptionColor.gray.chart, variant: 1) }
                    .jfArrival(4, rise: 8)
            }
            .buttonStyle(.pressable)
        }
        .startersCard()
    }
}
