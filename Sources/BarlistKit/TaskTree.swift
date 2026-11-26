import Foundation
import SwiftData

/// One row of the Tasks page tree (S-010): «Входящие», a project or a task.
public enum TreeItem: Hashable, Sendable, CustomStringConvertible {
    case inbox
    case project(UUID)
    case task(UUID)

    public var uid: UUID? {
        switch self {
        case .inbox: nil
        case .project(let uid), .task(let uid): uid
        }
    }

    public var isTask: Bool { if case .task = self { true } else { false } }
    public var isProject: Bool { if case .project = self { true } else { false } }
    /// Rows with a disclosure triangle.
    public var isContainer: Bool { !isTask }

    public var description: String {
        switch self {
        case .inbox: "inbox"
        case .project(let uid): "project(\(uid.uuidString.prefix(8)))"
        case .task(let uid): "task(\(uid.uuidString.prefix(8)))"
        }
    }
}

/// What the Tasks page shows, read from the store in one pass: «Входящие»
/// first, then the top-level projects. Inside a project its subprojects come
/// first, then its tasks, each in `sortIndex` order. Only open tasks are in
/// the tree, plus done tasks still in their 2-second grace (`held`). Deleted
/// projects and everything under them are left out.
@MainActor
public struct TaskTree {
    public private(set) var children: [TreeItem?: [TreeItem]] = [nil: [.inbox], .inbox: []]
    public private(set) var parents: [TreeItem: TreeItem] = [:]
    /// Open tasks in the whole subtree (done rows in their grace not counted).
    public private(set) var openCounts: [TreeItem: Int] = [:]
    public private(set) var tasks: [UUID: TaskItem] = [:]
    public private(set) var projects: [UUID: Project] = [:]

    public init() {}

    /// `keepingDoneSince` (S-043 «Никогда»): tasks done at or after that date
    /// stay too, after the open tasks of their project, in the order they were done.
    public init(context: ModelContext, held: Set<UUID> = [], keepingDoneSince since: Date? = nil) {
        let noDate: Date? = nil
        let liveProjects = (try? context.fetch(FetchDescriptor<Project>(predicate: #Predicate { $0.deletedAt == noDate }))) ?? []
        let open = (try? context.fetch(FetchDescriptor<TaskItem>(predicate: #Predicate { task in
            task.completedAt == noDate && task.deletedAt == noDate
        }))) ?? []
        var shown = open
        for uid in held where !open.contains(where: { $0.uid == uid }) {
            var descriptor = FetchDescriptor<TaskItem>(predicate: #Predicate { $0.uid == uid })
            descriptor.fetchLimit = 1
            if let task = try? context.fetch(descriptor).first, task.deletedAt == nil { shown.append(task) }
        }
        var kept: [TaskItem] = []
        if let since {
            let done = (try? context.fetch(FetchDescriptor<TaskItem>(predicate: #Predicate { task in
                task.completedAt != noDate && task.deletedAt == noDate
            }))) ?? []
            kept = done.filter { task in
                !held.contains(task.uid) && (task.completedAt ?? .distantPast) >= since
            }
            shown.removeAll { task in kept.contains { $0.uid == task.uid } }
        }

        // A project shows when it and all its parents are not deleted.
        let byUID = Dictionary(liveProjects.map { ($0.uid, $0) }, uniquingKeysWith: { first, _ in first })
        func visible(_ project: Project) -> Bool {
            var node: Project? = project
            var depth = 0
            while let current = node {
                guard current.deletedAt == nil, byUID[current.uid] != nil else { return false }
                node = current.parent
                depth += 1
                if depth > 10_000 { return false }  // a cycle; never made by the app
            }
            return true
        }
        let shownProjects = liveProjects.filter(visible)
        projects = Dictionary(shownProjects.map { ($0.uid, $0) }, uniquingKeysWith: { first, _ in first })

        var subprojects: [UUID?: [Project]] = [:]
        for project in shownProjects { subprojects[project.parent?.uid, default: []].append(project) }
        var listTasks: [UUID?: [TaskItem]] = [:]
        var doneTasks: [UUID?: [TaskItem]] = [:]
        for task in shown + kept {
            let owner = task.project?.uid
            if let owner, projects[owner] == nil { continue }  // in a deleted project
            if task.completedAt != nil, !held.contains(task.uid) {
                doneTasks[owner, default: []].append(task)
            } else {
                listTasks[owner, default: []].append(task)
            }
            tasks[task.uid] = task
        }

        func taskItems(_ owner: UUID?) -> [TreeItem] {
            Ordering.sorted(listTasks[owner] ?? []).map { .task($0.uid) }
                + (doneTasks[owner] ?? []).sorted { ($0.completedAt ?? .distantPast) < ($1.completedAt ?? .distantPast) }.map { .task($0.uid) }
        }

        func items(_ owner: UUID?) -> [TreeItem] {
            Ordering.sorted(subprojects[owner] ?? []).map { .project($0.uid) } + taskItems(owner)
        }
        children = [nil: [.inbox] + Ordering.sorted(subprojects[nil] ?? []).map { .project($0.uid) },
                    .inbox: taskItems(nil)]
        for project in shownProjects { children[.project(project.uid)] = items(project.uid) }
        for (parent, list) in children {
            guard let parent else { continue }
            for child in list { parents[child] = parent }
        }

        // Open counts, from the leaves up.
        func count(_ item: TreeItem) -> Int {
            if let known = openCounts[item] { return known }
            var total = 0
            for child in children[item] ?? [] {
                switch child {
                case .task(let uid): if tasks[uid]?.completedAt == nil { total += 1 }
                default: total += count(child)
                }
            }
            openCounts[item] = total
            return total
        }
        _ = count(.inbox)
        for project in shownProjects { _ = count(.project(project.uid)) }
    }

    public func children(of item: TreeItem?) -> [TreeItem] { children[item] ?? [] }
    public func parent(of item: TreeItem) -> TreeItem? { parents[item] }
    public func contains(_ item: TreeItem) -> Bool { item == .inbox || parents[item] != nil }
    public func task(_ uid: UUID) -> TaskItem? { tasks[uid] }
    public func project(_ uid: UUID) -> Project? { projects[uid] }
    public func openCount(_ item: TreeItem) -> Int { openCounts[item] ?? 0 }

    /// Every project under `item`, at any depth.
    public func descendantProjects(of item: TreeItem) -> [TreeItem] {
        children(of: item).filter(\.isProject).flatMap { [$0] + descendantProjects(of: $0) }
    }

    /// True when `item` sits somewhere under `ancestor`.
    public func isDescendant(_ item: TreeItem, of ancestor: TreeItem) -> Bool {
        var node = parent(of: item)
        while let current = node {
            if current == ancestor { return true }
            node = parent(of: current)
        }
        return false
    }

    /// 0 for «Входящие» and top-level projects.
    public func level(of item: TreeItem) -> Int {
        var depth = 0
        var node = parent(of: item)
        while let current = node {
            depth += 1
            node = parent(of: current)
        }
        return depth
    }

    /// S-032: the tree narrowed to what `query` finds. A task or project
    /// matches when every word of the query is in its title or in the titles
    /// of the projects above it (History's rule: no case, «ё» as «е»), so a
    /// found project brings everything inside it. The projects above a match
    /// stay, to show where it is; «Входящие» stays only with a match in it.
    /// Open counts stay those of the whole tree. A blank query changes nothing.
    public func filtered(matching query: String) -> TaskTree {
        let words = Search.words(query)
        guard !words.isEmpty else { return self }
        var kept: Set<TreeItem> = []
        func walk(_ item: TreeItem, path: String) -> Bool {
            let title = self.title(of: item)
            let text = "\(path) \(title)"
            var keep = Search.matches(words, in: text)
            for child in children(of: item) where walk(child, path: text) { keep = true }
            if keep { kept.insert(item) }
            return keep
        }
        for top in children(of: nil) { _ = walk(top, path: "") }
        var result = self
        result.children = children.reduce(into: [:]) { list, entry in
            guard entry.key == nil || kept.contains(entry.key!) else { return }
            list[entry.key] = entry.value.filter(kept.contains)
        }
        result.parents = parents.filter { kept.contains($0.key) }
        return result
    }

    /// «Входящие», or the title of a project or task.
    public func title(of item: TreeItem) -> String {
        switch item {
        case .inbox: "Входящие"
        case .project(let uid): projects[uid]?.title ?? ""
        case .task(let uid): tasks[uid]?.title ?? ""
        }
    }

    /// The rows on screen, top to bottom, given which containers are open.
    public func visibleRows(isExpanded: (TreeItem) -> Bool) -> [TreeItem] {
        var rows: [TreeItem] = []
        func walk(_ items: [TreeItem]) {
            for item in items {
                rows.append(item)
                if item.isContainer, isExpanded(item) { walk(children(of: item)) }
            }
        }
        walk(children(of: nil))
        return rows
    }
}
