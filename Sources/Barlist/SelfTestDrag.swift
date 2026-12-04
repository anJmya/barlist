import AppKit
import BarlistKit

/// Self-test steps for S-050: drag a row onto a project or between rows.
/// AppKit's drag loop needs a real mouse, so the steps call the outline's
/// drop handlers (the ones validateDrop and acceptDrop call) with the
/// proposals AppKit makes, on the real tree, store and undo stack.
extension SelfTest {
    static func dragChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        let tasks = delegate.tasks
        let store = tasks.store
        await openPanel(delegate)
        guard let outline = panel.contentView.flatMap({ Snapshot.findOutline(in: $0) }),
              let coordinator = outline.dataSource as? TreeOutlineCoordinator else {
            check("S-050 setup: the outline and its coordinator", false)
            return
        }
        func rows() -> [TreeItem] { (0..<outline.numberOfRows).compactMap { (outline.item(atRow: $0) as? TreeNode)?.item } }
        func synced() async { await waitUntil { rows() == tasks.visible } }
        func node(_ item: TreeItem) -> Any? { outline.item(atRow: rows().firstIndex(of: item) ?? -1) }

        // Перенос › Внутри › «Глубоко»; Внутри closed. Two tasks in «Входящие».
        tasks.focusNewTask()
        let outer = store.beginNewProject(in: nil)
        store.finishNewProject(outer.uid, title: "Перенос")
        let inner = store.beginNewProject(in: outer.uid)
        store.finishNewProject(inner.uid, title: "Внутри")
        store.add("Глубоко", to: inner)
        let (outerItem, innerItem) = (TreeItem.project(outer.uid), TreeItem.project(inner.uid))
        tasks.setExpanded(.inbox, true)
        tasks.setExpanded(outerItem, true)
        tasks.setExpanded(innerItem, false)
        guard let second = store.add("Перетащить вторую"), let first = store.add("Перетащить первую") else {
            check("S-050 setup: two tasks in «Входящие»", false)
            return
        }
        let (a, b) = (TreeItem.task(first.uid), TreeItem.task(second.uid))
        await synced()

        check("S-050 the tree takes its own rows", outline.registeredDraggedTypes.contains(TreeOutlineCoordinator.rowType))
        check("S-050 tasks and projects can be picked up, «Входящие» cannot",
              node(a).flatMap { coordinator.outlineView(outline, pasteboardWriterForItem: $0) } != nil
              && node(outerItem).flatMap { coordinator.outlineView(outline, pasteboardWriterForItem: $0) } != nil
              && node(.inbox).flatMap { coordinator.outlineView(outline, pasteboardWriterForItem: $0) } == nil)

        // A press on the title goes to the outline (which starts drags); one on the circle stays with it.
        if let row = rows().firstIndex(of: a), let root = panel.contentView?.superview {
            let rect = outline.rect(ofRow: row)
            let title = outline.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
            let circleX = outline.frameOfCell(atColumn: 0, row: row).minX + Space.xs + TaskRow.iconWidth / 2
            let circle = outline.convert(NSPoint(x: circleX, y: rect.midY), to: nil)
            let onTitle = root.hitTest(root.convert(title, from: nil))
            let onCircle = root.hitTest(root.convert(circle, from: nil))
            check("S-050 a press on a row's title reaches the outline, a press on the circle the circle",
                  !(onTitle is TreeCellView) && onTitle.map { $0 === outline || $0.isDescendant(of: outline) } == true
                  && onCircle is TreeCellView, "title \(onTitle.map { "\(type(of: $0))" } ?? "nil"), circle \(onCircle.map { "\(type(of: $0))" } ?? "nil")")
        }

        // Onto a closed project: the indicator is on the project, which opens while the row rests on it.
        coordinator.beginDrag(a)
        check("S-050 the panel knows a row is dragged, so losing key status does not close it",
              panel.isDraggingRow && tasks.selection == a)
        let onto = coordinator.proposal(item: innerItem, index: -1, location: nil)
        check("S-050 over a project the indicator is on the project (the row goes inside)",
              onto?.row == innerItem && onto?.childIndex == nil, "\(String(describing: onto))")
        // The outline's own spring-loading timer.
        await waitUntil(timeout: TreeOutlineCoordinator.springDelay + 1) { tasks.isExpanded(innerItem) }
        await synced()
        check("S-050 a closed project opens while the row rests on it", tasks.isExpanded(innerItem) && rows().contains(.task(store.openTasks(in: inner).first?.uid ?? UUID())))
        coordinator.performDrop(item: innerItem, index: -1, location: nil)
        coordinator.endDrag()
        await synced()
        check("S-050 the drop puts the task inside, at the bottom, selected",
              first.project?.uid == inner.uid && tasks.tree.children(of: innerItem).last == a && tasks.selection == a
              && tasks.undoManager.undoMenuItemTitle == "Отменить перемещение" && !panel.isDraggingRow)
        sendKeyEquivalent("z", in: panel)
        await synced()
        check("S-007 ⌘Z undoes the drop", first.project == nil && tasks.tree.children(of: .inbox).first == a)

        // Between rows: the line, then the new order.
        coordinator.beginDrag(b)
        let line = coordinator.proposal(item: .inbox, index: 0, location: nil)
        check("S-050 between rows the indicator is a line at that place", line?.row == .inbox && line?.childIndex == 0)
        coordinator.performDrop(item: .inbox, index: 0, location: nil)
        coordinator.endDrag()
        await synced()
        check("S-050 the drop between rows reorders", Array(tasks.tree.children(of: .inbox).prefix(2)) == [b, a] && tasks.selection == b)

        // On a task, the line goes above or below it by the pointer's half.
        coordinator.beginDrag(b)
        if let row = rows().firstIndex(of: a) {
            let rect = outline.rect(ofRow: row)
            let lower = coordinator.proposal(item: a, index: -1, location: NSPoint(x: rect.midX, y: rect.maxY - 2))
            let upper = coordinator.proposal(item: a, index: -1, location: NSPoint(x: rect.midX, y: rect.minY + 2))
            check("S-050 over a task the line goes below or above it, by the pointer's half",
                  lower?.row == .inbox && lower?.childIndex == 2 && upper?.childIndex == 1,
                  "\(String(describing: lower)) \(String(describing: upper))")
        }
        coordinator.endDrag()

        // A project into its own descendant: no indicator, no drop.
        coordinator.beginDrag(outerItem)
        check("S-050 a project cannot be dropped into its own subproject",
              coordinator.proposal(item: innerItem, index: -1, location: nil) == nil
              && !coordinator.performDrop(item: innerItem, index: -1, location: nil) && inner.parent?.uid == outer.uid)
        coordinator.endDrag()
        store.deleteProject(outer.uid)
        store.delete(first.uid)
        store.delete(second.uid)
        controller.close()
    }
}
