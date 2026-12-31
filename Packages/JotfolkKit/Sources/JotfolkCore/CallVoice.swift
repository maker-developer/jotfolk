import Foundation

/// A voice Jot or an agent can have on a call. They're Meta's, by their ids (the raw values, the same
/// as in supabase/functions/calls/relay.ts); the names are ours, since a person is called something.
/// https://dev.meta.ai/docs/muse-realtime-voice#voices
public enum CallVoice: String, CaseIterable, Identifiable, Sendable {
    // Spanish, from Mexico.
    case skylark, dove, quill, monument
    // Spanish, from Spain.
    case cirrus, sunshine, juniper, shelter, rocket, gravel, seaside, cornerstone
    // English, from the United States.
    case jade, opal, river, rain, sun, hazel, coffee, silver

    public enum Accent: String, CaseIterable, Sendable { case mexico, spain, english }

    /// What it sounds like, in a word or two.
    public enum Tone: String, Sendable { case bright, soft, serious, deep, calm, sunny, friendly, warm, easygoing, smooth, cheerful, light, rich }

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .skylark: "Lucía"
        case .dove: "Paloma"
        case .quill: "Emilio"
        case .monument: "Ramón"
        case .cirrus: "Celia"
        case .sunshine: "Sol"
        case .juniper: "Julia"
        case .shelter: "Elena"
        case .rocket: "Leo"
        case .gravel: "Mateo"
        case .seaside: "Mario"
        case .cornerstone: "Pedro"
        case .jade: "Jade"
        case .opal: "Opal"
        case .river: "River"
        case .rain: "Rain"
        case .sun: "Sonny"
        case .hazel: "Hazel"
        case .coffee: "Cole"
        case .silver: "Grant"
        }
    }

    public var accent: Accent {
        switch self {
        case .skylark, .dove, .quill, .monument: .mexico
        case .cirrus, .sunshine, .juniper, .shelter, .rocket, .gravel, .seaside, .cornerstone: .spain
        default: .english
        }
    }

    public var isWoman: Bool {
        switch self {
        case .skylark, .dove, .cirrus, .sunshine, .juniper, .shelter, .jade, .opal, .river, .rain: true
        default: false
        }
    }

    public var tone: Tone {
        switch self {
        case .skylark: .bright
        case .dove, .juniper: .soft
        case .quill, .cornerstone, .silver: .serious
        case .monument: .deep
        case .cirrus, .river: .calm
        case .sunshine: .sunny
        case .shelter, .gravel, .hazel: .warm
        case .rocket: .friendly
        case .seaside: .easygoing
        case .jade: .smooth
        case .opal: .bright
        case .rain: .light
        case .sun: .cheerful
        case .coffee: .rich
        }
    }

    /// The ones a person who speaks Spanish or English is offered first, with the others after.
    public static func offered(inSpanish: Bool) -> [CallVoice] {
        let order: [Accent] = inSpanish ? [.mexico, .spain, .english] : [.english, .mexico, .spain]
        return order.flatMap { accent in allCases.filter { $0.accent == accent } }
    }

    /// Jot's, until they give it another.
    public static func jot(inSpanish: Bool) -> CallVoice { inSpanish ? .skylark : .jade }

    /// The one an agent is born with: always the same for it, and never Jot's own.
    public static func of(_ agent: UUID, inSpanish: Bool) -> CallVoice {
        let all = allCases.filter { ($0.accent != .english) == inSpanish && $0 != jot(inSpanish: inSpanish) }
        let bytes = withUnsafeBytes(of: agent.uuid) { Array($0) }
        return all[Int(bytes.reduce(UInt32(7)) { ($0 &* 31) &+ UInt32($1) }) % all.count]
    }
}
