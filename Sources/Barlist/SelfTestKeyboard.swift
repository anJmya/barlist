import AppKit
import BarlistKit

/// Self-test steps for M4 Speed on the Tasks page: arrows between the add
/// field and the tree, type-select (S-031).
extension SelfTest {
    static func openPanel(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        if panel.isVisible { controller.close() }
        try? await Task.sleep(for: .seconds(0.4))
        delegate.statusItem.item.button?.performClick(nil)
        try? await Task.sleep(for: .seconds(0.3))
        _ = await waitForKey(panel)
    }

    static func fieldEditorOwner(_ panel: NSWindow) -> NSTextField? {
        (panel.firstResponder as? NSTextView)?.delegate as? NSTextField
    }

    // MARK: S-031

    static func keyboardChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        let tasks = delegate.tasks
        let store = tasks.store
        let brush = store.add("Щётка зубная")
        let sorrel = store.add("Щавель")
        let wardrobe = store.beginNewProject(in: nil)
        _ = store.finishNewProject(wardrobe.uid, title: "Шкаф")
        tasks.setExpanded(.inbox, true)

        await openPanel(delegate)
        press(.down, in: panel)
        check("S-031 ↓ from the add field selects the first row", tasks.selection == .inbox && !(panel.firstResponder is NSText))
        press(.up, in: panel)
        check("S-031 ↑ on the first row goes back to the add field, nothing selected",
              tasks.selection == nil && fieldEditorOwner(panel) === tasks.addField)
        press(.down, in: panel)
        typeText("щ", into: panel)
        check("S-031 a letter in the tree selects the first row below that starts with it",
              sorrel.map { tasks.selection == .task($0.uid) } == true, "\(tasks.selection.map(tasks.title(of:)) ?? "nil")")
        typeText("ё", into: panel)
        check("S-031 letters typed together narrow it, «ё» as typed", brush.map { tasks.selection == .task($0.uid) } == true,
              "\(tasks.selection.map(tasks.title(of:)) ?? "nil")")
        try? await Task.sleep(for: .seconds(1.2))
        typeText("Ш", into: panel)
        check("S-031 after a pause a new letter starts again, ignoring case", tasks.selection == .project(wardrobe.uid),
              "\(tasks.selection.map(tasks.title(of:)) ?? "nil")")
        typeText("я", into: panel)
        check("S-031 no match keeps the selection; the letters never reach the add field",
              tasks.selection == .project(wardrobe.uid) && tasks.addField?.stringValue == "")
        try? await Task.sleep(for: .seconds(1.2))
        typeText("щ", into: panel)
        press(.space, in: panel)
        let completed = sorrel.map { store.task($0.uid)?.completedAt != nil } == true
        check("S-031 Space after type-select still marks the task done", completed)
        if completed, let sorrel { tasks.toggleComplete(sorrel.uid) }
        press(.tab, in: panel)
        check("S-031 Tab goes back to the add field", fieldEditorOwner(panel) === tasks.addField)
        controller.close()
    }
}
