import Foundation

/// How Barlist compares typed text with titles: no case, no diacritics,
/// «ё» as «е» (History search S-023, type-select S-031, the Tasks filter S-032).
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

/// Type-select in the tree (S-031), as in a Finder list: letters typed
/// within a second of each other build one prefix, and the selection moves
/// to the nearest row whose title starts with it. After a pause a new
/// prefix starts below the selected row, so the same letter again goes on
/// to the next such row.
public struct TypeSelect: Sendable {
    public static let timeout: TimeInterval = 1
    public private(set) var prefix = ""
    private var lastTime: TimeInterval = -.infinity

    public init() {}

    /// `characters` typed at `time` (an event timestamp). Returns the index in
    /// `titles` to select, or nil when nothing starts with the prefix.
    public mutating func type(_ characters: String, at time: TimeInterval, titles: [String], selected: Int?) -> Int? {
        let fresh = time - lastTime > Self.timeout
        lastTime = time
        prefix = fresh ? characters : prefix + characters
        let wanted = Search.fold(prefix)
        guard !wanted.trimmingCharacters(in: .whitespaces).isEmpty, !titles.isEmpty else { return nil }
        // A growing prefix may keep the selected row; a fresh one starts below it.
        let start = selected.map { fresh ? $0 + 1 : $0 } ?? 0
        for offset in 0..<titles.count {
            let index = (start + offset) % titles.count
            if Search.fold(titles[index]).hasPrefix(wanted) { return index }
        }
        return nil
    }

    /// Forgets the prefix (the panel closed, a page changed).
    public mutating func reset() {
        prefix = ""
        lastTime = -.infinity
    }
}
