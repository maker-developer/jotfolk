import Foundation

/// People in person properties.
///
/// A person property keeps the people it has seen as its options: the option's id is the
/// account's id (lowercased) and its name the name they had when they were added. So a row
/// still shows who it was assigned to after that person leaves the shared page, on a device
/// that is offline, and in builds that don't know the person type (they read it as text).
public enum People {
    /// The filter value that means whoever is looking at the view.
    public static let me = "@me"

    /// The signed-in account's id, lowercased; set by the app when an account opens. Filters
    /// on "me" use it.
    nonisolated(unsafe) public static var currentID: String?

    /// An account id in the form options keep.
    public static func id(_ userID: String) -> String {
        userID.lowercased()
    }

    /// A colour that stays the same for the same person on every device: picked from the id,
    /// not from the order people were added in.
    public static func color(for id: String) -> OptionColor {
        let palette = OptionColor.allCases.filter { $0 != .gray }
        var hash: UInt32 = 2_166_136_261
        for byte in id.lowercased().utf8 {
            hash = (hash ^ UInt32(byte)) &* 16_777_619
        }
        return palette[Int(hash % UInt32(palette.count))]
    }

    /// One or two letters for an avatar: the first letters of the first and last words.
    public static func initials(_ name: String) -> String {
        let words = name.split(whereSeparator: { $0.isWhitespace || $0 == "@" || $0 == "." })
        guard let first = words.first?.first else { return "?" }
        guard words.count > 1, let last = words.last?.first else { return String(first).uppercased() }
        return (String(first) + String(last)).uppercased()
    }

    /// A name to show for someone: their name, else the part of their email before the @.
    public static func displayName(name: String, email: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let local = email.split(separator: "@").first.map(String.init) ?? email
        return local.isEmpty ? email : local
    }

    /// `config` with these people among its options: new ones added with their colour, known
    /// ones renamed when their name changed. Answers whether anything changed.
    @discardableResult
    public static func merge(_ people: [(id: String, name: String)], into config: inout PropertyConfig) -> Bool {
        var changed = false
        for person in people {
            let id = id(person.id)
            let name = person.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, !name.isEmpty else { continue }
            if let index = config.options.firstIndex(where: { $0.id == id }) {
                if config.options[index].name != name {
                    config.options[index].name = name
                    changed = true
                }
            } else {
                config.options.append(PropertyOption(id: id, name: name, color: color(for: id)))
                changed = true
            }
        }
        return changed
    }
}
