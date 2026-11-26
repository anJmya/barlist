import Foundation
import SwiftData
import Testing
@testable import BarlistKit

/// A store on an in-memory container with a clock the test moves.
@MainActor
private final class Clock {
    var now = Date(timeIntervalSince1970: 1_790_000_000)
    func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
}

@MainActor
private struct HistoryFixture {
    let container: ModelContainer
    let store: TaskStore
    let clock = Clock()

    init() throws {
        container = try BarlistSchema.container()
        let clock = clock
        store = TaskStore(context: container.mainContext, now: { clock.now })
    }

    var context: ModelContext { container.mainContext }
    var titles: [String] { store.history().map(\.title) }

    @discardableResult
    func add(_ title: String, to project: Project? = nil) throws -> TaskItem {
        clock.advance(60)
        return try #require(store.add(title, to: project))
    }

    func complete(_ task: TaskItem) {
        clock.advance(60)
        store.setCompleted(task.uid, true)
    }

    func delete(_ task: TaskItem) {
        clock.advance(60)
        store.delete(task.uid)
    }

    func project(_ title: String, in parent: Project? = nil) -> Project {
        let project = store.beginNewProject(in: parent?.uid)
        store.finishNewProject(project.uid, title: title)
        return project
    }
}

@MainActor
@Suite("S-020 Open History")
struct HistoryTests {
    @Test("Lines come from TaskEvent, newest first, done and deleted only")
    func newestFirst() throws {
        let f = try HistoryFixture()
        let a = try f.add("Первая")
        let b = try f.add("Вторая")
        let c = try f.add("Третья")
        try f.add("Открытая")
        f.complete(a)
        f.delete(b)
        f.complete(c)
        let lines = f.store.history()
        #expect(lines.map(\.title) == ["Третья", "Вторая", "Первая"])
        #expect(lines.map(\.kind) == [.completed, .deleted, .completed])
        #expect(lines.map(\.taskUID) == [c.uid, b.uid, a.uid])
        let events = try f.context.fetch(FetchDescriptor<TaskEvent>())
        #expect(Set(lines.map(\.id)).isSubset(of: Set(events.map(\.uid))))
    }

    @Test("A line keeps the project path and title it had, as text")
    func keepsPath() throws {
        let f = try HistoryFixture()
        let work = f.project("Работа")
        let site = f.project("Сайт", in: work)
        let task = try f.add("Обновить главную", to: site)
        f.complete(task)
        f.store.renameProject(work.uid, to: "Офис")
        let line = try #require(f.store.history().first)
        #expect(line.projectPath == "Работа / Сайт")
        #expect(History.shownPath(line.projectPath) == "Работа › Сайт")
        #expect(History.shownPath("") == "Входящие")
    }

    @Test("A task put back in work or undone leaves History")
    func onlyCurrentState() throws {
        let f = try HistoryFixture()
        let a = try f.add("Вернуть")
        let b = try f.add("Отменить")
        f.complete(a)
        f.clock.advance(60)
        f.store.setCompleted(a.uid, false)
        f.delete(b)
        f.store.undo()
        #expect(f.titles.isEmpty)
        // Done, back in work and done again: one line, the latest.
        f.complete(a)
        let date = f.clock.now
        f.store.setCompleted(a.uid, false)
        f.complete(a)
        #expect(f.store.history().count == 1)
        #expect(f.store.history().first?.date ?? date > date)
    }

    @Test("A done task that is then deleted shows once, as deleted")
    func doneThenDeleted() throws {
        let f = try HistoryFixture()
        let task = try f.add("Сделать и убрать")
        f.complete(task)
        f.delete(task)
        #expect(f.store.history().map(\.kind) == [.deleted])
    }

    @Test("Kept forever: years-old lines are still there")
    func keptForever() throws {
        let f = try HistoryFixture()
        let old = try f.add("Давняя")
        f.complete(old)
        f.clock.advance(3 * 365 * 86_400)
        let recent = try f.add("Свежая")
        f.delete(recent)
        #expect(f.titles == ["Свежая", "Давняя"])
    }

    @Test("Every task of a deleted project gets a line")
    func deletedProject() throws {
        let f = try HistoryFixture()
        let home = f.project("Дом")
        try f.add("Плитка", to: home)
        try f.add("Фильтр", to: home)
        f.clock.advance(60)
        f.store.deleteProject(home.uid)
        #expect(Set(f.titles) == ["Плитка", "Фильтр"])
        #expect(f.store.history().allSatisfy { $0.isDeleted && $0.projectPath == "Дом" })
    }

    @Test("Days: «Сегодня», «Вчера», then dates, newest first")
    func days() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow")!
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 26, hour: 15)))
        func line(_ title: String, _ hoursAgo: Double) -> HistoryEntry {
            HistoryEntry(id: UUID(), taskUID: UUID(), kind: .completed, title: title, projectPath: "",
                         date: now.addingTimeInterval(-hoursAgo * 3_600))
        }
        let lines = [line("Вчера утром", 30), line("Сейчас", 0), line("Утром", 6), line("Неделю назад", 24 * 7),
                     line("Прошлый год", 24 * 400)]
        let days = History.days(lines, now: now, calendar: calendar)
        #expect(days.map(\.title) == ["Сегодня", "Вчера", "19 ноября", "22 октября 2025"])
        #expect(days.first?.entries.map(\.title) == ["Сейчас", "Утром"])
        #expect(History.time(now, calendar: calendar) == "15:00")
    }
}

@MainActor
@Suite("S-021 Filter History")
struct HistoryFilterTests {
    @Test("«Удалённые» shows only deleted events of tasks deleted now")
    func deletedOnly() throws {
        let f = try HistoryFixture()
        let done = try f.add("Сделано")
        let gone = try f.add("Удалено")
        let back = try f.add("Было удалено")
        f.complete(done)
        f.delete(gone)
        f.delete(back)
        // Back in the tree some other way: its deleted event stays in the journal.
        back.deletedAt = nil
        let deleted = f.store.history(.deleted)
        #expect(deleted.map(\.taskUID) == [gone.uid])
        #expect(deleted.allSatisfy { $0.kind == .deleted })
        let events = try f.context.fetch(FetchDescriptor<TaskEvent>()).filter { $0.kind == .deleted }
        #expect(events.count == 2)
    }

    @Test("«Выполненные» shows only done tasks, «Все» both, newest first")
    func completedAndAll() throws {
        let f = try HistoryFixture()
        let a = try f.add("А")
        let b = try f.add("Б")
        let c = try f.add("В")
        f.complete(a)
        f.delete(b)
        f.complete(c)
        f.delete(c)
        #expect(f.store.history(.completed).map(\.title) == ["А"])
        #expect(f.store.history(.all).map(\.title) == ["В", "Б", "А"])
        #expect(f.store.history(.deleted).map(\.title) == ["В", "Б"])
        #expect(HistoryFilter.allCases.map(\.title) == ["Все", "Выполненные", "Удалённые"])
    }
}

@MainActor
@Suite("S-022 Restore from History")
struct RestoreTests {
    @Test("Restore clears completedAt and deletedAt and writes restored")
    func restores() throws {
        let f = try HistoryFixture()
        let done = try f.add("Сделано")
        let gone = try f.add("Удалено")
        try f.add("Открытая")
        f.complete(done)
        f.complete(gone)
        f.delete(gone)
        #expect(f.store.openTasks().map(\.title) == ["Открытая"])
        #expect(f.store.restore(done.uid))
        #expect(f.store.restore(gone.uid))
        #expect(done.completedAt == nil && done.deletedAt == nil)
        #expect(gone.completedAt == nil && gone.deletedAt == nil)
        let restored = try f.context.fetch(FetchDescriptor<TaskEvent>()).filter { $0.kind == .restored }
        #expect(Set(restored.compactMap(\.taskUID)) == [done.uid, gone.uid])
        #expect(f.titles.isEmpty)
        // Back at their old places, by sortIndex: each new task went on top.
        #expect(f.store.openTasks().map(\.title) == ["Открытая", "Удалено", "Сделано"])
        #expect(f.store.undoManager.undoMenuItemTitle == "Отменить восстановление")
    }

    @Test("An open task cannot be restored")
    func openTask() throws {
        let f = try HistoryFixture()
        let task = try f.add("Открытая")
        #expect(!f.store.canRestore(task.uid))
        #expect(!f.store.restore(task.uid))
    }

    @Test("A deleted project comes back with its chain of parents; its other tasks stay deleted")
    func restoresChain() throws {
        let f = try HistoryFixture()
        let work = f.project("Работа")
        let site = f.project("Сайт", in: work)
        let design = f.project("Дизайн", in: site)
        let other = f.project("Найм", in: work)
        let task = try f.add("Шрифт", to: design)
        let sibling = try f.add("Иконки", to: design)
        f.clock.advance(60)
        f.store.deleteProject(work.uid)
        f.store.setExpanded([work.uid, site.uid, design.uid], false)
        #expect(f.store.restore(task.uid))
        #expect([work, site, design].allSatisfy { $0.deletedAt == nil && $0.isExpanded })
        #expect(other.deletedAt != nil)
        #expect(sibling.deletedAt != nil)
        let tree = f.store.tree()
        #expect(tree.contains(.task(task.uid)))
        #expect(tree.children(of: .project(design.uid)) == [.task(task.uid)])
        #expect(tree.children(of: nil).contains(.project(work.uid)))
    }

    @Test("Undo puts the task and its projects back as they were, and removes the restored event")
    func undo() throws {
        let f = try HistoryFixture()
        let home = f.project("Дом")
        let task = try f.add("Плитка", to: home)
        f.clock.advance(60)
        f.store.deleteProject(home.uid)
        let deletedAt = home.deletedAt
        f.store.restore(task.uid)
        f.store.undo()
        #expect(task.deletedAt == deletedAt && home.deletedAt == deletedAt)
        #expect(try f.context.fetch(FetchDescriptor<TaskEvent>()).filter { $0.kind == .restored }.isEmpty)
        #expect(f.titles == ["Плитка"])
        f.store.redo()
        #expect(task.deletedAt == nil && home.deletedAt == nil)
        #expect(f.store.lastUndoneTask == task.uid)
    }

    @Test("A task whose project was erased for good goes to «Входящие»")
    func projectGone() throws {
        let f = try HistoryFixture()
        let trip = f.project("Поездка")
        let task = try f.add("Билеты", to: trip)
        f.complete(task)
        f.clock.advance(60)
        f.store.deleteProject(trip.uid)
        // What «Очистить Историю…» does to a done task in an erased project.
        task.project = nil
        f.context.delete(trip)
        try f.context.save()
        #expect(f.store.restore(task.uid))
        #expect(task.project == nil && task.isOpen)
        #expect(f.store.openTasks().map(\.uid) == [task.uid])
        let event = try f.context.fetch(FetchDescriptor<TaskEvent>()).first { $0.kind == .restored }
        #expect(event?.projectPath == "")
    }
}

@MainActor
@Suite("S-023 Search History")
struct HistorySearchTests {
    private func line(_ title: String, _ path: String = "") -> HistoryEntry {
        HistoryEntry(id: UUID(), taskUID: UUID(), kind: .completed, title: title, projectPath: path, date: .now)
    }

    @Test("Case- and diacritic-insensitive, in the title",
          arguments: ["ёлку", "ЕЛКУ", "Елку", "ёЛк", "cafe", "CAFÉ"])
    func folds(query: String) {
        let lines = [line("Купить ёлку и украсить"), line("Зайти в Café")]
        #expect(lines.contains { History.matches($0, query: query) })
    }

    @Test("Searches the project path too, written either way")
    func path() {
        let entry = line("Обновить главную", "Работа / Сайт")
        #expect(History.matches(entry, query: "сайт"))
        #expect(History.matches(entry, query: "работа › сайт"))
        #expect(History.matches(entry, query: "работа / сайт"))
        #expect(History.matches(entry, query: "главную работа"))
        #expect(History.matches(line("Позвонить"), query: "входящие"))
        #expect(!History.matches(entry, query: "дом"))
    }

    @Test("A blank query matches everything")
    func blank() {
        #expect(History.matches(line("Что угодно"), query: "  "))
    }

    @Test("The store applies the filter and the search together")
    func store() throws {
        let f = try HistoryFixture()
        let work = f.project("Работа")
        let a = try f.add("Отчёт", to: work)
        let b = try f.add("Отчет для дома")
        let c = try f.add("Счёт")
        f.complete(a)
        f.delete(b)
        f.complete(c)
        #expect(f.store.history(.all, matching: "ОТЧЕТ").map(\.title) == ["Отчет для дома", "Отчёт"])
        #expect(f.store.history(.completed, matching: "отчет").map(\.title) == ["Отчёт"])
        #expect(f.store.history(.all, matching: "работа").map(\.title) == ["Отчёт"])
        #expect(f.store.history(.all, matching: "отпуск").isEmpty)
    }
}

@MainActor
@Suite("S-024 Clear History")
struct ClearHistoryTests {
    @Test("Erases deleted tasks and their events; done ones stay")
    func deletedOnly() throws {
        let f = try HistoryFixture()
        let done = try f.add("Сделано")
        let gone = try f.add("Удалено")
        let open = try f.add("Открытая")
        f.complete(done)
        f.complete(gone)
        f.delete(gone)
        #expect(f.store.clearHistoryCounts() == (deleted: 1, completed: 1))
        let goneUID = gone.uid
        #expect(f.store.clearHistory(includingCompleted: false) == 1)
        #expect(f.store.task(goneUID) == nil)
        let events = try f.context.fetch(FetchDescriptor<TaskEvent>())
        #expect(!events.contains { $0.taskUID == goneUID })
        #expect(events.contains { $0.taskUID == done.uid && $0.kind == .completed })
        #expect(f.titles == ["Сделано"])
        #expect(f.store.openTasks().map(\.uid) == [open.uid])
        #expect(f.store.clearHistoryCounts() == (deleted: 0, completed: 1))
    }

    @Test("«и выполненные» erases done tasks too")
    func withCompleted() throws {
        let f = try HistoryFixture()
        let done = try f.add("Сделано")
        let gone = try f.add("Удалено")
        try f.add("Открытая")
        f.complete(done)
        f.delete(gone)
        #expect(f.store.clearHistory(includingCompleted: true) == 2)
        #expect(f.titles.isEmpty)
        #expect(try f.context.fetch(FetchDescriptor<TaskItem>()).map(\.title) == ["Открытая"])
        #expect(try f.context.fetch(FetchDescriptor<TaskEvent>()).allSatisfy { $0.taskTitle == "Открытая" })
    }

    @Test("Deleted projects go; a done task inside stays, in «Входящие», and restores there")
    func deletedProjects() throws {
        let f = try HistoryFixture()
        let work = f.project("Работа")
        let site = f.project("Сайт", in: work)
        let keep = f.project("Дом")
        let done = try f.add("Сдать макет", to: site)
        try f.add("Обновить главную", to: site)
        try f.add("Плитка", to: keep)
        f.complete(done)
        f.clock.advance(60)
        f.store.deleteProject(work.uid)
        f.store.clearHistory(includingCompleted: false)
        let projects = try f.context.fetch(FetchDescriptor<Project>())
        #expect(projects.map(\.title) == ["Дом"])
        #expect(done.project == nil && done.completedAt != nil)
        #expect(f.store.history().first?.projectPath == "Работа / Сайт")
        #expect(try f.context.fetch(FetchDescriptor<TaskItem>()).count == 2)
        #expect(f.store.restore(done.uid))
        #expect(f.store.openTasks().map(\.uid) == [done.uid])
    }

    @Test("It cannot be undone: the undo stack is emptied")
    func notUndoable() throws {
        let f = try HistoryFixture()
        let gone = try f.add("Удалено")
        f.delete(gone)
        #expect(f.store.undoManager.canUndo)
        f.store.clearHistory(includingCompleted: false)
        #expect(!f.store.undoManager.canUndo && !f.store.undoManager.canRedo)
    }
}
