import Foundation

/// A yes or a no said out loud on a call, read from the person's own words and by the app, never by a
/// model: whatever talks for Jot can't accept anything for them. What isn't clear is neither.
public enum SpokenAnswer: Equatable, Sendable {
    case yes, no
    /// Yes, and to all the ones like it.
    case all

    /// - Parameter isFirm: what's asked can't be undone, others will see it or it counts on a site: an
    ///   “ok” in passing isn't enough, it takes “confirmo”.
    /// - Parameter echo: words of what was asked: saying it back (“que lo pases a la papelera”) is a yes too.
    public static func read(_ text: String, isFirm: Bool = false, echo: Set<String> = []) -> SpokenAnswer? {
        // Someone who asks hasn't answered yet.
        guard !text.contains("?"), !text.contains("¿") else { return nil }
        var said = " " + text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "\u{2019}" }.joined(separator: " ").replacingOccurrences(of: "\u{2019}", with: "'") + " "
        // A long speech isn't an answer, even with a yes in it.
        let count = said.split(separator: " ").count
        guard count > 0, count <= 14 else { return nil }
        var isEager = false, isForAll = false, isGiven = false
        // “No me preguntes” is the opposite of a no, and for all that's left.
        for phrase in unasked where said.contains(" \(phrase) ") {
            said = said.replacingOccurrences(of: " \(phrase) ", with: " ")
            isEager = true
            isForAll = true
        }
        for phrase in agreeing where said.contains(" \(phrase) ") {
            said = said.replacingOccurrences(of: " \(phrase) ", with: " ")
            isEager = true
        }
        // “Sí, te doy el permiso” is as firm as it gets, whatever words it's said with.
        for phrase in granting where said.contains(" \(phrase) ") {
            said = said.replacingOccurrences(of: " \(phrase) ", with: " ")
            isGiven = true
        }
        func has(_ words: Set<String>, _ phrases: [String]) -> Bool {
            !words.isDisjoint(with: said.split(separator: " ").map(String.init)) || phrases.contains { said.contains(" \($0) ") }
        }
        // “Para” stops it when it's an order; “tienes permiso para tirarlas” isn't one.
        let words = said.split(separator: " "), halts = words.indices.contains { words[$0] == "para" && ($0 == words.count - 1 || ["ya", "por", "eso"].contains(words[$0 + 1])) }
        let isNo = halts || has(refusals, refusing), isFirmYes = isGiven || has(firm, []), isYes = isEager || isFirmYes || has(yeses, accepting) || has(echo, [])
        // “Sí, pero solo la primera” is neither: it's for whoever asked to understand.
        if has(limiting, []) { return nil }
        if isNo { return isYes ? nil : .no }
        guard isFirm ? isFirmYes : isYes else { return nil }
        return isForAll || has(["todo", "todos", "todas", "siempre", "all", "everything", "always"], []) ? .all : .yes
    }

    /// An answer with something else behind it: “sí, y apúntame llamar a Ana”. What's behind is another
    /// thing to do, and nothing when it's only more of the answer.
    public static func parts(_ text: String, echo: Set<String> = []) -> (answer: String, rest: String?) {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        for at in words.indices.dropFirst() where joints.contains(plain(words[at]).joined()) {
            let first = words[..<at].joined(separator: " "), rest = words[(at + 1)...].joined(separator: " "), after = plain(rest)
            guard read(first, echo: echo) != nil else { continue }
            guard after.count >= 3, read(rest, echo: echo) == nil, refusals.isDisjoint(with: after), !after.allSatisfy({ passing.contains($0) || parting.contains($0) }) else { break }
            return (first, rest)
        }
        return (text, nil)
    }
    private static let joints: Set<String> = ["y", "e", "and", "ademas", "tambien", "also"]

    /// Words for someone else in the room: “Oye Siri, apaga la tele”. They aren't for whoever's on the call.
    public static func isForAnother(_ text: String) -> Bool {
        let said = plain(text)
        guard let name = said.firstIndex(where: others.contains), name <= 2 else { return false }
        return said[..<name].allSatisfy { calling.contains($0) }
    }
    private static let others: Set<String> = ["siri", "alexa", "cortana", "bixby", "google"]
    private static let calling: Set<String> = ["oye", "hey", "ey", "hola", "ok", "okay", "okey", "a", "ver", "oiga", "eh"]

    /// It's done: said when the step was the person's own.
    public static func saysDone(_ text: String) -> Bool {
        let said = " " + text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split { !$0.isLetter }.joined(separator: " ") + " "
        return !text.contains("?") && !said.contains(" no ") && [" listo ", " lista ", " ya esta ", " hecho ", " ya lo hice ", " done ", " ready ", " finished "].contains { said.contains($0) }
    }

    /// They ask, in so many words, to hang up: “vale, ya puedes colgar”. With anything else in it (“cuelga
    /// el cuadro”, “no cuelgues todavía”) it isn't for the app to say; the voice, which understands, will.
    public static func asksToHangUp(_ text: String) -> Bool {
        let said = plain(text)
        guard said.contains(where: hanging.contains) || zip(said, said.dropFirst()).contains(where: { $0 == "hang" && $1 == "up" }) else { return false }
        return said.allSatisfy { hanging.contains($0) || passing.contains($0) }
    }

    /// A goodbye and nothing more, said over the other's.
    public static func isGoodbye(_ text: String) -> Bool {
        let said = plain(text)
        return !said.isEmpty && said.allSatisfy { parting.contains($0) || passing.contains($0) }
    }

    /// The voice has said goodbye with its last word, “Cuelgo”, which is how it hangs up.
    public static func hangsUp(_ text: String) -> Bool {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?") else { return false }
        let said = plain(text)
        return said.last == "cuelgo" || said.suffix(2) == ["hanging", "up"]
    }

    private static func plain(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split { !$0.isLetter }.map(String.init)
    }

    private static let hanging: Set<String> = ["cuelga", "cuelgas", "cuelgame", "cuelgalo", "cuelgue", "cuelgues", "colgar", "colgarme", "colguemos"]
    private static let parting: Set<String> = ["adios", "chao", "chau", "hasta", "luego", "manana", "pronto", "gracias", "cuidate", "besos", "nos", "vemos", "hablamos", "bye", "goodbye", "thanks", "thank", "later", "see"]
    /// What goes around it without changing it.
    private static let passing: Set<String> = ["vale", "ok", "okay", "okey", "bueno", "bien", "listo", "ya", "ahora", "mismo", "si", "claro", "dale", "pues", "entonces", "eso", "es", "esta", "todo", "tu", "te", "me", "la", "el", "llamada",
                                               "puedes", "podemos", "quiero", "que", "por", "favor", "porfa", "gracias", "muchas", "jot", "adios", "chao", "hasta", "luego", "nada", "mas",
                                               "hang", "up", "you", "can", "please", "now", "the", "call", "phone", "yes", "thanks", "thank", "bye", "goodbye", "so", "much", "that", "s", "all"]

    /// Whether words for someone at work ask them to leave it: only that, or leave it for something else.
    /// Anything else waits its turn. “Para mañana, compra pan” and “cancela la cita del martes” are new work.
    public enum Stop: Equatable, Sendable { case only, forThis }

    public static func stop(_ text: String) -> Stop? {
        let said = plain(text)
        if !said.isEmpty, said.count <= 8, said.contains(where: halting.contains) || text.lowercased().contains("no sigas"), said.allSatisfy({ halting.contains($0) || around.contains($0) }) { return .only }
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).trimmingCharacters(in: .whitespacesAndNewlines)
        let way = "^((vale|ok|no|oye|espera|bueno|hey)[ ,.]+)*(para ya|para|parate|detente|cancela eso|cancela|cancelalo|olvidalo|olvida eso|deja eso|dejalo|no sigas|stop|cancel that|cancel)[ ]*([,.;:!…]+|y |and )"
        return folded.range(of: way, options: .regularExpression) != nil ? .forThis : nil
    }

    private static let halting: Set<String> = ["para", "parate", "paralo", "detente", "detenlo", "cancela", "cancelalo", "dejalo", "olvidalo", "stop", "cancel", "basta", "alto", "sigas"]
    private static let around: Set<String> = ["ya", "eso", "esto", "ahi", "por", "favor", "no", "lo", "que", "estas", "haciendo", "ok", "vale", "de", "hacer", "un", "momento", "todo", "trabajar", "el", "trabajo", "oye", "deja", "it", "please", "working", "that", "now"]

    /// What's said while waiting for the work under way, and is about it: how it's going, or only going
    /// along (“me avisas cuando lo tengas”, “vale, gracias”). None of it is something else to do.
    public enum Waiting: Equatable, Sendable { case asks, nods }

    public static func waits(_ text: String) -> Waiting? {
        let said = plain(text), line = said.joined(separator: " ")
        guard !said.isEmpty, said.count <= 14 else { return nil }
        if text.contains("?"), said.allSatisfy({ $0 == "ya" || opening.contains($0) }) { return .asks }
        if line.range(of: "^((\(openings)) )*(\(wondering.joined(separator: "|")))( (ya|ahora|todavia|eso|con eso|en eso|ahi|now|yet|there))*$", options: .regularExpression) != nil { return .asks }
        // “Avísame cuando lo tengas” is about this; “avísame cuando llegue el tren” isn't, nor what comes with an “y”.
        if line.range(of: "^((\(openings)) )*(me avisas|avisame|me dices|dime|me cuentas|cuentame|let me know|tell me) (cuando|en cuanto|when|once) (ya |lo |la |los |las |me |you |you re |it s |este |todo )*(termines|acabes|tengas|hayas|encuentres|sepas|puedas|estes|listo|lista|hecho|done|have|find|finish|ready)\\b", options: .regularExpression) != nil,
           !said.contains("y"), !said.contains("and") { return .nods }
        return said.allSatisfy { nodding.contains($0) || opening.contains($0) } ? .nods : nil
    }
    private static let opening: Set<String> = ["oye", "y", "pero", "bueno", "ok", "okay", "vale", "entonces", "a", "ver", "eh", "hey", "so", "and"]
    private static let openings = opening.sorted().joined(separator: "|")
    private static let wondering = ["como vas", "como va", "como va todo", "como va la cosa", "como te va", "que tal vas", "por donde vas", "en que vas", "en que andas", "que estas haciendo", "que haces", "que andas haciendo",
                                    "cuanto falta", "cuanto te falta", "te falta mucho", "falta mucho", "ya esta", "ya esta listo", "ya esta lista", "esta listo", "ya lo tienes", "ya la tienes", "ya los tienes", "ya las tienes", "lo tienes", "la tienes",
                                    "ya lo encontraste", "lo encontraste", "lo has encontrado", "ya terminaste", "terminaste", "has terminado", "ya acabaste", "acabaste", "has acabado", "ya casi", "sigues ahi", "estas ahi", "que paso", "que ha pasado",
                                    "how s it going", "how is it going", "are you done", "is it done", "is it ready", "what are you doing", "how long", "are you there", "did you find it"]
    private static let nodding: Set<String> = ["si", "claro", "dale", "bien", "muy", "perfecto", "perfecta", "genial", "excelente", "estupendo", "gracias", "muchas", "mil", "listo", "ya", "eso", "esta", "aja", "mhm", "venga", "sigue", "siguele", "continua", "adelante",
                                               "te", "espero", "aqui", "me", "tranquilo", "tranquila", "sin", "prisa", "tomate", "tu", "tiempo", "date", "apurate", "rapido", "por", "favor", "jot", "quedo", "pendiente", "de", "acuerdo",
                                               "yes", "yeah", "sure", "great", "perfect", "good", "fine", "cool", "thanks", "thank", "you", "take", "your", "time", "keep", "going", "go", "on", "i", "ll", "wait", "hurry", "up", "please"]

    /// What one says back when it's about throwing something away.
    public static let throwing: Set<String> = ["papelera", "elimina", "eliminar", "elimines", "eliminen", "borra", "borrar", "borres", "bota", "botala", "botalo", "tira", "tirala", "tiralo", "trash", "delete", "remove"]

    // Without accents nor capitals.
    private static let unasked = ["no me preguntes mas", "no me preguntes", "no preguntes mas", "no preguntes", "sin preguntarme", "sin preguntar", "no me tienes que preguntar", "no tienes que preguntarme", "no tienes que preguntar",
                                  "no hace falta que me preguntes", "no hace falta que preguntes", "deja de preguntarme", "deja de preguntar", "don't ask me", "don't ask", "stop asking me", "stop asking", "without asking"]
    private static let granting = ["te doy el permiso", "te doy mi permiso", "te doy permiso", "te lo doy", "te lo permito", "te doy la autorizacion", "te doy autorizacion", "te autorizo", "tienes mi permiso", "tienes permiso", "tienes la autorizacion",
                                   "tienes autorizacion", "tienes mi autorizacion", "you have my permission", "you have permission", "i give you permission", "i allow it", "i allow you"]
    private static let agreeing = ["no hay problema", "no pasa nada", "como no", "por que no", "no problem", "why not"]
    private static let yeses: Set<String> = ["si", "sip", "claro", "dale", "vale", "ok", "okay", "okey", "hazlo", "hagale", "adelante", "acepto", "aceptado", "permito", "permitelo", "permite", "correcto", "exacto",
                                             "eliminalo", "eliminala", "eliminalos", "eliminalas", "borralo", "borrala", "borralos", "borralas", "yes", "yeah", "yep", "yup", "sure", "allow", "accept"]
    private static let accepting = ["por supuesto", "de acuerdo", "esta bien", "go ahead", "do it", "of course"]
    private static let firm: Set<String> = ["confirmo", "confirmado", "confirmalo", "confirmar", "apruebo", "aprobado", "autorizo", "autorizado", "confirm", "confirmed", "approve", "approved", "authorize"]
    private static let refusals: Set<String> = ["no", "nop", "nope", "nunca", "cancela", "cancelalo", "cancelar", "cancel", "detente", "espera", "esperate", "dejalo", "dejala", "negativo", "don't", "dont", "stop", "wait", "never"]
    private static let refusing = ["mejor luego", "todavia no", "not yet"]
    private static let limiting: Set<String> = ["pero", "solo", "solamente", "menos", "excepto", "salvo", "but", "only", "except", "unless"]
}
