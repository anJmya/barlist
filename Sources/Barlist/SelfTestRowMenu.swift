import AppKit
import BarlistKit

/// Self-test steps for S-051: the row's context menu, with its shortcuts
/// and «Переместить в» with the project tree.
extension SelfTest {
    static func rowMenuChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        let tasks = delegate.tasks
        let store = tasks.store
        await openPanel(delegate)
        guard let outline = panel.contentView.flatMap({ Snapshot.findOutline(in: $0) }) else {
            check("S-051 setup: the outline", false)
            return
        }
        func rows() -> [TreeItem] { (0..<outline.numberOfRows).compactMap { (outline.item(atRow: $0) as? TreeNode)?.item } }
        func synced() async { await waitUntil { rows() == tasks.visible } }
        func rowMenu(_ item: TreeItem) -> NSMenu? {
            guard let row = rows().firstIndex(of: item) else { return nil }
            return outline.menuProvider?(row)
        }
        func run(_ item: NSMenuItem?) {
            if let item, let action = item.action { NSApp.sendAction(action, to: item.target, from: item) }
        }

        tasks.focusNewTask()
        let goal = store.beginNewProject(in: nil)
        store.finishNewProject(goal.uid, title: "Цель")
        let sub = store.beginNewProject(in: goal.uid)
        store.finishNewProject(sub.uid, title: "Подцель")
        store.setExpanded([goal.uid], false)
        tasks.setExpanded(.inbox, true)
        guard let task = store.add("Переместить меня") else {
            check("S-051 setup: a task in «Входящие»", false)
            return
        }
        let item = TreeItem.task(task.uid)
        await synced()

        let menu = rowMenu(item)
        let entries = menu?.items.filter { !$0.isSeparatorItem } ?? []
        check("S-051 a task's menu shows its shortcuts: Return, Space, ⌘⌫, ⇧⌘N; «Переместить в» opens a submenu",
              entries.map(\.title) == ["Переименовать", "Выполнить", "Переместить в", "Удалить", "Новый проект"]
              && entries.map(\.keyEquivalent) == ["\r", " ", "", "\u{8}", "n"]
              && entries[0].keyEquivalentModifierMask == [] && entries[1].keyEquivalentModifierMask == []
              && entries[3].keyEquivalentModifierMask == [.command] && entries[4].keyEquivalentModifierMask == [.command, .shift]
              && entries[2].hasSubmenu && entries[2].isEnabled && tasks.selection == item,
              "\(entries.map { "\($0.title) [\($0.keyEquivalent)]" })")

        let choices = entries.count > 2 ? entries[2].submenu?.items.filter { !$0.isSeparatorItem } ?? [] : []
        func choice(_ title: String) -> NSMenuItem? { choices.first { $0.title == title } }
        check("S-051 «Переместить в» lists «Входящие» (checked: the task is there), then every project as a tree",
              choices.first?.title == "Входящие" && choices.first?.state == .on && choices.first?.isEnabled == false
              && choice("Цель")?.indentationLevel == 0 && choice("Подцель")?.indentationLevel == 2
              && choice("Подцель")?.isEnabled == true,
              "\(choices.map { "\($0.title)/\($0.indentationLevel)/\($0.isEnabled)" })")
        run(choice("Подцель"))
        await synced()
        check("S-051 picking a project moves the task there, opened and selected; ⌘Z «Отменить перемещение»",
              task.project?.uid == sub.uid && tasks.isExpanded(.project(goal.uid)) && tasks.selection == item
              && rows().contains(item) && tasks.undoManager.undoMenuItemTitle == "Отменить перемещение")
        sendKeyEquivalent("z", in: panel)
        await synced()
        check("S-007 ⌘Z puts the task back in «Входящие»", task.project == nil)

        let projectChoices = rowMenu(.project(sub.uid))?.items.first { $0.title == "Переместить в" }?.submenu?.items.filter { !$0.isSeparatorItem } ?? []
        func projectChoice(_ title: String) -> NSMenuItem? { projectChoices.first { $0.title == title } }
        check("S-051 for a project: «Верхний уровень» first; its own place is checked, itself cannot be picked",
              projectChoices.first?.title == "Верхний уровень" && projectChoices.first?.isEnabled == true
              && projectChoice("Цель")?.state == .on && projectChoice("Цель")?.isEnabled == false
              && projectChoice("Подцель")?.isEnabled == false, "\(projectChoices.map { "\($0.title)/\($0.isEnabled)" })")
        let goalChoices = rowMenu(.project(goal.uid))?.items.first { $0.title == "Переместить в" }?.submenu?.items.filter { !$0.isSeparatorItem } ?? []
        check("S-051 a project cannot go into its own subproject",
              goalChoices.first { $0.title == "Подцель" }?.isEnabled == false && goalChoices.first?.state == .on)

        run(rowMenu(item)?.items.first { $0.title == "Выполнить" })
        check("S-051 «Выполнить» in the row menu marks the task done; the menu then offers «Вернуть в работу»",
              task.completedAt != nil && rowMenu(item)?.items.contains { $0.title == "Вернуть в работу" } == true)
        tasks.toggleComplete(task.uid)
        store.deleteProject(goal.uid)
        store.delete(task.uid)
        controller.close()
    }
}
