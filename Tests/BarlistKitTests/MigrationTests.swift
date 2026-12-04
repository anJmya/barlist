import CoreData
import Foundation
import SwiftData
import Testing
@testable import BarlistKit

/// The schema as it was before S-060 (no `TaskItem.dueDate`), built as a
/// plain Core Data model, to make a store like the ones people have now.
/// Not as `@Model` classes: two Swift classes for one entity name in the
/// same test process make SwiftData trap in the other tests.
private enum SchemaBeforeDueDate {
    static func model() -> NSManagedObjectModel {
        func attribute(_ name: String, _ type: NSAttributeDescription.AttributeType, optional: Bool = false) -> NSAttributeDescription {
            let attribute = NSAttributeDescription()
            attribute.name = name
            attribute.type = type
            attribute.isOptional = optional
            return attribute
        }
        func relationship(_ name: String, to entity: NSEntityDescription, many: Bool, cascade: Bool = false) -> NSRelationshipDescription {
            let relationship = NSRelationshipDescription()
            relationship.name = name
            relationship.destinationEntity = entity
            relationship.isOptional = true
            relationship.minCount = 0
            relationship.maxCount = many ? 0 : 1
            relationship.deleteRule = cascade ? .cascadeDeleteRule : .nullifyDeleteRule
            return relationship
        }
        let project = NSEntityDescription()
        project.name = "Project"
        let task = NSEntityDescription()
        task.name = "TaskItem"
        let event = NSEntityDescription()
        event.name = "TaskEvent"

        let parent = relationship("parent", to: project, many: false)
        let children = relationship("children", to: project, many: true, cascade: true)
        parent.inverseRelationship = children
        children.inverseRelationship = parent
        let tasks = relationship("tasks", to: task, many: true, cascade: true)
        let owner = relationship("project", to: project, many: false)
        tasks.inverseRelationship = owner
        owner.inverseRelationship = tasks

        project.properties = [attribute("uid", .uuid), attribute("title", .string), attribute("sortIndex", .double),
                              attribute("isExpanded", .boolean), attribute("createdAt", .date),
                              attribute("deletedAt", .date, optional: true), parent, children, tasks]
        task.properties = [attribute("uid", .uuid), attribute("title", .string), attribute("sortIndex", .double),
                           attribute("createdAt", .date), attribute("completedAt", .date, optional: true),
                           attribute("deletedAt", .date, optional: true), owner]
        event.properties = [attribute("uid", .uuid), attribute("taskUID", .uuid, optional: true), attribute("kindRaw", .string),
                            attribute("taskTitle", .string), attribute("projectPath", .string), attribute("date", .date)]
        let model = NSManagedObjectModel()
        model.entities = [project, task, event]
        return model
    }

    /// A store at `url` with a project, a task in it and its event.
    static func makeStore(at url: URL) throws {
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model())
        let store = try coordinator.addPersistentStore(type: .sqlite, at: url)
        let context = NSManagedObjectContext(.mainQueue)
        context.persistentStoreCoordinator = coordinator
        let project = NSEntityDescription.insertNewObject(forEntityName: "Project", into: context)
        project.setValuesForKeys(["uid": UUID(), "title": "Работа", "sortIndex": 0.0, "isExpanded": false, "createdAt": Date.now])
        let task = NSEntityDescription.insertNewObject(forEntityName: "TaskItem", into: context)
        task.setValuesForKeys(["uid": UUID(), "title": "Старая задача", "sortIndex": 0.0, "createdAt": Date.now, "project": project])
        let event = NSEntityDescription.insertNewObject(forEntityName: "TaskEvent", into: context)
        event.setValuesForKeys(["uid": UUID(), "kindRaw": "created", "taskTitle": "Старая задача", "projectPath": "Работа", "date": Date.now])
        try context.save()
        try coordinator.remove(store)
    }
}

@MainActor
@Suite("S-060 A store from before due dates", .serialized)
struct MigrationTests {
    @Test("A store made without `dueDate` opens; its tasks have no due date and can get one")
    func opensOldStore() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "BarlistMigration-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "Barlist.store")
        try SchemaBeforeDueDate.makeStore(at: url)
        let container = try BarlistSchema.container(url: url)
        let tasks = try container.mainContext.fetch(FetchDescriptor<TaskItem>())
        #expect(tasks.map(\.title) == ["Старая задача"])
        #expect(tasks.first?.dueDate == nil)
        #expect(tasks.first?.project?.title == "Работа")
        #expect(try container.mainContext.fetchCount(FetchDescriptor<TaskEvent>()) == 1)
        let store = TaskStore(context: container.mainContext, now: { DueCalendar.today })
        store.calendar = DueCalendar.calendar
        let uid = try #require(tasks.first).uid
        #expect(store.rename(uid, to: "Старая задача 20.12"))
        #expect(store.task(uid)?.dueDate == DueCalendar.day(2026, 12, 20))
    }
}
