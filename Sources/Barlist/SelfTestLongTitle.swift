import AppKit
import BarlistKit

/// Self-test steps for S-053: long task titles wrap to 2 lines, the
/// selected one and the rename field show all of it.
extension SelfTest {
    static func longTitleChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        let tasks = delegate.tasks
        let store = tasks.store
        await openPanel(delegate)
        guard let outline = panel.contentView.flatMap({ Snapshot.findOutline(in: $0) }) else {
            check("S-053 setup: the outline", false)
            return
        }
        func rows() -> [TreeItem] { (0..<outline.numberOfRows).compactMap { (outline.item(atRow: $0) as? TreeNode)?.item } }
        func synced() async { await waitUntil { rows() == tasks.visible } }
        func height(_ item: TreeItem) -> CGFloat {
            rows().firstIndex(of: item).map { outline.rect(ofRow: $0).height } ?? -1
        }
        func onScreen(_ item: TreeItem) -> Bool {
            rows().firstIndex(of: item).map { outline.visibleRect.contains(outline.rect(ofRow: $0)) } ?? false
        }

        tasks.focusNewTask()
        tasks.setExpanded(.inbox, true)
        guard let below = store.add("Под длинной"), let long = store.add(SeedData.longExample), let above = store.add("Над длинной") else {
            check("S-053 setup: three tasks in «Входящие»", false)
            return
        }
        let (a, l, b) = (TreeItem.task(above.uid), TreeItem.task(long.uid), TreeItem.task(below.uid))
        await synced()
        guard let row = rows().firstIndex(of: l) else {
            check("S-053 setup: the long task is on screen", false)
            return
        }
        let width = TitleMetrics.titleWidth(cellWidth: outline.frameOfCell(atColumn: 0, row: row).width)
        let twoLines = TitleMetrics.rowHeight(long.title, width: width, maxLines: 2)
        let whole = TitleMetrics.rowHeight(long.title, width: width, maxLines: nil)
        check("S-053 a long task takes 2 lines, cut at the end; a short one stays 28 pt",
              height(l) == twoLines && twoLines > TaskRow.height && whole > twoLines && height(a) == TaskRow.height,
              "long \(height(l)) (2 lines \(twoLines), whole \(whole)), short \(height(a))")
        func tip(_ item: TreeItem) -> String? {
            rows().firstIndex(of: item).flatMap { (outline.rowView(atRow: $0, makeIfNecessary: false) as? TreeRowView)?.titleTip }
        }
        await waitUntil { tip(l) == long.title }
        check("S-053 only the cut title has the full-text tooltip",
              tasks.truncated.contains(l) && !tasks.truncated.contains(a) && tip(l) == long.title && tip(a) == nil)

        // ↓ through the rows: each press moves one row, the selected long task opens up and closes again.
        tasks.select(a)
        await synced()
        press(.down, in: panel)
        await waitUntil { height(l) == whole }
        let opened = tasks.selection == l && height(l) == whole && onScreen(l) && !tasks.truncated.contains(l)
        press(.down, in: panel)
        await waitUntil { height(l) == twoLines }
        let closed = tasks.selection == b && height(l) == twoLines && onScreen(b)
        press(.up, in: panel)
        await waitUntil { height(l) == whole }
        let back = tasks.selection == l && height(l) == whole
        check("S-053 selecting the long task shows all of it; leaving it folds it to 2 lines; ↑↓ go one row at a time",
              opened && closed && back, "opened \(opened) closed \(closed) back \(back), height \(height(l))")

        // Rename: the field wraps and the row grows with the text.
        press(.return, in: panel)
        await waitUntil(timeout: 2) { tasks.renameField != nil && fieldEditorOwner(panel) === tasks.renameField }
        let field = tasks.renameField
        check("S-053 the rename field wraps and shows the whole title",
              tasks.editing == l && field?.cell?.wraps == true && field?.usesSingleLineMode == false && height(l) == whole,
              "editing \(tasks.editing.map { "\($0)" } ?? "nil"), field focused \(fieldEditorOwner(panel) === field), wraps \(field?.cell?.wraps == true), key \(panel.isKeyWindow), height \(height(l)) whole \(whole)")
        press(.right, in: panel)
        typeText(" и обсудить договор на следующий год, сроки и оплату", into: panel)
        await waitUntil(timeout: 2) { height(l) > whole }
        check("S-053 typing more makes the rename row taller", height(l) > whole,
              "\(height(l)), field «\(field?.currentEditor()?.string ?? field?.stringValue ?? "nil")», editing \(tasks.editing != nil)")
        press(.escape, in: panel)
        await waitUntil { height(l) == whole }
        check("S-053 Esc keeps the title; the row is the selected height again",
              long.title == SeedData.longExample && tasks.editing == nil && height(l) == whole)

        store.delete(above.uid)
        store.delete(long.uid)
        store.delete(below.uid)
        controller.close()
    }
}
