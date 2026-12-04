import Foundation
import SwiftData

// The data model from docs/BRIEF.md ("Data"). CloudKit-ready from day one:
// every relationship is optional and has an inverse, every attribute has a
// default, nothing is `.unique`, no `.deny` delete rule. To-many relationships
// are unordered, so order lives in `sortIndex`. A later schema may only add.

/// A folder in the tree. Holds tasks and sub-projects (Подпроект).
@Model
public final class Project {
    /// Stable identity for selection, undo and History. `persistentModelID`
    /// changes on the first save, so it cannot be used for lookups.
    public var uid: UUID = UUID()
    public var title: String = ""
    /// nil for a top-level project.
    @Relationship(inverse: \Project.children)
    public var parent: Project?
    /// Unordered; sort by `sortIndex`. Deleting a project for good (Очистить Историю)
    /// takes its subtree with it; everyday deletion is soft (`deletedAt`).
    @Relationship(deleteRule: .cascade)
    public var children: [Project]? = []
    /// Unordered; sort by `sortIndex`. Inverse of `TaskItem.project`.
    @Relationship(deleteRule: .cascade, inverse: \TaskItem.project)
    public var tasks: [TaskItem]? = []
    public var sortIndex: Double = 0
    public var isExpanded: Bool = false
    public var createdAt: Date = Date.now
    public var deletedAt: Date?

    public init(title: String, parent: Project? = nil, sortIndex: Double = 0, createdAt: Date = .now) {
        self.title = title
        self.parent = parent
        self.sortIndex = sortIndex
        self.createdAt = createdAt
    }
}

/// One task (Задача). `project == nil` means it lives in «Входящие».
@Model
public final class TaskItem {
    /// Stable identity for selection, undo and History restore.
    public var uid: UUID = UUID()
    public var title: String = ""
    public var project: Project?
    public var sortIndex: Double = 0
    public var createdAt: Date = Date.now
    public var completedAt: Date?
    public var deletedAt: Date?
    /// S-060: the day the task is due, at the start of that day; nil: no due date.
    /// Optional, so a store made before it opens with a lightweight migration.
    public var dueDate: Date?

    public init(title: String, project: Project? = nil, sortIndex: Double = 0, createdAt: Date = .now, dueDate: Date? = nil) {
        self.title = title
        self.project = project
        self.sortIndex = sortIndex
        self.createdAt = createdAt
        self.dueDate = dueDate
    }

    public var isInInbox: Bool { project == nil }
    /// Shown on the Tasks page: not completed and not deleted.
    public var isOpen: Bool { completedAt == nil && deletedAt == nil }
}

/// What happened to a task. Stored as its raw string (`TaskEvent.kindRaw`),
/// because SwiftData predicates cannot read Codable enums.
public enum TaskEventKind: String, CaseIterable, Sendable {
    case created, completed, uncompleted, deleted, restored, renamed
}

/// One line of the History journal. Keeps the title and project path as text,
/// so the journal still reads right after the task or project changes.
@Model
public final class TaskEvent {
    public var uid: UUID = UUID()
    /// The task this line is about (`TaskItem.uid`), so History can restore it.
    /// nil only for a line whose task is unknown.
    public var taskUID: UUID?
    public var kindRaw: String = TaskEventKind.created.rawValue
    public var taskTitle: String = ""
    /// Project titles from the root, like "Работа / Сайт"; "" for «Входящие».
    public var projectPath: String = ""
    public var date: Date = Date.now

    public init(kind: TaskEventKind, taskUID: UUID? = nil, taskTitle: String, projectPath: String, date: Date = .now) {
        self.taskUID = taskUID
        self.kindRaw = kind.rawValue
        self.taskTitle = taskTitle
        self.projectPath = projectPath
        self.date = date
    }

    public var kind: TaskEventKind {
        get { TaskEventKind(rawValue: kindRaw) ?? .created }
        set { kindRaw = newValue.rawValue }
    }
}

/// The schema the app opens. Tests open the same one.
public enum BarlistSchema {
    public static let models: [any PersistentModel.Type] = [Project.self, TaskItem.self, TaskEvent.self]
    public static var schema: Schema { Schema(models) }

    /// A container on `url`, or in memory for tests. CloudKit stays off in v1
    /// (BRIEF: "Not in version one"); the schema is ready for it.
    public static func container(url: URL? = nil) throws -> ModelContainer {
        let configuration = url.map { ModelConfiguration(schema: schema, url: $0, cloudKitDatabase: .none) }
            ?? ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: configuration)
    }
}
