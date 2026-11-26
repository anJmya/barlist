import Foundation
import SwiftData
import Testing
@testable import BarlistKit

@MainActor
private struct TreeFixture {
    let container: ModelContainer
    let store: TaskStore

    init(url: URL? = nil) throws {
        container = try BarlistSchema.container(url: url)
        store = TaskStore(context: container.mainContext)
    }

    var context: ModelContext { container.mainContext }

    /// A named project, as people make one: begin, then type the name.
    @discardableResult
    func project(_ title: String, in parent: Project? = nil) throws -> Project {
        let project = store.beginNewProject(in: parent?.uid)
        #expect(store.finishNewProject(project.uid, title: title))
        return project
    }

    func titles(_ tree: TaskTree, _ item: TreeItem?) -> [String] {
        tree.children(of: item).map { child in
            switch child {
            case .inbox: "Входящие"
            case .project(let uid): tree.project(uid)?.title ?? "?"
            case .task(let uid): tree.task(uid)?.title ?? "?"
            }
        }
    }
}

@MainActor
@Suite("S-010 The project tree")
struct TreeTests {
    @Test("«Входящие» first, then projects; subprojects before tasks, each in order")
    func order() throws {
        let f = try TreeFixture()
        let work = try f.project("Работа")
        let home = try f.project("Дом")
        try f.project("Сайт", in: work)
        f.store.add("Отчёт", to: work)
        f.store.add("Позвонить")
        let tree = f.store.tree()
        // New projects go on top, as new tasks do.
        #expect(f.titles(tree, nil) == ["Входящие", "Дом", "Работа"])
        #expect(f.titles(tree, .project(work.uid)) == ["Сайт", "Отчёт"])
        #expect(f.titles(tree, .inbox) == ["Позвонить"])
        #expect(f.titles(tree, .project(home.uid)).isEmpty)
        #expect(tree.level(of: .inbox) == 0)
        #expect(tree.parent(of: .task(try #require(f.store.openTasks().first).uid)) == .inbox)
    }

    @Test("Completed and deleted tasks are not in the tree")
    func hidesDoneAndDeleted() throws {
        let f = try TreeFixture()
        let work = try f.project("Работа")
        let open = try #require(f.store.add("Открытая", to: work))
        let done = try #require(f.store.add("Выполненная", to: work))
        let gone = try #require(f.store.add("Удалённая"))
        let kept = try #require(f.store.add("Входящая"))
        f.store.setCompleted(done.uid, true)
        f.store.delete(gone.uid)
        let tree = f.store.tree()
        #expect(tree.children(of: .project(work.uid)) == [.task(open.uid)])
        #expect(tree.children(of: .inbox) == [.task(kept.uid)])
        #expect(!tree.contains(.task(done.uid)) && !tree.contains(.task(gone.uid)))
        #expect(tree.openCount(.project(work.uid)) == 1)
    }

    @Test("A done task in its grace stays, without counting as open")
    func graceRow() throws {
        let f = try TreeFixture()
        let task = try #require(f.store.add("Задача"))
        f.store.setCompleted(task.uid, true)
        let tree = f.store.tree(holding: [task.uid])
        #expect(tree.children(of: .inbox) == [.task(task.uid)])
        #expect(tree.openCount(.inbox) == 0)
    }

    @Test("A deleted project hides its whole subtree")
    func deletedProject() throws {
        let f = try TreeFixture()
        let work = try f.project("Работа")
        let site = try f.project("Сайт", in: work)
        f.store.add("Главная", to: site)
        work.deletedAt = .now
        let tree = f.store.tree()
        #expect(tree.children(of: nil) == [.inbox])
        #expect(!tree.contains(.project(site.uid)))
        #expect(tree.tasks.isEmpty)
    }

    @Test("The count is open tasks in the whole subtree")
    func counts() throws {
        let f = try TreeFixture()
        let work = try f.project("Работа")
        let site = try f.project("Сайт", in: work)
        f.store.add("A", to: work)
        f.store.add("B", to: site)
        f.store.add("C", to: site)
        let tree = f.store.tree()
        #expect(tree.openCount(.project(site.uid)) == 2)
        #expect(tree.openCount(.project(work.uid)) == 3)
    }

    @Test("Visible rows follow expansion")
    func visibleRows() throws {
        let f = try TreeFixture()
        let work = try f.project("Работа")
        let site = try f.project("Сайт", in: work)
        let task = try #require(f.store.add("Главная", to: site))
        let tree = f.store.tree()
        let all = tree.visibleRows { _ in true }
        #expect(all == [.inbox, .project(work.uid), .project(site.uid), .task(task.uid)])
        let closed = tree.visibleRows { $0 == .inbox }
        #expect(closed == [.inbox, .project(work.uid)])
        #expect(tree.descendantProjects(of: .project(work.uid)) == [.project(site.uid)])
        #expect(tree.isDescendant(.task(task.uid), of: .project(work.uid)))
        #expect(tree.level(of: .task(task.uid)) == 2)
    }
}

@MainActor
@Suite("S-011, S-012 New projects")
struct NewProjectTests {
    @Test("A new project is untitled until named, then one undo step")
    func namedThenUndo() throws {
        let f = try TreeFixture()
        let project = f.store.beginNewProject(in: nil)
        #expect(!f.store.undoManager.canUndo)
        #expect(!f.store.finishNewProject(project.uid, title: "   "))
        #expect(f.store.project(project.uid)?.title == "")
        #expect(f.store.finishNewProject(project.uid, title: " Работа "))
        #expect(f.store.project(project.uid)?.title == "Работа")
        #expect(f.store.undoManager.undoMenuItemTitle == "Отменить добавление проекта")
        f.store.undo()
        #expect(f.store.project(project.uid) == nil)
        f.store.redo()
        #expect(f.store.project(project.uid)?.title == "Работа")
        #expect(f.store.tree().children(of: nil) == [.inbox, .project(project.uid)])
    }

    @Test("Esc on a new project leaves nothing behind")
    func discard() throws {
        let f = try TreeFixture()
        let project = f.store.beginNewProject(in: nil)
        f.store.discardNewProject(project.uid)
        #expect(try f.context.fetchCount(FetchDescriptor<Project>()) == 0)
        #expect(!f.store.undoManager.canUndo)
    }

    @Test("A subproject points to its parent, which opens; depth has no limit (10 levels)")
    func tenLevels() throws {
        let f = try TreeFixture()
        var parent: Project?
        var chain: [Project] = []
        for level in 1...10 {
            let project = try f.project("Уровень \(level)", in: parent)
            #expect(project.parent?.uid == parent?.uid)
            #expect(parent?.isExpanded ?? true)
            chain.append(project)
            parent = project
        }
        let deepest = try #require(chain.last)
        f.store.add("На дне", to: deepest)
        let tree = f.store.tree()
        #expect(tree.level(of: .project(deepest.uid)) == 9)
        #expect(Queries.path(of: deepest).split(separator: "/").count == 10)
        #expect(tree.openCount(.project(chain[0].uid)) == 1)
        #expect(tree.visibleRows { _ in true }.count == 1 + 10 + 1)
    }
}

@MainActor
@Suite("S-013 Add into the selected project")
struct AddIntoProjectTests {
    @Test("No project means «Входящие»")
    func inbox() throws {
        let f = try TreeFixture()
        try f.project("Работа")
        let task = try #require(f.store.add("Задача", to: nil))
        #expect(task.project == nil)
        #expect(f.store.tree().children(of: .inbox) == [.task(task.uid)])
    }

    @Test("The add field names the target path with ›")
    func path() throws {
        let f = try TreeFixture()
        let work = try f.project("Работа")
        let site = try f.project("Сайт", in: work)
        #expect(Queries.path(of: site, separator: " › ") == "Работа › Сайт")
        let task = try #require(f.store.add("Главная", to: site))
        #expect(task.project?.uid == site.uid)
    }
}

@MainActor
@Suite("S-014 Expansion", .serialized)
struct ExpansionTests {
    @Test("isExpanded is saved and comes back after a relaunch")
    func survivesRestart() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "BarlistTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "Barlist.store")
        var uids: [UUID] = []
        do {
            let f = try TreeFixture(url: url)
            let work = try f.project("Работа")
            let site = try f.project("Сайт", in: work)
            let home = try f.project("Дом")
            uids = [work.uid, site.uid, home.uid]
            f.store.setExpanded([work.uid, site.uid], true)
            f.store.setExpanded([work.uid], false)
            #expect(!f.context.hasChanges)
        }
        let f = try TreeFixture(url: url)
        let expanded = uids.map { f.store.project($0)?.isExpanded }
        #expect(expanded == [false, true, false])
    }
}

@MainActor
@Suite("S-032 Filter the tree")
struct TreeFilterTests {
    @Test("A task matches by its title; the projects above it stay")
    func taskMatch() throws {
        let f = try TreeFixture()
        let work = try f.project("Работа")
        let site = try f.project("Сайт", in: work)
        let home = try f.project("Дом")
        let page = try #require(f.store.add("Обновить главную страницу", to: site))
        f.store.add("Отчёт", to: work)
        f.store.add("Позвонить")
        f.store.add("Плитка", to: home)
        let tree = f.store.tree().filtered(matching: "главную")
        #expect(f.titles(tree, nil) == ["Работа"])
        #expect(f.titles(tree, .project(work.uid)) == ["Сайт"])
        #expect(tree.children(of: .project(site.uid)) == [.task(page.uid)])
        #expect(tree.contains(.task(page.uid)) && !tree.contains(.project(home.uid)))
        #expect(tree.parent(of: .task(page.uid)) == .project(site.uid))
    }

    @Test("A project matches by its title and brings everything inside it")
    func projectMatch() throws {
        let f = try TreeFixture()
        let work = try f.project("Работа")
        let site = try f.project("Сайт", in: work)
        let design = try f.project("Дизайн", in: site)
        f.store.add("Шрифт", to: design)
        f.store.add("Главная", to: site)
        f.store.add("Отчёт", to: work)
        let tree = f.store.tree().filtered(matching: "сайт")
        #expect(f.titles(tree, .project(work.uid)) == ["Сайт"])
        #expect(f.titles(tree, .project(site.uid)) == ["Дизайн", "Главная"])
        #expect(f.titles(tree, .project(design.uid)) == ["Шрифт"])
        // Open counts stay those of the whole tree.
        #expect(tree.openCount(.project(work.uid)) == 3)
    }

    @Test("Every word must match, in the title or the path, ignoring case and «ё»")
    func wordsAndFolding() throws {
        let f = try TreeFixture()
        let work = try f.project("Работа")
        let task = try #require(f.store.add("Купить ёлку", to: work))
        f.store.add("Купить хлеб")
        let tree = f.store.tree()
        #expect(tree.filtered(matching: "ЕЛКУ").contains(.task(task.uid)))
        #expect(f.titles(tree.filtered(matching: "работа купить"), .project(work.uid)) == ["Купить ёлку"])
        #expect(f.titles(tree.filtered(matching: "купить"), nil) == ["Входящие", "Работа"])
        #expect(f.titles(tree.filtered(matching: "купить работа"), nil) == ["Работа"])
    }

    @Test("«Входящие» stays only with a match; no match leaves an empty tree; blank changes nothing")
    func inboxAndBlank() throws {
        let f = try TreeFixture()
        try f.project("Работа")
        f.store.add("Позвонить")
        let tree = f.store.tree()
        #expect(f.titles(tree.filtered(matching: "работа"), nil) == ["Работа"])
        #expect(f.titles(tree.filtered(matching: "входящие"), .inbox) == ["Позвонить"])
        #expect(tree.filtered(matching: "нет такого").children(of: nil).isEmpty)
        #expect(f.titles(tree.filtered(matching: "  "), nil) == f.titles(tree, nil))
        #expect(tree.filtered(matching: "нет такого").visibleRows { _ in true }.isEmpty)
    }
}

@MainActor
@Suite("S-043 Done tasks stay at the bottom («Никогда»)")
struct KeepDoneTests {
    @Test("Done tasks stay at the bottom of their project, in the order they were done, until «Убрать выполненные»")
    func keepsAtBottom() throws {
        let f = try TreeFixture()
        var clock = Date(timeIntervalSince1970: 1_000)
        f.store.now = { clock }
        let work = try f.project("Работа")
        let c = try #require(f.store.add("В", to: work))
        let b = try #require(f.store.add("Б", to: work))
        let a = try #require(f.store.add("А", to: work))
        f.store.keepsDoneSince = clock
        clock += 10
        f.store.setCompleted(a.uid, true)
        clock += 10
        f.store.setCompleted(c.uid, true)
        let tree = f.store.tree()
        #expect(tree.children(of: .project(work.uid)) == [.task(b.uid), .task(a.uid), .task(c.uid)])
        #expect(tree.openCount(.project(work.uid)) == 1)
        // A done task in its grace keeps its place.
        #expect(f.store.tree(holding: [c.uid]).children(of: .project(work.uid)) == [.task(b.uid), .task(c.uid), .task(a.uid)])
        #expect(f.store.tree(holding: [a.uid]).children(of: .project(work.uid)) == [.task(a.uid), .task(b.uid), .task(c.uid)])
        // Not in History, nor in what «Очистить Историю…» would erase.
        #expect(!f.store.history().contains { $0.taskUID == a.uid || $0.taskUID == c.uid })
        #expect(f.store.clearHistoryCounts().completed == 0)
        #expect(f.store.clearHistory(includingCompleted: true) == 0 && f.store.task(a.uid) != nil)
        // Back in work: its old place.
        f.store.setCompleted(a.uid, false)
        #expect(f.store.tree().children(of: .project(work.uid)) == [.task(a.uid), .task(b.uid), .task(c.uid)])
    }

    @Test("«Убрать выполненные» sends them to History in one undo step")
    func clearDone() throws {
        let f = try TreeFixture()
        var clock = Date(timeIntervalSince1970: 1_000)
        f.store.now = { clock }
        let task = try #require(f.store.add("Задача"))
        let other = try #require(f.store.add("Другая"))
        f.store.keepsDoneSince = clock
        clock += 5
        f.store.setCompleted(task.uid, true)
        #expect(f.store.doneInList().map(\.uid) == [task.uid])
        clock += 5
        #expect(f.store.clearDoneFromList() == 1)
        #expect(f.store.tree().children(of: .inbox) == [.task(other.uid)])
        #expect(f.store.history().map(\.taskUID) == [task.uid])
        #expect(f.store.undoManager.undoMenuItemTitle == "Отменить уборку выполненных")
        f.store.undo()
        #expect(f.store.tree().children(of: .inbox) == [.task(other.uid), .task(task.uid)])
        #expect(f.store.history().isEmpty)
        f.store.redo()
        #expect(f.store.history().map(\.taskUID) == [task.uid])
        // Nothing to clear: no step.
        #expect(f.store.clearDoneFromList() == 0 && f.store.undoManager.undoMenuItemTitle == "Отменить уборку выполненных")
    }

    @Test("Tasks done before «Никогда» was chosen, and every mode but «Никогда», keep done tasks out of the list")
    func onlySince() throws {
        let f = try TreeFixture()
        var clock = Date(timeIntervalSince1970: 1_000)
        f.store.now = { clock }
        let old = try #require(f.store.add("Старая"))
        f.store.setCompleted(old.uid, true)
        clock += 10
        f.store.keepsDoneSince = clock
        let new = try #require(f.store.add("Новая"))
        f.store.setCompleted(new.uid, true)
        #expect(f.store.tree().children(of: .inbox) == [.task(new.uid)])
        #expect(f.store.history().map(\.taskUID) == [old.uid])
        f.store.keepsDoneSince = nil
        #expect(f.store.tree().children(of: .inbox).isEmpty)
        #expect(Set(f.store.history().map(\.taskUID)) == [old.uid, new.uid])
    }
}
