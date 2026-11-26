import Foundation
import SwiftData
import Testing
@testable import BarlistKit

/// A store on an in-memory container with a fixed clock.
@MainActor
private struct Fixture {
    let container: ModelContainer
    let store: TaskStore
    static let now = Date(timeIntervalSince1970: 1_790_000_000)

    init() throws {
        container = try BarlistSchema.container()
        store = TaskStore(context: container.mainContext, now: { Fixture.now })
    }

    var context: ModelContext { container.mainContext }
    var inbox: [String] { store.openTasks().map(\.title) }

    func events(_ kind: TaskEventKind? = nil) throws -> [TaskEvent] {
        let all = try context.fetch(FetchDescriptor<TaskEvent>(sortBy: [SortDescriptor(\.date)]))
        return kind.map { kind in all.filter { $0.kind == kind } } ?? all
    }
}

@MainActor
@Suite("S-003 Add a task")
struct AddTests {
    @Test("Empty or blank text adds nothing", arguments: ["", " ", "   ", "\t", "\n", " \t\n "])
    func blank(text: String) throws {
        let f = try Fixture()
        #expect(f.store.add(text) == nil)
        #expect(try f.context.fetchCount(FetchDescriptor<TaskItem>()) == 0)
        #expect(try f.events().isEmpty)
        #expect(!f.store.undoManager.canUndo)
    }

    @Test("A new task goes to the top of «Входящие», trimmed")
    func addsOnTop() throws {
        let f = try Fixture()
        f.store.add("Первая")
        f.store.add("  Вторая  ")
        #expect(f.inbox == ["Вторая", "Первая"])
        #expect(f.store.openTasks().allSatisfy { $0.project == nil })
    }

    @Test("Adding writes a created event linked to the task")
    func writesCreated() throws {
        let f = try Fixture()
        let task = try #require(f.store.add("Позвонить Анне"))
        let events = try f.events()
        #expect(events.count == 1)
        #expect(events.first?.kind == .created)
        #expect(events.first?.taskUID == task.uid)
        #expect(events.first?.taskTitle == "Позвонить Анне")
        #expect(events.first?.projectPath == "")
        #expect(events.first?.date == Fixture.now)
    }

    @Test("A task added to a project lands there, on top")
    func addsToProject() throws {
        let f = try Fixture()
        let work = Project(title: "Работа")
        f.context.insert(work)
        f.store.add("Старая", to: work)
        f.store.add("Новая", to: work)
        #expect(f.store.openTasks(in: work).map(\.title) == ["Новая", "Старая"])
        #expect(f.inbox.isEmpty)
        #expect(try f.events().allSatisfy { $0.projectPath == "Работа" })
    }
}

@MainActor
@Suite("S-004 Complete a task")
struct CompleteTests {
    @Test("Completing sets completedAt and writes completed")
    func completes() throws {
        let f = try Fixture()
        let task = try #require(f.store.add("Задача"))
        f.store.setCompleted(task.uid, true)
        #expect(task.completedAt == Fixture.now)
        #expect(f.inbox.isEmpty)
        #expect(try f.events(.completed).map(\.taskUID) == [task.uid])
    }

    @Test("Back in work clears completedAt and writes uncompleted")
    func uncompletes() throws {
        let f = try Fixture()
        let task = try #require(f.store.add("Задача"))
        f.store.setCompleted(task.uid, true)
        f.store.setCompleted(task.uid, false)
        #expect(task.completedAt == nil)
        #expect(f.inbox == ["Задача"])
        #expect(try f.events(.uncompleted).map(\.taskUID) == [task.uid])
    }

    @Test("Completing a done task again writes nothing")
    func idempotent() throws {
        let f = try Fixture()
        let task = try #require(f.store.add("Задача"))
        f.store.setCompleted(task.uid, true)
        f.store.setCompleted(task.uid, true)
        #expect(try f.events(.completed).count == 1)
    }
}

@MainActor
@Suite("S-005 Rename a task")
struct RenameTests {
    @Test("Saving a new title writes renamed with the new title")
    func renames() throws {
        let f = try Fixture()
        let task = try #require(f.store.add("Старое"))
        #expect(f.store.rename(task.uid, to: " Новое "))
        #expect(task.title == "Новое")
        let renamed = try f.events(.renamed)
        #expect(renamed.map(\.taskTitle) == ["Новое"])
        #expect(renamed.first?.taskUID == task.uid)
    }

    @Test("An empty title is not saved", arguments: ["", "  ", "\n"])
    func emptyIsRefused(text: String) throws {
        let f = try Fixture()
        let task = try #require(f.store.add("Старое"))
        #expect(!f.store.rename(task.uid, to: text))
        #expect(task.title == "Старое")
        #expect(try f.events(.renamed).isEmpty)
    }

    @Test("The same title saves nothing and writes no event")
    func unchanged() throws {
        let f = try Fixture()
        let task = try #require(f.store.add("Старое"))
        #expect(f.store.rename(task.uid, to: "Старое"))
        #expect(try f.events(.renamed).isEmpty)
    }
}

@MainActor
@Suite("S-006 Delete a task")
struct DeleteTests {
    @Test("Delete is soft: deletedAt, a deleted event, and the row stays in the store")
    func softDelete() throws {
        let f = try Fixture()
        let task = try #require(f.store.add("Удалить меня"))
        f.store.delete(task.uid)
        #expect(task.deletedAt == Fixture.now)
        #expect(f.inbox.isEmpty)
        #expect(try f.context.fetchCount(FetchDescriptor<TaskItem>()) == 1)
        #expect(try f.events(.deleted).map(\.taskUID) == [task.uid])
    }
}

@MainActor
@Suite("S-007 Undo and redo")
struct UndoTests {
    @Test("Undo add removes the task and its event; redo brings both back with the same uid")
    func undoAdd() throws {
        let f = try Fixture()
        let uid = try #require(f.store.add("Задача")).uid
        #expect(f.store.undoManager.undoMenuItemTitle == "Отменить добавление задачи")
        f.store.undo()
        #expect(f.inbox.isEmpty)
        #expect(try f.context.fetchCount(FetchDescriptor<TaskItem>()) == 0)
        #expect(try f.events().isEmpty)
        #expect(f.store.undoManager.redoMenuItemTitle == "Повторить добавление задачи")
        f.store.redo()
        #expect(f.inbox == ["Задача"])
        #expect(f.store.task(uid) != nil)
        #expect(try f.events(.created).map(\.taskUID) == [uid])
        f.store.undo()
        #expect(f.inbox.isEmpty)
    }

    @Test("Undo complete puts the task back and removes the completed event")
    func undoComplete() throws {
        let f = try Fixture()
        let uid = try #require(f.store.add("Задача")).uid
        f.store.setCompleted(uid, true)
        #expect(f.store.undoManager.undoMenuItemTitle == "Отменить выполнение")
        f.store.undo()
        #expect(f.inbox == ["Задача"])
        #expect(try f.events(.completed).isEmpty)
        f.store.redo()
        #expect(f.inbox.isEmpty)
        #expect(try f.events(.completed).count == 1)
    }

    @Test("Undo rename restores the old title; redo the new one")
    func undoRename() throws {
        let f = try Fixture()
        let uid = try #require(f.store.add("Старое")).uid
        f.store.rename(uid, to: "Новое")
        #expect(f.store.undoManager.undoMenuItemTitle == "Отменить переименование")
        f.store.undo()
        #expect(f.inbox == ["Старое"])
        #expect(try f.events(.renamed).isEmpty)
        f.store.redo()
        #expect(f.inbox == ["Новое"])
    }

    @Test("Undo delete brings the task back at its old place")
    func undoDelete() throws {
        let f = try Fixture()
        f.store.add("Третья")
        let uid = try #require(f.store.add("Вторая")).uid
        f.store.add("Первая")
        f.store.delete(uid)
        #expect(f.store.undoManager.undoMenuItemTitle == "Отменить удаление")
        #expect(f.inbox == ["Первая", "Третья"])
        f.store.undo()
        #expect(f.inbox == ["Первая", "Вторая", "Третья"])
        #expect(try f.events(.deleted).isEmpty)
        f.store.redo()
        #expect(f.inbox == ["Первая", "Третья"])
    }

    @Test("Several actions undo one at a time, newest first, and redo in order")
    func stack() throws {
        let f = try Fixture()
        let uid = try #require(f.store.add("A")).uid
        f.store.rename(uid, to: "B")
        f.store.setCompleted(uid, true)
        f.store.undo()
        #expect(f.inbox == ["B"])
        f.store.undo()
        #expect(f.inbox == ["A"])
        f.store.undo()
        #expect(f.inbox.isEmpty)
        #expect(!f.store.undoManager.canUndo)
        #expect(f.store.undoManager.undoMenuItemTitle == "Отменить")
        f.store.redo()
        f.store.redo()
        f.store.redo()
        #expect(f.inbox.isEmpty)
        #expect(f.store.task(uid)?.title == "B")
        #expect(f.store.task(uid)?.completedAt != nil)
        #expect(f.store.undoManager.redoMenuItemTitle == "Повторить")
    }

    @Test("Undo reports the task it touched")
    func reportsTask() throws {
        let f = try Fixture()
        var touched: [UUID?] = []
        f.store.onChange = { touched.append($0) }
        let uid = try #require(f.store.add("A")).uid
        f.store.delete(uid)
        f.store.undo()
        #expect(touched == [uid, uid, uid])
        #expect(f.store.lastUndoneTask == uid)
    }

    @Test("Changes are saved, undo included")
    func saves() throws {
        let f = try Fixture()
        let uid = try #require(f.store.add("A")).uid
        f.store.delete(uid)
        f.store.undo()
        #expect(!f.context.hasChanges)
    }
}
