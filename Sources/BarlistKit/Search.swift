import Foundation

/// How Barlist compares typed text with titles: no case, no diacritics,
/// «ё» as «е» (History search S-023, the Tasks filter S-032).
public enum Search {
    /// Lower case with no diacritics.
    public static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "ru_RU"))
    }

    /// The folded words of a query; none for a blank one.
    public static func words(_ query: String) -> [Substring] {
        fold(query).split(whereSeparator: \.isWhitespace)
    }

    /// True when every word is somewhere in `text`, in any order. No words match everything.
    public static func matches(_ words: [Substring], in text: String) -> Bool {
        guard !words.isEmpty else { return true }
        let folded = fold(text)
        return words.allSatisfy { folded.contains($0) }
    }
}
