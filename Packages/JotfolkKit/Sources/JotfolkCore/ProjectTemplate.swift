import Foundation

/// What kind of project a set of files is, read from the files themselves.
public enum ProjectKind: String, Sendable, CaseIterable {
    case swiftUIApp, swiftPackage, web, python, node, generic

    /// How people call it (Spanish, like the samples): "App SwiftUI".
    public var title: String {
        switch self {
        case .swiftUIApp: "App SwiftUI"
        case .swiftPackage: "Paquete Swift"
        case .web: "Página web"
        case .python: "Python"
        case .node: "JavaScript"
        case .generic: "Proyecto"
        }
    }

    /// What exporting offers: a Swift app also goes out as a Swift Playgrounds package.
    public var canExportPlayground: Bool { self == .swiftUIApp }

    public static func detect(_ files: [(path: String, text: String)]) -> ProjectKind {
        let names = files.map { ($0.path as NSString).lastPathComponent.lowercased() }
        let swift = files.filter { $0.path.lowercased().hasSuffix(".swift") }
        if swift.contains(where: { $0.text.contains("@main") && $0.text.contains(": App") })
            || files.contains(where: { $0.path.hasSuffix("Package.swift") && $0.text.contains("AppleProductTypes") }) {
            return .swiftUIApp
        }
        if !swift.isEmpty { return .swiftPackage }
        if names.contains("index.html") || names.contains(where: { $0.hasSuffix(".html") }) { return .web }
        if names.contains(where: { $0.hasSuffix(".py") }) { return .python }
        if names.contains("package.json") || names.contains(where: { $0.hasSuffix(".js") || $0.hasSuffix(".ts") }) { return .node }
        return .generic
    }
}

/// The skeleton of a new project, correct from the first tap: an app that runs, a page that
/// opens, a script that answers. Written in Spanish, like the samples.
public enum ProjectTemplate: String, Sendable, CaseIterable, Identifiable {
    case swiftUIApp, web, python, empty

    public var id: String { rawValue }

    public struct File: Sendable, Hashable {
        public var path: String
        public var text: String

        public init(path: String, text: String) {
            self.path = path
            self.text = text
        }
    }

    public var kind: ProjectKind {
        switch self {
        case .swiftUIApp: .swiftUIApp
        case .web: .web
        case .python: .python
        case .empty: .generic
        }
    }

    /// The name a new project starts with.
    public var suggestedName: String {
        switch self {
        case .swiftUIApp: "Mi app"
        case .web: "Mi página"
        case .python: "Mi script"
        case .empty: "Proyecto"
        }
    }

    public func files(named name: String) -> [File] {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? suggestedName : name.trimmingCharacters(in: .whitespacesAndNewlines)
        let type = Self.typeName(title)
        switch self {
        case .swiftUIApp:
            return [
                File(path: "Package.swift", text: PlaygroundManifest.text(name: title)),
                File(path: "\(type)App.swift", text: """
                import SwiftUI

                @main
                struct \(type)App: App {
                    var body: some Scene {
                        WindowGroup {
                            ContentView()
                        }
                    }
                }

                """),
                File(path: "Views/ContentView.swift", text: """
                import SwiftUI

                struct ContentView: View {
                    @State private var model = Counter()

                    var body: some View {
                        VStack(spacing: 24) {
                            Text("\(Self.swiftString(title))")
                                .font(.largeTitle.bold())
                            Text("\\(model.count)")
                                .font(.system(size: 72, weight: .light, design: .rounded))
                                .contentTransition(.numericText())
                            HStack(spacing: 16) {
                                Button("Restar", systemImage: "minus") { model.decrement() }
                                Button("Sumar", systemImage: "plus") { model.increment() }
                            }
                            .buttonStyle(.glass)
                            .labelStyle(.iconOnly)
                            .controlSize(.extraLarge)
                        }
                        .animation(.snappy, value: model.count)
                        .padding()
                    }
                }

                #Preview {
                    ContentView()
                }

                """),
                File(path: "Model/Counter.swift", text: """
                import Observation

                /// Lo que la app recuerda: un número que sube y baja.
                @Observable
                final class Counter {
                    private(set) var count = 0

                    func increment() { count += 1 }
                    func decrement() { count = max(0, count - 1) }
                }

                """),
                File(path: "README.md", text: ProjectReadme.starter(name: title, kind: .swiftUIApp, files: [
                    ("Package.swift", "el manifiesto: hace de esta carpeta una app de Swift Playgrounds"),
                    ("\(type)App.swift", "el punto de entrada (`@main`)"),
                    ("Views/ContentView.swift", "la pantalla"),
                    ("Model/Counter.swift", "el modelo, `@Observable`"),
                ])),
            ]
        case .web:
            return [
                File(path: "index.html", text: """
                <!DOCTYPE html>
                <html lang="es">
                <head>
                  <meta charset="utf-8">
                  <meta name="viewport" content="width=device-width, initial-scale=1">
                  <title>\(Self.htmlString(title))</title>
                  <link rel="stylesheet" href="styles.css">
                </head>
                <body>
                  <main>
                    <h1>\(Self.htmlString(title))</h1>
                    <p class="lead">Hecho con tinta y un poco de JavaScript.</p>
                    <button id="ink" type="button">Toca para pintar</button>
                    <p id="count" aria-live="polite">0 gotas</p>
                  </main>
                  <script src="script.js"></script>
                </body>
                </html>

                """),
                File(path: "styles.css", text: """
                :root {
                  --paper: #fbfaf7;
                  --ink: #1f2430;
                  --accent: #2f5bd3;
                  color-scheme: light dark;
                }

                @media (prefers-color-scheme: dark) {
                  :root { --paper: #15171c; --ink: #ecebe6; --accent: #7c9cf0; }
                }

                body {
                  margin: 0;
                  min-height: 100vh;
                  display: grid;
                  place-items: center;
                  background: var(--paper);
                  color: var(--ink);
                  font: 17px/1.5 -apple-system, system-ui, sans-serif;
                }

                main { text-align: center; padding: 32px; }
                h1 { font-size: 40px; letter-spacing: -0.02em; margin: 0 0 8px; }
                .lead { opacity: 0.6; margin: 0 0 32px; }

                button {
                  font: inherit;
                  padding: 12px 28px;
                  border: none;
                  border-radius: 999px;
                  background: var(--accent);
                  color: white;
                  cursor: pointer;
                  transition: transform 0.15s ease;
                }

                button:active { transform: scale(0.96); }

                .drop {
                  position: fixed;
                  width: 18px;
                  height: 18px;
                  border-radius: 50%;
                  pointer-events: none;
                  animation: spread 1.2s ease-out forwards;
                }

                @keyframes spread {
                  from { transform: scale(0.2); opacity: 0.8; }
                  to { transform: scale(6); opacity: 0; }
                }

                """),
                File(path: "script.js", text: """
                // Cada toque deja una gota de acuarela que se extiende y se desvanece.
                const colors = ["#9cc3e4", "#b9a7e0", "#eab0c4", "#ecd29b", "#a9cfa4"];
                let drops = 0;

                function paint(x, y) {
                  const drop = document.createElement("span");
                  drop.className = "drop";
                  drop.style.left = `${x - 9}px`;
                  drop.style.top = `${y - 9}px`;
                  drop.style.background = colors[drops % colors.length];
                  document.body.appendChild(drop);
                  drop.addEventListener("animationend", () => drop.remove());
                  drops += 1;
                  document.getElementById("count").textContent = `${drops} gota${drops === 1 ? "" : "s"}`;
                }

                document.getElementById("ink").addEventListener("click", (event) => {
                  paint(event.clientX, event.clientY);
                });

                """),
                File(path: "README.md", text: ProjectReadme.starter(name: title, kind: .web, files: [
                    ("index.html", "la página"),
                    ("styles.css", "los colores y la tipografía, con modo oscuro"),
                    ("script.js", "las gotas de acuarela"),
                ])),
            ]
        case .python:
            return [
                File(path: "main.py", text: """
                \"\"\"\(title): un script pequeño, listo para crecer.\"\"\"

                import argparse


                def greet(name: str, times: int = 1) -> list[str]:
                    \"\"\"Devuelve el saludo, repetido las veces pedidas.\"\"\"
                    return [f"Hola, {name}" for _ in range(max(1, times))]


                def main() -> None:
                    parser = argparse.ArgumentParser(description="\(Self.pythonString(title))")
                    parser.add_argument("name", nargs="?", default="mundo")
                    parser.add_argument("--times", type=int, default=1)
                    args = parser.parse_args()
                    for line in greet(args.name, args.times):
                        print(line)


                if __name__ == "__main__":
                    main()

                """),
                File(path: "tests/test_main.py", text: """
                import unittest

                from main import greet


                class GreetTests(unittest.TestCase):
                    def test_greets_once_by_default(self):
                        self.assertEqual(greet("Lucía"), ["Hola, Lucía"])

                    def test_repeats(self):
                        self.assertEqual(len(greet("Lucía", 3)), 3)


                if __name__ == "__main__":
                    unittest.main()

                """),
                File(path: "requirements.txt", text: "# Una dependencia por línea, por ejemplo:\n# requests>=2.31\n"),
                File(path: "README.md", text: ProjectReadme.starter(name: title, kind: .python, files: [
                    ("main.py", "el script: `greet` y la línea de órdenes"),
                    ("tests/test_main.py", "las pruebas"),
                    ("requirements.txt", "las dependencias"),
                ])),
            ]
        case .empty:
            return [File(path: "README.md", text: "# \(title)\n\nEscribe aquí de qué trata el proyecto.\n")]
        }
    }

    // MARK: - Names

    /// A Swift type name from a title: "Mi app de notas" → "MiAppDeNotas".
    public static func typeName(_ title: String) -> String {
        let folded = title.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        let words = folded.split { !$0.isLetter && !$0.isNumber }.map { word -> String in
            let ascii = String(word.unicodeScalars.filter(\.isASCII).map(Character.init))
            return ascii.prefix(1).uppercased() + ascii.dropFirst()
        }
        var name = words.joined()
        if name.first?.isNumber == true { name = "App" + name }
        return name.isEmpty ? "MyApp" : name
    }

    /// A Python module name: "Mi script" → "mi_script".
    static func moduleName(_ title: String) -> String {
        let folded = title.folding(options: [.diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased()
        let words = folded.split { !$0.isLetter && !$0.isNumber }.map { String($0.unicodeScalars.filter(\.isASCII).map(Character.init)) }.filter { !$0.isEmpty }
        let name = words.joined(separator: "_")
        return name.isEmpty || name.first!.isNumber ? "app_" + name : name
    }

    static func swiftString(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    static func pythonString(_ text: String) -> String { swiftString(text) }

    static func htmlString(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }
}

/// The manifest that makes a folder a Swift Playgrounds app (`.swiftpm`): it opens and runs in
/// Swift Playgrounds on iPad and Mac, and in Xcode. Every `.swift` file of the folder, in any
/// subfolder, is part of the app.
public enum PlaygroundManifest {
    public static func text(name: String) -> String {
        let bundle = "com.jotfolk." + bundleSuffix(name)
        return """
        // swift-tools-version: 5.9

        // Hecho con Jotfolk. Este manifiesto convierte la carpeta en una app de Swift Playgrounds:
        // ábrela en Swift Playgrounds (iPad o Mac) o en Xcode y pulsa ▶︎.

        import PackageDescription
        import AppleProductTypes

        let package = Package(
            name: "\(ProjectTemplate.swiftString(name))",
            platforms: [
                .iOS("26.0")
            ],
            products: [
                .iOSApplication(
                    name: "\(ProjectTemplate.swiftString(name))",
                    targets: ["AppModule"],
                    bundleIdentifier: "\(bundle)",
                    displayVersion: "1.0",
                    bundleVersion: "1",
                    appIcon: .placeholder(icon: .pencil),
                    accentColor: .presetColor(.blue),
                    supportedDeviceFamilies: [
                        .pad,
                        .phone
                    ],
                    supportedInterfaceOrientations: [
                        .portrait,
                        .landscapeRight,
                        .landscapeLeft,
                        .portraitUpsideDown(.when(deviceFamilies: [.pad]))
                    ]
                )
            ],
            targets: [
                .executableTarget(
                    name: "AppModule",
                    path: "."
                )
            ]
        )

        """
    }

    /// True when the text already is a Playgrounds manifest.
    public static func isPlayground(_ text: String) -> Bool {
        text.contains("AppleProductTypes") && text.contains("iOSApplication")
    }

    static func bundleSuffix(_ name: String) -> String {
        let folded = name.folding(options: [.diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased()
        let cleaned = String(folded.unicodeScalars.filter { $0.isASCII && (CharacterSet.alphanumerics.contains($0)) }.map(Character.init))
        return cleaned.isEmpty ? "app" : String(cleaned.prefix(40))
    }
}

/// A project's README: what it is, what each file does and how to open it.
public enum ProjectReadme {
    /// The README a template starts with.
    static func starter(name: String, kind: ProjectKind, files: [(String, String)], extra: String? = nil) -> String {
        var lines = ["# \(name)", "", "\(kind.title) · hecho con Jotfolk.", ""]
        if let extra { lines += [extra, ""] }
        lines += ["## Archivos", ""]
        lines += files.map { "- `\($0.0)` — \($0.1)." }
        lines += ["", "## Cómo abrirlo", ""] + howToOpen(name: name, kind: kind) + [""]
        return lines.joined(separator: "\n")
    }

    /// A README written from the project as it is now: its files, what each declares and uses,
    /// and how to open it. Used by "Escribir README" and by exports without one.
    public static func generated(name: String, kind: ProjectKind, index: ProjectIndex) -> String {
        var lines = ["# \(name)", ""]
        let count = index.files.count
        lines.append("\(kind.title) · \(count) archivo\(count == 1 ? "" : "s") · \(index.totalLines) línea\(index.totalLines == 1 ? "" : "s")")
        lines += ["", "## Archivos", ""]
        for file in index.files where !file.path.lowercased().hasSuffix("readme.md") {
            var line = "- `\(file.path)`"
            let declared = file.symbols.filter { $0.kind == .type || $0.kind == .extension }.prefix(4).map { "`\($0.signature)`" }
            let functions = file.symbols.filter { $0.kind == .function }
            var parts: [String] = []
            if !declared.isEmpty { parts.append("declara " + declared.joined(separator: ", ")) }
            if !functions.isEmpty { parts.append(functions.count == 1 ? "1 función" : "\(functions.count) funciones") }
            if !file.uses.isEmpty { parts.append("usa " + file.uses.map { "`\(($0 as NSString).lastPathComponent)`" }.joined(separator: ", ")) }
            if parts.isEmpty { parts.append("\(file.lines) línea\(file.lines == 1 ? "" : "s")") }
            line += " — " + parts.joined(separator: "; ") + "."
            lines.append(line)
        }
        lines += ["", "## Cómo abrirlo", ""] + howToOpen(name: name, kind: kind) + [""]
        return lines.joined(separator: "\n")
    }

    static func howToOpen(name: String, kind: ProjectKind) -> [String] {
        switch kind {
        case .swiftUIApp:
            return [
                "1. En Jotfolk, en el proyecto: **Exportar › Swift Playgrounds**.",
                "2. Abre `\(ProjectPath.safeName(name)).swiftpm` en Swift Playgrounds (iPad o Mac) o en Xcode.",
                "3. Pulsa ▶︎.",
            ]
        case .swiftPackage:
            return ["Exporta el ZIP, ábrelo en tu Mac y ejecuta `swift run` en la carpeta, o ábrela en Xcode."]
        case .web:
            return ["Exporta el ZIP y abre `index.html` en tu navegador."]
        case .python:
            return ["Exporta el ZIP y, en la carpeta: `python3 main.py` para usarlo, `python3 -m unittest` para las pruebas."]
        case .node:
            return ["Exporta el ZIP y, en la carpeta: `npm install` y luego `npm start`."]
        case .generic:
            return ["Exporta el ZIP para tener todos los archivos en una carpeta."]
        }
    }
}
