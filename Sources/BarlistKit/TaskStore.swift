import Foundation
import SwiftData

/// The actions people take on tasks (S-003 to S-007), with History events
/// and undo. Every view that shows tasks (the «Входящие» list now, the
/// NSOutlineView tree in M2) calls these, so the rules live in one place.
///
/// Each action writes its TaskEvent and registers its reverse on `undoManager`.
/// Undo puts the task back the way it was and removes the event the action
/// wrote, so History only shows what really happened. Redo does the action again.
/// Tasks are found again by `uid`: after an undone add, redo inserts a new
/// object with the same uid.
@MainActor
public final class TaskStore {
    public let context: ModelContext
    public let undoManager: UndoManager
    /// Called after every change, including undo and redo, with the task it touched.
    public var onChange: ((UUID?) -> Void)?
    public var now: () -> Date
    /// The calendar due dates are read and counted in (S-060); tests set their own.
    public var calendar: Calendar = DueDateParser.calendar
    /// S-043 «Никогда (вниз списка)»: tasks done at or after this date stay
    /// in the tree, at the bottom of their project, and are not in History
    /// yet. nil in the other modes: a done task leaves the list.
    public var keepsDoneSince: Date?

    public init(context: ModelContext, undoManager: UndoManager = TaskUndoManager(), now: @escaping () -> Date = { .now }) {
        self.context = context
        self.undoManager = undoManager
        self.now = now
        // Explicit groups: one per action, also with no run loop (unit tests).
        undoManager.groupsByEvent = false
    }

    /// Undo action names, shown as «Отменить …» and «Повторить …».
    public enum ActionName {
        public static let add = "добавление задачи"
        public static let complete = "выполнение"
        public static let uncomplete = "возврат в работу"
        public static let rename = "переименование"
        public static let delete = "удаление"
        public static let addProject = "добавление проекта"
        public static let deleteProject = "удаление проекта"
        public static let move = "перемещение"
        public static let dueDate = "изменение срока"
    }

    // MARK: Reads

    public func task(_ uid: UUID) -> TaskItem? {
        let match: Predicate<TaskItem> = #Predicate { $0.uid == uid }
        var descriptor = FetchDescriptor(predicate: match)
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    public func project(_ uid: UUID?) -> Project? {
        guard let uid else { return nil }
        let match: Predicate<Project> = #Predicate { $0.uid == uid }
        var descriptor = FetchDescriptor(predicate: match)
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    private func event(_ uid: UUID) -> TaskEvent? {
        let match: Predicate<TaskEvent> = #Predicate { $0.uid == uid }
        var descriptor = FetchDescriptor(predicate: match)
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// Open tasks of one list («Входящие» when `project` is nil), in order.
    public func openTasks(in project: Project? = nil) -> [TaskItem] {
        guard let project else { return (try? Queries.inboxTasks(in: context)) ?? [] }
        // A fetch, not `project.tasks`: before a save that array can list a new task twice.
        let projectUID = project.uid
        let noDate: Date? = nil
        let open: Predicate<TaskItem> = #Predicate { task in
            task.project?.uid == projectUID && (task.completedAt == noDate && task.deletedAt == noDate)
        }
        return (try? context.fetch(FetchDescriptor(predicate: open, sortBy: Queries.taskOrder))) ?? []
    }

    /// The text people typed, ready to be a title: trimmed, nil when nothing is left.
    public static func cleanTitle(_ text: String) -> String? {
        let title = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? nil : title
    }

    // MARK: S-003 Add

    /// Adds a task at the top of `project` («Входящие» when nil). Empty or
    /// blank text adds nothing and returns nil. An explicit date in the text
    /// becomes the due date and leaves the title (S-060).
    @discardableResult
    public func add(_ text: String, to project: Project? = nil) -> TaskItem? {
        guard let typed = Self.cleanTitle(text) else { return nil }
        let parsed = DueDateParser.parse(typed, today: now(), calendar: calendar)
        let title = parsed?.title ?? typed
        let sortIndex = Ordering.indexAtTop(of: openTasks(in: project).map(\.sortIndex))
        let snapshot = Snapshot(uid: UUID(), title: title, projectUID: project?.uid, sortIndex: sortIndex, createdAt: now(),
                                dueDate: parsed?.dueDate)
        let eventUID = insert(snapshot)
        record(ActionName.add, task: snapshot.uid,
               undo: { store in store.removeInserted(snapshot.uid, event: eventUID) },
               redo: { store in _ = store.insert(snapshot, eventUID: eventUID) })
        return self.task(snapshot.uid)
    }

    /// What it takes to bring a task back after an undone add.
    private struct Snapshot {
        let uid: UUID
        let title: String
        let projectUID: UUID?
        let sortIndex: Double
        let createdAt: Date
        let dueDate: Date?
    }

    @discardableResult
    private func insert(_ snapshot: Snapshot, eventUID: UUID = UUID()) -> UUID {
        let project = project(snapshot.projectUID)
        // Insert first, then link: a model created with a relationship to an
        // inserted project is inserted once more by context.insert.
        let task = TaskItem(title: snapshot.title, sortIndex: snapshot.sortIndex, createdAt: snapshot.createdAt, dueDate: snapshot.dueDate)
        task.uid = snapshot.uid
        context.insert(task)
        task.project = project
        writeEvent(.created, for: task, uid: eventUID, date: snapshot.createdAt)
        return eventUID
    }

    private func removeInserted(_ uid: UUID, event eventUID: UUID) {
        if let task = task(uid) { context.delete(task) }
        if let event = event(eventUID) { context.delete(event) }
    }

    // MARK: S-004 Complete

    /// Marks the task done (`completed`) or back in work (`uncompleted`).
    public func setCompleted(_ uid: UUID, _ done: Bool) {
        guard let task = task(uid), (task.completedAt != nil) != done else { return }
        let previous = task.completedAt
        let date = now()
        let eventUID = UUID()
        let apply: (TaskStore) -> Void = { store in
            guard let task = store.task(uid) else { return }
            task.completedAt = done ? date : nil
            store.writeEvent(done ? .completed : .uncompleted, for: task, uid: eventUID, date: date)
        }
        apply(self)
        record(done ? ActionName.complete : ActionName.uncomplete, task: uid,
               undo: { store in
                   store.task(uid)?.completedAt = previous
                   store.deleteEvent(eventUID)
               },
               redo: apply)
    }

    // MARK: S-005 Rename

    /// Saves a new title and writes `renamed`. Returns false and changes
    /// nothing for an empty title; true when the title is unchanged too.
    /// A date in the new text sets a new due date and leaves the title
    /// (S-060); without one the due date stays. Undo puts both back.
    @discardableResult
    public func rename(_ uid: UUID, to text: String) -> Bool {
        guard let typed = Self.cleanTitle(text), let task = task(uid) else { return false }
        let parsed = DueDateParser.parse(typed, today: now(), calendar: calendar)
        let title = parsed?.title ?? typed
        let old = task.title
        let oldDue = task.dueDate
        let due = parsed?.dueDate ?? oldDue
        guard title != old || due != oldDue else { return true }
        let eventUID = UUID()
        let date = now()
        let apply: (TaskStore) -> Void = { store in
            guard let task = store.task(uid) else { return }
            task.title = title
            task.dueDate = due
            if title != old { store.writeEvent(.renamed, for: task, uid: eventUID, date: date) }
        }
        apply(self)
        record(ActionName.rename, task: uid,
               undo: { store in
                   store.task(uid)?.title = old
                   store.task(uid)?.dueDate = oldDue
                   store.deleteEvent(eventUID)
               },
               redo: apply)
        return true
    }

    // MARK: S-060 Due date

    /// «Убрать срок»: the task has no due date any more. One undo step,
    /// «Отменить изменение срока». No History line: History is about where tasks are.
    public func clearDueDate(_ uid: UUID) {
        guard let task = task(uid), let old = task.dueDate else { return }
        task.dueDate = nil
        record(ActionName.dueDate, task: uid,
               undo: { store in store.task(uid)?.dueDate = old },
               redo: { store in store.task(uid)?.dueDate = nil })
    }

    // MARK: S-006 Delete

    /// Soft delete: sets `deletedAt` and writes `deleted`; the row stays in
    /// the store for History. Undo brings it back at its old place.
    public func delete(_ uid: UUID) {
        guard let task = task(uid), task.deletedAt == nil else { return }
        let eventUID = UUID()
        let date = now()
        let apply: (TaskStore) -> Void = { store in
            guard let task = store.task(uid) else { return }
            task.deletedAt = date
            store.writeEvent(.deleted, for: task, uid: eventUID, date: date)
        }
        apply(self)
        record(ActionName.delete, task: uid,
               undo: { store in
                   store.task(uid)?.deletedAt = nil
                   store.deleteEvent(eventUID)
               },
               redo: apply)
    }

    // MARK: S-010 Tree

    /// The tree as the Tasks page shows it; `held` are done tasks still in their grace.
    public func tree(holding held: Set<UUID> = []) -> TaskTree {
        TaskTree(context: context, held: held, keepingDoneSince: keepsDoneSince)
    }

    /// True when a done task still stays in the list (S-043 «Никогда»).
    public func keepsInList(_ task: TaskItem) -> Bool {
        guard let since = keepsDoneSince, let done = task.completedAt, task.deletedAt == nil else { return false }
        return done >= since
    }

    // MARK: S-011, S-012 New project

    /// Projects directly in `parent` (top level when nil), not deleted, in order.
    public func subprojects(of parent: Project?) -> [Project] {
        let noDate: Date? = nil
        guard let parent else { return (try? Queries.rootProjects(in: context)) ?? [] }
        let parentUID = parent.uid
        let match: Predicate<Project> = #Predicate { project in
            project.parent?.uid == parentUID && project.deletedAt == noDate
        }
        return (try? context.fetch(FetchDescriptor(predicate: match, sortBy: Queries.projectOrder))) ?? []
    }

    /// Step one of a new project: an untitled project at the top of `parent`'s
    /// subprojects (top level when nil), shown with its name ready to type.
    /// Not saved and not on the undo stack until `finishNewProject` names it;
    /// `discardNewProject` takes it away again (Esc).
    @discardableResult
    public func beginNewProject(in parentUID: UUID?) -> Project {
        let parent = project(parentUID)
        let project = Project(title: "", sortIndex: Ordering.indexAtTop(of: subprojects(of: parent).map(\.sortIndex)), createdAt: now())
        context.insert(project)
        project.parent = parent
        if let parent, !parent.isExpanded { parent.isExpanded = true }
        return project
    }

    /// Names the new project, saves it and makes it one undo step
    /// («Отменить добавление проекта»). False for an empty name: nothing changes.
    @discardableResult
    public func finishNewProject(_ uid: UUID, title text: String) -> Bool {
        guard let title = Self.cleanTitle(text), let project = project(uid) else { return false }
        project.title = title
        let snapshot = ProjectSnapshot(uid: uid, title: title, parentUID: project.parent?.uid,
                                       sortIndex: project.sortIndex, createdAt: project.createdAt)
        record(ActionName.addProject, item: .project(uid),
               undo: { store in if let project = store.project(uid) { store.context.delete(project) } },
               redo: { store in store.insert(snapshot) })
        return true
    }

    /// Esc on a new project: it never existed.
    public func discardNewProject(_ uid: UUID) {
        guard let project = project(uid) else { return }
        context.delete(project)
        save()
        onChange?(uid)
    }

    private struct ProjectSnapshot {
        let uid: UUID
        let title: String
        let parentUID: UUID?
        let sortIndex: Double
        let createdAt: Date
    }

    private func insert(_ snapshot: ProjectSnapshot) {
        let parent = project(snapshot.parentUID)
        let project = Project(title: snapshot.title, sortIndex: snapshot.sortIndex, createdAt: snapshot.createdAt)
        project.uid = snapshot.uid
        context.insert(project)
        project.parent = parent
    }

    // MARK: S-015 Rename a project

    /// Saves a new project name. Returns false and changes nothing for an
    /// empty name; true when the name is unchanged too. No History event:
    /// History is about tasks, and its lines keep the old path as text.
    @discardableResult
    public func renameProject(_ uid: UUID, to text: String) -> Bool {
        guard let title = Self.cleanTitle(text), let project = project(uid) else { return false }
        let old = project.title
        guard title != old else { return true }
        project.title = title
        record(ActionName.rename, item: .project(uid),
               undo: { store in store.project(uid)?.title = old },
               redo: { store in store.project(uid)?.title = title })
        return true
    }

    // MARK: S-016 Delete a project

    /// Soft-deletes the project, every subproject under it and every open
    /// task in that subtree, with a `deleted` event per task. One undo step
    /// («Отменить удаление проекта») brings the whole subtree back in place.
    /// Done tasks keep their `completed` line and are not touched.
    public func deleteProject(_ uid: UUID) {
        guard let root = project(uid), root.deletedAt == nil else { return }
        var projectUIDs: [UUID] = []
        var taskUIDs: [UUID] = []
        func collect(_ project: Project) {
            projectUIDs.append(project.uid)
            taskUIDs += openTasks(in: project).map(\.uid)
            subprojects(of: project).forEach(collect)
        }
        collect(root)
        let eventUIDs = taskUIDs.map { _ in UUID() }
        let date = now()
        let apply: (TaskStore) -> Void = { store in
            for (taskUID, eventUID) in zip(taskUIDs, eventUIDs) {
                guard let task = store.task(taskUID) else { continue }
                task.deletedAt = date
                store.writeEvent(.deleted, for: task, uid: eventUID, date: date)
            }
            for projectUID in projectUIDs { store.project(projectUID)?.deletedAt = date }
        }
        apply(self)
        record(ActionName.deleteProject, item: .project(uid),
               undo: { store in
                   for projectUID in projectUIDs { store.project(projectUID)?.deletedAt = nil }
                   for taskUID in taskUIDs { store.task(taskUID)?.deletedAt = nil }
                   eventUIDs.forEach(store.deleteEvent)
               },
               redo: apply)
    }

    // MARK: S-017, S-018 Move

    /// ⌘↑ / ⌘↓ (among siblings, S-018), ⌘] (into the project above, S-017)
    /// and ⌘[ (out to the parent's level, S-017).
    public enum MoveDirection: Sendable, CaseIterable {
        case up, down, intoProjectAbove, outOfProject
    }

    /// Where a row sits: its project (nil for «Входящие» or the top level) and its order.
    private struct Placement: Equatable {
        let item: TreeItem
        let parent: UUID?
        let sortIndex: Double
    }

    /// True when `move(_:_:)` would change something.
    public func canMove(_ item: TreeItem, _ direction: MoveDirection) -> Bool {
        plan(item, direction) != nil
    }

    /// Moves a task or project one step. False when there is nowhere to go
    /// (the first sibling up, nothing above to go into, already at the top level).
    @discardableResult
    public func move(_ item: TreeItem, _ direction: MoveDirection) -> Bool {
        guard let after = plan(item, direction) else { return false }
        if let parent = after.first(where: { $0.item == item })?.parent { expandChain(parent) }
        return perform(after, moving: item)
    }

    /// Moves a task or project into `parent` (a project uid; nil means
    /// «Входящие» for a task, the top level for a project) at `position`
    /// among the rows of its kind there. A project never goes into itself
    /// or its own descendants. The parent and the projects above it open.
    @discardableResult
    public func move(_ item: TreeItem, into parent: UUID?, at position: Int) -> Bool {
        guard let after = plan(item, into: parent, at: position) else { return false }
        if let parent { expandChain(parent) }
        return perform(after, moving: item)
    }

    private func plan(_ item: TreeItem, _ direction: MoveDirection) -> [Placement]? {
        switch direction {
        case .up: return reorderPlan(item, by: -1)
        case .down: return reorderPlan(item, by: 1)
        case .intoProjectAbove:
            switch item {
            case .task(let uid):
                // A task's siblings above it that can hold it are its list's
                // subprojects, which come first: it goes into the last one, at the bottom.
                guard let owner = task(uid)?.project, let target = subprojects(of: owner).last else { return nil }
                return plan(item, into: target.uid, at: openTasks(in: target).count)
            case .project(let uid):
                guard let project = project(uid) else { return nil }
                let siblings = subprojects(of: project.parent)
                guard let index = siblings.firstIndex(where: { $0.uid == uid }), index > 0 else { return nil }
                let target = siblings[index - 1]
                return plan(item, into: target.uid, at: subprojects(of: target).count)
            case .inbox: return nil
            }
        case .outOfProject:
            switch item {
            case .task(let uid):
                // Tasks come after subprojects, so the closest place after the
                // parent is the top of the grandparent's tasks («Входящие» at the top level).
                guard let owner = task(uid)?.project else { return nil }
                return plan(item, into: owner.parent?.uid, at: 0)
            case .project(let uid):
                guard let parent = project(uid)?.parent else { return nil }
                let siblings = subprojects(of: parent.parent)
                guard let index = siblings.firstIndex(where: { $0.uid == parent.uid }) else { return nil }
                return plan(item, into: parent.parent?.uid, at: index + 1)
            case .inbox: return nil
            }
        }
    }

    private func plan(_ item: TreeItem, into parent: UUID?, at position: Int) -> [Placement]? {
        guard placement(of: item) != nil else { return nil }
        if let parent {
            guard let target = project(parent), target.deletedAt == nil else { return nil }
            if case .project(let uid) = item {
                var node: Project? = target
                while let current = node {
                    if current.uid == uid { return nil }  // into itself or its own descendant
                    node = current.parent
                }
            }
        }
        let siblings = list(like: item, in: parent).filter { $0.item != item }
        let position = min(max(position, 0), siblings.count)
        let above = position > 0 ? siblings[position - 1].sortIndex : nil
        let below = position < siblings.count ? siblings[position].sortIndex : nil
        if let above, let below, !(above < below) {
            // Equal neighbors leave no room between them: number the list again.
            var order = siblings.map(\.item)
            order.insert(item, at: position)
            return order.enumerated().map { Placement(item: $1, parent: parent, sortIndex: Double($0)) }
        }
        return [Placement(item: item, parent: parent, sortIndex: Ordering.index(between: above, and: below))]
    }

    /// ⌘↑ / ⌘↓: the row and its neighbor swap `sortIndex`.
    private func reorderPlan(_ item: TreeItem, by step: Int) -> [Placement]? {
        guard let current = placement(of: item) else { return nil }
        let siblings = list(like: item, in: current.parent)
        guard let index = siblings.firstIndex(where: { $0.item == item }), siblings.indices.contains(index + step) else { return nil }
        let other = siblings[index + step]
        if Set(siblings.map(\.sortIndex)).count == siblings.count {
            return [Placement(item: item, parent: current.parent, sortIndex: other.sortIndex),
                    Placement(item: other.item, parent: current.parent, sortIndex: current.sortIndex)]
        }
        // Ties order by date; a swap of equal values would change nothing.
        var order = siblings.map(\.item)
        order.swapAt(index, index + step)
        return order.enumerated().map { Placement(item: $1, parent: current.parent, sortIndex: Double($0)) }
    }

    /// The open tasks (for a task) or projects (for a project) in `parent`, in order.
    private func list(like item: TreeItem, in parent: UUID?) -> [Placement] {
        let owner = project(parent)
        if item.isTask {
            return openTasks(in: owner).map { Placement(item: .task($0.uid), parent: parent, sortIndex: $0.sortIndex) }
        }
        return subprojects(of: owner).map { Placement(item: .project($0.uid), parent: parent, sortIndex: $0.sortIndex) }
    }

    private func placement(of item: TreeItem) -> Placement? {
        switch item {
        case .task(let uid): task(uid).map { Placement(item: item, parent: $0.project?.uid, sortIndex: $0.sortIndex) }
        case .project(let uid): project(uid).map { Placement(item: item, parent: $0.parent?.uid, sortIndex: $0.sortIndex) }
        case .inbox: nil
        }
    }

    private func apply(_ placements: [Placement]) {
        for placement in placements {
            let parent = project(placement.parent)
            switch placement.item {
            case .task(let uid):
                guard let task = task(uid) else { continue }
                if task.project?.uid != placement.parent { task.project = parent }
                task.sortIndex = placement.sortIndex
            case .project(let uid):
                guard let project = project(uid) else { continue }
                if project.parent?.uid != placement.parent { project.parent = parent }
                project.sortIndex = placement.sortIndex
            case .inbox: continue
            }
        }
    }

    /// One undo step («Отменить перемещение») from the rows' places now to `after`.
    private func perform(_ after: [Placement], moving item: TreeItem) -> Bool {
        let before = after.compactMap { placement(of: $0.item) }
        guard before != after else { return false }
        apply(after)
        record(ActionName.move, item: item,
               undo: { store in store.apply(before) },
               redo: { store in store.apply(after) })
        return true
    }

    /// Opens a project and every project above it, so a row moved into it stays on screen.
    private func expandChain(_ uid: UUID) {
        var node = project(uid)
        while let current = node {
            if !current.isExpanded { current.isExpanded = true }
            node = current.parent
        }
    }

    // MARK: S-014 Expand and collapse

    /// Opens or closes projects and saves it, so the tree looks the same
    /// after a relaunch. Not an undo step, as in Finder.
    public func setExpanded(_ uids: [UUID], _ expanded: Bool) {
        var changed = false
        for uid in uids {
            guard let project = project(uid), project.isExpanded != expanded else { continue }
            project.isExpanded = expanded
            changed = true
        }
        if changed { save() }
    }

    // MARK: S-007 Undo and redo

    /// The row the last undo or redo touched, so the tree can select it.
    public private(set) var lastUndone: TreeItem?
    /// The task the last undo or redo touched.
    public var lastUndoneTask: UUID? { if case .task(let uid) = lastUndone { uid } else { nil } }

    public func undo() {
        guard undoManager.canUndo else { return }
        undoManager.undo()
    }

    public func redo() {
        guard undoManager.canRedo else { return }
        undoManager.redo()
    }

    // MARK: Helpers (internal: TaskStore+History.swift uses them too)

    func writeEvent(_ kind: TaskEventKind, for task: TaskItem, uid: UUID, date: Date) {
        let event = TaskEvent(kind: kind, taskUID: task.uid, taskTitle: task.title,
                              projectPath: Queries.path(of: task.project), date: date)
        event.uid = uid
        context.insert(event)
    }

    func deleteEvent(_ uid: UUID) {
        if let event = event(uid) { context.delete(event) }
    }

    func save() {
        try? context.save()
    }

    /// Saves the action just done, registers its reverse as one undo step,
    /// and tells the views.
    func record(_ name: String, task: UUID,
                        undo: @escaping (TaskStore) -> Void, redo: @escaping (TaskStore) -> Void) {
        record(name, item: .task(task), undo: undo, redo: redo)
    }

    func record(_ name: String, item: TreeItem?,
                        undo: @escaping (TaskStore) -> Void, redo: @escaping (TaskStore) -> Void) {
        save()
        undoManager.beginUndoGrouping()
        register(name, item: item, undo: undo, redo: redo)
        undoManager.endUndoGrouping()
        onChange?(item?.uid)
    }

    /// Undo runs `undo` and registers `redo` as its own reverse, and so on:
    /// UndoManager files a registration made during undo on the redo stack.
    private func register(_ name: String, item: TreeItem?,
                          undo: @escaping (TaskStore) -> Void, redo: @escaping (TaskStore) -> Void) {
        undoManager.registerUndo(withTarget: self) { store in
            undo(store)
            store.save()
            store.register(name, item: item, undo: redo, redo: undo)
            store.lastUndone = item
            store.onChange?(item?.uid)
        }
        undoManager.setActionName(name)
    }
}

/// An UndoManager whose menu titles read «Отменить удаление» and «Повторить
/// удаление», and plain «Отменить» / «Повторить» when there is nothing to name
/// (glossary: Отменить / Повторить). The app has no Russian Foundation strings.
public final class TaskUndoManager: UndoManager {
    override public var undoMenuItemTitle: String {
        canUndo ? undoMenuTitle(forUndoActionName: undoActionName) : "Отменить"
    }

    override public var redoMenuItemTitle: String {
        canRedo ? redoMenuTitle(forUndoActionName: redoActionName) : "Повторить"
    }

    override public func undoMenuTitle(forUndoActionName actionName: String) -> String {
        actionName.isEmpty ? "Отменить" : "Отменить \(actionName)"
    }

    override public func redoMenuTitle(forUndoActionName actionName: String) -> String {
        actionName.isEmpty ? "Повторить" : "Повторить \(actionName)"
    }
}
