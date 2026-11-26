import Foundation
import SwiftData
import Testing
@testable import BarlistKit

@MainActor
private struct EditFixture {
    let container: ModelContainer
    let store: TaskStore

    init(url: URL? = nil) throws {
        container = try BarlistSchema.container(url: url)
        store = TaskStore(context: container.mainContext)
    }

    var context: ModelContext { container.mainContext }

    @discardableResult
    func project(_ title: String, in parent: Project? = nil) throws -> Project {
        let project = store.beginNewProject(in: parent?.uid)
        #expect(store.finishNewProject(project.uid, title: title))
        return project
    }

    func events(_ kind: TaskEventKind) throws -> [TaskEvent] {
        try context.fetch(FetchDescriptor<TaskEvent>()).filter { $0.kind == kind }
    }

    func titles(_ item: TreeItem?) -> [String] {
        let tree = store.tree()
        return tree.children(of: item).map { child in
            switch child {
            case .inbox: "Входящие"
            case .project(let uid): tree.project(uid)?.title ?? "?"
            case .task(let uid): tree.task(uid)?.title ?? "?"
            }
        }
    }
}

@MainActor
@Suite("S-015 Rename a project")
struct ProjectRenameTests {
    @Test("A new name is saved and is one undo step; an empty name is not saved")
    func rename() throws {
        let f = try EditFixture()
        let work = try f.project("Работа")
        #expect(!f.store.renameProject(work.uid, to: "   "))
        #expect(!f.store.renameProject(work.uid, to: ""))
        #expect(work.title == "Работа")
        #expect(f.store.undoManager.undoMenuItemTitle == "Отменить добавление проекта")
        #expect(f.store.renameProject(work.uid, to: " Офис "))
        #expect(work.title == "Офис")
        #expect(!f.context.hasChanges)
        #expect(f.store.undoManager.undoMenuItemTitle == "Отменить переименование")
        f.store.undo()
        #expect(work.title == "Работа")
        #expect(f.store.lastUndone == .project(work.uid))
        f.store.redo()
        #expect(work.title == "Офис")
        // The same name again is not a change and not an undo step.
        #expect(f.store.renameProject(work.uid, to: "Офис"))
        #expect(f.store.undoManager.undoMenuItemTitle == "Отменить переименование")
    }
}

@MainActor
@Suite("S-016 Delete a project")
struct ProjectDeleteTests {
    @Test("deletedAt on the project, its subprojects and open tasks; a deleted event per task; undo brings all back")
    func subtree() throws {
        let f = try EditFixture()
        let work = try f.project("Работа")
        let site = try f.project("Сайт", in: work)
        let design = try f.project("Дизайн", in: site)
        let home = try f.project("Дом")
        let report = try #require(f.store.add("Отчёт", to: work))
        let page = try #require(f.store.add("Главная", to: site))
        let font = try #require(f.store.add("Шрифт", to: design))
        let done = try #require(f.store.add("Счёт", to: work))
        f.store.setCompleted(done.uid, true)
        let away = try #require(f.store.add("Полка", to: home))
        let before = f.store.tree().visibleRows { _ in true }

        f.store.deleteProject(work.uid)
        #expect([work, site, design].allSatisfy { $0.deletedAt != nil })
        #expect([report, page, font].allSatisfy { $0.deletedAt != nil })
        #expect(done.deletedAt == nil && done.completedAt != nil)
        #expect(home.deletedAt == nil && away.deletedAt == nil)
        let deleted = try f.events(.deleted)
        #expect(Set(deleted.compactMap(\.taskUID)) == [report.uid, page.uid, font.uid] && deleted.count == 3)
        #expect(deleted.first { $0.taskUID == font.uid }?.projectPath == "Работа / Сайт / Дизайн")
        #expect(f.titles(nil) == ["Входящие", "Дом"])
        // Soft: every row is still in the store.
        #expect(try f.context.fetchCount(FetchDescriptor<Project>()) == 4)
        #expect(!f.context.hasChanges)
        #expect(f.store.undoManager.undoMenuItemTitle == "Отменить удаление проекта")

        f.store.undo()
        #expect([work, site, design].allSatisfy { $0.deletedAt == nil })
        #expect([report, page, font].allSatisfy { $0.deletedAt == nil })
        #expect(try f.events(.deleted).isEmpty)
        #expect(f.store.tree().visibleRows { _ in true } == before)
        #expect(f.store.lastUndone == .project(work.uid))

        f.store.redo()
        let redone = try f.events(.deleted).count
        #expect(work.deletedAt != nil && font.deletedAt != nil && redone == 3)
    }

    @Test("A task deleted before keeps its own deletion after the project comes back")
    func earlierDeletion() throws {
        let f = try EditFixture()
        let work = try f.project("Работа")
        let gone = try #require(f.store.add("Старое", to: work))
        f.store.delete(gone.uid)
        f.store.deleteProject(work.uid)
        f.store.undo()
        #expect(gone.deletedAt != nil && work.deletedAt == nil)
        #expect(try f.events(.deleted).count == 1)
    }
}

@MainActor
@Suite("S-017 Move one level in or out")
struct MoveLevelTests {
    @Test("⌘] on a task under a project moves it into that project, at the bottom")
    func taskIntoProject() throws {
        let f = try EditFixture()
        let work = try f.project("Работа")
        let site = try f.project("Сайт", in: work)
        let old = try #require(f.store.add("Старая", to: site))
        let task = try #require(f.store.add("Задача", to: work))
        f.store.setExpanded([site.uid], false)
        #expect(f.store.canMove(.task(task.uid), .intoProjectAbove))
        #expect(f.store.move(.task(task.uid), .intoProjectAbove))
        #expect(task.project?.uid == site.uid)
        #expect(f.titles(.project(site.uid)) == ["Старая", "Задача"])
        #expect(site.isExpanded, "the project opens so the task stays on screen")
        #expect(f.store.undoManager.undoMenuItemTitle == "Отменить перемещение")
        f.store.undo()
        #expect(task.project?.uid == work.uid && f.store.lastUndone == .task(task.uid))
        f.store.redo()
        #expect(task.project?.uid == site.uid)
        _ = old
    }

    @Test("⌘] on a project makes it a subproject of the project above")
    func projectIntoProjectAbove() throws {
        let f = try EditFixture()
        let home = try f.project("Дом")
        let work = try f.project("Работа")  // on top, above Дом
        try f.project("Найм", in: home)
        #expect(f.titles(nil) == ["Входящие", "Работа", "Дом"])
        #expect(!f.store.canMove(.project(work.uid), .intoProjectAbove), "only «Входящие» is above it")
        #expect(f.store.move(.project(home.uid), .intoProjectAbove))
        #expect(home.parent?.uid == work.uid)
        #expect(f.titles(nil) == ["Входящие", "Работа"])
        #expect(f.titles(.project(work.uid)) == ["Дом"])
    }

    @Test("⌘[ moves a project to its parent's level, right after the parent")
    func projectOut() throws {
        let f = try EditFixture()
        let home = try f.project("Дом")
        let work = try f.project("Работа")
        let site = try f.project("Сайт", in: work)
        #expect(f.titles(nil) == ["Входящие", "Работа", "Дом"])
        #expect(f.store.move(.project(site.uid), .outOfProject))
        #expect(site.parent == nil)
        #expect(f.titles(nil) == ["Входящие", "Работа", "Сайт", "Дом"])
        #expect(!f.store.canMove(.project(home.uid), .outOfProject), "already at the top level")
        f.store.undo()
        #expect(site.parent?.uid == work.uid && f.titles(nil) == ["Входящие", "Работа", "Дом"])
    }

    @Test("⌘[ moves a task to the top of the grandparent's tasks, or to «Входящие»")
    func taskOut() throws {
        let f = try EditFixture()
        let work = try f.project("Работа")
        let site = try f.project("Сайт", in: work)
        f.store.add("Отчёт", to: work)
        let task = try #require(f.store.add("Главная", to: site))
        #expect(f.store.move(.task(task.uid), .outOfProject))
        #expect(task.project?.uid == work.uid)
        #expect(f.titles(.project(work.uid)) == ["Сайт", "Главная", "Отчёт"])
        #expect(f.store.move(.task(task.uid), .outOfProject))
        #expect(task.project == nil && f.titles(.inbox).first == "Главная")
        #expect(!f.store.canMove(.task(task.uid), .outOfProject))
        #expect(!f.store.canMove(.task(task.uid), .intoProjectAbove), "nothing above it in «Входящие» can hold it")
    }

    @Test("A project cannot move into itself or its own descendant")
    func noCycles() throws {
        let f = try EditFixture()
        let work = try f.project("Работа")
        let site = try f.project("Сайт", in: work)
        let design = try f.project("Дизайн", in: site)
        #expect(!f.store.move(.project(work.uid), into: design.uid, at: 0))
        #expect(!f.store.move(.project(work.uid), into: site.uid, at: 0))
        #expect(!f.store.move(.project(work.uid), into: work.uid, at: 0))
        #expect(work.parent == nil && site.parent?.uid == work.uid)
        #expect(!f.store.undoManager.canUndo || f.store.undoManager.undoMenuItemTitle != "Отменить перемещение")
        // Sideways and out are fine.
        #expect(f.store.move(.project(design.uid), into: work.uid, at: 0))
        #expect(f.titles(.project(work.uid)) == ["Дизайн", "Сайт"])
    }
}

@MainActor
@Suite("S-018 Reorder among siblings", .serialized)
struct ReorderTests {
    @Test("⌘↑ / ⌘↓ swap sortIndex with the neighbor, and the order survives a relaunch")
    func swapAndPersist() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "BarlistTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "Barlist.store")
        do {
            let f = try EditFixture(url: url)
            let c = try #require(f.store.add("C"))
            let b = try #require(f.store.add("B"))
            let a = try #require(f.store.add("A"))
            #expect(f.titles(.inbox) == ["A", "B", "C"])
            let (ia, ib) = (a.sortIndex, b.sortIndex)
            #expect(!f.store.canMove(.task(a.uid), .up))
            #expect(f.store.move(.task(a.uid), .down))
            #expect(a.sortIndex == ib && b.sortIndex == ia)
            #expect(f.titles(.inbox) == ["B", "A", "C"])
            #expect(f.store.move(.task(c.uid), .up))
            #expect(f.titles(.inbox) == ["B", "C", "A"])
            #expect(!f.store.canMove(.task(a.uid), .down))
            #expect(f.store.undoManager.undoMenuItemTitle == "Отменить перемещение")
            f.store.undo()
            #expect(f.titles(.inbox) == ["B", "A", "C"])
            f.store.redo()
            #expect(!f.context.hasChanges)
        }
        let f = try EditFixture(url: url)
        #expect(f.titles(.inbox) == ["B", "C", "A"])
    }

    @Test("Projects reorder among projects; subprojects stay before tasks")
    func projects() throws {
        let f = try EditFixture()
        let work = try f.project("Работа")
        let b = try f.project("B", in: work)
        try f.project("A", in: work)
        let task = try #require(f.store.add("Задача", to: work))
        #expect(f.titles(.project(work.uid)) == ["A", "B", "Задача"])
        #expect(!f.store.canMove(.task(task.uid), .up), "a task never goes above the subprojects")
        #expect(f.store.move(.project(b.uid), .up))
        #expect(f.titles(.project(work.uid)) == ["B", "A", "Задача"])
        #expect(!f.store.canMove(.project(b.uid), .up))
        #expect(!f.store.canMove(.inbox, .down))
    }

    @Test("Equal sortIndex values are numbered again, so the move still happens")
    func ties() throws {
        let f = try EditFixture()
        let tasks = (0..<3).map { index -> TaskItem in
            let task = TaskItem(title: "T\(index)", sortIndex: 0, createdAt: Date(timeIntervalSince1970: Double(index)))
            f.context.insert(task)
            return task
        }
        try f.context.save()
        // Ties: newest first, so T2, T1, T0.
        #expect(f.titles(.inbox) == ["T2", "T1", "T0"])
        #expect(f.store.move(.task(tasks[2].uid), .down))
        #expect(f.titles(.inbox) == ["T1", "T2", "T0"])
        f.store.undo()
        #expect(f.titles(.inbox) == ["T2", "T1", "T0"])
    }
}
