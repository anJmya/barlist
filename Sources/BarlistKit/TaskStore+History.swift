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
        let tasks = ((try? context.fetch(FetchDescriptor<TaskItem>())) ?? []).filter { !keepsInList($0) }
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
        // Done tasks still in the list (S-043) are not in History, so they stay.
        let doomed = tasks.filter { $0.deletedAt != nil || (includingCompleted && $0.completedAt != nil && !keepsInList($0)) }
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

extension TaskStore.ActionName {
    /// «Отменить уборку выполненных» (S-043).
    public static let clearDone = "уборку выполненных"
}

extension TaskStore {
    // MARK: S-043 «Убрать выполненные»

    /// The done tasks still in the list (S-043 «Никогда»).
    public func doneInList() -> [TaskItem] {
        guard keepsDoneSince != nil else { return [] }
        let noDate: Date? = nil
        let done = (try? context.fetch(FetchDescriptor<TaskItem>(predicate: #Predicate { task in
            task.completedAt != noDate && task.deletedAt == noDate
        }))) ?? []
        return done.filter(keepsInList)
    }

    /// «Убрать выполненные»: every done task in the list goes to History at
    /// once, with the date it was done. Only the list's start date moves, so
    /// one undo step («Отменить уборку выполненных») brings them all back.
    /// `after` keeps the new date (the app saves it for the next launch).
    @discardableResult
    public func clearDoneFromList() -> Int {
        let count = doneInList().count
        guard count > 0, let before = keepsDoneSince else { return 0 }
        let after = now()
        keepsDoneSince = after
        record(ActionName.clearDone, item: nil,
               undo: { store in store.keepsDoneSince = before },
               redo: { store in store.keepsDoneSince = after })
        return count
    }
}
