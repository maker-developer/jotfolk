import Foundation

// Dates in the order of the language they're written in. An iPhone in Spanish with the region set
// to the United States would say "dic 23": the region decides the order, and it reads as a
// mistake. Here the language decides, and the region only keeps what's really its own: the clock
// and the day weeks begin on.

extension Locale {
    /// The person's language as it's written where it's spoken, with their own clock and week.
    public static var written: Locale { .written(from: .autoupdatingCurrent) }

    static func written(from own: Locale) -> Locale {
        guard let language = own.language.languageCode?.identifier, language != "en", own.region?.identifier == "US" else { return own }
        var parts = Locale.Components(identifier: language)
        parts.hourCycle = own.hourCycle
        parts.firstDayOfWeek = own.firstDayOfWeek
        return Locale(components: parts)
    }
}

extension FormatStyle where Self == Date.FormatStyle {
    /// `.dateTime`, in the order of the language.
    public static var written: Date.FormatStyle { Date.FormatStyle(locale: .written) }
}
