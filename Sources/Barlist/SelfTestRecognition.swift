import AppKit
import BarlistKit

/// Self-test steps for M7 Recognition: the due date from the text (S-060),
/// the due date in the row (S-061), the phone number to copy (S-062).
extension SelfTest {
    // MARK: S-060

    static func dueDateChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        let tasks = delegate.tasks
        let store = tasks.store
        await openPanel(delegate)
        guard let outline = panel.contentView.flatMap({ Snapshot.findOutline(in: $0) }) else {
            check("S-060 setup: the outline", false)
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
        let today = store.now()
        let december20 = DueDateParser.date(day: 20, month: 12, year: nil, today: today)
        let december25 = DueDateParser.date(day: 25, month: 12, year: nil, today: today)

        // Typed into «Новая задача», as a person types it.
        tasks.focusNewTask()
        tasks.setExpanded(.inbox, true)
        await waitUntil { fieldEditorOwner(panel) === tasks.addField }
        typeText("20 декабря созвониться с директором Симплекс +79264265555", into: panel)
        press(.return, in: panel)
        await waitUntil { tasks.rows.first?.title.hasPrefix("Созвониться") == true }
        let task = tasks.rows.first
        check("S-060 «20 декабря созвониться…» adds «Созвониться с директором Симплекс +79264265555» due 20 December",
              task?.title == "Созвониться с директором Симплекс +79264265555" && task?.dueDate == december20 && december20 != nil,
              "«\(task?.title ?? "nil")» due \(task?.dueDate.map { "\($0)" } ?? "nil")")
        guard let task else { return }
        let item = TreeItem.task(task.uid)
        let plain = store.add("Позвонить завтра в понедельник")
        check("S-060 a task without an explicit date is plain text", plain?.title == "Позвонить завтра в понедельник" && plain?.dueDate == nil)

        // Rename with a new date: new due date, the date leaves the title.
        await synced()
        tasks.select(item)
        press(.return, in: panel)
        await waitUntil(timeout: 2) { tasks.renameField != nil && fieldEditorOwner(panel) === tasks.renameField }
        let shown = tasks.renameField?.stringValue
        tasks.renameField?.currentEditor()?.selectAll(nil)
        typeText("Созвониться с директором 25.12", into: panel)
        press(.return, in: panel)
        await waitUntil { tasks.editing == nil }
        check("S-060 the rename field shows the title without the date; renaming with «25.12» moves the due date and drops the date from the title",
              shown == "Созвониться с директором Симплекс +79264265555" && task.title == "Созвониться с директором" && task.dueDate == december25,
              "field «\(shown ?? "nil")», «\(task.title)» due \(task.dueDate.map { "\($0)" } ?? "nil")")
        sendKeyEquivalent("z", in: panel)
        check("S-007 ⌘Z after the rename brings back the title and the due date together",
              task.title == "Созвониться с директором Симплекс +79264265555" && task.dueDate == december20)

        // «Убрать срок» in the row menu and the «…» menu, ⇧⌘D, then ⌘Z.
        await synced()
        let clear = rowMenu(item)?.items.first { $0.title == "Убрать срок" }
        check("S-060 the row menu offers «Убрать срок» with ⇧⌘D for a task with a due date, not for one without",
              clear?.keyEquivalent == "d" && clear?.keyEquivalentModifierMask == [.command, .shift] && clear?.isEnabled == true
              && plain.flatMap { rowMenu(.task($0.uid)) }?.items.contains { $0.title == "Убрать срок" } == false)
        run(clear)
        check("S-060 «Убрать срок» removes the due date, keeps the title; «Отменить изменение срока»",
              task.dueDate == nil && task.title == "Созвониться с директором Симплекс +79264265555"
              && tasks.undoManager.undoMenuItemTitle == "Отменить изменение срока")
        sendKeyEquivalent("z", in: panel)
        check("S-007 ⌘Z brings the due date back", task.dueDate == december20)
        tasks.select(item)
        let footer = FooterMenu.make(for: tasks).items.first { $0.title == "Убрать срок" }
        sendKeyEquivalent("d", shift: true, in: panel)
        check("S-060 «…» has «Убрать срок» for the selected task; ⇧⌘D does it",
              footer?.isEnabled == true && footer?.keyEquivalent == "d" && task.dueDate == nil, "due \(task.dueDate.map { "\($0)" } ?? "nil")")
        sendKeyEquivalent("z", in: panel)
        check("S-060 the order stays as people set it: the new task is still on top",
              task.dueDate == december20 && tasks.rows.first?.uid == plain?.uid && tasks.rows.dropFirst().first?.uid == task.uid)

        store.delete(task.uid)
        if let plain { store.delete(plain.uid) }
        controller.close()
    }
}
