import Foundation
import SwiftData

/// One line of the History page (S-020): a task that is done or deleted now,
/// with the event that put it there. Built from `TaskEvent`, which keeps the
/// title and project path as text, so a line reads right after its project
/// is renamed or gone.
public struct HistoryEntry: Identifiable, Hashable, Sendable {
    /// The event's uid.
    public let id: UUID
    public let taskUID: UUID
    /// `.completed` or `.deleted`.
    public let kind: TaskEventKind
    public let title: String
    /// "Работа / Сайт", "" for «Входящие».
    public let projectPath: String
    public let date: Date
    /// The task's due date, if it has one (S-061).
    public let dueDate: Date?

    public init(id: UUID, taskUID: UUID, kind: TaskEventKind, title: String, projectPath: String, date: Date, dueDate: Date? = nil) {
        self.id = id
        self.taskUID = taskUID
        self.kind = kind
        self.title = title
        self.projectPath = projectPath
        self.date = date
        self.dueDate = dueDate
    }

    public var isDeleted: Bool { kind == .deleted }
}

/// The lines of one day, under «Сегодня», «Вчера» or a date.
public struct HistoryDay: Identifiable, Hashable, Sendable {
    /// The start of the day.
    public let id: Date
    public let title: String
    public let entries: [HistoryEntry]
}

/// The History rules. Kept forever: nothing here ever drops old lines;
/// only «Очистить Историю…» (S-024) erases them.
@MainActor
public enum History {
    /// One line per task that is done or deleted now, newest first. A
    /// deleted task shows its last `deleted` event; a done one its last
    /// `completed` event. A task put back in work or restored has no line,
    /// so History shows where every task is now, as Logbook in Things does.
    /// Done tasks still in the list (S-043 «Никогда», done at or after
    /// `keptSince`) are not in History yet.
    public static func entries(in context: ModelContext, keptSince: Date? = nil) -> [HistoryEntry] {
        let completed = TaskEventKind.completed.rawValue
        let deleted = TaskEventKind.deleted.rawValue
        let match: Predicate<TaskEvent> = #Predicate { $0.kindRaw == completed || $0.kindRaw == deleted }
        let events = (try? context.fetch(FetchDescriptor(predicate: match, sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
        let noDate: Date? = nil
        let gone: Predicate<TaskItem> = #Predicate { $0.completedAt != noDate || $0.deletedAt != noDate }
        let tasks = (try? context.fetch(FetchDescriptor(predicate: gone))) ?? []
        let byUID = Dictionary(tasks.map { ($0.uid, $0) }, uniquingKeysWith: { first, _ in first })
        var seen: Set<UUID> = []
        var lines: [HistoryEntry] = []
        for event in events {
            guard let uid = event.taskUID, !seen.contains(uid), let task = byUID[uid] else { continue }
            // The state the task is in now decides which of its events is its line.
            let now: TaskEventKind = task.deletedAt != nil ? .deleted : .completed
            if now == .completed, let keptSince, let done = task.completedAt, done >= keptSince { continue }
            guard event.kind == now else { continue }
            seen.insert(uid)
            lines.append(HistoryEntry(id: event.uid, taskUID: uid, kind: now, title: event.taskTitle,
                                      projectPath: event.projectPath, date: event.date, dueDate: task.dueDate))
        }
        return lines
    }

    /// Lines grouped by day, the newest day first, each day newest first.
    public static func days(_ entries: [HistoryEntry], now: Date = .now, calendar: Calendar = .current) -> [HistoryDay] {
        var order: [Date] = []
        var groups: [Date: [HistoryEntry]] = [:]
        for entry in entries.sorted(by: { $0.date > $1.date }) {
            let day = calendar.startOfDay(for: entry.date)
            if groups[day] == nil { order.append(day) }
            groups[day, default: []].append(entry)
        }
        return order.map { HistoryDay(id: $0, title: dayTitle($0, now: now, calendar: calendar), entries: groups[$0] ?? []) }
    }

    /// «Сегодня», «Вчера», «24 ноября», or «24 ноября 2025» for another year.
    public static func dayTitle(_ day: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "Сегодня" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(day, inSameDayAs: yesterday) {
            return "Вчера"
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        let sameYear = calendar.component(.year, from: day) == calendar.component(.year, from: now)
        // "MMMM" in a date is the genitive in Russian: «24 ноября». No «г.» after the year.
        formatter.dateFormat = sameYear ? "d MMMM" : "d MMMM y"
        return formatter.string(from: day)
    }

    /// «14:05».
    public static func time(_ date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    /// The path as the page shows it: «Работа › Сайт», «Входящие» for none.
    public static func shownPath(_ projectPath: String) -> String {
        projectPath.isEmpty ? "Входящие" : projectPath.replacingOccurrences(of: " / ", with: " › ")
    }
}

extension TaskStore {
    /// What the History page shows (S-020), newest first.
    public func history() -> [HistoryEntry] {
        History.entries(in: context, keptSince: keepsDoneSince)
    }
}

/// «Все / Выполненные / Удалённые» above the History list (S-021).
public enum HistoryFilter: String, CaseIterable, Sendable, Identifiable {
    case all, completed, deleted
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: "Все"
        case .completed: "Выполненные"
        case .deleted: "Удалённые"
        }
    }

    /// True when the line belongs on the page under this filter. Lines are
    /// already one per task in its state now, so «Удалённые» shows only
    /// `deleted` events of tasks that are deleted now.
    public func includes(_ entry: HistoryEntry) -> Bool {
        switch self {
        case .all: true
        case .completed: entry.kind == .completed
        case .deleted: entry.kind == .deleted
        }
    }
}

extension TaskStore {
    /// The History lines under a filter, newest first (S-021).
    public func history(_ filter: HistoryFilter) -> [HistoryEntry] {
        history().filter(filter.includes)
    }
}

extension History {
    /// S-023: true when every word of `query` is in the title or the project
    /// path, ignoring case and diacritics («ё» finds «е», «e» finds «é»).
    /// A blank query matches everything.
    public static func matches(_ entry: HistoryEntry, query: String) -> Bool {
        Search.matches(Search.words(query), in: "\(entry.title) \(entry.projectPath) \(shownPath(entry.projectPath))")
    }

    /// Lower case with no diacritics, the way search compares text.
    static func fold(_ text: String) -> String { Search.fold(text) }
}

extension TaskStore {
    /// The History lines under a filter and a search, newest first (S-021, S-023).
    public func history(_ filter: HistoryFilter, matching query: String) -> [HistoryEntry] {
        history(filter).filter { History.matches($0, query: query) }
    }
}
