import Foundation

/// Something left in a thread for the person to take: a file of a page, a picture, a message that only
/// needs their thumb, an event put in their calendar. It travels inside what a call answers, so the
/// thread shows it wherever it's opened, and it isn't told back to the model.
public struct Handout: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case file, picture, mail, message, whatsapp, call, event, watch }

    public var id: UUID
    public var kind: Kind
    /// A file's name, who a message is for, what a picture shows, what an event is.
    public var title: String
    /// The file itself in the account's own files, by its SHA-256.
    public var file: String?
    /// Width over height, for a picture.
    public var aspect: Double?
    /// How many a PDF has.
    public var pages: Int?
    /// A mail's. For a picture that says something up to its edges, what it is: `chart`, `words` or `code`.
    public var subject: String?
    public var text: String?
    /// Who it goes to: addresses or numbers.
    public var to: [String]?
    /// An event in the phone's calendar, by the name it has there, and when it is; with no end it lasts
    /// all of its day. For something an agent sees to by itself, which.
    public var event: String?
    public var at: Date?
    public var until: Date?

    public init(id: UUID = UUID(), kind: Kind, title: String, file: String? = nil, aspect: Double? = nil, pages: Int? = nil, subject: String? = nil, text: String? = nil, to: [String]? = nil, event: String? = nil, at: Date? = nil, until: Date? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.file = file
        self.aspect = aspect
        self.pages = pages
        self.subject = subject
        self.text = text
        self.to = to
        self.event = event
        self.at = at
        self.until = until
    }

    /// Where a call's answer keeps them.
    public static let key = "given"

    /// The ones in an answer.
    public static func read(_ answer: JSONValue) -> [Handout] {
        guard let list = answer[key], let data = try? list.data() else { return [] }
        let reader = JSONDecoder()
        reader.dateDecodingStrategy = .iso8601
        return (try? reader.decode([Handout].self, from: data)) ?? []
    }

    /// An answer with these in it.
    public static func put(_ given: [Handout], in answer: JSONValue) -> JSONValue {
        guard !given.isEmpty, case .object(var object) = answer else { return answer }
        let writer = JSONEncoder()
        writer.dateEncodingStrategy = .iso8601
        guard let data = try? writer.encode(given), let list = try? JSONValue(data: data) else { return answer }
        object[key] = list
        return .object(object)
    }

    /// An answer as the model is told it.
    public static func without(_ answer: JSONValue) -> JSONValue {
        guard case .object(var object) = answer else { return answer }
        object[key] = nil
        return .object(object)
    }

    // MARK: Messages

    /// A message ready to go; `nil` when it says nothing to nobody.
    public static func message(_ kind: Kind, to: [String], subject: String?, text: String?, title: String? = nil) -> Handout? {
        let kinds: [Kind] = [.mail, .message, .whatsapp, .call]
        guard kinds.contains(kind) else { return nil }
        let who = to.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { kind == .mail ? isMail($0) : number($0) != nil || (kind == .message && isMail($0)) }
        let words = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard kind == .call ? !who.isEmpty : !(who.isEmpty && words.isEmpty) else { return nil }
        // Whoever has only a name: they choose them there.
        let named = title ?? to.first { !who.contains($0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? who.first ?? ""
        return Handout(kind: kind, title: String(named.prefix(80)), subject: subject.flatMap { $0.isEmpty ? nil : String($0.prefix(200)) }, text: words.isEmpty ? nil : String(words.prefix(6_000)), to: who.isEmpty ? nil : who)
    }

    /// The address that opens it, written, in the app it goes by.
    public var address: URL? {
        let who = to ?? []
        func escaped(_ text: String) -> String {
            var allowed = CharacterSet.alphanumerics
            allowed.insert(charactersIn: "-._~")
            return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        }
        switch kind {
        case .mail:
            let parts = [subject.map { "subject=" + escaped($0) }, text.map { "body=" + escaped($0.replacingOccurrences(of: "\n", with: "\r\n")) }].compactMap { $0 }
            return URL(string: "mailto:" + who.map { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "" }.joined(separator: ",") + (parts.isEmpty ? "" : "?" + parts.joined(separator: "&")))
        case .message:
            let numbers = who.map { Self.number($0) ?? $0 }.joined(separator: ",")
            return URL(string: "sms:" + numbers + (text.map { "&body=" + escaped($0) } ?? ""))
        case .whatsapp:
            // Its own address takes only a number with its country; without one, they choose who there.
            let number = who.first.flatMap(Self.number).flatMap { $0.hasPrefix("+") ? String($0.dropFirst()) : nil } ?? ""
            return URL(string: "https://wa.me/" + number + (text.map { "?text=" + escaped($0) } ?? ""))
        case .call:
            return who.first.flatMap(Self.number).flatMap { URL(string: "tel:" + $0) }
        case .file, .picture, .event, .watch:
            return nil
        }
    }

    static func isMail(_ text: String) -> Bool {
        text.range(of: #"^[^\s@,;<>]+@[^\s@,;<>]+\.[A-Za-z]{2,}$"#, options: .regularExpression) != nil
    }

    /// A telephone number, only its digits and its plus; `nil` when it isn't one.
    static func number(_ text: String) -> String? {
        guard text.allSatisfy({ $0.isNumber || " +-().·/".contains($0) }) else { return nil }
        let digits = text.filter { $0.isASCII && $0.isNumber }
        guard (3...15).contains(digits.count) else { return nil }
        let isWhole = text.trimmingCharacters(in: .whitespaces).hasPrefix("+")
        return (isWhole ? "+" : "") + digits
    }
}

/// The stretches of a day with nothing in them.
public enum FreeTime {
    /// - Parameters:
    ///   - busy: what there is, in minutes since midnight, in any order and one over another.
    ///   - from: when the day begins, to: when it ends.
    ///   - least: shorter ones aren't worth a mention.
    public static func gaps(busy: [Range<Int>], from: Int = 8 * 60, to: Int = 21 * 60, least: Int = 30) -> [Range<Int>] {
        guard from < to else { return [] }
        var gaps: [Range<Int>] = [], at = from
        for one in busy.sorted(by: { $0.lowerBound < $1.lowerBound }) where one.upperBound > from && one.lowerBound < to {
            if one.lowerBound - at >= least { gaps.append(at..<one.lowerBound) }
            at = max(at, one.upperBound)
        }
        if to - at >= least { gaps.append(at..<to) }
        return gaps
    }

    public static func clock(_ minutes: Int) -> String { String(format: "%02d:%02d", min(minutes, 24 * 60 - 1) / 60, min(minutes, 24 * 60 - 1) % 60) }
}

extension CodeResult {
    /// What a run gave, for a model: tables as lines, which take half the room, and only the first rows of
    /// a long one.
    public func told(rows most: Int = 60, letters: Int = 9_000) -> JSONValue {
        var parts: [JSONValue] = [], left = letters
        for output in outputs {
            guard left > 0 else { parts.append("… and more: ask for less."); break }
            switch output.kind {
            case .error:
                return ["error": .string((output.text ?? "It failed.") + (output.line.map { " (line \($0))" } ?? ""))]
            case .text:
                let text = String((output.text ?? "").prefix(left))
                left -= text.count
                parts.append(.string(text))
            case .metric:
                parts.append(.string("\(output.title ?? ""): \(output.value?.said ?? "")"))
            case .table:
                let all = output.rows ?? []
                var lines = [(output.columns ?? []).joined(separator: " | ")]
                for row in all.prefix(most) {
                    let line = row.map(\.said).joined(separator: " | ")
                    guard left - line.count > 0 else { break }
                    left -= line.count
                    lines.append(line)
                }
                let more = all.count - (lines.count - 1) + (output.more ?? 0)
                if more > 0 { lines.append("… \(more) more rows") }
                parts.append(.string(lines.joined(separator: "\n")))
            case .chart:
                parts.append(.string("[chart: \(output.title ?? "")]"))
            }
        }
        return parts.isEmpty ? ["note": "It ran and gave nothing back: show(…) what you want to see, or SELECT it."] : ["result": .array(parts)]
    }
}

extension RunValue {
    /// As it's written in a line, a number with all it has.
    public var said: String {
        switch self {
        case .number(let number): number == number.rounded() && abs(number) < 1e15 ? String(Int(number)) : String(format: "%.12g", number)
        case .text(let text): text.replacingOccurrences(of: "\n", with: " ")
        case .bool(let bool): bool ? "true" : "false"
        case .null: ""
        }
    }
}
