import Foundation

/// What the person's agents know of them, the same for Jot and every other: what one is told, all
/// of them know. The person sees it, changes it and erases it.
public struct KnownNote: SyncedNote {
    public struct Fact: Codable, Equatable, Identifiable, Sendable {
        public var id: UUID
        public var text: String
        /// When it was last written.
        public var date: Date
        /// The agent that noted it down; none, the person wrote it.
        public var by: UUID?

        /// How an AI names it.
        public var mark: String { String(id.uuidString.prefix(5)).lowercased() }
    }

    /// The oldest first.
    public private(set) var facts: [Fact] = []
    /// Those that went, so a device that still has them doesn't bring them back.
    private var erased: [UUID] = []
    /// The person wants nothing noted down but what they write.
    public var isClosed = false
    public var changedAt = Date.distantPast

    public init() {}

    public static let recordID = UUID(uuid: (0x4A, 0x4F, 0x54, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, 3))

    public static let most = 80
    static let longest = 240

    public enum Refusal: Error, Equatable, Sendable {
        case empty, secret, known, full
    }

    public mutating func add(_ text: String, by agent: UUID? = nil, id: UUID = UUID(), at date: Date = .now) throws(Refusal) {
        let text = Self.clean(text)
        guard !text.isEmpty else { throw .empty }
        guard !Self.isSecret(text) else { throw .secret }
        guard !facts.contains(where: { Self.plain($0.text) == Self.plain(text) }) else { throw .known }
        guard facts.count < Self.most else { throw .full }
        facts.append(Fact(id: id, text: text, date: Self.whole(date), by: agent))
    }

    /// Written again by the person. Left empty, it goes.
    public mutating func write(_ text: String, in id: UUID, at date: Date = .now) {
        let text = Self.clean(text)
        guard !text.isEmpty else { return erase(id) }
        guard let index = facts.firstIndex(where: { $0.id == id }), facts[index].text != text else { return }
        facts[index].text = text
        facts[index].date = Self.whole(date)
        facts[index].by = nil
    }

    public mutating func erase(_ id: UUID) {
        guard facts.contains(where: { $0.id == id }) else { return }
        facts.removeAll { $0.id == id }
        erased = Array((erased + [id]).suffix(300))
    }

    /// The one an AI means, by its mark or its words.
    public func fact(_ reference: String) -> Fact? {
        let wanted = reference.trimmingCharacters(in: CharacterSet(charactersIn: "[]\"“”«» \n")).lowercased()
        guard wanted.count >= 4 else { return nil }
        return facts.first { $0.id.uuidString.lowercased().hasPrefix(wanted) } ?? facts.first { Self.plain($0.text) == Self.plain(reference) }
    }

    /// The newest first, as many as fit.
    public func newest(within letters: Int) -> [Fact] {
        var left = letters
        return facts.reversed().prefix { left -= $0.text.count + 2; return left >= 0 }.map { $0 }
    }

    /// Both devices' facts: what one erased is gone from the other, and what each noted stays.
    public func joined(with other: KnownNote) -> KnownNote {
        var both = other.changedAt > changedAt ? other : self
        both.erased = (erased + other.erased.filter { !erased.contains($0) }).suffix(300)
        let gone = Set(both.erased)
        var all: [UUID: Fact] = [:]
        for fact in facts + other.facts where !gone.contains(fact.id) && (all[fact.id]?.date ?? .distantPast) <= fact.date { all[fact.id] = fact }
        both.facts = all.values.sorted { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }
        // The same as one of them, it's that one: nothing new to tell.
        for one in [other, self] where one.facts == both.facts && Set(one.erased) == gone && one.isClosed == both.isClosed { return one }
        return both
    }

    // MARK: Words

    static func clean(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: "-•* "))
        return line.count > longest ? String(line.prefix(longest - 1)) + "…" : line
    }

    private static func plain(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
    }

    /// In whole seconds, which every device reads the same.
    private static func whole(_ date: Date) -> Date { Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down)) }

    /// A password, a code or a card: never kept here, whoever asks.
    static func isSecret(_ text: String) -> Bool {
        let plain = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        if plain.range(of: #"\b(contrasena|password|passcode|pin|cvv|cvc)\b.*(\bes\b|\bis\b|[:=\d])"#, options: .regularExpression) != nil { return true }
        if plain.range(of: #"\b(clave|codigo|code)\b.*\d{3,}"#, options: .regularExpression) != nil { return true }
        // A telephone with its country isn't one, whatever its figures add up to.
        var digits: [Int] = [], isPhone = false
        for character in plain + "." {
            if let digit = character.wholeNumberValue { digits.append(digit); continue }
            if character == " " || character == "-" { continue }
            if !isPhone, (14...19).contains(digits.count), isCard(digits) { return true }
            digits = []
            isPhone = character == "+"
        }
        return false
    }

    private static func isCard(_ digits: [Int]) -> Bool {
        digits.reversed().enumerated().reduce(0) { sum, next in
            let (place, digit) = next
            let twice = place.isMultiple(of: 2) ? digit : digit * 2
            return sum + (twice > 9 ? twice - 9 : twice)
        }.isMultiple(of: 10)
    }
}
