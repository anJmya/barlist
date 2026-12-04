import Foundation
import SwiftData
import Testing
@testable import BarlistKit

@MainActor
@Suite("S-050 Drag and drop", .serialized)
struct DropTests {
    let container: ModelContainer
    let store: TaskStore

    init() throws {
        container = try BarlistSchema.container(url: nil)
        store = TaskStore(context: container.mainContext)
    }

    func project(_ title: String, in parent: Project? = nil) -> Project {
        let project = store.beginNewProject(in: parent?.uid)
        _ = store.finishNewProject(project.uid, title: title)
        return project
    }

    func titles(_ item: TreeItem?) -> [String] {
        let tree = store.tree()
        return tree.children(of: item).map { tree.title(of: $0) }
    }

    /// Drops `item` where the outline proposed, as TaskTreeView does.
    @discardableResult
    func drop(_ item: TreeItem, on proposed: TreeItem?, at index: Int = -1) -> Bool {
        guard let target = store.tree().dropTarget(for: item, proposed: proposed, childIndex: index) else { return false }
        return store.move(item, into: target.parent, at: target.position)
    }

    @Test("A drop on a project puts the row inside, at the bottom of its kind, and opens the project")
    func dropOnProject() throws {
        let work = project("Работа")
        let site = project("Сайт", in: work)
        store.setExpanded([work.uid], false)
        store.add("Отчёт", to: work)
        let task = try #require(store.add("Позвонить"))
        #expect(drop(.task(task.uid), on: .project(work.uid)))
        #expect(titles(.project(work.uid)) == ["Сайт", "Отчёт", "Позвонить"])
        #expect(work.isExpanded)
        #expect(store.undoManager.undoMenuItemTitle == "Отменить перемещение")
        let home = project("Дом")
        #expect(drop(.project(home.uid), on: .project(site.uid)))
        #expect(home.parent?.uid == site.uid)
        store.undo()
        #expect(home.parent == nil)
    }

    @Test("A drop between rows reorders, and the proposal moves to where that kind of row can go")
    func dropBetween() throws {
        let work = project("Работа")
        _ = project("Сайт", in: work)
        let c = try #require(store.add("C", to: work))
        _ = try #require(store.add("B", to: work))
        let a = try #require(store.add("A", to: work))
        #expect(titles(.project(work.uid)) == ["Сайт", "A", "B", "C"])
        // C to the top of the tasks: the outline proposes index 0, above Сайт; it goes under Сайт.
        let tree = store.tree()
        let target = try #require(tree.dropTarget(for: .task(c.uid), proposed: .project(work.uid), childIndex: 0))
        #expect(target.childIndex == 1 && target.position == 0)
        #expect(drop(.task(c.uid), on: .project(work.uid), at: 0))
        #expect(titles(.project(work.uid)) == ["Сайт", "C", "A", "B"])
        // A to the very end.
        #expect(drop(.task(a.uid), on: .project(work.uid), at: 4))
        #expect(titles(.project(work.uid)) == ["Сайт", "C", "B", "A"])
        // A task between top-level rows goes into «Входящие».
        #expect(drop(.task(a.uid), on: nil, at: 2))
        #expect(a.project == nil && titles(.inbox).last == "A")
    }

    @Test("Projects stay among projects and never go above «Входящие» or into it")
    func projectsAmongProjects() throws {
        let work = project("Работа")
        let home = project("Дом")
        #expect(titles(nil) == ["Входящие", "Дом", "Работа"])
        let tree = store.tree()
        #expect(tree.dropTarget(for: .project(work.uid), proposed: nil, childIndex: 0)?.childIndex == 1)
        #expect(tree.dropTarget(for: .project(work.uid), proposed: .inbox, childIndex: 0) == nil)
        #expect(tree.dropTarget(for: .project(work.uid), proposed: .inbox, childIndex: -1) == nil)
        #expect(drop(.project(work.uid), on: nil, at: 0))
        #expect(titles(nil) == ["Входящие", "Работа", "Дом"])
        // Between a project's tasks: it stays above them.
        store.add("Пылесос", to: home)
        let site = project("Сайт")
        let target = store.tree().dropTarget(for: .project(site.uid), proposed: .project(home.uid), childIndex: 1)
        #expect(target?.childIndex == 0 && target?.position == 0)
    }

    @Test("A project dropped into itself or its own descendant is refused")
    func noCycles() throws {
        let work = project("Работа")
        let site = project("Сайт", in: work)
        let design = project("Дизайн", in: site)
        let tree = store.tree()
        #expect(tree.dropTarget(for: .project(work.uid), proposed: .project(work.uid), childIndex: -1) == nil)
        #expect(tree.dropTarget(for: .project(work.uid), proposed: .project(site.uid), childIndex: 0) == nil)
        #expect(tree.dropTarget(for: .project(work.uid), proposed: .project(design.uid), childIndex: -1) == nil)
        #expect(!store.move(.project(work.uid), into: design.uid, at: 0))
        #expect(work.parent == nil && site.parent?.uid == work.uid && design.parent?.uid == site.uid)
        // The other way round is fine.
        #expect(drop(.project(design.uid), on: .project(work.uid)))
        #expect(design.parent?.uid == work.uid)
    }

    @Test("«Входящие», done tasks and drops onto a task are not drags or targets")
    func notDraggable() throws {
        let task = try #require(store.add("A"))
        let other = try #require(store.add("B"))
        let tree = store.tree()
        #expect(!tree.canDrag(.inbox))
        #expect(tree.canDrag(.task(task.uid)))
        #expect(tree.dropTarget(for: .task(task.uid), proposed: .task(other.uid), childIndex: -1) == nil)
        store.setCompleted(task.uid, true)
        #expect(!store.tree(holding: [task.uid]).canDrag(.task(task.uid)))
    }
}
