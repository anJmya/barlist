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
