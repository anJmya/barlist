import Foundation
import SwiftData
import Testing
@testable import BarlistKit

/// Dates in a fixed calendar: Gregorian, Russian, Moscow, so the tests do not depend on the Mac.
enum DueCalendar {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "ru_RU")
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow")!
        return calendar
    }()

    static func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    /// 4 December 2026, 15:00: the day the stories were written.
    static let today = day(2026, 12, 4, hour: 15)
}

@Suite("S-060 Due date parser")
struct DueDateParserTests {
    private func parse(_ text: String, today: Date = DueCalendar.today) -> DueDateParser.Result? {
        DueDateParser.parse(text, today: today, calendar: DueCalendar.calendar)
    }

    private let december20 = DueCalendar.day(2026, 12, 20)

    @Test("Every explicit form is a date", arguments: [
        "Позвонить 20 декабря", "Позвонить 20 дек", "Позвонить 20 дек.", "Позвонить 20 ДЕКАБРЯ",
        "Позвонить 20.12", "Позвонить 20.12.2026", "Позвонить 20.12.26", "Позвонить 20 декабря 2026",
    ])
    func forms(text: String) {
        #expect(parse(text) == .init(title: "Позвонить", dueDate: december20))
    }

    @Test("Every month, full and short")
    func months() {
        let names = [(1, "января", "янв"), (2, "февраля", "фев"), (3, "марта", "мар"), (4, "апреля", "апр"),
                     (5, "мая", "мая"), (6, "июня", "июн"), (7, "июля", "июл"), (8, "августа", "авг"),
                     (9, "сентября", "сен"), (10, "октября", "окт"), (11, "ноября", "ноя"), (12, "декабря", "дек")]
        for (month, full, short) in names {
            let year = month == 12 ? 2026 : 2027
            #expect(parse("Дело 10 \(full)")?.dueDate == DueCalendar.day(year, month, 10), "\(full)")
            #expect(parse("Дело 10 \(short).")?.dueDate == DueCalendar.day(year, month, 10), "\(short)")
        }
        #expect(parse("Дело 5 сент")?.dueDate == DueCalendar.day(2027, 9, 5))
        #expect(parse("Дело 5 нояб.")?.dueDate == DueCalendar.day(2027, 11, 5))
    }

    @Test("Without a year: the nearest such day from today on")
    func defaultYear() {
        #expect(parse("Отчёт 21 января")?.dueDate == DueCalendar.day(2027, 1, 21))
        #expect(parse("Отчёт 4 декабря")?.dueDate == DueCalendar.day(2026, 12, 4), "today counts")
        #expect(parse("Отчёт 3 декабря")?.dueDate == DueCalendar.day(2027, 12, 3), "yesterday is next year")
        #expect(parse("Отчёт 31.12")?.dueDate == DueCalendar.day(2026, 12, 31))
        // A year given is kept, even in the past.
        #expect(parse("Отчёт 1.03.2025")?.dueDate == DueCalendar.day(2025, 3, 1))
        #expect(parse("Отчёт 20 дек 2027")?.dueDate == DueCalendar.day(2027, 12, 20))
    }

    @Test("Impossible dates stay text", arguments: ["Сдать 31.02", "Сдать 30 февраля", "Сдать 32.01", "Сдать 10.13", "Сдать 0.12", "Сдать 29.02.2027"])
    func impossible(text: String) {
        #expect(parse(text) == nil)
    }

    @Test("29 February: the next leap year it exists in, without a year")
    func leapDay() {
        // 2027 has no 29 February: it is not recognized.
        #expect(parse("Сдать 29.02") == nil)
        #expect(parse("Сдать 29.02", today: DueCalendar.day(2028, 1, 10))?.dueDate == DueCalendar.day(2028, 2, 29))
        #expect(parse("Сдать 29.02.2028")?.dueDate == DueCalendar.day(2028, 2, 29))
    }

    @Test("A date at the start leaves with its mark; the title starts with a capital")
    func atStart() {
        #expect(parse("20 декабря созвониться с директором Симплекс +79264265555")
                == .init(title: "Созвониться с директором Симплекс +79264265555", dueDate: december20))
        #expect(parse("20.12 - позвонить")?.title == "Позвонить")
        #expect(parse("20.12: позвонить")?.title == "Позвонить")
        #expect(parse("20 дек. купить ёлку")?.title == "Купить ёлку")
    }

    @Test("A date in the middle or at the end leaves with the spaces and the mark before it")
    func middleAndEnd() {
        #expect(parse("Созвониться 20 декабря с директором")?.title == "Созвониться с директором")
        #expect(parse("Позвонить, 20 декабря")?.title == "Позвонить")
        #expect(parse("Созвониться с директором - 20.12")?.title == "Созвониться с директором")
        #expect(parse("Созвониться 20.12, обсудить договор")?.title == "Созвониться, обсудить договор")
        #expect(parse("Позвонить   20 дек   Анне")?.title == "Позвонить Анне")
        #expect(parse("Сдать отчёт до 20 декабря.")?.title == "Сдать отчёт до.")
    }

    @Test("The first explicit date counts; a later one stays text")
    func first() {
        #expect(parse("Купить билеты 20.12 на 25 декабря") == .init(title: "Купить билеты на 25 декабря", dueDate: december20))
        #expect(parse("Сдать 31.02 или 20.12")?.dueDate == december20, "an impossible one is skipped")
    }

    @Test("A task that is only a date is not recognized", arguments: ["20 декабря", "20.12", " 20 дек. ", "- 20.12 -", "20.12.2026"])
    func onlyDate(text: String) {
        #expect(parse(text) == nil)
    }

    @Test("Relative words, weekdays and times stay text", arguments: [
        "Позвонить завтра", "Позвонить сегодня", "Встреча в понедельник", "Созвон в 15:00", "Созвон в 15.30 завтра",
    ])
    func relative(text: String) {
        #expect(parse(text) == nil)
    }

    @Test("Phones, counts and versions are not dates", arguments: [
        "Позвонить +79264265555", "Позвонить 8 (926) 426-55-55", "Позвонить +7 926 426 55 55",
        "Купить 3 шт", "Обновить до v2.1", "Обновить до 2.1", "Сумма 12,50", "Цена 1.250.000", "IP 10.12.1.1",
        "Купить 3 марки", "Версия 1.12.3", "Счёт 20.12.2026.1",
    ])
    func notDates(text: String) {
        #expect(parse(text) == nil, "\(text)")
    }
}

@MainActor
@Suite("S-060 Due date in the store")
struct DueDateStoreTests {
    private func store() throws -> (ModelContainer, TaskStore) {
        let container = try BarlistSchema.container()
        let store = TaskStore(context: container.mainContext, now: { DueCalendar.today })
        store.calendar = DueCalendar.calendar
        return (container, store)
    }

    private let december20 = DueCalendar.day(2026, 12, 20)

    @Test("Adding with a date: the title without it, the due date set; undo and redo take both")
    func add() throws {
        let (container, store) = try store()
        let task = try #require(store.add("20 декабря созвониться с директором Симплекс +79264265555"))
        let uid = task.uid
        #expect(task.title == "Созвониться с директором Симплекс +79264265555")
        #expect(task.dueDate == december20)
        let event = try container.mainContext.fetch(FetchDescriptor<TaskEvent>()).first
        #expect(event?.taskTitle == "Созвониться с директором Симплекс +79264265555")
        store.undo()
        #expect(store.task(uid) == nil)
        store.redo()
        #expect(store.task(uid)?.dueDate == december20)
        #expect(store.task(uid)?.title == "Созвониться с директором Симплекс +79264265555")
    }

    @Test("Without a date the task is plain text")
    func plain() throws {
        let (container, store) = try store()
        defer { withExtendedLifetime(container) {} }
        let task = try #require(store.add("Позвонить завтра"))
        #expect(task.title == "Позвонить завтра")
        #expect(task.dueDate == nil)
        #expect(store.add("20 декабря")?.title == "20 декабря")
    }

    @Test("Renaming with a new date sets it; without a date the due date stays; undo restores both")
    func rename() throws {
        let (container, store) = try store()
        let uid = try #require(store.add("Позвонить 20.12")).uid
        #expect(store.rename(uid, to: "Позвонить Анне 25 декабря"))
        #expect(store.task(uid)?.title == "Позвонить Анне")
        #expect(store.task(uid)?.dueDate == DueCalendar.day(2026, 12, 25))
        #expect(store.undoManager.undoActionName == TaskStore.ActionName.rename)
        #expect(store.rename(uid, to: "Позвонить Анне вечером"))
        #expect(store.task(uid)?.dueDate == DueCalendar.day(2026, 12, 25), "no date: the due date stays")
        store.undo()
        store.undo()
        #expect(store.task(uid)?.title == "Позвонить")
        #expect(store.task(uid)?.dueDate == december20)
        store.redo()
        #expect(store.task(uid)?.title == "Позвонить Анне")
        #expect(store.task(uid)?.dueDate == DueCalendar.day(2026, 12, 25))
        let renamed = try container.mainContext.fetch(FetchDescriptor<TaskEvent>()).filter { $0.kind == .renamed }
        #expect(renamed.map(\.taskTitle) == ["Позвонить Анне"])
    }

    @Test("Renaming to the same title with a new date changes only the date, with no History line")
    func renameDateOnly() throws {
        let (container, store) = try store()
        let uid = try #require(store.add("Позвонить 20.12")).uid
        #expect(store.rename(uid, to: "Позвонить 21.12"))
        #expect(store.task(uid)?.title == "Позвонить")
        #expect(store.task(uid)?.dueDate == DueCalendar.day(2026, 12, 21))
        #expect(try container.mainContext.fetch(FetchDescriptor<TaskEvent>()).filter { $0.kind == .renamed }.isEmpty)
        store.undo()
        #expect(store.task(uid)?.dueDate == december20)
    }

    @Test("«Убрать срок» is one undo step, «Отменить изменение срока»")
    func clear() throws {
        let (container, store) = try store()
        defer { withExtendedLifetime(container) {} }
        let uid = try #require(store.add("Позвонить 20.12")).uid
        store.clearDueDate(uid)
        #expect(store.task(uid)?.dueDate == nil)
        #expect(store.undoManager.undoMenuItemTitle == "Отменить изменение срока")
        store.undo()
        #expect(store.task(uid)?.dueDate == december20)
        #expect(store.task(uid)?.title == "Позвонить")
        store.redo()
        #expect(store.task(uid)?.dueDate == nil)
        // Nothing to clear: no undo step.
        store.undo()
        store.clearDueDate(uid)
        store.clearDueDate(uid)
        store.undo()
        #expect(store.task(uid)?.dueDate == december20)
    }

    @Test("The due date does not change the order")
    func order() throws {
        let (container, store) = try store()
        defer { withExtendedLifetime(container) {} }
        store.add("Позже 25.12")
        store.add("Раньше 5.12")
        #expect(store.openTasks().map(\.title) == ["Раньше", "Позже"])
    }
}

@Suite("S-061 Due date in the row")
struct DueLabelTests {
    private func label(_ due: Date, today: Date = DueCalendar.today) -> DueLabel {
        DueLabel(due: due, today: today, calendar: DueCalendar.calendar)
    }

    @Test("Today: «Сегодня», at any hour of the day")
    func today() {
        let shown = label(DueCalendar.day(2026, 12, 4))
        #expect(shown.state == .today)
        #expect(shown.text == "Сегодня")
        #expect(shown.help == "Срок: 4 декабря 2026")
        #expect(shown.accessibility == "срок сегодня")
        #expect(shown.inSentence == "срок сегодня")
        #expect(label(DueCalendar.day(2026, 12, 4), today: DueCalendar.day(2026, 12, 4, hour: 23)).state == .today)
    }

    @Test("Later this year: «20 дек»")
    func thisYear() {
        let shown = label(DueCalendar.day(2026, 12, 20))
        #expect(shown.state == .future)
        #expect(shown.text == "20 дек")
        #expect(shown.help == "Срок: 20 декабря 2026")
        #expect(shown.accessibility == "срок 20 декабря")
        #expect(shown.inSentence == "срок 20 дек")
    }

    @Test("Another year: «20 дек 2027»")
    func otherYear() {
        let shown = label(DueCalendar.day(2027, 1, 15))
        #expect(shown.state == .future)
        #expect(shown.text == "15 янв 2027")
        #expect(shown.accessibility == "срок 15 января 2027")
        #expect(label(DueCalendar.day(2025, 5, 3)).text == "3 мая 2025")
    }

    @Test("Past: overdue, from yesterday on")
    func overdue() {
        let shown = label(DueCalendar.day(2026, 12, 3))
        #expect(shown.state == .overdue)
        #expect(shown.text == "3 дек")
        #expect(shown.accessibility == "просрочено, срок 3 декабря")
        #expect(shown.spoken == "срок 3 декабря")
        #expect(label(DueCalendar.day(2025, 12, 20)).state == .overdue)
    }

    @Test("A new day changes the state: future, then today, then overdue")
    func dayChange() {
        let due = DueCalendar.day(2026, 12, 5)
        #expect(label(due).state == .future)
        #expect(label(due, today: DueCalendar.day(2026, 12, 5, hour: 0)).state == .today)
        #expect(label(due, today: DueCalendar.day(2026, 12, 6, hour: 0)).state == .overdue)
        #expect(label(due, today: DueCalendar.day(2027, 1, 2)).text == "5 дек 2026")
    }
}

@MainActor
@Suite("S-061 Due date in History")
struct DueDateHistoryTests {
    @Test("A History line carries the task's due date")
    func historyLine() throws {
        let container = try BarlistSchema.container()
        let store = TaskStore(context: container.mainContext, now: { DueCalendar.today })
        store.calendar = DueCalendar.calendar
        let due = try #require(store.add("Позвонить 20.12"))
        let plain = try #require(store.add("Купить хлеб"))
        store.setCompleted(due.uid, true)
        store.delete(plain.uid)
        let lines = store.history()
        #expect(lines.first { $0.taskUID == due.uid }?.dueDate == DueCalendar.day(2026, 12, 20))
        #expect(lines.first { $0.taskUID == plain.uid }.map { $0.dueDate == nil } == true)
        #expect(lines.first { $0.taskUID == due.uid }?.title == "Позвонить")
    }
}

@Suite("S-062 Phone numbers in a title")
struct PhoneNumberTests {
    @Test("Common Russian forms are found as typed", arguments: [
        ("Позвонить +79264265555", "+79264265555"),
        ("Позвонить 8 (926) 426-55-55 завтра", "8 (926) 426-55-55"),
        ("Позвонить +7 926 426 55 55", "+7 926 426 55 55"),
    ])
    func found(text: String, number: String) {
        let matches = PhoneNumbers.find(in: text)
        #expect(matches.map(\.text) == [number])
        #expect(matches.first.map { (text as NSString).substring(with: $0.range) } == number)
    }

    @Test("Dates, counts and codes are not phone numbers", arguments: [
        "Встреча 20.12.2026", "Купить 3 шт", "Сдать 20.12", "Код 123456", "Счёт 2026", "IP 10.12.1.1", "Позвонить завтра",
    ])
    func notPhones(text: String) {
        #expect(PhoneNumbers.find(in: text).isEmpty, "\(text)")
    }

    @Test("Several numbers, left to right; ranges in UTF-16 after Cyrillic text")
    func several() {
        let text = "Созвониться с директором Симплекс - Дмитрием Владимировичем. +79264265555 или 8 916 123-45-67"
        let matches = PhoneNumbers.find(in: text)
        #expect(matches.map(\.text) == ["+79264265555", "8 916 123-45-67"])
        #expect(matches.map { (text as NSString).substring(with: $0.range) } == matches.map(\.text))
    }
}
