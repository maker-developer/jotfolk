import Foundation
import JotfolkCore

/// The sample code project: a calculator in SwiftUI, five files in two folders, that opens as a
/// real app in Swift Playgrounds (Export › Swift Playgrounds) and in Xcode.
extension SampleContent {
    static let projectKey = "jotfolk.didSeedSamples.project.v1"

    static let projectFiles: [ProjectTemplate.File] = [
        .init(path: "Package.swift", text: PlaygroundManifest.text(name: "Calculadora")),
        .init(path: "CalculadoraApp.swift", text: """
        import SwiftUI

        @main
        struct CalculadoraApp: App {
            var body: some Scene {
                WindowGroup {
                    ContentView()
                }
            }
        }
        """),
        .init(path: "Views/ContentView.swift", text: """
        import SwiftUI

        /// The display and the keys, five rows of four, the zero twice as wide.
        struct ContentView: View {
            @State private var calculator = Calculator()

            private let rows: [[Key]] = [
                [.clear, .sign, .percent, .operation(.divide)],
                [.digit(7), .digit(8), .digit(9), .operation(.multiply)],
                [.digit(4), .digit(5), .digit(6), .operation(.subtract)],
                [.digit(1), .digit(2), .digit(3), .operation(.add)],
                [.digit(0), .point, .equals],
            ]

            var body: some View {
                VStack(spacing: 16) {
                    Spacer(minLength: 0)
                    Text(calculator.display)
                        .font(.system(size: 76, weight: .light, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .contentTransition(.numericText())
                        .animation(.snappy, value: calculator.display)
                        .padding(.horizontal, 8)
                        .accessibilityLabel(calculator.display)
                    Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                        ForEach(rows.indices, id: \\.self) { row in
                            GridRow {
                                ForEach(rows[row]) { key in
                                    KeyButton(key: key, isActive: key.operation != nil && key.operation == calculator.pending) {
                                        press(key)
                                    }
                                    .gridCellColumns(key == .digit(0) ? 2 : 1)
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }

            private func press(_ key: Key) {
                switch key {
                case .digit(let digit): calculator.digit(digit)
                case .point: calculator.decimalPoint()
                case .operation(let operation): calculator.choose(operation)
                case .equals: calculator.equals()
                case .clear: calculator.clear()
                case .sign: calculator.toggleSign()
                case .percent: calculator.percent()
                }
            }
        }
        """),
        .init(path: "Views/KeyButton.swift", text: """
        import SwiftUI

        /// One key of the calculator.
        enum Key: Hashable, Identifiable {
            case digit(Int)
            case point, equals, clear, sign, percent
            case operation(Calculator.Operation)

            var id: String { title }

            var title: String {
                switch self {
                case .digit(let digit): String(digit)
                case .point: "."
                case .equals: "="
                case .clear: "AC"
                case .sign: "±"
                case .percent: "%"
                case .operation(let operation): operation.rawValue
                }
            }

            var operation: Calculator.Operation? {
                if case .operation(let operation) = self { return operation }
                return nil
            }
        }

        /// A key of glass: the operations tinted, the one waiting for its second number lit.
        struct KeyButton: View {
            let key: Key
            var isActive = false
            let action: () -> Void

            var body: some View {
                let label = Text(key.title)
                    .font(.system(size: 30, weight: .medium, design: .rounded))
                    .frame(maxWidth: .infinity, minHeight: 66)
                if key.operation != nil || key == .equals {
                    Button(action: action) { label }
                        .buttonStyle(.glassProminent)
                        .tint(isActive ? .white : .orange)
                        .foregroundStyle(isActive ? .orange : .white)
                        .sensoryFeedback(.selection, trigger: isActive)
                } else {
                    Button(action: action) { label }
                        .buttonStyle(.glass)
                }
            }
        }
        """),
        .init(path: "Model/Calculator.swift", text: """
        import Foundation
        import Observation

        /// What the display shows and the operation waiting for its second number.
        @Observable
        final class Calculator {
            enum Operation: String, Hashable {
                case add = "+", subtract = "−", multiply = "×", divide = "÷"

                func apply(_ first: Double, _ second: Double) -> Double? {
                    switch self {
                    case .add: first + second
                    case .subtract: first - second
                    case .multiply: first * second
                    case .divide: second == 0 ? nil : first / second
                    }
                }
            }

            private(set) var display = "0"
            private(set) var pending: Operation?
            private var stored: Double?
            private var isTyping = false

            private var value: Double { Double(display) ?? 0 }

            func digit(_ digit: Int) {
                if !isTyping || display == "0" {
                    display = String(digit)
                } else if display.count < 12 {
                    display += String(digit)
                }
                isTyping = true
            }

            func decimalPoint() {
                if !isTyping {
                    display = "0."
                } else if !display.contains(".") {
                    display += "."
                }
                isTyping = true
            }

            func choose(_ operation: Operation) {
                if isTyping, pending != nil { equals() }
                stored = value
                pending = operation
                isTyping = false
            }

            func equals() {
                guard let stored, let pending else { return }
                if let result = pending.apply(stored, value) {
                    show(result)
                } else {
                    display = "Error"
                }
                self.stored = nil
                self.pending = nil
                isTyping = false
            }

            func clear() {
                display = "0"
                stored = nil
                pending = nil
                isTyping = false
            }

            func toggleSign() {
                guard display != "0", display != "Error" else { return }
                display = display.hasPrefix("-") ? String(display.dropFirst()) : "-" + display
            }

            func percent() {
                show(value / 100)
                isTyping = false
            }

            private func show(_ number: Double) {
                guard number.isFinite else {
                    display = "Error"
                    return
                }
                if number == number.rounded(), abs(number) < 1e12 {
                    display = String(Int64(number))
                } else {
                    display = String(format: "%.8g", number)
                }
            }
        }
        """),
    ]

    /// A calculator in SwiftUI as a code project, with a note on what to try with it.
    @MainActor
    static func seedProject(using repository: PageRepository) {
        let root = repository.createPage(title: "Calculadora", icon: "folder", uuid: IDs.project)
        let note = """
        Un proyecto de código de ejemplo: una calculadora en SwiftUI. Toca un archivo para ver su código con números de línea, o activa «Mapa» para ver lo que declara cada uno.
        """
        repository.appendBlock(to: root, type: .callout, text: note)
        repository.appendBlock(to: root, type: .bulleted, text: "Exportar › Swift Playgrounds la convierte en una app de verdad para tu iPhone, iPad o Mac.")
        repository.appendBlock(to: root, type: .bulleted, text: "Pídele al asistente: «Añade a la Calculadora una tecla de raíz cuadrada».")
        repository.appendBlock(to: root, type: .bulleted, text: "Crea los tuyos con + › Proyecto de código, o importa un ZIP.")
        for file in projectFiles {
            _ = try? repository.writeFile(at: file.path, text: file.text, in: root)
        }
        _ = repository.writeReadme(for: root)
    }
}
