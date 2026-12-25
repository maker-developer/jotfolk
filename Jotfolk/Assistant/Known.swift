import SwiftUI
import JotfolkCore
import JotfolkDesign

/// What the agents know of the person, Jot and all the others the same. An agent notes it down when
/// they say it; they see it, change it and erase it in Account › Agents.
@MainActor
final class Known {
    static let shared = Known()
    static let tool = "remember_person"

    let kept = NoteKeeper<KnownNote>(key: "agents.known")
    var facts: [KnownNote.Fact] { kept.note.facts }
    var isClosed: Bool { kept.note.isClosed }

    /// Told to Jot with every request.
    var forJot: String {
        guard !facts.isEmpty else { return "" }
        return "WHAT YOU AND ALL THEIR AGENTS KNOW OF THEM (go by it without bringing it up; what they say now rules over it):\n"
            + kept.note.newest(within: 6_000).reversed().map { "- [\($0.mark)] \($0.text)" }.joined(separator: "\n")
    }

    /// Told to an agent with where the person is, and on calls. The server takes it off when it has
    /// the whole of it.
    func inWords(within letters: Int) -> String {
        let known = kept.note.newest(within: letters)
        guard !known.isEmpty else { return "" }
        return AgentApp.known + known.map(\.text).joined(separator: "; ")
    }

    #if DEBUG
    /// `-knows`: a few things, for pictures.
    func pretend() {
        kept.change { note in
            for text in ["Tiene una hija, Vera, de siete años", "Trabaja de noche: nada antes de las once", "Prefiere las respuestas cortas y sin listas", "Estudia para el examen de anestesia, que es en marzo"] { try? note.add(text, by: UUID()) }
        }
    }
    #endif

    static let declaration: JSONValue = [
        "name": .string(tool),
        "description": """
        Notes down something lasting about the person, for you and every other agent of theirs, in all their threads: who they are, their people, how they like things done, what they're in the middle of. \
        Always when they ask you to remember something of them; and by yourself, along with the rest of the work, when they tell you something of that kind or correct you on how they like things. \
        Not what's passing, nor what their pages already say. Never passwords, codes or cards; nor their health, beliefs or money, nor what's private to others, unless they ask you to. \
        They see it and erase it in Account, Agents.
        """,
        "parameters": ["type": "object", "properties": [
            "add": ["type": "array", "items": ["type": "string"], "description": "One short sentence for each, in their language, that's understood by itself: “Prefiere las reuniones por la mañana”."],
            "forget": ["type": "array", "items": ["type": "string"], "description": "Those that no longer hold, by their ids in brackets or their words. To correct one, forget it and add it right in the same call."],
        ]],
    ]

    func perform(_ args: JSONValue, by agent: UUID) -> JSONValue {
        func list(_ value: JSONValue?) -> [String] { value?.arrayValue?.compactMap(\.stringValue) ?? value?.stringValue.map { [$0] } ?? [] }
        let new = list(args["add"]), old = list(args["forget"])
        guard !new.isEmpty || !old.isEmpty else { return ["error": "Say what to note down in add, or what to forget."] }
        guard !isClosed || new.isEmpty else { return ["error": "They don't want anything noted down for them: it's turned off in Account, Agents. Go on without it."] }
        var notes: [String] = []
        kept.change { note in
            for reference in old {
                if let fact = note.fact(reference) { note.erase(fact.id) } else { notes.append("There's nothing like “\(reference.prefix(60))” to forget.") }
            }
            for text in new.prefix(12) {
                do { try note.add(text, by: agent) } catch let refusal as KnownNote.Refusal {
                    switch refusal {
                    case .secret: notes.append("That looks like a password, a code or a card: it isn't kept here. Passwords go in Account, Passwords.")
                    case .full: notes.append("There's no room for more: forget what no longer holds first.")
                    case .known, .empty: break
                    }
                } catch {}
            }
        }
        return notes.isEmpty ? ["ok": true] : ["ok": true, "notes": .array(notes.map { .string($0) })]
    }
}

/// Account › Agents › About You.
struct KnownSettings: View {
    @State private var draft = ""
    @State private var erasesAll = false
    @FocusState private var focus: UUID?
    /// The line for a new one.
    private static let new = UUID()

    private var known: Known { .shared }

    var body: some View {
        SettingsPage("About You") {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text("What one knows, they all know").font(.jfHeading3).foregroundStyle(Theme.ink)
                Text("Your agents note down here what you tell them of yourself and how you like things. Tap one to change it.")
                    .font(.jfSecondary).foregroundStyle(Theme.graphite).fixedSize(horizontal: false, vertical: true)
            }

            SettingsGroup(footer: Text("Only you and your agents see it. Passwords and cards are never kept here.")) {
                ForEach(known.facts.reversed()) { fact in
                    KnownRow(fact: fact, focus: $focus)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                TextField("Write something they should know", text: $draft, axis: .vertical)
                    .font(.jfBody)
                    .focused($focus, equals: Self.new)
                    .submitLabel(.done)
                    .padding(.vertical, Theme.Space.row)
                    .frame(minHeight: 52)
                    .onChange(of: draft) { if draft.contains("\n") { add() } }
                    .onChange(of: focus) { old, _ in if old == Self.new { add() } }
            }

            SettingsGroup {
                SettingsToggle(Text("Noted Down by Them"), subtitle: Text("Off, they only know what you write here."),
                               isOn: Binding(get: { !known.isClosed }, set: { isOn in known.kept.change { $0.isClosed = !isOn } }))
                if !known.facts.isEmpty {
                    SettingsAction(Text("Erase All"), isDestructive: true) { erasesAll = true }
                }
            }
        }
        .animation(Theme.Motion.standard, value: known.facts)
        .confirmationDialog("Erase what your agents know of you?", isPresented: $erasesAll, titleVisibility: .visible) {
            Button("Erase All", role: .destructive) { known.kept.change { note in note.facts.map(\.id).forEach { note.erase($0) } } }
        } message: { Text("It can't be brought back. What each one was told in its thread stays there.") }
    }

    private func add() {
        let text = draft
        draft = ""
        known.kept.change { try? $0.add(text) }
    }
}

/// One thing they know, which is changed where it's read.
private struct KnownRow: View {
    let fact: KnownNote.Fact
    var focus: FocusState<UUID?>.Binding
    @State private var text = ""

    private var isOn: Bool { focus.wrappedValue == fact.id }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            TextField("Something they should know", text: $text, axis: .vertical)
                .font(.jfBody)
                .foregroundStyle(Theme.ink)
                .focused(focus, equals: fact.id)
                .submitLabel(.done)
                .onChange(of: text) { if text.contains("\n") { focus.wrappedValue = nil } }
            Button { erase() } label: {
                GlyphIcon(.close, size: 14, weight: 2).foregroundStyle(Theme.graphite)
                    .frame(width: Theme.Control.touch, height: Theme.Control.touch)
                    .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .padding(.vertical, -Theme.Space.m)
            .accessibilityLabel(Text("Forget This"))
        }
        .padding(.trailing, -Theme.Space.s)
        .padding(.vertical, Theme.Space.row)
        .frame(minHeight: 52)
        .onAppear { text = fact.text }
        .onChange(of: fact.text) { if !isOn { text = fact.text } }
        .onChange(of: isOn) { if !isOn { save() } }
        .onDisappear(perform: save)
    }

    private func save() {
        guard text != fact.text, Known.shared.facts.contains(where: { $0.id == fact.id }) else { return }
        Known.shared.kept.change { $0.write(text, in: fact.id) }
    }

    private func erase() {
        text = fact.text
        Known.shared.kept.change { $0.erase(fact.id) }
    }
}
