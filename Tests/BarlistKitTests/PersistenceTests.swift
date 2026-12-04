import Foundation
import SwiftData
import Testing
@testable import BarlistKit

/// A store file in a fresh temporary folder, removed after the test.
private struct TempStore {
    let dir = FileManager.default.temporaryDirectory.appending(path: "BarlistTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    var url: URL { dir.appending(path: "Barlist.store") }

    init() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    func remove() { try? FileManager.default.removeItem(at: dir) }
}

@MainActor
@Suite("Persistence", .serialized)
struct PersistenceTests {
    @Test("Tasks keep their sortIndex order after the container reopens")
    func orderSurvivesRestart() throws {
        let store = try TempStore()
        defer { store.remove() }
        let titles = ["Позвонить Анне", "Купить хлеб", "Записаться к стоматологу"]
        do {
            let container = try BarlistSchema.container(url: store.url)
            let context = container.mainContext
            // Inserted in reverse, so only sortIndex can produce the right order.
            for (index, title) in titles.enumerated().reversed() {
                context.insert(TaskItem(title: title, sortIndex: Double(index)))
            }
            try context.save()
        }
        let reopened = try BarlistSchema.container(url: store.url)
        let tasks = try Queries.inboxTasks(in: reopened.mainContext)
        #expect(tasks.map(\.title) == titles)
    }

    @Test("A task added at the top stays on top after a restart")
    func topInsertSurvivesRestart() throws {
        let store = try TempStore()
        defer { store.remove() }
        do {
            let container = try BarlistSchema.container(url: store.url)
            let context = container.mainContext
            context.insert(TaskItem(title: "Старая", sortIndex: 0))
            context.insert(TaskItem(title: "Вторая", sortIndex: 1))
            try context.save()
            let indices = try Queries.inboxTasks(in: context).map(\.sortIndex)
            context.insert(TaskItem(title: "Новая", sortIndex: Ordering.indexAtTop(of: indices)))
            try context.save()
        }
        let container = try BarlistSchema.container(url: store.url)
        let context = container.mainContext
        #expect(try Queries.inboxTasks(in: context).map(\.title) == ["Новая", "Старая", "Вторая"])
    }

    @Test("Projects, sub-projects, tasks and events survive a restart with their links")
    func treeSurvivesRestart() throws {
        let store = try TempStore()
        defer { store.remove() }
        let done = Date(timeIntervalSince1970: 1_790_000_000)
        do {
            let container = try BarlistSchema.container(url: store.url)
            let context = container.mainContext
            let work = Project(title: "Работа", sortIndex: 0)
            let site = Project(title: "Сайт", parent: work, sortIndex: 0)
            let home = Project(title: "Дом", sortIndex: 1)
            context.insert(work)
            context.insert(site)
            context.insert(home)
            let task = TaskItem(title: "Обновить главную", project: site)
            task.completedAt = done
            context.insert(task)
            context.insert(TaskEvent(kind: .completed, taskTitle: task.title, projectPath: Queries.path(of: site), date: done))
            try context.save()
        }
        let container = try BarlistSchema.container(url: store.url)
        let context = container.mainContext
        let roots = try Queries.rootProjects(in: context)
        #expect(roots.map(\.title) == ["Работа", "Дом"])
        let site = try #require(roots.first?.children?.first)
        #expect(site.title == "Сайт")
        #expect(site.parent?.title == "Работа")
        let task = try #require(site.tasks?.first)
        #expect(task.completedAt == done)
        #expect(task.project?.title == "Сайт")
        let events = try context.fetch(FetchDescriptor<TaskEvent>())
        #expect(events.count == 1)
        #expect(events.first?.kind == .completed)
        #expect(events.first?.projectPath == "Работа / Сайт")
    }

    @Test("Completed and deleted tasks stay in the store but leave «Входящие»")
    func softStatesStayStored() throws {
        let container = try BarlistSchema.container()
        let context = container.mainContext
        let open = TaskItem(title: "Открытая", sortIndex: 0)
        let done = TaskItem(title: "Выполненная", sortIndex: 1)
        done.completedAt = .now
        let gone = TaskItem(title: "Удалённая", sortIndex: 2)
        gone.deletedAt = .now
        [open, done, gone].forEach(context.insert)
        try context.save()
        #expect(try Queries.inboxTasks(in: context).map(\.title) == ["Открытая"])
        #expect(try context.fetchCount(FetchDescriptor<TaskItem>()) == 3)
    }

    @Test("uid stays the same after save and reopen, and events link to their task")
    func uidIsStable() throws {
        let store = try TempStore()
        defer { store.remove() }
        let uids: (UUID, UUID)
        do {
            let container = try BarlistSchema.container(url: store.url)
            let context = container.mainContext
            let task = TaskItem(title: "Позвонить Анне")
            let project = Project(title: "Работа")
            uids = (task.uid, project.uid)
            context.insert(task)
            context.insert(project)
            context.insert(TaskEvent(kind: .created, taskUID: task.uid, taskTitle: task.title, projectPath: ""))
            try context.save()
        }
        let container = try BarlistSchema.container(url: store.url)
        let context = container.mainContext
        let tasks = try context.fetch(FetchDescriptor<TaskItem>())
        let projects = try context.fetch(FetchDescriptor<Project>())
        let events = try context.fetch(FetchDescriptor<TaskEvent>())
        #expect(tasks.map(\.uid) == [uids.0])
        #expect(projects.map(\.uid) == [uids.1])
        #expect(events.first?.taskUID == uids.0)
        #expect(tasks.first?.uid != events.first?.uid)
    }

    @Test("Equal sortIndex falls back to the newer task first")
    func tiesBreakByNewest() throws {
        let container = try BarlistSchema.container()
        let context = container.mainContext
        context.insert(TaskItem(title: "Раньше", sortIndex: 0, createdAt: Date(timeIntervalSince1970: 100)))
        context.insert(TaskItem(title: "Позже", sortIndex: 0, createdAt: Date(timeIntervalSince1970: 200)))
        try context.save()
        let fetched = try Queries.inboxTasks(in: context)
        #expect(fetched.map(\.title) == ["Позже", "Раньше"])
        #expect(Ordering.sorted(fetched.reversed()).map(\.title) == ["Позже", "Раньше"])
    }
}

@Suite("Ordering")
struct OrderingTests {
    @Test("Index between neighbors", arguments: [
        (Double?.some(1), Double?.some(2), 1.5),
        (nil, 0, -1),
        (3, nil, 4),
        (nil, nil, 0),
    ])
    func between(above: Double?, below: Double?, expected: Double) {
        #expect(Ordering.index(between: above, and: below) == expected)
    }

    @Test("Top and bottom of a list")
    func edges() {
        #expect(Ordering.indexAtTop(of: [0, 1, 2]) == -1)
        #expect(Ordering.indexAtBottom(of: [0, 1, 2]) == 3)
        #expect(Ordering.indexAtTop(of: []) == 0)
        #expect(Ordering.indexAtBottom(of: []) == 0)
    }
}

/// CloudKit rules from docs/BRIEF.md ("Data"): optional relationships with
/// inverses, defaults on every attribute, no `.unique`, no `.deny`.
@Suite("CloudKit-ready schema")
struct SchemaTests {
    private let schema = BarlistSchema.schema

    @Test("The schema has exactly Project, TaskItem and TaskEvent")
    func entities() {
        #expect(Set(schema.entities.map(\.name)) == ["Project", "TaskItem", "TaskEvent"])
    }

    @Test("Attributes match docs/BRIEF.md")
    func attributes() {
        let names = Dictionary(uniqueKeysWithValues: schema.entities.map { ($0.name, Set($0.attributes.map(\.name))) })
        #expect(names["Project"] == ["uid", "title", "sortIndex", "isExpanded", "createdAt", "deletedAt"])
        #expect(names["TaskItem"] == ["uid", "title", "sortIndex", "createdAt", "completedAt", "deletedAt", "dueDate"])
        #expect(names["TaskEvent"] == ["uid", "taskUID", "kindRaw", "taskTitle", "projectPath", "date"])
    }

    @Test("Relationships are optional, have inverses and never deny")
    func relationships() {
        let all = schema.entities.flatMap { entity in entity.relationships.map { (entity.name, $0) } }
        #expect(Set(all.map { "\($0.0).\($0.1.name)" }) == ["Project.parent", "Project.children", "Project.tasks", "TaskItem.project"])
        for (entity, relationship) in all {
            #expect(relationship.isOptional, "\(entity).\(relationship.name) must be optional")
            #expect(relationship.inverseName != nil, "\(entity).\(relationship.name) needs an inverse")
            #expect(relationship.deleteRule != .deny, "\(entity).\(relationship.name) must not use .deny")
            #expect(!relationship.isUnique, "\(entity).\(relationship.name) must not be unique")
        }
    }

    @Test("Every attribute is optional or has a default, and none is unique")
    func attributeRules() {
        for entity in schema.entities {
            for attribute in entity.attributes {
                #expect(!attribute.isUnique, "\(entity.name).\(attribute.name) must not be unique")
                #expect(attribute.isOptional || attribute.defaultValue != nil,
                        "\(entity.name).\(attribute.name) needs a default value")
            }
        }
    }

    @Test("Event kinds round-trip through their stored string")
    func eventKinds() {
        for kind in TaskEventKind.allCases {
            let event = TaskEvent(kind: kind, taskTitle: "", projectPath: "")
            #expect(event.kindRaw == kind.rawValue)
            #expect(event.kind == kind)
        }
        #expect(Set(TaskEventKind.allCases.map(\.rawValue)) == ["created", "completed", "uncompleted", "deleted", "restored", "renamed"])
    }
}
