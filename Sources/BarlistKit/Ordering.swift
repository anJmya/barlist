import Foundation
import SwiftData

/// Order of rows. To-many relationships are unordered (and CloudKit keeps
/// them so), so every row carries a `sortIndex`: smaller is higher.
/// Ties fall back to the newer `createdAt` first, so the order is total.
public enum Ordering {
    /// The index for a new row at the top of a list.
    public static func indexAtTop(of indices: [Double]) -> Double {
        (indices.min() ?? 1) - 1
    }

    /// The index for a new row at the bottom of a list.
    public static func indexAtBottom(of indices: [Double]) -> Double {
        (indices.max() ?? -1) + 1
    }

    /// An index between two neighbors, so a move writes only the moved row.
    /// nil on either side means the top or bottom edge.
    public static func index(between above: Double?, and below: Double?) -> Double {
        switch (above, below) {
        case let (a?, b?): (a + b) / 2
        case let (a?, nil): a + 1
        case let (nil, b?): b - 1
        case (nil, nil): 0
        }
    }

    public static func sorted(_ tasks: [TaskItem]) -> [TaskItem] {
        tasks.sorted { ($0.sortIndex, $1.createdAt) < ($1.sortIndex, $0.createdAt) }
    }

    public static func sorted(_ projects: [Project]) -> [Project] {
        projects.sorted { ($0.sortIndex, $1.createdAt) < ($1.sortIndex, $0.createdAt) }
    }
}

/// Reads the store needs in more than one place.
public enum Queries {
    /// Open tasks in «Входящие», in list order.
    public static func inboxTasks(in context: ModelContext) throws -> [TaskItem] {
        let noDate: Date? = nil
        let open: Predicate<TaskItem> = #Predicate { task in
            task.project == nil && (task.completedAt == noDate && task.deletedAt == noDate)
        }
        return try context.fetch(FetchDescriptor(predicate: open, sortBy: taskOrder))
    }

    /// Top-level projects that are not deleted, in tree order.
    public static func rootProjects(in context: ModelContext) throws -> [Project] {
        let noDate: Date? = nil
        let roots: Predicate<Project> = #Predicate { project in
            project.parent == nil && project.deletedAt == noDate
        }
        return try context.fetch(FetchDescriptor(predicate: roots, sortBy: projectOrder))
    }

    /// `sortIndex`, then newest first: the same order as `Ordering.sorted`.
    public static let taskOrder: [SortDescriptor<TaskItem>] = [
        SortDescriptor(\TaskItem.sortIndex), SortDescriptor(\TaskItem.createdAt, order: .reverse),
    ]
    public static let projectOrder: [SortDescriptor<Project>] = [
        SortDescriptor(\Project.sortIndex), SortDescriptor(\Project.createdAt, order: .reverse),
    ]

    /// "Работа / Сайт" for a task in Сайт inside Работа; "" for «Входящие».
    /// The add field shows the same path with " › " (S-013).
    public static func path(of project: Project?, separator: String = " / ") -> String {
        var titles: [String] = []
        var node = project
        while let current = node {
            titles.insert(current.title, at: 0)
            node = current.parent
        }
        return titles.joined(separator: separator)
    }
}
