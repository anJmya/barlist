import Foundation

/// S-060: a due date typed in a task's text. Only an explicit date counts:
/// a day with a month («20 декабря», «20 дек», «20 дек.», «20.12»,
/// «20.12.2026», «20.12.26»). «сегодня», «завтра», weekdays and times stay
/// text. The first such date becomes the due date and leaves the title.
public enum DueDateParser {
    /// What the text says: the title without the date, and the day it is due.
    public struct Result: Equatable, Sendable {
        public let title: String
        /// The start of the day, in the calendar the parser was given.
        public let dueDate: Date
    }

    /// The calendar Barlist reads and shows dates in: Gregorian, Russian, the Mac's time zone.
    public static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "ru_RU")
        calendar.timeZone = .current
        return calendar
    }

    /// The first explicit date in `text`, or nil when there is none, it is
    /// impossible («31.02»), or nothing but the date would be left.
    /// Without a year, the nearest such day from `today` on.
    public static func parse(_ text: String, today: Date, calendar: Calendar = DueDateParser.calendar) -> Result? {
        let ns = text as NSString
        var candidates: [(range: NSRange, day: Int, month: Int, year: Int?)] = []
        for match in named.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let word = ns.substring(with: match.range(at: 2)).lowercased()
            guard let day = Int(ns.substring(with: match.range(at: 1))), let month = month(word) else { continue }
            let year = match.range(at: 4).location != NSNotFound ? Int(ns.substring(with: match.range(at: 4))) : nil
            var range = match.range
            // The dot after a short month name («20 дек.») belongs to the date; after a full name it ends a sentence.
            if match.range(at: 3).location != NSNotFound, fullNames.contains(word), year == nil {
                range.length -= 1
            }
            candidates.append((range, day, month, year))
        }
        for match in numeric.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard let day = Int(ns.substring(with: match.range(at: 1))),
                  let month = Int(ns.substring(with: match.range(at: 2))) else { continue }
            var year: Int?
            if match.range(at: 3).location != NSNotFound, let value = Int(ns.substring(with: match.range(at: 3))) {
                year = value < 100 ? 2000 + value : value
            }
            candidates.append((match.range, day, month, year))
        }
        for candidate in candidates.sorted(by: { $0.range.location < $1.range.location }) {
            guard let due = date(day: candidate.day, month: candidate.month, year: candidate.year, today: today, calendar: calendar),
                  let title = removing(candidate.range, from: ns) else { continue }
            return Result(title: title, dueDate: due)
        }
        return nil
    }

    // MARK: Patterns

    /// Genitive month names and their short forms, as people write them after a day.
    private static let months: [(Int, [String])] = [
        (1, ["января", "янв"]), (2, ["февраля", "фев", "февр"]), (3, ["марта", "мар"]),
        (4, ["апреля", "апр"]), (5, ["мая"]), (6, ["июня", "июн"]), (7, ["июля", "июл"]),
        (8, ["августа", "авг"]), (9, ["сентября", "сен", "сент"]), (10, ["октября", "окт"]),
        (11, ["ноября", "ноя", "нояб"]), (12, ["декабря", "дек"]),
    ]
    private static let fullNames: Set<String> = Set(months.map { $0.1[0] })

    private static func month(_ word: String) -> Int? {
        months.first { $0.1.contains(word) }?.0
    }

    /// «20 декабря», «20 дек», «20 дек.», «20 декабря 2027». Not inside a
    /// number or a word: the day has no digit, letter, «.», «,» or «+» before it,
    /// the month no letter after it.
    private static let named: NSRegularExpression = {
        let words = months.flatMap(\.1).sorted { $0.count > $1.count }.joined(separator: "|")
        let pattern = #"(?<![\p{L}\d.,+])(\d{1,2})[  ]+("# + words + #")(\.)?(?:[  ]+(\d{4})(?![\p{L}\d]))?(?![\p{L}\d])"#
        return try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }()

    /// «20.12», «20.12.2026», «20.12.26». The month has two digits, so a
    /// version like «2.1» stays text; nothing numeric touches it on either side.
    private static let numeric: NSRegularExpression = {
        let pattern = #"(?<![\p{L}\d.,+\-/])(\d{1,2})\.(\d{2})(?:\.(\d{4}|\d{2}))?(?![\p{L}\d]|[.,/\-]\d)"#
        return try! NSRegularExpression(pattern: pattern)
    }()

    // MARK: Rules

    /// The start of that day; nil for a day that does not exist. With no
    /// year: this year when the day is today or later, else next year.
    public static func date(day: Int, month: Int, year: Int?, today: Date, calendar: Calendar = DueDateParser.calendar) -> Date? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        func make(_ year: Int) -> Date? {
            let components = DateComponents(year: year, month: month, day: day)
            guard let date = calendar.date(from: components) else { return nil }
            let back = calendar.dateComponents([.year, .month, .day], from: date)
            guard back.year == year, back.month == month, back.day == day else { return nil }
            return calendar.startOfDay(for: date)
        }
        if let year { return make(year) }
        let start = calendar.startOfDay(for: today)
        let thisYear = calendar.component(.year, from: start)
        if let date = make(thisYear), date >= start { return date }
        return make(thisYear + 1)
    }

    /// The text without the date at `range`: with the spaces and the mark
    /// before it («, », « - »), or after it when the date opens the text.
    /// Nil when nothing would be left.
    private static func removing(_ range: NSRange, from text: NSString) -> String? {
        let before = text.substring(to: range.location)
        let after = text.substring(from: range.location + range.length)
        let marks = CharacterSet(charactersIn: ",;:-–—")
        let blank = CharacterSet.whitespacesAndNewlines
        func trimmedEnd(_ string: String, set: CharacterSet) -> String {
            var scalars = Array(string.unicodeScalars)
            while let last = scalars.last, set.contains(last) { scalars.removeLast() }
            return String(String.UnicodeScalarView(scalars))
        }
        func trimmedStart(_ string: String, set: CharacterSet) -> String {
            String(String.UnicodeScalarView(string.unicodeScalars.drop { set.contains($0) }))
        }
        var head = trimmedEnd(before, set: blank)
        var tail = after
        let atStart = head.isEmpty
        if atStart {
            // «20.12 - позвонить»: the mark after the date goes with it.
            tail = trimmedStart(trimmedStart(tail, set: blank), set: marks)
            tail = trimmedStart(tail, set: blank)
        } else {
            // «Позвонить, 20 декабря»: one mark before it goes with it.
            if let last = head.unicodeScalars.last, marks.contains(last) {
                head = trimmedEnd(String(String.UnicodeScalarView(head.unicodeScalars.dropLast())), set: blank)
            }
        }
        var title: String
        if head.isEmpty {
            title = tail
        } else if let first = tail.unicodeScalars.first, blank.contains(first) || CharacterSet.punctuationCharacters.contains(first) {
            title = head + tail
        } else {
            title = tail.isEmpty ? head : head + " " + tail
        }
        title = title.replacingOccurrences(of: #"[ \u00A0]{2,}"#, with: " ", options: .regularExpression).trimmingCharacters(in: blank)
        // Nothing but marks left: the text was only the date.
        guard title.unicodeScalars.contains(where: { CharacterSet.alphanumerics.contains($0) }) else { return nil }
        if atStart, let first = title.first {
            title = first.uppercased() + title.dropFirst()
        }
        return title
    }
}

/// S-061: how a due date reads in a row, against «today».
public struct DueLabel: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        /// The day has passed: red in the row (not for done tasks).
        case overdue
        /// «Сегодня», in the accent color.
        case today
        case future
    }

    public let state: State
    /// «Сегодня», «20 дек», «20 дек 2027».
    public let text: String
    /// The hover help: «Срок: 20 декабря 2026».
    public let help: String
    /// What VoiceOver reads: «срок 20 декабря», «просрочено, срок 20 декабря», «срок сегодня».
    public let accessibility: String
    /// The same without «просрочено»: for done tasks and History, which never show red.
    public let spoken: String
    /// For History's second line: «срок 20 дек», «срок сегодня».
    public var inSentence: String { state == .today ? "срок сегодня" : "срок \(text)" }

    public init(due: Date, today: Date, calendar: Calendar = DueDateParser.calendar) {
        let day = calendar.startOfDay(for: due)
        let now = calendar.startOfDay(for: today)
        state = day < now ? .overdue : day == now ? .today : .future
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        let (dayNumber, month, year) = (parts.day ?? 1, (parts.month ?? 1) - 1, parts.year ?? 0)
        let sameYear = year == calendar.component(.year, from: now)
        let short = "\(dayNumber) \(Self.shortMonths[month])" + (sameYear ? "" : " \(year)")
        let long = "\(dayNumber) \(Self.fullMonths[month])"
        text = state == .today ? "Сегодня" : short
        help = "Срок: \(long) \(year)"
        let spoken = state == .today ? "срок сегодня" : "срок \(long)" + (sameYear ? "" : " \(year)")
        self.spoken = spoken
        accessibility = state == .overdue ? "просрочено, \(spoken)" : spoken
    }

    /// Short months as Barlist shows them: three letters, no dot («20 дек», «3 мая»).
    static let shortMonths = ["янв", "фев", "мар", "апр", "мая", "июн", "июл", "авг", "сен", "окт", "ноя", "дек"]
    /// Genitive, as after a day number («20 декабря»).
    static let fullMonths = ["января", "февраля", "марта", "апреля", "мая", "июня", "июля", "августа", "сентября", "октября", "ноября", "декабря"]
}
