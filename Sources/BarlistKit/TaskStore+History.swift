import Foundation
import SwiftData

extension TaskStore.ActionName {
    /// «Отменить восстановление» (S-022).
    public static let restore = "восстановление"
}

extension TaskStore {
    // MARK: S-022 Restore

    /// True when the task is done or deleted, so «Восстановить» applies.
    public func canRestore(_ uid: UUID) -> Bool {
        guard let task = task(uid) else { return false }
        return task.completedAt != nil || task.deletedAt != nil
    }

    /// «Восстановить»: the task goes back to its project as open. Clears
    /// `completedAt` and `deletedAt` and writes `restored`. Deleted projects
    /// above it come back too, so it lands at its old place; the projects
    /// above it open, so it is on screen. A task whose project was erased
    /// for good has no project left and lands in «Входящие». One undo step
    /// («Отменить восстановление»).
    @discardableResult
    public func restore(_ uid: UUID) -> Bool {
        guard let task = task(uid), canRestore(uid) else { return false }
        let completedAt = task.completedAt
        let deletedAt = task.deletedAt
        var deletedProjects: [(uid: UUID, date: Date)] = []
        var chain: [UUID] = []
        var node = task.project
        while let current = node {
            chain.append(current.uid)
            if let date = current.deletedAt { deletedProjects.append((current.uid, date)) }
            node = current.parent
        }
        let eventUID = UUID()
        let date = now()
        let apply: (TaskStore) -> Void = { store in
            guard let task = store.task(uid) else { return }
            for project in deletedProjects { store.project(project.uid)?.deletedAt = nil }
            task.completedAt = nil
            task.deletedAt = nil
            store.writeEvent(.restored, for: task, uid: eventUID, date: date)
        }
        apply(self)
        // Not part of the undo step: opening projects never is (S-014).
        for projectUID in chain {
            if let project = project(projectUID), !project.isExpanded { project.isExpanded = true }
        }
        record(ActionName.restore, task: uid,
               undo: { store in
                   guard let task = store.task(uid) else { return }
                   task.completedAt = completedAt
                   task.deletedAt = deletedAt
                   for project in deletedProjects { store.project(project.uid)?.deletedAt = project.date }
                   store.deleteEvent(eventUID)
               },
               redo: apply)
        return true
    }
}

extension TaskStore {
    // MARK: S-024 Clear History

    /// How many tasks «Очистить Историю…» would erase: the deleted ones, and
    /// the done ones that the «и выполненные» option adds.
    public func clearHistoryCounts() -> (deleted: Int, completed: Int) {
        let tasks = (try? context.fetch(FetchDescriptor<TaskItem>())) ?? []
        let deleted = tasks.filter { $0.deletedAt != nil }.count
        let completed = tasks.filter { $0.deletedAt == nil && $0.completedAt != nil }.count
        return (deleted, completed)
    }

    /// «Очистить Историю…»: erases for good every deleted task with all its
    /// events, every deleted project, and with `includingCompleted` every
    /// done task too. Done tasks that stay but sat in an erased project move
    /// to «Входящие». The only action that cannot be undone, so the undo
    /// stack is emptied: no step in it could bring this back. Returns the
    /// number of tasks erased.
    @discardableResult
    public func clearHistory(includingCompleted: Bool) -> Int {
        let tasks = (try? context.fetch(FetchDescriptor<TaskItem>())) ?? []
        let doomed = tasks.filter { $0.deletedAt != nil || (includingCompleted && $0.completedAt != nil) }
        let doomedUIDs = Set(doomed.map(\.uid))
        let events = (try? context.fetch(FetchDescriptor<TaskEvent>())) ?? []
        for event in events where event.taskUID.map(doomedUIDs.contains) == true {
            context.delete(event)
        }

        // Deleted projects go too; whatever stays inside them moves out first,
        // or the cascade would take it along.
        let projects = (try? context.fetch(FetchDescriptor<Project>())) ?? []
        let erased = Set(projects.filter { $0.deletedAt != nil }.map(\.uid))
        func inErased(_ project: Project?) -> Bool {
            var node = project
            while let current = node {
                if erased.contains(current.uid) { return true }
                node = current.parent
            }
            return false
        }
        for task in tasks where !doomedUIDs.contains(task.uid) && inErased(task.project) {
            task.project = nil
        }
        for project in projects where !erased.contains(project.uid) && inErased(project.parent) {
            project.parent = nil  // never made by the app: a live project under a deleted one
        }
        for task in doomed { context.delete(task) }
        for project in projects where erased.contains(project.uid) && !inErased(project.parent) {
            context.delete(project)  // its deleted subprojects go with it
        }
        save()
        undoManager.removeAllActions()
        onChange?(nil)
        return doomed.count
    }
}
