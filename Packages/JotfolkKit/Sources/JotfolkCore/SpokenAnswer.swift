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
        var isEager = false
        for phrase in agreeing where said.contains(" \(phrase) ") {
            said = said.replacingOccurrences(of: " \(phrase) ", with: " ")
            isEager = true
        }
        func has(_ words: Set<String>, _ phrases: [String]) -> Bool {
            !words.isDisjoint(with: said.split(separator: " ").map(String.init)) || phrases.contains { said.contains(" \($0) ") }
        }
        let isNo = has(refusals, refusing), isFirmYes = has(firm, []), isYes = isEager || isFirmYes || has(yeses, accepting) || has(echo, [])
        if isNo { return isYes ? nil : .no }
        guard isFirm ? isFirmYes : isYes else { return nil }
        return has(["todo", "todos", "todas", "all", "everything"], []) ? .all : .yes
    }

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

    /// What one says back when it's about throwing something away.
    public static let throwing: Set<String> = ["papelera", "elimina", "eliminar", "elimines", "eliminen", "borra", "borrar", "borres", "bota", "botala", "botalo", "tira", "tirala", "tiralo", "trash", "delete", "remove"]

    // Without accents nor capitals.
    private static let agreeing = ["no hay problema", "no pasa nada", "como no", "por que no", "no problem", "why not"]
    private static let yeses: Set<String> = ["si", "sip", "claro", "dale", "vale", "ok", "okay", "okey", "hazlo", "hagale", "adelante", "acepto", "aceptado", "permito", "permitelo", "permite", "correcto", "exacto",
                                             "eliminalo", "eliminala", "eliminalos", "eliminalas", "borralo", "borrala", "borralos", "borralas", "yes", "yeah", "yep", "yup", "sure", "allow", "accept"]
    private static let accepting = ["por supuesto", "de acuerdo", "esta bien", "go ahead", "do it", "of course"]
    private static let firm: Set<String> = ["confirmo", "confirmado", "confirmalo", "confirmar", "apruebo", "aprobado", "autorizo", "autorizado", "confirm", "confirmed", "approve", "approved", "authorize"]
    private static let refusals: Set<String> = ["no", "nop", "nope", "nunca", "cancela", "cancelalo", "cancelar", "cancel", "para", "detente", "espera", "esperate", "dejalo", "dejala", "negativo", "don't", "dont", "stop", "wait", "never"]
    private static let refusing = ["mejor luego", "todavia no", "not yet"]
}
