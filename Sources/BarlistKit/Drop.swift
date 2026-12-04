import Foundation

/// S-050: where a dragged row lands, and what the outline shows for it.
/// The outline proposes a parent and an index among all its children
/// (subprojects first, then open tasks, then done tasks kept in the list).
/// A task lands only among open tasks, a project only among projects, so a
/// proposal is moved to the nearest place that kind of row can take; the
/// indicator then shows exactly where the row goes.
public struct DropTarget: Equatable, Sendable {
    /// The row the indicator is in or on: nil for the top level.
    public let row: TreeItem?
    /// The line between children of `row`; nil highlights `row` itself
    /// (the row goes inside it, at the bottom of its kind).
    public let childIndex: Int?
    /// For `TaskStore.move(_:into:at:)`: the project, nil for «Входящие» or the top level.
    public let parent: UUID?
    /// The place among the rows of the same kind there, without the dragged row.
    public let position: Int

    public init(row: TreeItem?, childIndex: Int?, parent: UUID?, position: Int) {
        self.row = row
        self.childIndex = childIndex
        self.parent = parent
        self.position = position
    }
}

extension TaskTree {
    /// True for rows that can be dragged: a project, or a task still open.
    public func canDrag(_ item: TreeItem) -> Bool {
        switch item {
        case .project(let uid): projects[uid] != nil
        case .task(let uid): tasks[uid].map { $0.completedAt == nil } ?? false
        case .inbox: false
        }
    }

    /// Where `item` lands when dropped on `proposed` (childIndex -1) or
    /// between its children at `childIndex`. nil when it cannot go there:
    /// a project into itself, its own descendant or «Входящие», anything
    /// onto a task (the outline asks again between rows).
    public func dropTarget(for item: TreeItem, proposed: TreeItem?, childIndex: Int) -> DropTarget? {
        guard canDrag(item) else { return nil }
        if case .project = item, let proposed, proposed == item || isDescendant(proposed, of: item) { return nil }
        let list = children(of: proposed)
        func isOpenTask(_ child: TreeItem) -> Bool {
            if case .task(let uid) = child { return tasks[uid]?.completedAt == nil }
            return false
        }
        let projectCount = list.filter(\.isProject).count
        let openCount = list.filter(isOpenTask).count
        let parentUID = proposed?.uid

        if childIndex < 0 {
            // On a row: inside it, at the bottom of the dragged row's kind.
            switch (proposed, item) {
            case (.inbox?, .task), (.project?, .task):
                return DropTarget(row: proposed, childIndex: nil, parent: parentUID,
                                  position: list.filter { isOpenTask($0) && $0 != item }.count)
            case (.project?, .project):
                return DropTarget(row: proposed, childIndex: nil, parent: parentUID,
                                  position: list.filter { $0.isProject && $0 != item }.count)
            default:
                return nil
            }
        }

        switch (proposed, item) {
        case (nil, .task):
            // Between top-level rows: a task can only go into «Входящие».
            return dropTarget(for: item, proposed: .inbox, childIndex: -1)
        case (nil, .project):
            // Never above «Входящие».
            let index = min(max(childIndex, 1), list.count)
            return DropTarget(row: nil, childIndex: index, parent: nil,
                              position: list[..<index].filter { $0.isProject && $0 != item }.count)
        case (.inbox?, .project), (.task?, _):
            return nil
        case (_, .task):
            let index = min(max(childIndex, projectCount), projectCount + openCount)
            return DropTarget(row: proposed, childIndex: index, parent: parentUID,
                              position: list[projectCount..<index].filter { $0 != item }.count)
        case (_, .project):
            let index = min(childIndex, projectCount)
            return DropTarget(row: proposed, childIndex: index, parent: parentUID,
                              position: list[..<index].filter { $0 != item }.count)
        case (_, .inbox):
            return nil
        }
    }
}
